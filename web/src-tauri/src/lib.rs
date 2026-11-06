use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::thread;
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter};

const LOGIN_WAIT: Duration = Duration::from_secs(300);

// The browser ends the login by coming to this address with a code. It listens for one login,
// so an abandoned one leaves nothing running.
#[tauri::command]
fn listen_for_login(app: AppHandle) -> Result<u16, String> {
    let listener = TcpListener::bind(("127.0.0.1", 0)).map_err(|e| e.to_string())?;
    let port = listener.local_addr().map_err(|e| e.to_string())?.port();
    listener.set_nonblocking(true).map_err(|e| e.to_string())?;
    thread::spawn(move || {
        let deadline = Instant::now() + LOGIN_WAIT;
        while Instant::now() < deadline {
            match listener.accept() {
                Ok((stream, _)) => {
                    if let Some(code) = answer(stream) {
                        let _ = app.emit("login-code", code);
                        return;
                    }
                }
                Err(_) => thread::sleep(Duration::from_millis(200)),
            }
        }
    });
    Ok(port)
}

fn answer(mut stream: TcpStream) -> Option<String> {
    stream.set_nonblocking(false).ok()?;
    stream.set_read_timeout(Some(Duration::from_secs(5))).ok()?;
    let mut buffer = [0; 2048];
    let length = stream.read(&mut buffer).ok()?;
    let request = String::from_utf8_lossy(&buffer[..length]);
    let code = code_in(&request);
    let (status, text) = match code {
        Some(_) => (
            "200 OK",
            "Signed in. You can close this tab and return to Citadel.",
        ),
        None => ("404 Not Found", "Not found."),
    };
    let _ = write!(
        stream,
        "HTTP/1.1 {status}\r\nContent-Type: text/plain; charset=utf-8\r\nConnection: close\r\n\r\n{text}"
    );
    code.map(String::from)
}

fn code_in(request: &str) -> Option<&str> {
    let code = request
        .strip_prefix("GET /callback?code=")?
        .split(' ')
        .next()?;
    (!code.is_empty()).then_some(code)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_http::init())
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![listen_for_login])
        .run(tauri::generate_context!())
        .expect("error while running Citadel");
}
