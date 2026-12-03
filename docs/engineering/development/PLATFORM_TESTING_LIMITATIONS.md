# Platform Testing Limitations

## iOS device and delivery validation

The current local validation environment provides an Android emulator, but no
macOS/Xcode toolchain, iOS simulator, or iOS device. iOS compilation, native
notification configuration, APNs/FCM delivery, and iOS lifecycle behavior are
therefore not validated in this environment.

F-008's current device verification is Android-focused. The Flutter application
uses shared Dart code, but Android test results do not establish that iOS native
configuration or delivery works. Treat iOS validation as deferred until an iOS
release is planned and the required Apple toolchain, app configuration, and test
device are available. Before any iOS release, run the applicable iOS build,
notification lifecycle, and device-delivery checks and record their results.

This limitation does not block Android validation or an Android-only release.
