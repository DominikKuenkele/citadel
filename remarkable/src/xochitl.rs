use serde_json::{Value, json};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

pub fn new_uuid() -> io::Result<String> {
    Ok(fs::read_to_string("/proc/sys/kernel/random/uuid")?
        .trim()
        .to_string())
}

fn millis() -> String {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0)
        .to_string()
}

pub fn write_folder(root: &Path, uuid: &str, name: &str) -> io::Result<()> {
    let metadata = json!({"deleted": false, "lastModified": millis(), "parent": "", "type": "CollectionType", "visibleName": name});
    fs::write(
        root.join(format!("{uuid}.metadata")),
        serde_json::to_vec_pretty(&metadata)?,
    )?;
    fs::write(root.join(format!("{uuid}.content")), b"{}")
}

/// The fewest files xochitl takes a PDF document from; it adds the rest when it opens it.
pub fn write_document(
    root: &Path,
    uuid: &str,
    parent: &str,
    name: &str,
    pdf: &Path,
) -> io::Result<()> {
    fs::copy(pdf, root.join(format!("{uuid}.pdf")))?;
    fs::write(
        root.join(format!("{uuid}.content")),
        br#"{"fileType":"pdf"}"#,
    )?;
    fs::write(
        root.join(format!("{uuid}.local")),
        br#"{"contentFormatVersion":1}"#,
    )?;
    let metadata = json!({"deleted": false, "lastModified": millis(), "parent": parent, "type": "DocumentType", "visibleName": name});
    fs::write(
        root.join(format!("{uuid}.metadata")),
        serde_json::to_vec_pretty(&metadata)?,
    )
}

/// Into the trash, as the device's own delete does: with cloud sync on, a document whose files
/// are deleted is downloaded again.
pub fn trash(root: &Path, uuid: &str) -> io::Result<()> {
    let path = root.join(format!("{uuid}.metadata"));
    let mut metadata: Value = match fs::read(&path) {
        Ok(bytes) => serde_json::from_slice(&bytes).map_err(io::Error::other)?,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(()),
        Err(e) => return Err(e),
    };
    metadata["parent"] = json!("trash");
    metadata["lastModified"] = json!(millis());
    fs::write(path, serde_json::to_vec_pretty(&metadata)?)
}

#[derive(Debug, PartialEq)]
pub enum Place {
    Present,
    /// Can still be restored, so it doesn't count as deleted yet.
    Trashed,
    Gone,
}

/// Deleted documents go to the trash first, then are marked deleted or vanish.
pub fn place(root: &Path, uuid: &str) -> Place {
    let Ok(bytes) = fs::read(root.join(format!("{uuid}.metadata"))) else {
        return Place::Gone;
    };
    let Ok(metadata) = serde_json::from_slice::<Value>(&bytes) else {
        return Place::Present;
    };
    if metadata["deleted"] == json!(true) {
        Place::Gone
    } else if metadata["parent"] == json!("trash") {
        Place::Trashed
    } else {
        Place::Present
    }
}

pub struct Annotations {
    pub fingerprint: String,
    pub last_written: SystemTime,
    files: Vec<(String, PathBuf)>,
}

pub fn annotations(root: &Path, uuid: &str) -> io::Result<Option<Annotations>> {
    let mut files = Vec::new();
    for name in [format!("{uuid}.content"), format!("{uuid}.pagedata")] {
        let path = root.join(&name);
        if path.exists() {
            files.push((name, path));
        }
    }
    let pages = root.join(uuid);
    if pages.is_dir() {
        let mut strokes: Vec<_> = fs::read_dir(&pages)?
            .filter_map(|e| e.ok().map(|e| e.path()))
            .filter(|p| p.extension().is_some_and(|e| e == "rm"))
            .collect();
        strokes.sort();
        for path in strokes {
            let name = format!("{uuid}/{}", path.file_name().unwrap().to_string_lossy());
            files.push((name, path));
        }
    }
    if !files.iter().any(|(name, _)| name.ends_with(".rm")) {
        return Ok(None);
    }
    let mut fingerprint = String::new();
    let mut last_written = UNIX_EPOCH;
    for (name, path) in &files {
        let meta = fs::metadata(path)?;
        let modified = meta.modified()?;
        last_written = last_written.max(modified);
        let since = modified
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        fingerprint.push_str(&format!("{name}:{}:{since};", meta.len()));
    }
    Ok(Some(Annotations {
        fingerprint,
        last_written,
        files,
    }))
}

