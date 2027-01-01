#[allow(dead_code)]
#[path = "../../src/cf_solver_mobile.rs"]
mod cf_solver;
#[allow(dead_code)]
#[path = "../../src/http_fetch.rs"]
mod http_fetch;
#[allow(dead_code)]
#[path = "../../src/http_redirect.rs"]
mod http_redirect;
#[allow(dead_code)]
#[path = "../../src/playback_redirect.rs"]
mod playback_redirect;
#[allow(dead_code)]
#[path = "../../src/settings_store.rs"]
mod settings_store;
#[allow(dead_code)]
#[path = "../../src/source_challenge.rs"]
mod source_challenge;
#[allow(dead_code)]
#[path = "../../src/streams.rs"]
mod streams;
#[allow(dead_code)]
#[path = "../../src/subtitle_credentials.rs"]
mod subtitle_credentials;
#[allow(dead_code)]
#[path = "../../src/thumb_cache.rs"]
mod thumb_cache;

#[path = "../../src/stremio_auth.rs"]
mod stremio_auth;

mod native;

#[tauri::command]
fn install_features() -> serde_json::Value {
    serde_json::json!({"plugins":false,"games":false,"music":false,"ebook":true,"manga":true})
}

#[tauri::mobile_entry_point]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_os::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_deep_link::init())
        .setup(|app| {
            native::attach(app)?;
            thumb_cache::allow_asset_access(app.handle());
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            install_features,
            stremio_auth::stremio_auth_start,
            native::play,
            native::mpv_set_property,
            native::ipad_ready,
            native::keychain_read,
            native::keychain_write,
            native::ipad_pick_video,
            native::ipad_share,
            settings_store::settings_read,
            settings_store::settings_write,
            settings_store::user_data_read,
            settings_store::user_data_write,
            http_fetch::harbor_fetch,
            http_fetch::cached_thumb_path,
            http_fetch::thumb_cache_size,
            http_fetch::clear_thumb_cache,
            http_fetch::harbor_upload,
            subtitle_credentials::subtitle_credential_bind,
            subtitle_credentials::subtitle_credentials_clear,
            streams::streams_run_pipeline,
            streams::resolve_playback_redirect,
        ])
        .run(tauri::generate_context!())
        .expect("Harbor failed to start");
}
