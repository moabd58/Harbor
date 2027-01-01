import AVFAudio
import Libmpv
import MediaPlayer
import UIKit
import WebKit

private final class Surface: UIView {
    var resized: ((Int, Int) -> Void)?
    private var lastSize = CGSize.zero
    override class var layerClass: AnyClass { CAMetalLayer.self }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metal = layer as? CAMetalLayer, !bounds.isEmpty else { return }
        let scale = window?.screen.scale ?? contentScaleFactor
        metal.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(),
                          height: (bounds.height * scale).rounded())
        guard size != lastSize, size.width > 0, size.height > 0 else { return }
        lastSize = size
        metal.drawableSize = size
        resized?(Int(size.width), Int(size.height))
    }
}

final class Player {
    static let shared = Player()
    weak var web: WKWebView?
    private let queue = DispatchQueue(label: "app.harbor.mpv", qos: .userInitiated)
    private var surface: Surface?
    private var handle: OpaquePointer?
    private var scopedURL: URL?
    private var session = ""
    private var loaded = false
    private var title = ""
    private var lastTick: TimeInterval = 0
    private var wake: DispatchSourceUserDataAdd!
    private var observations: [NSObjectProtocol] = []
    private var remotes: [(MPRemoteCommand, Any)] = []

    private init() {
        wake = DispatchSource.makeUserDataAddSource(queue: queue)
        wake.setEventHandler { [weak self] in self?.drain() }
        wake.resume()
    }

    private func check(_ status: Int32) throws {
        if status < 0 { throw NativeError.playback(status) }
    }