pub fn unsent(root: &Path, uuid: &str, uploaded: Option<&String>) -> io::Result<bool> {
    Ok(annotations(root, uuid)?.is_some_and(|a| uploaded != Some(&a.fingerprint)))
}

pub fn bundle(annotations: &Annotations) -> io::Result<Vec<u8>> {
    let mut zip = zip::ZipWriter::new(io::Cursor::new(Vec::new()));
    let options = zip::write::SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Deflated);
    for (name, path) in &annotations.files {
        zip.start_file(name.as_str(), options)
            .map_err(io::Error::other)?;
        zip.write_all(&fs::read(path)?)?;
    }
    Ok(zip.finish().map_err(io::Error::other)?.into_inner())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(name: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("citadel-remarkable-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn writes_a_document_xochitl_takes_and_moves_it_to_the_trash() {
        let root = scratch("write");
        let pdf = root.join("source.pdf");
        fs::write(&pdf, b"%PDF-1.7 a paper").unwrap();
        write_folder(&root, "f", "Citadel").unwrap();
        write_document(&root, "d", "f", "lovelace-2026 - A Paper", &pdf).unwrap();
        let metadata: Value =
            serde_json::from_slice(&fs::read(root.join("d.metadata")).unwrap()).unwrap();
        assert_eq!(
            (
                metadata["parent"].as_str(),
                metadata["visibleName"].as_str()
            ),
            (Some("f"), Some("lovelace-2026 - A Paper"))
        );
        assert_eq!(fs::read(root.join("d.pdf")).unwrap(), b"%PDF-1.7 a paper");
        assert_eq!(place(&root, "d"), Place::Present);

        trash(&root, "d").unwrap();
        assert_eq!(place(&root, "d"), Place::Trashed);
        let metadata: Value =
            serde_json::from_slice(&fs::read(root.join("d.metadata")).unwrap()).unwrap();
        assert_eq!(
            metadata["visibleName"].as_str(),
            Some("lovelace-2026 - A Paper")
        );
        assert!(root.join("d.pdf").exists());
        trash(&root, "never").unwrap();
    }

    #[test]
    fn tells_a_document_in_the_trash_from_a_deleted_one() {
        let root = scratch("trash");
        fs::write(
            root.join("t.metadata"),
            br#"{"parent": "trash", "deleted": false}"#,
        )
        .unwrap();
        fs::write(
            root.join("d.metadata"),
            br#"{"parent": "trash", "deleted": true}"#,
        )
        .unwrap();
        assert_eq!(place(&root, "t"), Place::Trashed);
        assert_eq!(place(&root, "d"), Place::Gone);
        assert_eq!(place(&root, "never"), Place::Gone);
    }

    #[test]
    fn bundles_annotations_only_once_there_are_strokes_and_notices_new_ones() {
        let root = scratch("bundle");
        fs::write(root.join("d.content"), b"{}").unwrap();
        assert!(annotations(&root, "d").unwrap().is_none());

        fs::create_dir_all(root.join("d")).unwrap();
        fs::write(root.join("d/p1.rm"), b"strokes").unwrap();
        let first = annotations(&root, "d").unwrap().unwrap();
        fs::write(root.join("d/p2.rm"), b"more strokes").unwrap();
        let second = annotations(&root, "d").unwrap().unwrap();
        assert_ne!(first.fingerprint, second.fingerprint);
        assert!(unsent(&root, "d", Some(&first.fingerprint)).unwrap());
        assert!(!unsent(&root, "d", Some(&second.fingerprint)).unwrap());

        let mut zip = zip::ZipArchive::new(io::Cursor::new(bundle(&second).unwrap())).unwrap();
        let mut names: Vec<_> = (0..zip.len())
            .map(|i| zip.by_index(i).unwrap().name().unwrap().to_string())
            .collect();
        names.sort();
        assert_eq!(names, ["d.content", "d/p1.rm", "d/p2.rm"]);
    }
}
