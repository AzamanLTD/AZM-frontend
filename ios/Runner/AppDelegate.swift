import Flutter
import GoogleMaps
import LocalAuthentication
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
