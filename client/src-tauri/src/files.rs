use std::{
    fs,
    io::{ErrorKind, Write},
    path::{Path, PathBuf},
    time::Duration,
};
use tauri::{AppHandle, Manager, ipc::Response};

fn place(app: &AppHandle, name: &str) -> Result<PathBuf, String> {
    let plain = name
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || "-.".contains(c));
    if !plain || name.starts_with('.') {
        return Err(format!("not a file of the library: {name}"));
    }
    // Android's data directory is above the files directory, which alone can be lent to a viewer.
    let dir = app
        .path()
        .app_data_dir()
        .map_err(|e| e.to_string())?
        .join("files/library");
    fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir.join(name))
}

// Empty if there is no such file, as no file here is ever empty.
#[tauri::command(async)]
pub fn read_file(app: AppHandle, name: String) -> Result<Response, String> {
    match fs::read(place(&app, &name)?) {
        Ok(content) => Ok(Response::new(content)),
        Err(e) if e.kind() == ErrorKind::NotFound => Ok(Response::new(Vec::new())),
        Err(e) => Err(e.to_string()),
    }
}

// In parts, as Android's webview passes the app no raw bytes, only JSON. Into a temporary file, so
// that being killed halfway leaves the previous version.
#[tauri::command(async)]
pub fn write_part(app: AppHandle, name: String, part: Vec<u8>, first: bool) -> Result<(), String> {
    let temporary = place(&app, &name)?.with_extension("partial");
    let mut file = fs::OpenOptions::new()
        .create(true)
        .write(true)
        .append(!first)
        .truncate(first)
        .open(temporary)
        .map_err(|e| e.to_string())?;
    file.write_all(&part).map_err(|e| e.to_string())
}

#[tauri::command(async)]
pub fn finish_file(app: AppHandle, name: String) -> Result<(), String> {
    let target = place(&app, &name)?;
    let temporary = target.with_extension("partial");
    fs::File::open(&temporary)
        .and_then(|file| file.sync_all())
        .map_err(|e| e.to_string())?;
    fs::rename(&temporary, &target).map_err(|e| e.to_string())
}

// What was being written when the app was last stopped, and might never be written again.
#[tauri::command(async)]
pub fn remove_partial_files(app: AppHandle) -> Result<(), String> {
    let folder = place(&app, "any")?;
    let folder = folder.parent().ok_or("no folder")?;
    for file in fs::read_dir(folder).map_err(|e| e.to_string())? {
        let path = file.map_err(|e| e.to_string())?.path();
        if path
            .extension()
            .is_some_and(|extension| extension == "partial")
        {
            fs::remove_file(path).map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

#[tauri::command(async)]
pub fn remove_all_files(app: AppHandle) -> Result<(), String> {
    let folder = place(&app, "any")?;
    let folder = folder.parent().ok_or("no folder")?;
    for file in fs::read_dir(folder).map_err(|e| e.to_string())? {
        fs::remove_file(file.map_err(|e| e.to_string())?.path()).map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[tauri::command(async)]
pub fn remove_file(app: AppHandle, name: String) -> Result<(), String> {
    match fs::remove_file(place(&app, &name)?) {
        Err(e) if e.kind() != ErrorKind::NotFound => Err(e.to_string()),
        _ => Ok(()),
    }
}

const COPIES_LAST: Duration = Duration::from_secs(24 * 60 * 60);
const LONGEST_TITLE: usize = 200;

// What a title may be as a file name on any of the systems the apps run on.
fn file_name(title: &str) -> String {
    let spaced: String = title
        .chars()
        .map(|c| {
            if c.is_control() || "/\\:*?\"<>|".contains(c) {
                ' '
            } else {
                c
            }
        })
        .collect();
    let words = spaced.split_whitespace().collect::<Vec<_>>().join(" ");
    let mut end = words.len().min(LONGEST_TITLE);
    while !words.is_char_boundary(end) {
        end -= 1;
    }
    let name = words[..end].trim_matches(['.', ' ']);
    format!("{}.pdf", if name.is_empty() { "paper" } else { name })
}

fn remove_old_copies(copies: &Path) -> std::io::Result<()> {
    for copy in fs::read_dir(copies)? {
        let path = copy?.path();
        if path
            .metadata()?
            .modified()?
            .elapsed()
            .is_ok_and(|age| age > COPIES_LAST)
        {
            fs::remove_dir_all(path)?;
        }
    }
    Ok(())
}

// Viewers show a file's name, so they get a copy named after the paper. In a folder of its own, as
// two papers can have the same title.
#[tauri::command(async)]
pub fn reading_copy(app: AppHandle, name: String, title: String) -> Result<Option<String>, String> {
    let original = place(&app, &name)?;
    if !original.exists() {
        return Ok(None);
    }
    let copies = app
        .path()
        .app_cache_dir()
        .map_err(|e| e.to_string())?
        .join("reading");
    fs::create_dir_all(&copies).map_err(|e| e.to_string())?;
    // Tidying up is no reason not to open a PDF.
    let _ = remove_old_copies(&copies);
    let folder = copies.join(name.trim_end_matches(".pdf"));
    fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    let copy = folder.join(file_name(&title));
    fs::copy(original, &copy).map_err(|e| e.to_string())?;
    Ok(Some(copy.to_string_lossy().into_owned()))
}

#[cfg(test)]
mod tests {
    use super::file_name;

    #[test]
    fn keeps_a_title_readable() {
        assert_eq!(file_name("Llama See, Llama Do"), "Llama See, Llama Do.pdf");
        assert_eq!(file_name("Über Sätze"), "Über Sätze.pdf");
    }

    #[test]
    fn leaves_out_what_a_file_name_cant_hold() {
        assert_eq!(file_name("A/B: C?\n  D"), "A B C D.pdf");
        assert_eq!(file_name("../../secret"), "secret.pdf");
        assert_eq!(file_name("..."), "paper.pdf");
    }

    #[test]
    fn shortens_long_titles_between_characters() {
        let name = file_name(&"ä".repeat(150));
        assert_eq!(name, format!("{}.pdf", "ä".repeat(100)));
    }
}
