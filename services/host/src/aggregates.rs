use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

use concord_proto::ApiError;
use regex::Regex;
use rusqlite::{params, Connection, OptionalExtension};
use serde::Deserialize;
use serde_json::{json, Map, Value as Json};

use crate::api::Topic;
use crate::database::FILE;
use crate::files::{profile_entries, Changes};
use crate::profiles;
use crate::queries::Empty;
use crate::record::{self, Create, Delete, Edit, Update};
use crate::remembered;
use crate::settings::edits::Edits;
use crate::state::State;
use crate::{Home, Result};

pub(crate) const TABLE: &str = "aggregate_profiles";
pub(crate) const AGGREGATES: Topic<BTreeMap<String, String>> = Topic::new(TABLE);
pub(crate) const LEGACY_FILE: &str = "aggregate_profiles.json";
pub(crate) const MIGRATION_KEY: &str = "kirz_aggregate_migration";

const MAX_LEGACY_VERSION: i64 = 2;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct AggregatePut {
    pub profile_id: i64,
    pub spec: String,
    pub file: Option<String>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct AggregateSave {
    pub profile_id: i64,
    pub create: bool,
    pub row: Option<Map<String, Json>>,
    #[serde(default)]
    pub set: Map<String, Json>,
    #[serde(default)]
    pub unset: Vec<String>,
    pub spec: String,
    pub file: Option<String>,
}

#[derive(Default)]
pub(crate) struct BackupRecipes {
    pub specs: BTreeMap<i64, String>,
    pub notice: Option<String>,
}

fn ensure_table(tx: &Connection) -> Result<()> {
    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS aggregate_profiles
             (profile_id INTEGER NOT NULL PRIMARY KEY
                  REFERENCES profiles (id) ON DELETE CASCADE,
              spec TEXT NOT NULL)",
    )?;
    Ok(())
}

