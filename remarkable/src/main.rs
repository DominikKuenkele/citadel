//! Documents are changed only by `apply`, as the device goes to sleep: xochitl must not run
//! while they change, and restarting it then doesn't ask for the passcode once more.

mod citadel;
mod plan;
mod state;
mod xochitl;

use citadel::Citadel;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use state::{Doc, Pending, State};
use std::error::Error;
use std::fs::{self, File};
use std::path::PathBuf;
use std::process::{Command, ExitCode};
use std::thread::sleep;
use std::time::{Duration, SystemTime};
use xochitl::Place;

const QUIET: Duration = Duration::from_secs(30);
const EVERY: Duration = Duration::from_secs(60);

struct Paths {
    home: PathBuf,
    xochitl: PathBuf,
}

impl Paths {
    fn from_env() -> Paths {
        let var = |name: &str, default: &str| {
            PathBuf::from(std::env::var(name).unwrap_or_else(|_| default.into()))
        };
        Paths {
            home: var("CITADEL_HOME", "/home/root/citadel"),
            xochitl: var("XOCHITL_DIR", "/home/root/.local/share/remarkable/xochitl"),
        }
    }
    fn state(&self) -> PathBuf {
        self.home.join("state.json")
    }
    fn pending(&self, paper_id: i64) -> PathBuf {
        self.home.join("pending").join(format!("{paper_id}.pdf"))
    }
    fn lock(&self) -> std::io::Result<File> {
        File::create(self.home.join("lock"))
    }
}

#[derive(Deserialize)]
struct Config {
    server: String,
    token: String,
}