    private func command(_ args: [String]) throws {
        var strings: [UnsafePointer<CChar>?] = args.map { UnsafePointer<CChar>(strdup($0)) }
        strings.append(nil)
        defer { strings.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
        try check(mpv_command(handle, &strings))
    }

    private func property(_ name: String) -> String? {
        guard let value = mpv_get_property_string(handle, name) else { return nil }
        defer { mpv_free(value) }
        return String(cString: value)
    }

    private func number(_ name: String) -> Double {
        guard let value = property(name), let n = Double(value), n.isFinite else { return 0 }
        return n
    }

    private func set(_ name: String, _ value: String) throws {
        try check(mpv_set_property_string(handle, name, value))
    }

    // Only accept media URLs. Never interpret a playlist as a list of local files,
    // arbitrary mpv commands, scripts, shader paths or user configuration.
    private func media(_ raw: String, local: Bool = false) throws -> String {
        if local && raw.hasPrefix("harbor-file://") {
            let url = try DispatchQueue.main.sync { try Documents.shared.resolve(raw) }
            if url.startAccessingSecurityScopedResource() { scopedURL = url }
            guard FileManager.default.isReadableFile(atPath: url.path) else { throw NativeError.unavailable }
            return url.path
        }
        guard !raw.contains("\0"), let url = URL(string: raw), url.host != nil,
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil else { throw NativeError.invalidRequest }
        return raw
    }

    func style(_ name: String, _ value: String) throws {
        try queue.sync {
            guard loaded, handle != nil else { throw NativeError.unavailable }
            try set(name, value)
        }
    }

    func perform(_ input: Payload) throws {
        try queue.sync {
            guard let id = input["session"] as? String, UUID(uuidString: id) != nil else {
                throw NativeError.invalidRequest
            }
            if let url = input["url"] as? String {
                stop()
                session = id
                do { try open(try media(url, local: true), input) }
                catch { stop(); throw error }
                return
            }
            guard session == id, handle != nil, let action = input["action"] as? String else {
                throw NativeError.unavailable
            }
            let value = input["value"] as? String ?? (input["value"] as? NSNumber)?.stringValue ?? ""
            switch action {
            case "stop": stop()
            case "seek": try command(["seek", value, "absolute+exact"])
            case "sub-add":
                try command(["sub-add", try media(value), input["select"] as? Bool == false ? "auto" : "select",
                             input["title"] as? String ?? "", input["lang"] as? String ?? ""])
            case "pause", "mute", "volume", "speed", "aid", "sid", "secondary-sid",
                 "sub-visibility", "sub-delay", "audio-delay", "panscan", "video-zoom",
                 "video-aspect-override", "keepaspect", "brightness", "contrast", "gamma",
                 "saturation", "hue", "ab-loop-a", "ab-loop-b", "sub-scale", "sub-pos":
                try set(action, value)
            default: throw NativeError.unavailable
            }
        }
    }

    private func open(_ url: String, _ input: Payload) throws {
        let active = session
        let view: Surface = try DispatchQueue.main.sync {
            guard let web = self.web, let parent = web.superview else { throw NativeError.unavailable }
            web.isOpaque = false
            web.backgroundColor = .clear
            web.scrollView.backgroundColor = .clear
            let view = Surface(frame: web.frame)
            view.resized = { [weak self] width, height in
                self?.queue.async {
                    guard let self = self, self.session == active, self.handle != nil else { return }
                    // Ask gpu-next to reread the layer and resize its swapchain.
                    try? self.set("metal-surface-size", "\(width)x\(height)")
                }
            }
            view.isUserInteractionEnabled = false
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            parent.insertSubview(view, belowSubview: web)
            view.setNeedsLayout()
            view.layoutIfNeeded()
            return view
        }
        surface = view
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .moviePlayback)
        try audio.setActive(true)
        guard let roots = Bundle.main.path(forResource: "roots", ofType: "pem"), let h = mpv_create()
        else { throw NativeError.unavailable }
        handle = h
        title = input["title"] as? String ?? "Harbor"
        var layer = DispatchQueue.main.sync { Int64(Int(bitPattern: Unmanaged.passUnretained(view.layer).toOpaque())) }
        try check(mpv_set_option(h, "wid", MPV_FORMAT_INT64, &layer))
        let options = [
            "vo": "gpu-next", "gpu-api": "vulkan", "gpu-context": "moltenvk",
            "hwdec": "videotoolbox", "tls-verify": "yes", "tls-ca-file": roots,
            "config": "no", "idle": "yes",
            "demuxer-max-bytes": "64MiB", "demuxer-max-back-bytes": "16MiB",
            "pause": input["paused"] as? Bool == true ? "yes" : "no",
            "volume-max": String(min(600, max(100, input["volumeMax"] as? Int ?? 100)))
        ]
        for (key, value) in options { try check(mpv_set_option_string(h, key, value)) }
        if let start = input["start"] as? Double, start.isFinite, start > 0 {
            try check(mpv_set_option_string(h, "start", String(start)))
        }
        if let headers = input["headers"] as? [String: String] {
            var fields: [String] = []
            for (name, value) in headers {
                guard !value.contains("\r"), !value.contains("\n"), !value.contains("\0") else {
                    throw NativeError.invalidRequest
                }
                switch name.lowercased() {
                case "user-agent": try check(mpv_set_option_string(h, "user-agent", value))
                case "referer", "origin", "accept-language":
                    fields.append("\(name): \(value.replacingOccurrences(of: ",", with: "\\,"))")
                default: continue
                }
            }
            if !fields.isEmpty {
                try check(mpv_set_option_string(h, "http-header-fields", fields.joined(separator: ",")))
            }
        }
        do { try check(mpv_initialize(h)) }
        catch { handle = nil; mpv_destroy(h); throw error }
        for name in ["pause", "paused-for-cache", "time-pos", "duration", "track-list",
                     "volume", "mute", "speed", "sub-delay", "audio-delay", "width", "height"] {
            try check(mpv_observe_property(h, 0, name, MPV_FORMAT_NONE))
        }
        // A process-lifetime source coalesces wakeups. The callback never calls mpv.
        mpv_set_wakeup_callback(h, { _ in Player.shared.wake.add(data: 1) }, nil)
        installControls()
        try command(["loadfile", url, "replace"])
    }