pub(crate) fn all(conn: &Connection) -> Result<BTreeMap<String, String>> {
    if !conn.table_exists(None, TABLE)? {
        return Ok(BTreeMap::new());
    }
    let mut select =
        conn.prepare("SELECT profile_id, spec FROM aggregate_profiles ORDER BY profile_id")?;
    let rows = select.query_map([], |row| {
        let id: i64 = row.get(0)?;
        let spec: String = row.get(1)?;
        Ok((id.to_string(), spec))
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub(crate) fn existing_ids(conn: &Connection) -> Result<BTreeSet<i64>> {
    if !conn.table_exists(None, TABLE)? {
        return Ok(BTreeSet::new());
    }
    let mut select = conn.prepare("SELECT profile_id FROM aggregate_profiles")?;
    let rows = select.query_map([], |row| row.get(0))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub(crate) fn list(conn: &Connection, _: Empty) -> Result<BTreeMap<String, String>> {
    all(conn)
}

pub(crate) fn put(tx: &Connection, files: &mut Changes, put: AggregatePut) -> Result<()> {
    if !profile_exists(tx, put.profile_id)? {
        return Err(ApiError::not_found("profiles", put.profile_id.to_string()).into());
    }
    validate_spec(tx, put.profile_id, &put.spec, false)?;
    if let Some(file) = put.file {
        let [config, _] = profile_entries(put.profile_id);
        files.place(&file, &config)?;
    }
    upsert_spec(tx, put.profile_id, &put.spec)
}

pub(crate) fn save(state: &mut State, save: AggregateSave) -> Result<bool> {
    let AggregateSave {
        profile_id,
        create,
        row,
        set,
        unset,
        spec,
        file,
    } = save;
    if create {
        let row = row.ok_or_else(|| record::refused("row"))?;
        if row.get("id").and_then(Json::as_i64) != Some(profile_id) {
            return Err(record::refused("profile_id"));
        }
        let edits = match state.settings().current_profile() {
            None => Edits::default().set(profiles::CURRENT, profile_id),
            Some(_) => Edits::default(),
        };
        let (saved, _) = state.write_with(edits, |tx, files| {
            validate_spec(tx, profile_id, &spec, true)?;
            profiles::insert(tx, files, Create { row, file })?;
            upsert_spec(tx, profile_id, &spec)?;
            Ok(true)
        })?;
        Ok(saved)
    } else {
        state.write(|tx, files| {
            validate_spec(tx, profile_id, &spec, true)?;
            let edit = Edit {
                expect: Map::new(),
                set,
                unset,
            };
            let updated = profiles::update(
                tx,
                files,
                Update {
                    id: profile_id,
                    edit,
                    file,
                },
            )?;
            if !updated {
                return Ok(false);
            }
            upsert_spec(tx, profile_id, &spec)?;
            Ok(true)
        })
    }
}

pub(crate) fn delete(tx: &Connection, Delete { id }: Delete) -> Result<()> {
    if !tx.table_exists(None, TABLE)? {
        return Ok(());
    }
    tx.execute("DELETE FROM aggregate_profiles WHERE profile_id = ?", [id])?;
    Ok(())
}

pub(crate) fn cleanup_orphans(tx: &Connection, _: Empty) -> Result<usize> {
    if !tx.table_exists(None, TABLE)? {
        return Ok(0);
    }
    let removed = tx.execute(
        "DELETE FROM aggregate_profiles WHERE profile_id NOT IN (SELECT id FROM profiles)",
        [],
    )?;
    Ok(removed)
}

pub(crate) fn on_profile_deleted(
    tx: &Connection,
    deleted_id: i64,
    deleted_label: &str,
) -> Result<()> {
    if !tx.table_exists(None, TABLE)? {
        return Ok(());
    }
    tx.execute(
        "DELETE FROM aggregate_profiles WHERE profile_id = ?",
        [deleted_id],
    )?;
    let rows = read_all_rows(tx)?;
    for (profile_id, spec_text) in rows {
        let Ok(mut spec) = serde_json::from_str::<Json>(&spec_text) else {
            continue;
        };
        let Some(object) = spec.as_object_mut() else {
            continue;
        };
        let Some(removed_tag) = detach_source(object, deleted_id) else {
            continue;
        };
        record_invalid_source(object, deleted_id, &removed_tag, deleted_label);
        let updated = serde_json::to_string(&spec)
            .map_err(|error| ApiError::internal(error.to_string()))?;
        tx.execute(
            "UPDATE aggregate_profiles SET spec = ? WHERE profile_id = ?",
            params![updated, profile_id],
        )?;
    }
    Ok(())
}

pub(crate) fn read_backup_recipes(staging: &Path) -> Result<BackupRecipes> {
    let specs = read_backup_db_recipes(&staging.join(FILE))?;
    if !specs.is_empty() {
        return Ok(BackupRecipes {
            specs,
            notice: None,
        });
    }
    let legacy_path = staging.join(LEGACY_FILE);
    if !legacy_path.is_file() {
        return Ok(BackupRecipes::default());
    }
    let text = match fs::read_to_string(&legacy_path) {
        Ok(text) => text,
        Err(error) => {
            let notice = make_error_notice("parse_error", &sanitize_error(&error.to_string()));
            return Ok(BackupRecipes {
                specs: BTreeMap::new(),
                notice: Some(notice),
            });
        }
    };
    Ok(parse_legacy_without_db(&text))
}

fn read_backup_db_recipes(db_path: &Path) -> Result<BTreeMap<i64, String>> {
    if !db_path.is_file() {
        return Ok(BTreeMap::new());
    }
    let Ok(conn) = Connection::open(db_path) else {
        return Ok(BTreeMap::new());
    };
    if !conn.table_exists(None, TABLE).unwrap_or(false) {
        return Ok(BTreeMap::new());
    }
    read_all_rows(&conn)
}

pub(crate) fn restore_recipes(
    tx: &Connection,
    incoming: &BackupRecipes,
    replaces: bool,
) -> Result<()> {
    let live_profiles = read_live_profiles(tx)?;
    let had_table = tx.table_exists(None, TABLE)?;
    let valid_incoming: BTreeMap<i64, String> = incoming
        .specs
        .iter()
        .filter(|(id, _)| {
            live_profiles
                .get(id)
                .is_some_and(|(kind, _)| kind != "custom")
        })
        .map(|(id, spec)| (*id, spec.clone()))
        .collect();
    if replaces {
        if had_table {
            tx.execute_batch("DELETE FROM aggregate_profiles WHERE true")?;
        }
        if !valid_incoming.is_empty() {
            ensure_table(tx)?;
            let aggregate_ids: BTreeSet<i64> = valid_incoming.keys().copied().collect();
            for (profile_id, raw_spec) in &valid_incoming {
                let reconciled =
                    reconcile_restored_spec(*profile_id, raw_spec, &live_profiles, &aggregate_ids);
                upsert_spec(tx, *profile_id, &reconciled)?;
            }
        }
        cleanup_orphans(tx, Empty {})?;
    } else {
        let local_ids = existing_ids(tx)?;
        let mut local_source_ids = BTreeSet::new();
        for (_, raw) in read_all_rows(tx)? {
            local_source_ids.extend(extract_source_ids(&raw));
        }
        if !valid_incoming.is_empty() {
            ensure_table(tx)?;
            let mut all_aggregates = local_ids.clone();
            all_aggregates.extend(
                valid_incoming
                    .keys()
                    .copied()
                    .filter(|id| !local_source_ids.contains(id)),
            );
            for (profile_id, raw_spec) in &valid_incoming {
                if local_ids.contains(profile_id) || local_source_ids.contains(profile_id) {
                    continue;
                }
                let reconciled =
                    reconcile_restored_spec(*profile_id, raw_spec, &live_profiles, &all_aggregates);
                tx.execute(
                    "INSERT OR IGNORE INTO aggregate_profiles (profile_id, spec) VALUES (?, ?)",
                    params![profile_id, reconciled],
                )?;
            }
        }
        cleanup_orphans(tx, Empty {})?;
    }
    if let Some(notice) = &incoming.notice {
        remembered::set(tx, MIGRATION_KEY, notice)?;
    }
    Ok(())
}

pub(crate) fn migrate_legacy_file(state: &mut State, home: &Home) -> Result<()> {
    let legacy_path = find_legacy_file(home);
    let Some(legacy_path) = legacy_path else {
        return Ok(());
    };
    let text = match fs::read_to_string(&legacy_path) {
        Ok(text) => text,
        Err(error) => {
            let notice = make_error_notice("parse_error", &sanitize_error(&error.to_string()));
            state.write(|tx, _| remembered::set(tx, MIGRATION_KEY, &notice))?;
            return Ok(());
        }
    };
    let outcome = parse_legacy_for_db(&state.database.conn, &text)?;
    if !outcome.can_rename {
        if let Some(notice) = outcome.notice {
            state.write(|tx, _| remembered::set(tx, MIGRATION_KEY, &notice))?;
        }
        return Ok(());
    }
    state.write(|tx, _| {
        if !outcome.specs.is_empty() {
            ensure_table(tx)?;
            for (profile_id, spec) in &outcome.specs {
                tx.execute(
                    "INSERT OR IGNORE INTO aggregate_profiles (profile_id, spec) VALUES (?, ?)",
                    params![profile_id, spec],
                )?;
            }
        }
        if let Some(notice) = &outcome.notice {
            remembered::set(tx, MIGRATION_KEY, notice)?;
        }
        Ok(())
    })?;
    let migrated = legacy_path.with_extension("json.migrated");
    let _ = fs::rename(&legacy_path, &migrated);
    Ok(())
}

pub(crate) fn sanitize_error(input: &str) -> String {
    let without_definitions = redact_definitions(input);
    let without_links = link_regex().replace_all(&without_definitions, "[redacted-link]");
    let without_dquoted =
        double_quoted_secret_regex().replace_all(&without_links, r#"$1"[redacted]""#);
    let without_squoted =
        single_quoted_secret_regex().replace_all(&without_dquoted, "$1'[redacted]'");
    unquoted_secret_regex()
        .replace_all(&without_squoted, "$1[redacted]")
        .into_owned()
}

fn link_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)(?:vless|vmess|ss|ssr|trojan|hysteria2?|hy2|tuic|socks5?|https?|anytls|wireguard|wg|snell)://[^\s'")\]\},]+"#,
        )
        .expect("valid link regex")
    })
}

