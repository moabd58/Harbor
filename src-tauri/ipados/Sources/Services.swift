import Security
import UIKit
import UniformTypeIdentifiers
import WebKit

enum Credentials {
    private static var key: Payload {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Bundle.main.bundleIdentifier ?? "app.harbor.ipados",
         kSecAttrAccount as String: "harbor-secrets"]
    }

    static func read() throws -> Any {
        var query = key
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return NSNull() }
        guard status == errSecSuccess, let bytes = item as? Data,
              let json = String(data: bytes, encoding: .utf8) else { throw NativeError.unavailable }
        return json
    }

    static func write(_ json: String) throws {
        let attributes: Payload = [
            kSecValueData as String: Data(json.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = key.merging(attributes) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        if status != errSecSuccess { throw NativeError.unavailable }
    }
}

final class Documents: NSObject, UIDocumentPickerDelegate {
    static let shared = Documents()
    private var selection: (String, URL)?

    func present(_ link: String?) throws {
        guard let web = Player.shared.web, let root = web.window?.rootViewController,
              root.presentedViewController == nil else { throw NativeError.unavailable }
        if let link = link {
            let sheet = UIActivityViewController(activityItems: [link], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = web
            sheet.popoverPresentationController?.sourceRect = CGRect(x: web.bounds.midX, y: web.bounds.midY,
                                                                      width: 1, height: 1)
            root.present(sheet, animated: true)
        } else {
            var types = [UTType.movie, UTType.video]
            types += ["mkv", "webm", "avi"].compactMap { UTType(filenameExtension: $0) }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
            picker.delegate = self
            root.present(picker, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, url.isFileURL else { return }
        // Only expose an opaque, session-local reference and the display name to the page.
        let token = "harbor-file://\(UUID().uuidString)/\(url.lastPathComponent)"
        selection = (token, url)
        token.withCString { harbor_open_file($0) }
    }

    func resolve(_ token: String) throws -> URL {
        guard let (key, url) = selection, key == token else { throw NativeError.invalidRequest }
        return url
    }
}