    private func stop() {
        loaded = false
        session = ""
        if let h = handle {
            handle = nil
            mpv_set_wakeup_callback(h, nil, nil)
            mpv_terminate_destroy(h)
        }
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        observations.removeAll()
        for (remote, token) in remotes { remote.removeTarget(token) }
        remotes.removeAll()
        if let old = surface {
            surface = nil
            DispatchQueue.main.async {
                old.removeFromSuperview()
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func emit(_ patch: Payload) {
        var state = patch
        state["session"] = session
        guard let data = try? JSONSerialization.data(withJSONObject: state) else { return }
        String(decoding: data, as: UTF8.self).withCString { harbor_event($0) }
    }

    private func tracks() {
        var audio: [Payload] = []
        var subtitles: [Payload] = []
        for i in 0..<min(512, Int(number("track-list/count"))) {
            let key = "track-list/\(i)/"
            guard let kind = property(key + "type"), kind == "audio" || kind == "sub",
                  let id = property(key + "id") else { continue }
            let lang = property(key + "lang") ?? ""
            let label = property(key + "title") ?? (lang.isEmpty ? id : lang)
            let row: Payload = [
                "kind": kind == "sub" ? "subtitle" : "audio", "id": id,
                "label": label, "lang": lang, "codec": property(key + "codec") ?? "",
                "selected": property(key + "selected") == "yes",
                "external": property(key + "external") == "yes",
                "forced": property(key + "forced") == "yes"
            ]
            if kind == "audio" { audio.append(row) } else { subtitles.append(row) }
        }
        emit(["audioTracks": audio, "subtitleTracks": subtitles])
    }

    private func drain() {
        var changed = false
        var updateTracks = false
        var updateControls = false
        while let h = handle, let event = mpv_wait_event(h, 0)?.pointee {
            if event.event_id == MPV_EVENT_NONE { break }
            switch event.event_id {
            case MPV_EVENT_FILE_LOADED:
                loaded = true
                updateTracks = true
                updateControls = true
                changed = true
            case MPV_EVENT_PLAYBACK_RESTART:
                emit(["firstFrameReady": true])
                changed = true
                updateControls = true
            case MPV_EVENT_PROPERTY_CHANGE:
                guard loaded, let data = event.data else { continue }
                let key = String(cString: data.assumingMemoryBound(to: mpv_event_property.self).pointee.name)
                if key == "track-list" { updateTracks = true }
                if key == "pause" || key == "speed" { updateControls = true }
                if key != "time-pos" || ProcessInfo.processInfo.systemUptime - lastTick > 0.24 {
                    changed = true
                }
            case MPV_EVENT_END_FILE:
                let reason = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee.reason
                emit(["status": reason == MPV_END_FILE_REASON_EOF ? "ended" : "error", "buffering": false])
                stop()
                return
            case MPV_EVENT_SHUTDOWN:
                emit(["status": "error"])
                stop()
                return
            default: continue
            }
        }
        guard loaded else { return }
        if updateTracks { tracks() }
        guard changed else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let paused = property("pause") == "yes"
        let position = number("time-pos")
        let duration = number("duration")
        let rate = number("speed")
        let width = number("width"), height = number("height")
        emit(["positionSec": position, "durationSec": duration, "rate": rate,
              "status": paused ? "paused" : "playing", "buffering": property("paused-for-cache") == "yes",
              "bufferedSec": position + number("demuxer-cache-duration"),
              "volume": number("volume") / 100, "muted": property("mute") == "yes",
              "videoWidth": width, "videoHeight": height, "videoSourceWidth": width,
              "videoSourceHeight": height, "subDelaySec": number("sub-delay"),
              "audioDelaySec": number("audio-delay")])
        if updateControls {
            let info: Payload = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyPlaybackDuration: duration,
                                 MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
                                 MPNowPlayingInfoPropertyPlaybackRate: paused ? 0 : rate]
            DispatchQueue.main.async { MPNowPlayingInfoCenter.default().nowPlayingInfo = info }
        }
    }

    private func installControls() {
        let center = MPRemoteCommandCenter.shared()
        let active = session
        let pause: (Bool) -> Void = { [weak self] paused in
            self?.queue.async {
                guard let self = self, self.session == active else { return }
                try? self.set("pause", paused ? "yes" : "no")
            }
        }
        for (remote, paused) in [(center.pauseCommand, true), (center.playCommand, false)] {
            let token = remote.addTarget { _ in pause(paused); return .success }
            remotes.append((remote, token))
        }
        let notifications = NotificationCenter.default
        observations.append(notifications.addObserver(forName: AVAudioSession.interruptionNotification,
                                                       object: nil, queue: nil) { event in
            if event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                pause(true)
            }
        })
        observations.append(notifications.addObserver(forName: AVAudioSession.routeChangeNotification,
                                                       object: nil, queue: nil) { event in
            if event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                pause(true)
            }
        })
        for (name, background) in [(UIApplication.didEnterBackgroundNotification, true),
                                   (UIApplication.willEnterForegroundNotification, false)] {
            observations.append(notifications.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.queue.async {
                    guard let self = self, self.session == active else { return }
                    if background { try? self.set("pause", "yes") }
                    try? self.set("vid", background ? "no" : "auto")
                }
            })
        }
    }
}
