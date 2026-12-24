import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

/// Whether this person agreed, on this phone, to what the live microphone does
/// (FR-076, SP-013). A new phone, or another account, asks again.
class MicrophoneDisclosure {
  MicrophoneDisclosure(this._storage, this._userId);

  final FlutterSecureStorage _storage;
  final String? _userId;
  bool _agreed = false;

  String get _key => 'halaqaty_microphone_disclosure_$_userId';

  /// An answer that cannot be read counts as none, so the person is asked.
  Future<bool> isAgreed() async {
    if (_agreed || _userId == null) return _agreed;
    try {
      return _agreed = await _storage.read(key: _key) != null;
    } catch (error) {
      debugPrint('Microphone disclosure not read: ${error.runtimeType}');
      return false;
    }
  }

  /// The answer holds for now even if the phone cannot keep it.
  Future<void> agree() async {
    _agreed = true;
    if (_userId == null) return;
    try {
      await _storage.write(key: _key, value: '1');
    } catch (error) {
      debugPrint('Microphone disclosure not kept: ${error.runtimeType}');
    }
  }

  /// After the phone's request was refused, so that the explanation comes
  /// right before the phone asks again.
  Future<void> forget() async {
    _agreed = false;
    if (_userId == null) return;
    try {
      await _storage.delete(key: _key);
    } catch (error) {
      debugPrint('Microphone disclosure not forgotten: ${error.runtimeType}');
    }
  }
}

final microphoneDisclosureProvider = Provider<MicrophoneDisclosure>((ref) =>
    MicrophoneDisclosure(ref.watch(flutterSecureStorageProvider),
        ref.watch(authControllerProvider.select((auth) => auth.user?.id))));
