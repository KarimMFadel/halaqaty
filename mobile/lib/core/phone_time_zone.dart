import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _channel = MethodChannel('halaqaty/time_zone');

/// The IANA name of the phone's own time zone, or null when it is unknown.
final phoneTimeZoneProvider = FutureProvider<String?>((ref) async {
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return null;
  }
  try {
    return await _channel.invokeMethod<String>('get');
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
});
