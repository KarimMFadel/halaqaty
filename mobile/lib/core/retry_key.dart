import 'dart:convert';

/// The idempotency key of one write. Sending the same content again keeps the
/// key until [answered], so a request whose answer was lost cannot make a second
/// item. Other content gets a new key.
class RetryKey {
  RetryKey(this._newKey);

  final String Function() _newKey;
  ({String content, String key})? _pending;

  String forContent(Object? content) {
    final encoded = jsonEncode(content);
    final pending = _pending;
    if (pending != null && pending.content == encoded) return pending.key;
    final key = _newKey();
    _pending = (content: encoded, key: key);
    return key;
  }

  /// Ends the action: the next write is a new one, even with equal content.
  void answered() => _pending = null;
}
