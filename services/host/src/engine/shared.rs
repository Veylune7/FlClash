use std::collections::BTreeMap;
use std::fs;
use std::sync::Arc;
use std::time::SystemTime;

use futures_util::future::FutureExt;
use md5::{Digest, Md5};
use rusqlite::OptionalExtension;
use serde_json::value::RawValue;
use serde_json::Value as Json;

use super::control::{Answer, Engine};
use crate::aggregates;
use crate::files::{hex, module_entry, profile_entries, resolve, script_entry};
use crate::methods::Run;
use crate::queries::{self, Empty, Rules};
use crate::recipe::{id, rows, text, Setup};
use crate::schema::{Table, CLASH_PROVIDERS, MITM_MODULES, SCRIPTS};
use crate::state::State;
use crate::updates::After;
use crate::Result;

type Written = Option<SystemTime>;

/// What profiles share. What one has of its own is applied once its editor is
/// left, or each edit would make the config again.
struct Shared {
    rules: Vec<Json>,
    modules: Vec<(Json, Written)>,
    scripts: BTreeMap<i64, Written>,
    /// The label and the URL of each.
    rule_sets: BTreeMap<i64, (String, String)>,
    // Aggregates commit a complete YAML outside `ApplyScope`, so watch the active one here.
    aggregate: Option<(i64, Option<i64>, Option<String>)>,
}

impl Shared {
    fn read(state: &State) -> Result<Self> {
        let conn = &state.database.conn;
        let files = &state.database.home.files;
        let written = |entry: String| {
            let meta = resolve(files, &entry).metadata();
            meta.and_then(|meta| meta.modified()).ok()
        };
        let all = |table: &'static Table| queries::all(table)(conn, Empty {}).map(rows);
        let mut modules = all(&MITM_MODULES)?;
        modules.retain(|row| row["enabled"] == 1);
        let module = |row: Json| {
            let written = written(module_entry(id(&row)));
            (row, written)
        };
        let script = |row: &Json| (id(row), written(script_entry(id(row))));
        let rule_set = |row: &Json| {
            let set = ["label", "url"].map(|column| text(row, column).to_owned());
            (id(row), set.into())
        };
        Ok(Shared {
            rules: rows(queries::rules(conn, Rules { profile: None })?),
            modules: modules.into_iter().map(module).collect(),
            scripts: all(&SCRIPTS)?.iter().map(script).collect(),
            rule_sets: all(&CLASH_PROVIDERS)?.iter().map(rule_set).collect(),
            aggregate: read_aggregate(state)?,
        })
    }

    /// Whether the config is to be made again.
    fn since(&self, before: &Self, state: &State) -> Result<bool> {
        let settings = state.settings();
        let modules = settings.decrypts() && self.modules != before.modules;
        let rules = self.rules != before.rules;
        let aggregate = self.aggregate != before.aggregate;
        if !rules && self.scripts == before.scripts && self.rule_sets == before.rule_sets {
            return Ok(modules || aggregate);
        }
        let profile = settings.current_profile();
        let setup = Setup::read(&state.database.conn, settings, profile)?;
        let rules = rules && profile.is_some() && !setup.is_custom();
        let script = match setup.script() {
            Some(id) => self.scripts.get(&id) != before.scripts.get(&id),
            // It may have been this profile's, which goes on without one.
            None => before
                .scripts
                .keys()
                .any(|id| !self.scripts.contains_key(id)),
        };
        let mut used = setup.used_rule_sets().into_iter();
        let rule_set = used.any(|(id, _, _)| self.rule_sets.get(&id) != before.rule_sets.get(&id));
        Ok(modules || aggregate || rules || script || rule_set)
    }
}

fn read_aggregate(state: &State) -> Result<Option<(i64, Option<i64>, Option<String>)>> {
    let Some(profile) = state.settings().current_profile() else {
        return Ok(None);
    };
    let conn = &state.database.conn;
    if !conn.table_exists(None, aggregates::TABLE)? {
        return Ok(None);
    }
    let is_aggregate: Option<i64> = conn
        .query_row(
            "SELECT profile_id FROM aggregate_profiles WHERE profile_id = ?",
            [profile],
            |row| row.get(0),
        )
        .optional()?;
    if is_aggregate.is_none() {
        return Ok(None);
    }
    let script_id: Option<i64> = conn
        .query_row(
            "SELECT script_id FROM profiles WHERE id = ?",
            [profile],
            |row| row.get(0),
        )
        .optional()?
        .flatten();
    let [config, _] = profile_entries(profile);
    let digest = fs::read(resolve(&state.database.home.files, &config))
        .ok()
        .map(|bytes| hex(&Md5::digest(bytes)));
    Ok(Some((profile, script_id, digest)))
}

/// Compares within one turn of the state's thread, for downloads and the Core
/// write these files too.
pub(super) fn following<R>(
    state: &mut State,
    change: impl FnOnce(&mut State) -> R,
) -> (R, Result<bool>) {
    let before = Shared::read(state);
    let done = change(state);
    let follow = before.and_then(|before| Shared::read(state)?.since(&before, state));
    (done, follow)
}

impl Engine {
    /// Does what a client asks of the state, and has the Core follow.
    pub(crate) fn command(
        self: &Arc<Self>,
        run: Run<State>,
        params: Option<Box<RawValue>>,
    ) -> Answer {
        let engine = self.clone();
        let done = self.sources.state.run(move |state| {
            let run = |state: &mut State| state.run(|state| run(state, params.as_deref()));
            let before = state.settings().current_profile();
            let (done, follow) = following(state, run);
            if state.settings().current_profile() != before {
                engine.switched();
                return done;
            }
            match follow {
                Ok(true) => engine.follow(After::Apply { force: false }),
                Ok(false) => {}
                Err(error) => (engine.sources.log)(&format!("follow an edit: {error}")),
            }
            done
        });
        done.boxed()
    }
}
