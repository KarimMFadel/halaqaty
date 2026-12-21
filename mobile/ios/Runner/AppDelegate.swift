import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let badgeChannel = FlutterMethodChannel(
      name: "halaqaty/notification_badge",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    badgeChannel.setMethodCallHandler { call, result in
      guard call.method == "setBadgeCount", let count = call.arguments as? Int, count >= 0 else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.applicationIconBadgeNumber = count
      result(nil)
    }
    let timeZoneChannel = FlutterMethodChannel(
      name: "halaqaty/time_zone",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    timeZoneChannel.setMethodCallHandler { call, result in
      result(call.method == "get" ? TimeZone.current.identifier : FlutterMethodNotImplemented)
    }
    let microphoneChannel = FlutterMethodChannel(
      name: "halaqaty/microphone_permission",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    microphoneChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "request":
        // iOS asks once; every later answer comes from Settings.
        AVCaptureDevice.requestAccess(for: .audio) { granted in
          DispatchQueue.main.async {
            result(granted ? "granted" : "permanentlyDenied")
          }
        }
      case "openSettings":
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
          result(FlutterError(code: "settings_unavailable", message: nil, details: nil))
          return
        }
        UIApplication.shared.open(url) { opened in
          result(
            opened ? nil : FlutterError(code: "settings_unavailable", message: nil, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
