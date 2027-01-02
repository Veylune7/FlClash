use std::fs;
use std::path::Path;
use std::sync::Arc;

use rusqlite::params;
use serde_json::{json, Value as Json};
use tempfile::TempDir;

use super::{at, dump_of, open_state};
use crate::aggregates::{self, AggregateSave, LEGACY_FILE, MIGRATION_KEY};
use crate::profiles;
use crate::queries::Empty;
use crate::record::{Create, Delete};
use crate::remembered;
use crate::restore::{self, Restore, Source};
use crate::state::State;

fn new_state(root: &Path) -> State {
    open_state(&at(root), Arc::default()).unwrap()
}

fn add_profile(state: &mut State, id: i64, kind: &str, label: &str) {
    let mut row = profiles::fresh(kind, "", Some(label));
    row.insert("id".into(), json!(id));
    profiles::create(state, Create { row, file: None }).unwrap();
}

fn write_staged(root: &Path, name: &str, content: &str) -> String {
    let rel = format!("temp/{name}");
    let path = root.join(&rel);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, content).unwrap();
    rel
}

fn save_agg(
    state: &mut State,
    root: &Path,
    id: i64,
    label: &str,
    sources: Json,
) -> crate::Result<bool> {
    let mut row = profiles::fresh("file", "", Some(label));
    row.insert("id".into(), json!(id));
    let spec = json!({
        "profileId": id,
        "sources": sources,
        "enablePrefix": true,
        "excludeAdNodes": false,
    })
    .to_string();
    let file = write_staged(root, &format!("agg-{id}.yaml"), "proxies: []\n");
    aggregates::save(
        state,
        AggregateSave {
            profile_id: id,
            create: true,
            row: Some(row),
            set: Default::default(),
            unset: vec![],
            spec,
            file: Some(file),
        },
    )
}

#[test]
fn save_validates_sources_and_tags() {
    let dir = TempDir::new().unwrap();
    let mut state = new_state(dir.path());
    add_profile(&mut state, 1, "url", "Sub1");
    add_profile(&mut state, 2, "file", "Sub2");
    add_profile(&mut state, 3, "custom", "Custom");

    assert!(save_agg(
        &mut state,
        dir.path(),
        10,
        "Self",
        json!([{"profileId": 10, "tag": "S1"}]),
    )
    .is_err());
    assert!(save_agg(
        &mut state,
        dir.path(),
        10,
        "Dup",
        json!([{"profileId": 1, "tag": "S1"}, {"profileId": 1, "tag": "S2"}]),
    )
    .is_err());
    assert!(save_agg(
        &mut state,
        dir.path(),
        10,
        "DupTag",
        json!([{"profileId": 1, "tag": "a"}, {"profileId": 2, "tag": "A"}]),
    )
    .is_err());
    assert!(save_agg(
        &mut state,
        dir.path(),
        10,
        "CustomSrc",
        json!([{"profileId": 3, "tag": "S1"}]),
    )
    .is_err());
    assert!(save_agg(
        &mut state,
        dir.path(),
        10,
        "Agg1",
        json!([{"profileId": 1, "tag": "S1"}, {"profileId": 2, "tag": "S2"}]),
    )
    .unwrap());
    assert!(save_agg(
        &mut state,
        dir.path(),
        11,
        "Nested",
        json!([{"profileId": 10, "tag": "S1"}]),
    )
    .is_err());
}

