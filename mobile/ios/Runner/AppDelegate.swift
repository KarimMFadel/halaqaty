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
    // F-011: hands a report's picture to the phone's own share list.
    let reportChannel = FlutterMethodChannel(
      name: "halaqaty/report_share",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    reportChannel.setMethodCallHandler { call, result in
      switch (call.method, call.arguments) {
      case ("share", let png as FlutterStandardTypedData):
        do {
          try SharedReports.share(png.data)
          result(nil)
        } catch {
          result(FlutterError(code: "share_failed", message: nil, details: nil))
        }
      case ("clear", let age as Int):
        SharedReports.clear(olderThanMs: age)
        result(nil)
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

/// F-011 FR-016: report pictures on their way to another app, in the app's own
/// temporary folder.
enum SharedReports {
  private struct NoScreen: Error {}

  private static var folder: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("shared_reports")
  }

  /// Each picture has a place of its own, so a later one never replaces a
  /// picture still being read. The name says nothing about anyone.
  static func share(_ png: Data) throws {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard
      var screen = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
    else { throw NoScreen() }
    while let above = screen.presentedViewController { screen = above }

    let place = folder.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    let file = place.appendingPathComponent("halaqaty-report.png")
    try png.write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)

    let list = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    // Saving to Photos needs a permission text that the app does not have; iOS
    // closes an app that tries without one.
    list.excludedActivityTypes = [.saveToCameraRoll]
    // An iPad shows the list as a bubble that needs a place to point at.
    list.popoverPresentationController?.sourceView = screen.view
    list.popoverPresentationController?.sourceRect = CGRect(
      x: screen.view.bounds.midX, y: screen.view.bounds.maxY - 80, width: 0, height: 0)
    screen.present(list, animated: true)
  }

  /// Deletes pictures of this age or more. A clock set back counts as old.
  static func clear(olderThanMs: Int) {
    let places =
      (try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for place in places {
      let values = try? place.resourceValues(forKeys: [.contentModificationDateKey])
      let age = Date().timeIntervalSince(values?.contentModificationDate ?? .distantPast) * 1000
      if age < 0 || age >= Double(olderThanMs) {
        try? FileManager.default.removeItem(at: place)
      }
    }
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
