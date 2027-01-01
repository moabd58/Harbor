import Foundation
import WebKit

typealias Payload = [String: Any]

enum NativeError: Error {
    case invalidRequest, unavailable, playback(Int32)
}

@_cdecl("harbor_attach")
public func attach(_ pointer: UnsafeMutableRawPointer) {
    Player.shared.web = Unmanaged<WKWebView>.fromOpaque(pointer).takeUnretainedValue()
}

@_cdecl("harbor_free")
public func releaseReply(_ pointer: UnsafeMutablePointer<CChar>) {
    free(pointer)
}

// Called only by Tauri's blocking pool. Never block WebKit on mpv or Keychain.
@_cdecl("harbor_request")
public func request(_ pointer: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? {
    let reply: Payload
    do {
        let data = Data(bytes: pointer, count: strlen(pointer))
        guard let body = try JSONSerialization.jsonObject(with: data) as? Payload else {
            throw NativeError.invalidRequest
        }
        switch body["op"] as? String {
        case "read":
            reply = ["value": try Credentials.read()]
        case "write":
            guard let json = body["content"] as? String else { throw NativeError.invalidRequest }
            try Credentials.write(json)
            reply = ["value": true]
        case "share", "pick":
            try DispatchQueue.main.sync { try Documents.shared.present(body["link"] as? String) }
            reply = ["value": true]
        case "style":
            guard let name = body["name"] as? String, let value = body["value"] as? String
            else { throw NativeError.invalidRequest }
            try Player.shared.style(name, value)
            reply = ["value": true]
        case "play":
            guard let input = body["input"] as? Payload else { throw NativeError.invalidRequest }
            try Player.shared.perform(input)
            reply = ["value": true]
        default:
            throw NativeError.invalidRequest
        }
    } catch {
        reply = ["error": String(describing: error)]
    }
    guard let data = try? JSONSerialization.data(withJSONObject: reply) else { return nil }
    return strdup(String(decoding: data, as: UTF8.self))
}