fn main() -> ExitCode {
    let paths = Paths::from_env();
    let result = match std::env::args().nth(1).as_deref() {
        Some("run") => run(&paths),
        Some("apply") => apply(&paths),
        _ => {
            eprintln!("usage: citadel-remarkable run|apply");
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}

fn run(paths: &Paths) -> Result<(), Box<dyn Error>> {
    let path = paths.home.join("config.json");
    let config: Config = fs::read(&path)
        .map_err(|e| format!("Reading {}: {e}", path.display()))
        .and_then(|bytes| {
            serde_json::from_slice(&bytes).map_err(|e| format!("Reading {}: {e}", path.display()))
        })?;
    let citadel = Citadel::new(config.server, config.token);
    fs::create_dir_all(paths.home.join("pending"))?;
    loop {
        if let Err(e) = cycle(paths, &citadel) {
            eprintln!("Syncing failed: {e}");
        }
        sleep(EVERY);
    }
}

fn cycle(paths: &Paths, citadel: &Citadel) -> Result<(), Box<dyn Error>> {
    let lock = paths.lock()?;
    lock.lock()?;
    let mut state = State::load(&paths.state())?;

    let changes = citadel.changes(state.revision)?;
    let synced: Vec<plan::Synced> = changes
        .papers
        .iter()
        .map(|p| plan::Synced {
            paper_id: p.paper.paper_id,
            has_pdf: p.pdf.is_some(),
        })
        .collect();
    plan::absorb(&mut state, changes.revision, &synced, &changes.removed);
    state.save(&paths.state())?;

    for id in state.wanted.clone() {
        let pdf = match citadel.original_pdf(id) {
            Ok(pdf) => pdf,
            Err(e) => {
                eprintln!("Fetching the PDF of paper {id} failed: {e}");
                continue;
            }
        };
        let part = paths.pending(id).with_extension("pdf.part");
        fs::write(&part, &pdf.bytes)?;
        fs::rename(&part, paths.pending(id))?;
        state.wanted.remove(&id);
        state.pending.insert(
            id,
            Pending {
                name: pdf.name,
                pdf_sha256: Sha256::digest(&pdf.bytes)
                    .iter()
                    .map(|b| format!("{b:02x}"))
                    .collect(),
            },
        );
        state.save(&paths.state())?;
        println!("Fetched paper {id}; it goes on the device when it next sleeps");
    }
    for entry in fs::read_dir(paths.home.join("pending"))? {
        let path = entry?.path();
        let id = path
            .file_stem()
            .and_then(|s| s.to_str())
            .and_then(|s| s.parse::<i64>().ok());
        if !id.is_some_and(|id| state.pending.contains_key(&id)) {
            fs::remove_file(path)?;
        }
    }

    let now = SystemTime::now();
    for (id, doc) in state.docs.clone() {
        match xochitl::place(&paths.xochitl, &doc.uuid) {
            Place::Present => {}
            Place::Trashed => continue,
            Place::Gone => {
                state.docs.remove(&id);
                state.removed.remove(&id);
                state.dismissed.insert(id);
                state.save(&paths.state())?;
                println!("Paper {id} was deleted on the device; it won't be put there again");
                continue;
            }
        }
        let Some(annotations) = xochitl::annotations(&paths.xochitl, &doc.uuid)? else {
            continue;
        };
        let quiet = now
            .duration_since(annotations.last_written)
            .unwrap_or_default()
            >= QUIET;
        if !quiet || doc.uploaded.as_ref() == Some(&annotations.fingerprint) {
            continue;
        }
        match citadel.upload(id, &doc.pdf_sha256, xochitl::bundle(&annotations)?) {
            Ok(answer) => {
                // A refusal won't change by sending the same files again.
                if !answer.contains(r#""outcome":"changed""#) {
                    eprintln!("Citadel refused the annotations of paper {id}: {answer}");
                }
                state.docs.get_mut(&id).unwrap().uploaded = Some(annotations.fingerprint);
                state.save(&paths.state())?;
                println!("Uploaded the annotations of paper {id}");
            }
            Err(e) => eprintln!("Uploading the annotations of paper {id} failed: {e}"),
        }
    }
    Ok(())
}

fn apply(paths: &Paths) -> Result<(), Box<dyn Error>> {
    let lock = paths.lock()?;
    if lock.try_lock().is_err() {
        println!("Still syncing; the device's documents change at the next sleep");
        return Ok(());
    }
    let mut state = State::load(&paths.state())?;
    // Strokes Citadel doesn't have yet would go with the document; it goes once they're uploaded.
    let mut removable = Vec::new();
    for &id in &state.removed {
        if !state.docs.get(&id).is_some_and(|doc| {
            xochitl::unsent(&paths.xochitl, &doc.uuid, doc.uploaded.as_ref()).unwrap_or(true)
        }) {
            removable.push(id);
        }
    }
    if state.pending.is_empty() && removable.is_empty() {
        return Ok(());
    }
    systemctl("stop")?;
    let changed = change_documents(paths, &mut state, &removable);
    let started = systemctl("start");
    state.save(&paths.state())?;
    changed?;
    started
}

fn change_documents(
    paths: &Paths,
    state: &mut State,
    removable: &[i64],
) -> Result<(), Box<dyn Error>> {
    let root = &paths.xochitl;
    let folder = match &state.folder {
        Some(uuid) if xochitl::place(root, uuid) == Place::Present => uuid.clone(),
        _ => {
            let uuid = xochitl::new_uuid()?;
            xochitl::write_folder(root, &uuid, "Citadel")?;
            state.folder = Some(uuid.clone());
            uuid
        }
    };
    for (id, pending) in state.pending.clone() {
        let uuid = xochitl::new_uuid()?;
        xochitl::write_document(root, &uuid, &folder, &pending.name, &paths.pending(id))?;
        state.docs.insert(
            id,
            Doc {
                uuid,
                pdf_sha256: pending.pdf_sha256,
                uploaded: None,
            },
        );
        state.pending.remove(&id);
        fs::remove_file(paths.pending(id))?;
        println!("Put paper {id} on the device");
    }
    for &id in removable {
        state.removed.remove(&id);
        if let Some(doc) = state.docs.remove(&id) {
            xochitl::trash(root, &doc.uuid)?;
            println!("Moved paper {id} to the device's trash");
        }
    }
    Ok(())
}

fn systemctl(action: &str) -> Result<(), Box<dyn Error>> {
    let status = Command::new("systemctl")
        .args([action, "xochitl"])
        .status()?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("systemctl {action} xochitl failed: {status}").into())
    }
}