fn double_quoted_secret_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)(["']?\b(?:password|username|short[-_]?id|public[-_]?key|private[-_]?key|age[-_]?secret[-_]?key|uuid|secret|token|psk|auth[-_]?str|auth[-_]?key|access[-_]?token|api[-_]?key)\b["']?\s*[:=]\s*)"(?:\\.|[^"\\\r\n])*""#,
        )
        .expect("valid double-quoted secret regex")
    })
}

fn single_quoted_secret_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)(["']?\b(?:password|username|short[-_]?id|public[-_]?key|private[-_]?key|age[-_]?secret[-_]?key|uuid|secret|token|psk|auth[-_]?str|auth[-_]?key|access[-_]?token|api[-_]?key)\b["']?\s*[:=]\s*)'(?:\\.|[^'\\\r\n])*'"#,
        )
        .expect("valid single-quoted secret regex")
    })
}

fn unquoted_secret_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)(["']?\b(?:password|username|short[-_]?id|public[-_]?key|private[-_]?key|age[-_]?secret[-_]?key|uuid|secret|token|psk|auth[-_]?str|auth[-_]?key|access[-_]?token|api[-_]?key)\b["']?\s*[:=]\s*)[^\s,}\]"'&;\r\n]+"#,
        )
        .expect("valid unquoted secret regex")
    })
}

