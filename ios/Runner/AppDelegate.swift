import Flutter
import UIKit
import UserNotifications
import workmanager_apple

extension Notification.Name {
  static let tsumiruScreenSecurityChanged = Notification.Name("tsumiruScreenSecurityChanged")
}

final class ScreenSecurityPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "tsumiru/screen_security",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(ScreenSecurityPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "setSecure" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let args = call.arguments as? [String: Any]
    let enabled = args?["enabled"] as? Bool ?? false
    NotificationCenter.default.post(
      name: .tsumiruScreenSecurityChanged,
      object: nil,
      userInfo: ["enabled": enabled]
    )
    result(nil)
  }
}

final class StoragePlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "tsumiru/storage",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(StoragePlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "getDeviceStorage" else {
      result(FlutterMethodNotImplemented)
      return
    }
    do {
      let home = URL(fileURLWithPath: NSHomeDirectory())
      let values = try home.resourceValues(forKeys: [
        .volumeTotalCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeAvailableCapacityKey,
      ])
      let total = Int64(values.volumeTotalCapacity ?? 0)
      let free = values.volumeAvailableCapacityForImportantUsage
        ?? Int64(values.volumeAvailableCapacity ?? 0)
      result([
        "totalBytes": total,
        "freeBytes": free,
        "usedBytes": max(0, total - free),
      ])
    } catch {
      result(FlutterError(code: "STORAGE_UNAVAILABLE", message: error.localizedDescription, details: nil))
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var privacyOverlay: UIVisualEffectView?
  private var hideRecentsEnabled = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "tsumiru.newChapterCheck.periodic", earliestBeginInSeconds: 3600)
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "tsumiru.localBackup.periodic", earliestBeginInSeconds: 86400)
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(addPrivacyOverlay),
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(removePrivacyOverlay),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(screenSecurityChanged),
      name: .tsumiruScreenSecurityChanged,
      object: nil
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  @objc private func screenSecurityChanged(_ notification: Notification) {
    let enabled = notification.userInfo?["enabled"] as? Bool ?? false
    hideRecentsEnabled = enabled
    if !enabled {
      removePrivacyOverlay()
    }
  }

  private func activeWindow() -> UIWindow? {
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      if let key = windowScene.windows.first(where: { $0.isKeyWindow }) {
        return key
      }
      if let first = windowScene.windows.first {
        return first
      }
    }
    return window
  }

  @objc private func addPrivacyOverlay() {
    guard hideRecentsEnabled, privacyOverlay == nil, let window = activeWindow() else { return }
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    blur.frame = window.bounds
    blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(blur)
    privacyOverlay = blur
  }

  @objc private func removePrivacyOverlay() {
    privacyOverlay?.removeFromSuperview()
    privacyOverlay = nil
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ScreenSecurityPlugin") {
      ScreenSecurityPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "StoragePlugin") {
      StoragePlugin.register(with: registrar)
    }
  }
}