#[test]
fn deleting_source_marks_invalid_and_deleting_aggregate_keeps_sources() {
    let dir = TempDir::new().unwrap();
    let mut state = new_state(dir.path());
    add_profile(&mut state, 1, "url", "Sub1");
    add_profile(&mut state, 2, "file", "Sub2");
    assert!(save_agg(
        &mut state,
        dir.path(),
        10,
        "Agg1",
        json!([{"profileId": 1, "tag": "A"}, {"profileId": 2, "tag": "B"}]),
    )
    .unwrap());

    profiles::delete(&mut state, Delete { id: 1 }).unwrap();
    let specs = aggregates::all(&state.database.conn).unwrap();
    let parsed: Json = serde_json::from_str(&specs["10"]).unwrap();
    assert_eq!(parsed["sources"].as_array().unwrap().len(), 1);
    assert_eq!(parsed["invalidSources"][0]["profileId"], 1);
    assert_eq!(parsed["invalidSources"][0]["tag"], "A");
    assert_eq!(parsed["invalidSources"][0]["label"], "Sub1");

    profiles::delete(&mut state, Delete { id: 10 }).unwrap();
    assert!(aggregates::all(&state.database.conn).unwrap().is_empty());
    let remaining: i64 = state
        .database
        .conn
        .query_row("SELECT COUNT(*) FROM profiles WHERE id = 2", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(remaining, 1);
}

#[test]
fn compatible_restore_preserves_local_is_idempotent_and_cleans_orphans() {
    let root = TempDir::new().unwrap();
    let live_dir = root.path().join("live");
    let backup_dir = root.path().join("backup");

    {
        fs::create_dir_all(&backup_dir).unwrap();
        let mut bstate = new_state(&backup_dir);
        add_profile(&mut bstate, 1, "url", "Sub1");
        add_profile(&mut bstate, 2, "url", "Sub2");
        assert!(save_agg(
            &mut bstate,
            &backup_dir,
            10,
            "BackupAgg10",
            json!([{"profileId": 1, "tag": "BK"}]),
        )
        .unwrap());
        assert!(save_agg(
            &mut bstate,
            &backup_dir,
            20,
            "BackupAgg20",
            json!([{"profileId": 2, "tag": "S2"}]),
        )
        .unwrap());
        let staging = live_dir.join("temp/staging");
        fs::create_dir_all(&staging).unwrap();
        bstate.back_up(&staging).unwrap();
        let src_profile = backup_dir.join("profiles/10.yaml");
        let dst_profile = staging.join("profiles/10.yaml");
        fs::create_dir_all(dst_profile.parent().unwrap()).unwrap();
        fs::copy(src_profile, dst_profile).unwrap();
        let orphan_conn = rusqlite::Connection::open(staging.join("database.sqlite")).unwrap();
        orphan_conn
            .execute(
                "INSERT INTO aggregate_profiles (profile_id, spec) VALUES (?, ?)",
                params![999, r#"{"profileId":999,"sources":[]}"#],
            )
            .unwrap();
    }

    let mut lstate = new_state(&live_dir);
    add_profile(&mut lstate, 1, "url", "Sub1");
    assert!(save_agg(
        &mut lstate,
        &live_dir,
        10,
        "LocalAgg10",
        json!([{"profileId": 1, "tag": "LOC"}]),
    )
    .unwrap());
    fs::write(live_dir.join("profiles/10.yaml"), "local: true\n").unwrap();

    let compatible_restore = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all: true },
        compatible: true,
        settings: None,
    };
    restore::run(&mut lstate, compatible_restore).unwrap();
    let after_first = dump_of(&live_dir);
    let specs = aggregates::all(&lstate.database.conn).unwrap();
    assert!(specs.contains_key("10"));
    assert!(specs.contains_key("20"));
    assert!(!specs.contains_key("999"));
    let spec10: Json = serde_json::from_str(&specs["10"]).unwrap();
    assert_eq!(spec10["sources"][0]["tag"], "LOC");
    assert_eq!(
        fs::read_to_string(live_dir.join("profiles/10.yaml")).unwrap(),
        "local: true\n"
    );

    let repeat_restore = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all: true },
        compatible: true,
        settings: None,
    };
    restore::run(&mut lstate, repeat_restore).unwrap();
    assert_eq!(dump_of(&live_dir), after_first);
    assert_eq!(
        aggregates::cleanup_orphans(&lstate.database.conn, Empty {}).unwrap(),
        0
    );

    let override_restore = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all: true },
        compatible: false,
        settings: None,
    };
    restore::run(&mut lstate, override_restore).unwrap();
    let overridden = aggregates::all(&lstate.database.conn).unwrap();
    let overridden10: Json = serde_json::from_str(&overridden["10"]).unwrap();
    assert_eq!(overridden10["sources"][0]["tag"], "BK");
    assert!(!overridden.contains_key("999"));
}

#[test]
fn compatible_restore_refuses_turning_local_aggregate_source_into_aggregate() {
    let root = TempDir::new().unwrap();
    let live_dir = root.path().join("live");
    let backup_dir = root.path().join("backup");

    {
        fs::create_dir_all(&backup_dir).unwrap();
        let mut bstate = new_state(&backup_dir);
        add_profile(&mut bstate, 2, "url", "Sub2");
        assert!(save_agg(
            &mut bstate,
            &backup_dir,
            1,
            "BackupTurns1IntoAgg",
            json!([{"profileId": 2, "tag": "B2"}]),
        )
        .unwrap());
        let staging = live_dir.join("temp/staging");
        fs::create_dir_all(&staging).unwrap();
        bstate.back_up(&staging).unwrap();
    }

    let mut lstate = new_state(&live_dir);
    add_profile(&mut lstate, 1, "url", "LocalSource1");
    assert!(save_agg(
        &mut lstate,
        &live_dir,
        10,
        "LocalAggUsing1",
        json!([{"profileId": 1, "tag": "S1"}]),
    )
    .unwrap());

    let restore = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all: true },
        compatible: true,
        settings: None,
    };
    restore::run(&mut lstate, restore).unwrap();
    let specs = aggregates::all(&lstate.database.conn).unwrap();
    assert!(specs.contains_key("10"));
    assert!(!specs.contains_key("1"));
}

