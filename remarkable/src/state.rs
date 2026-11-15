use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io;
use std::path::Path;

#[derive(Debug, Default, Serialize, Deserialize, PartialEq)]
#[serde(default)]
pub struct State {
    pub revision: i64,
    pub folder: Option<String>,
    pub docs: BTreeMap<i64, Doc>,
    /// Kept until fetched, as the library reports each change only once.
    pub wanted: BTreeSet<i64>,
    pub pending: BTreeMap<i64, Pending>,
    pub removed: BTreeSet<i64>,
    pub dismissed: BTreeSet<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Doc {
    pub uuid: String,
    pub pdf_sha256: String,
    pub uploaded: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Pending {
    pub name: String,
    pub pdf_sha256: String,
}

impl State {
    pub fn load(path: &Path) -> io::Result<State> {
        match fs::read(path) {
            Ok(bytes) => serde_json::from_slice(&bytes).map_err(io::Error::other),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(State::default()),
            Err(e) => Err(e),
        }
    }

    // Written aside and renamed, so a crash or a sleep mid-write never leaves half a state.
    pub fn save(&self, path: &Path) -> io::Result<()> {
        let part = path.with_extension("json.part");
        fs::write(
            &part,
            serde_json::to_vec_pretty(self).map_err(io::Error::other)?,
        )?;
        fs::rename(part, path)
    }
}