fn definition_key_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)["']?\bdefinition\b["']?\s*[:=][ \t]*"#)
            .expect("valid definition regex")
    })
}

fn redact_definitions(input: &str) -> String {
    let mut output = String::with_capacity(input.len());
    let mut cursor = 0;
    while let Some(found) = definition_key_regex().find_at(input, cursor) {
        let end = found.end();
        let rest = &input[end..];
        let trimmed = rest.trim_start();
        if trimmed.starts_with('{') {
            let leading = rest.len() - trimmed.len();
            if let Some(close_offset) = find_balanced_brace(trimmed) {
                output.push_str(&input[cursor..end]);
                if !input[cursor..end].ends_with([' ', '\t']) {
                    output.push(' ');
                }
                output.push_str("[redacted]");
                cursor = end + leading + close_offset;
                continue;
            }
        }
        let scalar_rest = strip_yaml_block_header(rest);
        if scalar_rest.starts_with('\n') || scalar_rest.starts_with("\r\n") {
            let line_start = input[..found.start()]
                .rfind('\n')
                .map_or(0, |index| index + 1);
            let base_indent = input[line_start..found.start()]
                .chars()
                .take_while(|ch| *ch == ' ' || *ch == '\t')
                .count();
            let block_len = indented_yaml_block_len(scalar_rest, base_indent);
            if block_len > 0 {
                output.push_str(&input[cursor..end]);
                if !input[cursor..end].ends_with([' ', '\t']) {
                    output.push(' ');
                }
                output.push_str("[redacted]");
                cursor = end + (rest.len() - scalar_rest.len()) + block_len;
                continue;
            }
        }
        output.push_str(&input[cursor..end]);
        cursor = end;
    }
    output.push_str(&input[cursor..]);
    output
}

fn strip_yaml_block_header(rest: &str) -> &str {
    for header in ["|-", "|+", ">-", ">+", "|", ">"] {
        if let Some(stripped) = rest.strip_prefix(header) {
            return stripped;
        }
    }
    rest
}

fn find_balanced_brace(text: &str) -> Option<usize> {
    let mut depth = 0usize;
    let mut in_string = false;
    let mut quote = '\0';
    let mut escaped = false;
    for (idx, ch) in text.char_indices() {
        if in_string {
            if escaped {
                escaped = false;
            } else if ch == '\\' {
                escaped = true;
            } else if ch == quote {
                in_string = false;
            }
            continue;
        }
        match ch {
            '"' | '\'' => {
                in_string = true;
                quote = ch;
            }
            '{' => depth += 1,
            '}' => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    return Some(idx + ch.len_utf8());
                }
            }
            _ => {}
        }
    }
    None
}

fn indented_yaml_block_len(rest: &str, base_indent: usize) -> usize {
    let mut consumed = 0usize;
    let mut has_child = false;
    for segment in rest.split_inclusive('\n') {
        let stripped = segment.trim_end_matches(['\r', '\n']);
        if consumed == 0 && stripped.is_empty() {
            consumed += segment.len();
            continue;
        }
        if stripped.trim().is_empty() {
            consumed += segment.len();
            continue;
        }
        let indent = stripped
            .chars()
            .take_while(|ch| *ch == ' ' || *ch == '\t')
            .count();
        if indent > base_indent {
            has_child = true;
            consumed += segment.len();
        } else {
            break;
        }
    }
    if !has_child {
        return 0;
    }
    let slice = &rest[..consumed];
    if slice.ends_with("\r\n") {
        consumed - 2
    } else if slice.ends_with('\n') {
        consumed - 1
    } else {
        consumed
    }
}

fn upsert_spec(tx: &Connection, profile_id: i64, spec: &str) -> Result<()> {
    ensure_table(tx)?;
    tx.execute(
        "INSERT OR REPLACE INTO aggregate_profiles (profile_id, spec) VALUES (?, ?)",
        params![profile_id, spec],
    )?;
    Ok(())
}

fn profile_exists(tx: &Connection, id: i64) -> Result<bool> {
    let found: Option<i64> = tx
        .query_row("SELECT id FROM profiles WHERE id = ?", [id], |row| {
            row.get(0)
        })
        .optional()?;
    Ok(found.is_some())
}

