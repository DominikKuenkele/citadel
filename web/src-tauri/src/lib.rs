#[cfg(desktop)]
mod desktop_login;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let builder = tauri::Builder::default()
        .plugin(tauri_plugin_http::init())
        .plugin(tauri_plugin_opener::init());
    #[cfg(target_os = "android")]
    let builder = builder.plugin(tauri_plugin_deep_link::init());
    #[cfg(desktop)]
    let builder = builder.invoke_handler(tauri::generate_handler![desktop_login::listen_for_login]);
    builder
        .run(tauri::generate_context!())
        .expect("error while running Citadel");
}
