#if targetEnvironment(simulator)
import Foundation
import Libmpv

// Run only on an explicit simctl test launch, on Tauri's blocking pool.
// Decode the generated clip without depending on simulator Metal support.
@_cdecl("harbor_decode_probe")
public func decodeProbe(_ file: UnsafePointer<CChar>) -> Int32 {
    guard let h = mpv_create() else { return -1 }
    var initialized = false
    defer {
        if initialized { mpv_terminate_destroy(h) } else { mpv_destroy(h) }
    }
    for (key, value) in ["config": "no", "vo": "null", "ao": "null", "hwdec": "no"] {
        let status = mpv_set_option_string(h, key, value)
        guard status >= 0 else { return status }
    }
    let status = mpv_initialize(h)
    guard status >= 0 else { return status }
    initialized = true
    let result = "loadfile".withCString { command -> Int32 in
        var args: [UnsafePointer<CChar>?] = [command, file, nil]
        return mpv_command(h, &args)
    }
    guard result >= 0 else { return result }
    let deadline = ProcessInfo.processInfo.systemUptime + 15
    while ProcessInfo.processInfo.systemUptime < deadline {
        guard let event = mpv_wait_event(h, 0.2)?.pointee else { return -2 }
        switch event.event_id {
        case MPV_EVENT_PLAYBACK_RESTART:
            var width: Int64 = 0, height: Int64 = 0
            guard mpv_get_property(h, "video-params/w", MPV_FORMAT_INT64, &width) >= 0,
                  mpv_get_property(h, "video-params/h", MPV_FORMAT_INT64, &height) >= 0,
                  width == 160, height == 96 else { return -3 }
            return 0
        case MPV_EVENT_SHUTDOWN, MPV_EVENT_END_FILE:
            return -4
        default: continue
        }
    }
    return -5
}
#endif
