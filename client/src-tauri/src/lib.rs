use tauri::Manager;

#[cfg(desktop)]
mod desktop_login;
mod files;

// The server is fixed at build time, so the permission to reach it is set here, not in a
// capability file.
fn server_capability() -> String {
    let server = option_env!("VITE_SERVER_URL").unwrap_or("http://localhost:8080");
    format!(
        r#"{{
            "identifier": "server",
            "windows": ["main"],
            "permissions": [{{ "identifier": "http:default", "allow": [{{ "url": "{server}/*" }}] }}]
        }}"#
    )
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let builder = tauri::Builder::default()
        .plugin(tauri_plugin_http::init())
        .plugin(tauri_plugin_opener::init())
        .setup(|app| Ok(app.add_capability(server_capability())?));
    #[cfg(desktop)]
    let builder = builder.invoke_handler(tauri::generate_handler![
        desktop_login::listen_for_login,
        desktop_login::device_name,
        files::read_file,
        files::write_part,
        files::finish_file,
        files::remove_file,
        files::remove_partial_files,
        files::remove_all_files,
        files::reading_copy
    ]);
    #[cfg(mobile)]
    let builder = builder.invoke_handler(tauri::generate_handler![
        files::read_file,
        files::write_part,
        files::finish_file,
        files::remove_file,
        files::remove_partial_files,
        files::remove_all_files,
        files::reading_copy
    ]);
    builder
        .run(tauri::generate_context!())
        .expect("error while running Citadel");
}
