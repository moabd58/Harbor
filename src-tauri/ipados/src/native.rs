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

#[tauri::command(rename = "secrets_read")]
pub async fn keychain_read() -> Result<Value, String> {
    request(serde_json::json!({"op":"read"})).await
}

#[tauri::command(rename = "secrets_write")]
pub async fn keychain_write(content: String) -> Result<Value, String> {
    serde_json::from_str::<serde_json::Map<String, Value>>(&content)
        .map_err(|_| "Invalid credential store".to_owned())?;
    request(serde_json::json!({"op":"write","content":content})).await
}

#[tauri::command]
pub async fn ipad_pick_video() -> Result<Value, String> {
    request(serde_json::json!({"op":"pick"})).await
}

#[tauri::command]
pub async fn ipad_share(link: String) -> Result<Value, String> {
    if !link.starts_with("harbor://detail/") {
        return Err("Expected a Harbor detail link".into());
    }
    request(serde_json::json!({"op":"share","link":link})).await
}

#[no_mangle]
pub unsafe extern "C" fn harbor_open_file(raw: *const c_char) {
    if let Some(app) = APP.get() {
        if !raw.is_null() {
            if let Ok(path) = CStr::from_ptr(raw).to_str() {
                let _ = app.emit_to("main", "harbor:open-file", path);
            }
        }
    }
}

#[tauri::command]
pub async fn ipad_ready() -> Result<(), String> {
    #[cfg(target_abi = "sim")]
    if std::env::var_os("HARBOR_DECODE_PROBE").is_some() {
        tauri::async_runtime::spawn_blocking(run_probe)
            .await
            .map_err(|e| e.to_string())??;
    }
    Ok(())
}

#[cfg(target_abi = "sim")]
fn run_probe() -> Result<(), String> {
    extern "C" {
        fn harbor_decode_probe(path: *const c_char) -> i32;
        fn mpv_client_api_version() -> std::ffi::c_ulong;
    }
    let dir = std::env::temp_dir();
    let clip = dir.join("harbor-probe.mp4");
    let path = CString::new(clip.as_os_str().as_encoded_bytes()).map_err(|e| e.to_string())?;
    let version = unsafe { mpv_client_api_version() };
    let result = unsafe { harbor_decode_probe(path.as_ptr()) };
    let status = if version > 0 && result == 0 {
        format!("Ready. libmpv client API {version} decoded 160x96 MPEG-4")
    } else {
        format!("Decode probe failed with status {result}, API {version}")
    };
    let pending = dir.join("harbor-result");
    std::fs::write(&pending, status).map_err(|e| e.to_string())?;
    std::fs::rename(pending, dir.join("harbor-ready")).map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn mpv_set_property(name: String, value: Value) -> Result<Value, String> {
    // The shared style writer targets the active player. Reject all other keys,
    // including arbitrary scripts, paths, filters and network options.
    if !matches!(
        name.as_str(),
        "secondary-sub-pos"
            | "secondary-sub-visibility"
            | "sub-align-x"
            | "sub-ass-force-margins"
            | "sub-ass-override"
            | "sub-ass-style-overrides"
            | "sub-back-color"
            | "sub-bold"
            | "sub-border-color"
            | "sub-border-size"
            | "sub-color"
            | "sub-filter-sdh"
            | "sub-filter-sdh-harder"
            | "sub-font"
            | "sub-font-size"
            | "sub-margin-y"
            | "sub-outline-color"
            | "sub-outline-size"
            | "sub-pos"
            | "sub-scale"
            | "sub-shadow-color"
            | "sub-shadow-offset"
            | "sub-spacing"
            | "sub-use-margins"
    ) {
        return Err("Unsupported iPad player property".into());
    }
    let text = match value {
        Value::Bool(v) => if v { "yes" } else { "no" }.to_owned(),
        Value::String(v) if v.len() <= 4096 && !v.contains('\0') => v,
        Value::Number(v) => v.to_string(),
        _ => return Err("Invalid subtitle option".into()),
    };
    request(serde_json::json!({"op":"style", "name":name, "value":text})).await
}
