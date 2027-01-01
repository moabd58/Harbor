use serde_json::Value;
use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::OnceLock;
use tauri::{AppHandle, Emitter, Manager};

static APP: OnceLock<AppHandle> = OnceLock::new();

extern "C" {
    fn harbor_attach(view: *mut c_void);
    fn harbor_request(request: *const c_char) -> *mut c_char;
    fn harbor_free(reply: *mut c_char);
}

pub fn attach(app: &tauri::App) -> tauri::Result<()> {
    let _ = APP.set(app.handle().clone());
    if let Some(window) = app.get_webview_window("main") {
        // Tauri supplies its WKWebView on the main thread. Swift retains it weakly.
        window.with_webview(|webview| unsafe { harbor_attach(webview.inner()) })?;
    }
    Ok(())
}

#[no_mangle]
pub unsafe extern "C" fn harbor_event(raw: *const c_char) {
    if raw.is_null() {
        return;
    }
    if let (Some(app), Ok(event)) = (
        APP.get(),
        serde_json::from_slice::<Value>(CStr::from_ptr(raw).to_bytes()),
    ) {
        let _ = app.emit_to("main", "harbor:mpv-state", event);
    }
}

async fn request(input: Value) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let json = CString::new(input.to_string()).map_err(|e| e.to_string())?;
        // Swift returns an owned, NUL-terminated JSON envelope. Copy before freeing.
        unsafe {
            let reply = harbor_request(json.as_ptr());
            if reply.is_null() {
                return Err("Native request failed".into());
            }
            let result = serde_json::from_slice::<Value>(CStr::from_ptr(reply).to_bytes());
            harbor_free(reply);
            let result = result.map_err(|e| e.to_string())?;
            match result["error"].as_str() {
                Some(error) => Err(error.to_owned()),
                None => Ok(result["value"].clone()),
            }
        }
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
pub async fn play(request: Value) -> Result<Value, String> {
    self::request(serde_json::json!({"op":"play", "input":request})).await
}
