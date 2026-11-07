#[cfg(desktop)]
mod desktop_login;
mod files;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let builder = tauri::Builder::default()
        .plugin(tauri_plugin_http::init())
        .plugin(tauri_plugin_opener::init());
    #[cfg(desktop)]
    let builder = builder.invoke_handler(tauri::generate_handler![
        desktop_login::listen_for_login,
        files::read_file,
        files::write_part,
        files::finish_file,
        files::remove_file,
        files::reading_copy
    ]);
    #[cfg(mobile)]
    let builder = builder.invoke_handler(tauri::generate_handler![
        files::read_file,
        files::write_part,
        files::finish_file,
        files::remove_file,
        files::reading_copy
    ]);
    builder
        .run(tauri::generate_context!())
        .expect("error while running Citadel");
}
