import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var brightnessBeforeBoost: CGFloat?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    NotificationCenter.default.addObserver(
      self, selector: #selector(restoreBrightnessOnDeactivate),
      name: UIScene.willDeactivateNotification, object: nil
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let storage = FlutterMethodChannel(
      name: "com.linqi.campus_hub/device_store",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    storage.setMethodCallHandler { call, reply in
      guard call.method == "excludeFromBackup" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      guard let path = call.arguments as? String else {
        reply(FlutterError(code: "missing_path", message: nil, details: nil))
        return
      }
      do {
        var directory = URL(fileURLWithPath: path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        reply(nil)
      } catch {
        reply(FlutterError(code: "backup_exclusion_failed", message: error.localizedDescription, details: nil))
      }
    }

    let display = FlutterMethodChannel(
      name: "com.linqi.campus_hub/display_brightness",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    display.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "setMaxBrightness" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
            let enabled = arguments["enabled"] as? Bool else {
        reply(FlutterError(code: "invalid_arguments", message: "Expected a boolean enabled argument", details: nil))
        return
      }
      DispatchQueue.main.async {
        self?.setBrightnessBoost(enabled)
        reply(nil)
      }
    }
  }

  @objc private func restoreBrightnessOnDeactivate() {
    setBrightnessBoost(false)
  }

  private func setBrightnessBoost(_ enabled: Bool) {
    let screen = UIScreen.main
    if enabled {
      if brightnessBeforeBoost == nil {
        brightnessBeforeBoost = screen.brightness
      }
      screen.brightness = 1
    } else if let previous = brightnessBeforeBoost {
      screen.brightness = previous
      brightnessBeforeBoost = nil
    }
  }
}