#[test]
fn unsupported_and_malformed_legacy_files_stay_unrenamed() {
    let dir = TempDir::new().unwrap();
    let mut state = new_state(dir.path());
    let legacy_path = dir.path().join(LEGACY_FILE);

    fs::write(&legacy_path, r#"{"version": 99, "profiles": []}"#).unwrap();
    aggregates::migrate_legacy_file(&mut state, &at(dir.path())).unwrap();
    assert!(legacy_path.exists());
    let found = remembered::all(&state.database.conn).unwrap();
    let notice: Json = serde_json::from_str(&found[MIGRATION_KEY]).unwrap();
    assert_eq!(notice["status"], "unsupported_version");

    fs::write(&legacy_path, r#"{bad json password: "secret""#).unwrap();
    aggregates::migrate_legacy_file(&mut state, &at(dir.path())).unwrap();
    assert!(legacy_path.exists());
    let found = remembered::all(&state.database.conn).unwrap();
    let notice: Json = serde_json::from_str(&found[MIGRATION_KEY]).unwrap();
    assert_eq!(notice["status"], "parse_error");
    assert!(!notice["error"].as_str().unwrap().contains("secret"));
}

#[test]
fn migrates_legacy_recipe_v2_and_reports_inline_nodes() {
    let dir = TempDir::new().unwrap();
    let mut state = new_state(dir.path());
    add_profile(&mut state, 1, "url", "Sub1");
    add_profile(&mut state, 10, "file", "Agg10");
    add_profile(&mut state, 11, "file", "InlineOnly");
    add_profile(&mut state, 12, "custom", "Custom");

    let legacy = json!({
        "version": 2,
        "profiles": [
            {
                "profileId": 10,
                "sources": [{"profileId": 1, "tag": "A"}],
                "inlineNodes": [
                    {"id": "n1", "tag": "N1", "definition": {"name": "Landing", "password": "secret"}}
                ],
                "enablePrefix": true,
                "excludeAdNodes": true
            },
            {
                "profileId": 11,
                "sources": [],
                "inlineNodes": [{"id": "n2", "tag": "N2", "definition": {"name": "Solo"}}]
            },
            {
                "profileId": 12,
                "sources": [{"profileId": 1, "tag": "A"}]
            }
        ]
    });
    let legacy_path = dir.path().join(LEGACY_FILE);
    fs::write(&legacy_path, legacy.to_string()).unwrap();

    aggregates::migrate_legacy_file(&mut state, &at(dir.path())).unwrap();
    assert!(!legacy_path.exists());
    assert!(dir.path().join("aggregate_profiles.json.migrated").exists());

    let specs = aggregates::all(&state.database.conn).unwrap();
    assert!(specs.contains_key("10"));
    assert!(!specs.contains_key("11"));
    assert!(!specs.contains_key("12"));
    let migrated: Json = serde_json::from_str(&specs["10"]).unwrap();
    assert_eq!(migrated["excludeAdNodes"], true);
    assert_eq!(migrated["migrationInlineNodes"][0], "N1 (Landing)");

    let found = remembered::all(&state.database.conn).unwrap();
    let notice: Json = serde_json::from_str(&found[MIGRATION_KEY]).unwrap();
    assert_eq!(notice["status"], "migrated");
    assert_eq!(notice["droppedInlineItems"].as_array().unwrap().len(), 1);
    assert_eq!(notice["unmigrated"].as_array().unwrap().len(), 2);
}

#[test]
fn sanitize_error_redacts_multiformat_secrets() {
    let raw = "url: https://sub.example.com/?token=topsecret123\n\
link: vless://11111111-2222-3333-4444-555555555555@a.test:443#n\n\
{\"password\":\"json-pw\",\"username\":\"alice\",\"short-id\":\"abcd\"}\n\
password: \"yaml-double\"\n\
password: 'yaml-single'\n\
public-key: unquoted-pub\n\
definition: {name: \"secret\", password: \"inner\"}\n\
definition:\n  type: trojan\n  password: nested-yaml-password\n\
definition: |\n  server: hidden.example.com\n  password: scalar-password\n\
after: keep-me\n";
    let clean = aggregates::sanitize_error(raw);
    for secret in [
        "topsecret123",
        "11111111-2222-3333-4444-555555555555",
        "json-pw",
        "alice",
        "abcd",
        "yaml-double",
        "yaml-single",
        "unquoted-pub",
        "inner",
        "nested-yaml-password",
        "scalar-password",
    ] {
        assert!(!clean.contains(secret), "leaked {secret}: {clean}");
    }
    assert!(clean.contains("[redacted-link]"));
    assert!(clean.contains("after: keep-me"));
}