fn read_all_rows(conn: &Connection) -> Result<BTreeMap<i64, String>> {
    if !conn.table_exists(None, TABLE)? {
        return Ok(BTreeMap::new());
    }
    let mut select =
        conn.prepare("SELECT profile_id, spec FROM aggregate_profiles ORDER BY profile_id")?;
    let rows = select.query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

fn read_live_profiles(conn: &Connection) -> Result<BTreeMap<i64, (String, String)>> {
    let mut select = conn.prepare("SELECT id, type, label, url FROM profiles")?;
    let rows = select.query_map([], |row| {
        let id: i64 = row.get(0)?;
        let kind: String = row.get(1)?;
        let label: Option<String> = row.get(2)?;
        let url: String = row.get(3)?;
        let shown = profiles::shown(id, label.as_deref().unwrap_or_default(), &url);
        Ok((id, (kind, shown)))
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

fn validate_spec(
    tx: &Connection,
    profile_id: i64,
    spec_text: &str,
    require_sources_exist: bool,
) -> Result<()> {
    let spec: Json = serde_json::from_str(spec_text)
        .map_err(|_| ApiError::invalid_field("spec", "aggregate spec is not valid JSON"))?;
    let object = spec
        .as_object()
        .ok_or_else(|| ApiError::invalid_field("spec", "aggregate spec must be an object"))?;
    if object.get("profileId").and_then(Json::as_i64) != Some(profile_id) {
        return Err(ApiError::invalid_field("profileId", "spec profileId does not match").into());
    }
    let sources = object
        .get("sources")
        .and_then(Json::as_array)
        .ok_or_else(|| ApiError::invalid_field("sources", "sources must be a list"))?;
    let mut source_ids = Vec::with_capacity(sources.len());
    let mut seen_ids = BTreeSet::new();
    let mut seen_tags = BTreeSet::new();
    for entry in sources {
        let Some(entry_obj) = entry.as_object() else {
            return Err(ApiError::invalid_field("sources", "invalid source entry").into());
        };
        let Some(source_id) = entry_obj.get("profileId").and_then(Json::as_i64) else {
            return Err(ApiError::invalid_field("sources", "source profileId missing").into());
        };
        let tag = entry_obj
            .get("tag")
            .and_then(Json::as_str)
            .unwrap_or_default()
            .trim();
        if tag.is_empty() {
            return Err(ApiError::invalid_field("sources", "source tag cannot be empty").into());
        }
        if source_id == profile_id {
            return Err(
                ApiError::invalid_field("sources", "aggregate cannot reference itself").into(),
            );
        }
        if !seen_ids.insert(source_id) {
            return Err(ApiError::invalid_field("sources", "duplicate source profile").into());
        }
        if !seen_tags.insert(tag.to_lowercase()) {
            return Err(ApiError::invalid_field("sources", "duplicate source tag").into());
        }
        source_ids.push(source_id);
    }

    let existing = read_all_rows(tx)?;
    let mut graph: BTreeMap<i64, Vec<i64>> = BTreeMap::new();
    for (agg_id, raw) in &existing {
        let ids = extract_source_ids(raw);
        if *agg_id != profile_id && ids.contains(&profile_id) {
            return Err(ApiError::invalid_field(
                "profile_id",
                "profile is already used as a source by another aggregate",
            )
            .into());
        }
        graph.insert(*agg_id, ids);
    }
    for &source_id in &source_ids {
        if existing.contains_key(&source_id) {
            return Err(ApiError::invalid_field(
                "sources",
                "aggregate profile cannot reference another aggregate",
            )
            .into());
        }
        let kind: Option<String> = tx
            .query_row(
                "SELECT type FROM profiles WHERE id = ?",
                [source_id],
                |row| row.get(0),
            )
            .optional()?;
        match kind.as_deref() {
            None if require_sources_exist => {
                return Err(ApiError::not_found("profiles", source_id.to_string()).into());
            }
            Some("custom") => {
                return Err(ApiError::invalid_field(
                    "sources",
                    "custom profile cannot be an aggregate source",
                )
                .into());
            }
            _ => {}
        }
    }
    graph.insert(profile_id, source_ids);
    if has_cycle(&graph, profile_id) {
        return Err(ApiError::invalid_field("sources", "aggregate source cycle detected").into());
    }
    Ok(())
}

fn extract_source_ids(raw: &str) -> Vec<i64> {
    let Ok(value) = serde_json::from_str::<Json>(raw) else {
        return vec![];
    };
    value
        .get("sources")
        .and_then(Json::as_array)
        .map(|items| {
            items
                .iter()
                .filter_map(|item| item.get("profileId").and_then(Json::as_i64))
                .collect()
        })
        .unwrap_or_default()
}

fn has_cycle(graph: &BTreeMap<i64, Vec<i64>>, start: i64) -> bool {
    let mut visited = BTreeSet::new();
    let mut stack = BTreeSet::new();
    dfs_cycle(graph, start, &mut visited, &mut stack)
}

fn dfs_cycle(
    graph: &BTreeMap<i64, Vec<i64>>,
    node: i64,
    visited: &mut BTreeSet<i64>,
    stack: &mut BTreeSet<i64>,
) -> bool {
    if !stack.insert(node) {
        return true;
    }
    if visited.insert(node) {
        if let Some(children) = graph.get(&node) {
            for &child in children {
                if dfs_cycle(graph, child, visited, stack) {
                    return true;
                }
            }
        }
    }
    stack.remove(&node);
    false
}

fn detach_source(spec: &mut Map<String, Json>, deleted_id: i64) -> Option<String> {
    let sources = spec.get_mut("sources")?.as_array_mut()?;
    let mut removed_tag = None;
    sources.retain(|entry| {
        if entry.get("profileId").and_then(Json::as_i64) == Some(deleted_id) {
            if removed_tag.is_none() {
                removed_tag = Some(
                    entry
                        .get("tag")
                        .and_then(Json::as_str)
                        .unwrap_or_default()
                        .to_owned(),
                );
            }
            false
        } else {
            true
        }
    });
    removed_tag
}

fn record_invalid_source(
    spec: &mut Map<String, Json>,
    deleted_id: i64,
    tag: &str,
    label: &str,
) {
    let is_empty_sources = spec
        .get("sources")
        .and_then(Json::as_array)
        .is_none_or(Vec::is_empty);
    let invalid = spec
        .entry("invalidSources")
        .or_insert_with(|| Json::Array(vec![]));
    if let Some(list) = invalid.as_array_mut() {
        let already = list
            .iter()
            .any(|item| item.get("profileId").and_then(Json::as_i64) == Some(deleted_id));
        if !already {
            list.push(json!({
                "profileId": deleted_id,
                "tag": tag,
                "label": label,
            }));
        }
    }
    let display = if !label.is_empty() && !tag.is_empty() {
        format!("{tag} ({label})")
    } else if !label.is_empty() {
        label.to_owned()
    } else if !tag.is_empty() {
        tag.to_owned()
    } else {
        deleted_id.to_string()
    };
    let report = spec
        .entry("lastReport")
        .or_insert_with(|| Json::Object(Map::new()));
    if let Some(report_obj) = report.as_object_mut() {
        let missing = report_obj
            .entry("missingSources")
            .or_insert_with(|| Json::Array(vec![]));
        if let Some(list) = missing.as_array_mut() {
            if !list.iter().any(|item| item.as_str() == Some(&display)) {
                list.push(Json::String(display));
            }
        }
        report_obj.insert("allSourcesMissing".into(), Json::Bool(is_empty_sources));
    }
}

fn reconcile_restored_spec(
    profile_id: i64,
    raw_spec: &str,
    live_profiles: &BTreeMap<i64, (String, String)>,
    aggregate_ids: &BTreeSet<i64>,
) -> String {
    let Ok(mut spec) = serde_json::from_str::<Json>(raw_spec) else {
        return raw_spec.to_owned();
    };
    let Some(object) = spec.as_object_mut() else {
        return raw_spec.to_owned();
    };
    object.insert("profileId".into(), json!(profile_id));
    let mut dropped = Vec::new();
    let mut seen = BTreeSet::new();
    if let Some(sources) = object.get_mut("sources").and_then(Json::as_array_mut) {
        sources.retain(|entry| {
            let Some(source_id) = entry.get("profileId").and_then(Json::as_i64) else {
                return false;
            };
            let tag = entry
                .get("tag")
                .and_then(Json::as_str)
                .unwrap_or_default()
                .trim()
                .to_owned();
            if source_id == profile_id || !seen.insert(source_id) {
                return false;
            }
            let invalid_kind = aggregate_ids.contains(&source_id)
                || live_profiles
                    .get(&source_id)
                    .is_none_or(|(kind, _)| kind == "custom");
            if invalid_kind {
                dropped.push((source_id, tag));
                return false;
            }
            true
        });
    }
    for (source_id, tag) in dropped {
        record_invalid_source(object, source_id, &tag, "");
    }
    serde_json::to_string(&spec).unwrap_or_else(|_| raw_spec.to_owned())
}

fn find_legacy_file(home: &Home) -> Option<PathBuf> {
    let in_files = home.files.join(LEGACY_FILE);
    if in_files.is_file() {
        return Some(in_files);
    }
    let in_data = home.data.join(LEGACY_FILE);
    if in_data != in_files && in_data.is_file() {
        return Some(in_data);
    }
    None
}

struct LegacyMigrationOutcome {
    specs: BTreeMap<i64, String>,
    notice: Option<String>,
    can_rename: bool,
}

fn parse_legacy_without_db(text: &str) -> BackupRecipes {
    let outcome = parse_legacy_inner(text, None);
    BackupRecipes {
        specs: outcome.specs,
        notice: outcome.notice,
    }
}

fn parse_legacy_for_db(conn: &Connection, text: &str) -> Result<LegacyMigrationOutcome> {
    let live = read_live_profiles(conn)?;
    Ok(parse_legacy_inner(text, Some(&live)))
}

fn parse_legacy_inner(
    text: &str,
    live_profiles: Option<&BTreeMap<i64, (String, String)>>,
) -> LegacyMigrationOutcome {
    if text.trim().is_empty() {
        return LegacyMigrationOutcome {
            specs: BTreeMap::new(),
            notice: None,
            can_rename: true,
        };
    }
    let root: Json = match serde_json::from_str(text) {
        Ok(value) => value,
        Err(error) => {
            return LegacyMigrationOutcome {
                specs: BTreeMap::new(),
                notice: Some(make_error_notice(
                    "parse_error",
                    &sanitize_error(&error.to_string()),
                )),
                can_rename: false,
            };
        }
    };
    let Some(root_obj) = root.as_object() else {
        return LegacyMigrationOutcome {
            specs: BTreeMap::new(),
            notice: Some(make_error_notice("parse_error", "root must be a JSON object")),
            can_rename: false,
        };
    };
    let version = root_obj
        .get("version")
        .and_then(Json::as_i64)
        .unwrap_or(1);
    if version > MAX_LEGACY_VERSION {
        return LegacyMigrationOutcome {
            specs: BTreeMap::new(),
            notice: Some(
                json!({
                    "status": "unsupported_version",
                    "version": version,
                })
                .to_string(),
            ),
            can_rename: false,
        };
    }
    let Some(entries) = root_obj.get("profiles").and_then(Json::as_array) else {
        return LegacyMigrationOutcome {
            specs: BTreeMap::new(),
            notice: Some(make_error_notice("parse_error", "missing profiles array")),
            can_rename: false,
        };
    };

    let legacy_agg_ids: BTreeSet<i64> = entries
        .iter()
        .filter_map(|entry| entry.get("profileId").and_then(Json::as_i64))
        .collect();
    let mut specs = BTreeMap::new();
    let mut dropped_inline_items = Vec::new();
    let mut unmigrated = Vec::new();
    let mut invalid_source_total = 0usize;

    for entry in entries {
        let Some(entry_obj) = entry.as_object() else {
            unmigrated.push(json!({"reason": "invalid_entry"}));
            continue;
        };
        let Some(profile_id) = entry_obj.get("profileId").and_then(Json::as_i64) else {
            unmigrated.push(json!({"reason": "invalid_entry"}));
            continue;
        };
        let profile_label = live_profiles
            .and_then(|live| live.get(&profile_id))
            .map(|(_, shown)| shown.clone())
            .unwrap_or_default();
        if let Some(live) = live_profiles {
            match live.get(&profile_id) {
                None => {
                    unmigrated.push(json!({
                        "profileId": profile_id,
                        "reason": "profile_missing",
                    }));
                    continue;
                }
                Some((kind, _)) if kind == "custom" => {
                    unmigrated.push(json!({
                        "profileId": profile_id,
                        "label": profile_label,
                        "reason": "custom_profile",
                    }));
                    continue;
                }
                _ => {}
            }
        }
        let inline_labels = extract_safe_inline_labels(entry_obj);
        let (sources, invalid_sources) =
            extract_legacy_sources(entry_obj, profile_id, &legacy_agg_ids, live_profiles);
        invalid_source_total += invalid_sources.len();

        if sources.is_empty() && invalid_sources.is_empty() {
            let reason = if inline_labels.is_empty() {
                "empty_sources"
            } else {
                "inline_only"
            };
            unmigrated.push(json!({
                "profileId": profile_id,
                "label": profile_label,
                "reason": reason,
                "inlineNodes": inline_labels,
            }));
            continue;
        }

        if !inline_labels.is_empty() {
            dropped_inline_items.push(json!({
                "profileId": profile_id,
                "label": profile_label,
                "inlineNodes": inline_labels,
            }));
        }

        let enable_prefix = entry_obj
            .get("enablePrefix")
            .and_then(Json::as_bool)
            .unwrap_or(true);
        let exclude_ad_nodes = entry_obj
            .get("excludeAdNodes")
            .and_then(Json::as_bool)
            .unwrap_or(false);

        let mut migrated = Map::new();
        migrated.insert("profileId".into(), json!(profile_id));
        migrated.insert("sources".into(), Json::Array(sources));
        if !invalid_sources.is_empty() {
            migrated.insert("invalidSources".into(), Json::Array(invalid_sources));
        }
        migrated.insert("enablePrefix".into(), Json::Bool(enable_prefix));
        migrated.insert("excludeAdNodes".into(), Json::Bool(exclude_ad_nodes));
        if !inline_labels.is_empty() {
            migrated.insert("migrationInlineNodes".into(), json!(inline_labels));
        }
        if let Some(report) = entry_obj.get("lastReport").and_then(Json::as_object) {
            migrated.insert("lastReport".into(), Json::Object(report.clone()));
        }
        if let Ok(encoded) = serde_json::to_string(&Json::Object(migrated)) {
            specs.insert(profile_id, encoded);
        }
    }

    let needs_notice =
        !dropped_inline_items.is_empty() || !unmigrated.is_empty() || invalid_source_total > 0;
    let notice = needs_notice.then(|| {
        json!({
            "status": "migrated",
            "migratedCount": specs.len(),
            "droppedInlineItems": dropped_inline_items,
            "unmigrated": unmigrated,
            "invalidSourceCount": invalid_source_total,
        })
        .to_string()
    });
    LegacyMigrationOutcome {
        specs,
        notice,
        can_rename: true,
    }
}

fn extract_safe_inline_labels(entry: &Map<String, Json>) -> Vec<String> {
    let Some(nodes) = entry.get("inlineNodes").and_then(Json::as_array) else {
        return vec![];
    };
    let mut labels = Vec::with_capacity(nodes.len());
    for (index, node) in nodes.iter().enumerate() {
        let Some(obj) = node.as_object() else {
            labels.push(format!("N{}", index + 1));
            continue;
        };
        let tag = obj
            .get("tag")
            .and_then(Json::as_str)
            .map(str::trim)
            .filter(|tag| !tag.is_empty());
        let name = obj
            .get("definition")
            .and_then(Json::as_object)
            .and_then(|def| def.get("name"))
            .and_then(Json::as_str)
            .map(str::trim)
            .filter(|name| !name.is_empty());
        let label = match (tag, name) {
            (Some(tag), Some(name)) => format!("{tag} ({})", sanitize_error(name)),
            (Some(tag), None) => tag.to_owned(),
            (None, Some(name)) => sanitize_error(name),
            (None, None) => format!("N{}", index + 1),
        };
        labels.push(label);
    }
    labels
}

fn extract_legacy_sources(
    entry: &Map<String, Json>,
    profile_id: i64,
    legacy_agg_ids: &BTreeSet<i64>,
    live_profiles: Option<&BTreeMap<i64, (String, String)>>,
) -> (Vec<Json>, Vec<Json>) {
    let mut sources = Vec::new();
    let mut invalid_sources = Vec::new();
    let mut seen = BTreeSet::new();
    let Some(raw_sources) = entry.get("sources").and_then(Json::as_array) else {
        return (sources, invalid_sources);
    };
    for (index, item) in raw_sources.iter().enumerate() {
        let Some(obj) = item.as_object() else {
            continue;
        };
        let Some(source_id) = obj.get("profileId").and_then(Json::as_i64) else {
            continue;
        };
        if source_id == profile_id || !seen.insert(source_id) {
            continue;
        }
        let raw_tag = obj
            .get("tag")
            .and_then(Json::as_str)
            .map(str::trim)
            .filter(|tag| !tag.is_empty());
        let tag = raw_tag
            .map(str::to_owned)
            .unwrap_or_else(|| format!("S{}", index + 1));
        if legacy_agg_ids.contains(&source_id) {
            invalid_sources.push(json!({
                "profileId": source_id,
                "tag": tag,
                "label": "",
            }));
            continue;
        }
        if let Some(live) = live_profiles {
            match live.get(&source_id) {
                Some((kind, _)) if kind != "custom" => {
                    sources.push(json!({"profileId": source_id, "tag": tag}));
                }
                _ => {
                    invalid_sources.push(json!({
                        "profileId": source_id,
                        "tag": tag,
                        "label": "",
                    }));
                }
            }
        } else {
            sources.push(json!({"profileId": source_id, "tag": tag}));
        }
    }
    (sources, invalid_sources)
}

fn make_error_notice(status: &str, message: &str) -> String {
    json!({
        "status": status,
        "error": message,
    })
    .to_string()
}
