import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let audioInterruptions = AudioInterruptionStream()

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
    // F-020 FR-017: a call or another app taking the audio. iPhone reports it
    // to every app, so there is no focus to ask for ("halaqaty/audio_focus"
    // is left unregistered on purpose).
    FlutterEventChannel(
      name: "halaqaty/audio_interruptions",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setStreamHandler(audioInterruptions)
  }
}

/// Sends one event each time an audio interruption begins.
final class AudioInterruptionStream: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(interrupted(_:)),
      name: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance()
    )
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    NotificationCenter.default.removeObserver(
      self, name: AVAudioSession.interruptionNotification, object: nil)
    sink = nil
    return nil
  }

  @objc private func interrupted(_ notification: Notification) {
    guard
      let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      AVAudioSession.InterruptionType(rawValue: raw) == .began
    else { return }
    DispatchQueue.main.async { [weak self] in self?.sink?("interrupted") }
  }
}
