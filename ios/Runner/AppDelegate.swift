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
      if unlocked { _ = ChatStorage.prepare(ChatStorage.historyKey) }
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
      case "protectChatOutbox":
        ChatStorage.queue.async {
          let ok = ChatStorage.protectFolder(create: true)
          DispatchQueue.main.async { result(ok) }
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

enum ChatStorage {
  static let historyKey = "azm.chat.direct.v1"
  static let queue = DispatchQueue(label: "com.azaman.app.chat-storage", qos: .userInitiated)

  static func protectFolder(create: Bool, under root: URL? = nil) -> Bool {
    let files = FileManager.default
    do {
      let base = try root ?? files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                               appropriateFor: nil, create: create)
      var folder = base.appendingPathComponent("chat_outbox", isDirectory: true)
      if create && !files.fileExists(atPath: folder.path) {
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
      }
      let type = try folder.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
      guard type.isDirectory == true, type.isSymbolicLink == false else { return false }
      var flags = URLResourceValues()
      flags.isExcludedFromBackup = true
      try folder.setResourceValues(flags)
      folder.removeAllCachedResourceValues()
      return try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    } catch {
      return false
    }
  }

  static func accepts(_ key: String) -> Bool {
    if key == "azm.chat.outbox" || key == historyKey { return true }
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
