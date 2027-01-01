import Flutter
import GoogleMaps
import LocalAuthentication
import Security
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Written into the built Info.plist by scripts/firebase_config.sh.
    if let key = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String, !key.isEmpty {
      GMSServices.provideAPIKey(key)
    }
    // Protect existing files and ordinary offline text even before opening
    // a chat. A locked phone retries the upgrade on the next history access.
    let unlocked = application.isProtectedDataAvailable
    ChatStorage.queue.async {
      _ = ChatStorage.protectFolder(create: false)
      _ = ChatStorage.historyDirectory(create: false)
      if unlocked {
        _ = ChatStorage.prepare(ChatStorage.historyKey)
        _ = ChatStorage.prepare(ChatStorage.databaseKey)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Info.plist starts an iPhone upright. This is the widest the app may ever
  // turn; the app itself (lib/services/screen_turning.dart) narrows it to
  // upright, except on an iPad and while a picture or video fills the screen.
  override func application(
    _ application: UIApplication,
    supportedInterfaceOrientationsFor window: UIWindow?
  ) -> UIInterfaceOrientationMask {
    return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // The phone's own time zone, for quiet hours: lib/services/phone_notices.dart.
    let phone = FlutterMethodChannel(
      name: "azaman/phone",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    phone.setMethodCallHandler { call, result in
      switch call.method {
      case "chatPdfPreview":
        ChatPdfPreview.draw(call.arguments, result: result)
      case "protectChatOutbox":
        ChatStorage.queue.async {
          let ok = ChatStorage.protectFolder(create: true)
          DispatchQueue.main.async { result(ok) }
        }
      case "chatHistoryDirectory":
        guard UIApplication.shared.isProtectedDataAvailable else {
          result(FlutterError(code: "CHAT_LOCKED", message: "Chat storage unavailable.", details: nil))
          return
        }
        ChatStorage.queue.async {
          let path = ChatStorage.historyDirectory()?.path
          DispatchQueue.main.async {
            if let path = path, UIApplication.shared.isProtectedDataAvailable {
              result(path)
            } else {
              result(FlutterError(code: "CHAT_LOCKED", message: "Chat storage unavailable.", details: nil))
            }
          }
        }
      case "saveChatKey":
        guard UIApplication.shared.isProtectedDataAvailable,
              let request = call.arguments as? [String: String], let key = request["key"],
              let value = request["value"], !value.isEmpty, ChatStorage.accepts(key) else {
          result(false)
          return
        }
        ChatStorage.queue.async {
          let saved = ChatStorage.save(key, bytes: Data(value.utf8))
          DispatchQueue.main.async { result(saved) }
        }
      case "prepareChatKey":
        guard UIApplication.shared.isProtectedDataAvailable, let key = call.arguments as? String,
              ChatStorage.accepts(key) else {
          result(FlutterError(code: "CHAT_LOCKED", message: "Chat storage unavailable.", details: nil))
          return
        }
        ChatStorage.queue.async {
          let outcome = ChatStorage.prepare(key)
          DispatchQueue.main.async {
            if let outcome = outcome, UIApplication.shared.isProtectedDataAvailable {
              result(outcome)
            } else {
              result(FlutterError(code: "CHAT_LOCKED", message: "Chat storage unavailable.", details: nil))
            }
          }
        }
      case "clearDeliveredChatAlerts":
        DeliveredChat.clear(call.arguments, result: result)
      case "timeZone":
        result(TimeZone.current.identifier)
      case "privateScreen":
        PrivateCover.shared.isNeeded = (call.arguments as? Bool) ?? false
        result(nil)
      // Whose face or finger opens the money: lib/services/finger_owner.dart.
      case "fingerMark":
        result(FingerMark.now())
      case "fingerMarkHolds":
        let mark = (call.arguments as? [String: Any])?["mark"] as? String
        result(mark != nil && mark == FingerMark.now())
      case "forgetFingerMark":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    ReadTextChannel.register(with: engineBridge.applicationRegistrar.messenger())
  }
}

// A small PDF can describe an enormous page. The native destination is
// fixed and no rendered image is placed in the photo library or on disk.
enum ChatPdfPreview {
  static let queue = DispatchQueue(label: "com.azaman.app.chat-pdf", qos: .utility)
  static let width = 126
  static let height = 162

  static func draw(_ arguments: Any?, result: @escaping FlutterResult) {
    guard UIApplication.shared.isProtectedDataAvailable,
          let args = arguments as? [String: Any],
          let session = args["session"] as? String,
          session.range(of: #"\Aazaman-documents-[a-zA-Z0-9_-]{1,64}\z"#, options: .regularExpression) != nil,
          let folder = args["folder"] as? String,
          folder.range(of: #"\Afile-[a-zA-Z0-9_-]{1,64}\z"#, options: .regularExpression) != nil,
          let length = args["length"] as? Int, (8...1048576).contains(length) else {
      result(nil)
      return
    }
    queue.async {
      let output = autoreleasepool { render(session, folder, length) }
      DispatchQueue.main.async {
        guard UIApplication.shared.isProtectedDataAvailable, let data = output else {
          result(nil)
          return
        }
        result(FlutterStandardTypedData(bytes: data))
      }
    }
  }

  private static func render(_ session: String, _ folder: String, _ length: Int) -> Data? {
    guard let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
      return nil
    }
    let url = cache.resolvingSymlinksInPath().appendingPathComponent(session)
      .appendingPathComponent(folder).appendingPathComponent("document.pdf")
    guard url.resolvingSymlinksInPath().path == url.path,
          let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let bytes = try? handle.read(upToCount: length + 1), bytes.count == length else { return nil }
    return firstPage(bytes)
  }

  static func firstPage(_ bytes: Data) -> Data? {
    guard (8...1048576).contains(bytes.count),
          let provider = CGDataProvider(data: bytes as CFData),
          let document = CGPDFDocument(provider), !document.isEncrypted,
          (1...256).contains(document.numberOfPages),
          let page = document.page(at: 1) else { return nil }
    for box in [CGPDFBox.mediaBox, .cropBox] {
      let bounds = page.getBoxRect(box)
      guard (1...4096).contains(bounds.width), (1...4096).contains(bounds.height),
            abs(bounds.minX) <= 8192, abs(bounds.minY) <= 8192 else { return nil }
    }
    let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                 bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: info) else { return nil }
    let target = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
    canvas.setFillColor(CGColor(gray: 1, alpha: 1))
    canvas.fill(target)
    canvas.concatenate(page.getDrawingTransform(.mediaBox, rect: target, rotate: 0, preserveAspectRatio: true))
    canvas.drawPDFPage(page)
    guard let data = canvas.data else { return nil }
    return Data(bytes: data, count: width * height * 4)
  }
}

enum ChatStorage {
  static let historyKey = "azm.chat.direct.v1"
  static let databaseKey = "azm.chat.history.key.v2"
  static let queue = DispatchQueue(label: "com.azaman.app.chat-storage", qos: .userInitiated)

  static func protectFolder(create: Bool, under root: URL? = nil) -> Bool {
    return protectedDirectory("chat_outbox", create: create, under: root) != nil
  }

  // Exclude the directory before SQLite opens it, including any future
  // rollback journals, shared memory and write-ahead logs.
  static func historyDirectory(create: Bool = true, under root: URL? = nil) -> URL? {
    return protectedDirectory("chat_history", create: create, under: root)
  }

  private static func protectedDirectory(_ name: String, create: Bool, under root: URL?) -> URL? {
    let files = FileManager.default
    do {
      let base = try root ?? files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                               appropriateFor: nil, create: create)
      var folder = base.appendingPathComponent(name, isDirectory: true)
      if create && !files.fileExists(atPath: folder.path) {
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
      }
      let type = try folder.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
      guard type.isDirectory == true, type.isSymbolicLink == false else { return nil }
      var flags = URLResourceValues()
      flags.isExcludedFromBackup = true
      try folder.setResourceValues(flags)
      folder.removeAllCachedResourceValues()
      guard try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
        return nil
      }
      return folder
    } catch {
      return nil
    }
  }

  static func accepts(_ key: String) -> Bool {
    if key == "azm.chat.outbox" || key == historyKey || key == databaseKey { return true }
    let prefix = "az.friend.device.1."
    guard key.hasPrefix(prefix) else { return false }
    let suffix = String(key.dropFirst(prefix.count))
    let account = suffix.hasSuffix(".inbox") ? String(suffix.dropLast(6)) : suffix
    guard let id = Int(account), id > 0 else { return false }
    return account == String(id)
  }

  private static func address(_ key: String, service: String) -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecAttrSynchronizable as String: false
    ]
  }

  // A write failure must leave the old queue or device identity intact.
  // Never fall back to deleting the item and inserting it again.
  static func save(_ key: String, bytes: Data, service: String = "flutter_secure_storage_service") -> Bool {
    guard !bytes.isEmpty, let existing = prepare(key, service: service) else { return false }
    var item = address(key, service: service)
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    if existing == "absent" {
      item[kSecValueData as String] = bytes
      return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    let changes = [kSecValueData as String: bytes]
    return SecItemUpdate(item as CFDictionary, changes as CFDictionary) == errSecSuccess
  }

  // Query attributes only. The plugin reads data only after this upgrade succeeds.
  // Never delete or recreate an identity when an upgrade cannot be verified.
  static func prepare(_ key: String, service: String = "flutter_secure_storage_service") -> String? {
    guard accepts(key) else { return nil }
    let identity = address(key, service: service)
    var lookup = identity
    lookup[kSecReturnAttributes as String] = true
    lookup[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(lookup as CFDictionary, &item)
    if status == errSecItemNotFound { return "absent" }
    guard status == errSecSuccess, let fields = item as? [String: Any],
          let level = fields[kSecAttrAccessible as String] as? String else { return nil }
    if level == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String) { return "present" }
    guard level == (kSecAttrAccessibleWhenUnlocked as String) else { return nil }
    var legacy = identity
    legacy[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
    let changes = [kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
    guard SecItemUpdate(legacy as CFDictionary, changes as CFDictionary) == errSecSuccess else { return nil }
    return "present"
  }
}

private struct DeliveredChat: Hashable {
  let owner: String
  let thread: String
  let message: String

  static func clear(_ arguments: Any?, result: @escaping FlutterResult) {
    let rows = arguments as? [[String: String]] ?? []
    let seen = Set(rows.compactMap { row -> DeliveredChat? in
      guard let owner = row["ownerId"], !owner.isEmpty,
            let thread = row["threadKey"], !thread.isEmpty,
            let message = row["messageId"], !message.isEmpty else { return nil }
      return DeliveredChat(owner: owner, thread: thread, message: message)
    })
    guard !seen.isEmpty else { result(nil); return }
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { notifications in
      let ids = notifications.compactMap { notification -> String? in
        let request = notification.request
        let data = request.content.userInfo
        guard request.trigger is UNPushNotificationTrigger,
              let owner = data["recipientId"] as? String,
              let message = data["messageId"] as? String,
              let type = data["type"] as? String else { return nil }
        let thread: String
        switch type {
        case "FRIEND_CHAT":
          guard let id = data["friendshipId"] as? String else { return nil }
          thread = "friend:\(id)"
        case "GROUP_CHAT":
          guard let id = data["groupId"] as? String else { return nil }
          thread = "group:\(id)"
        default: return nil
        }
        let key = DeliveredChat(owner: owner, thread: thread, message: message)
        return seen.contains(key) ? request.identifier : nil
      }
      if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
      DispatchQueue.main.async { result(nil) }
    }
  }
}

/// The system's stamp of the faces and fingers it knows. It changes when one is
/// added or taken away, and is nil when there is none.
enum FingerMark {
  static func now() -> String? {
    let context = LAContext()
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
      return nil
    }
    return context.evaluatedPolicyDomainState?.base64EncodedString()
  }
}

/// Covers the app before the phone takes its picture for the app switcher,
/// while a private page is open: lib/widgets/private_screen.dart.
final class PrivateCover {
  static let shared = PrivateCover()

  var isNeeded = false
  private var covers: [UIView] = []

  private init() {
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(cover(_:)),
      name: UIScene.didEnterBackgroundNotification, object: nil)
    center.addObserver(
      self, selector: #selector(uncover),
      name: UIScene.willEnterForegroundNotification, object: nil)
  }

  @objc private func cover(_ note: Notification) {
    guard isNeeded, let scene = note.object as? UIWindowScene else { return }
    for window in scene.windows {
      let view = UIView(frame: window.bounds)
      view.backgroundColor = .systemBackground
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      window.addSubview(view)
      covers.append(view)
    }
  }

  @objc private func uncover() {
    covers.forEach { $0.removeFromSuperview() }
    covers.removeAll()
  }
}
