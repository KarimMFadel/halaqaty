import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _channel = MethodChannel('halaqaty/app_store');

/// The page of this app in the store. Empty until the app is in one.
final storeUrlProvider =
    Provider<String>((ref) => const String.fromEnvironment('STORE_URL'));

/// Opens [url] in the store app or the browser. Returns whether it opened.
Future<bool> openAppStore(String url) async {
  try {
    await _channel.invokeMethod<void>('open', url);
    return true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    // Only the Android app has this channel so far.
    return false;
  }
}
