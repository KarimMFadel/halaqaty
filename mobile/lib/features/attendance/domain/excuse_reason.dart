/// The rules for an excuse reason. The server applies the same ones, in
/// `backend/internal/attendance/excuse_service.go`.
library;

/// Counted in Unicode code points, like the server, so an emoji made of several
/// counts as several.
const maxExcuseReasonLength = 500;

/// The spaces the server removes. [String.trim] also removes U+FEFF, which the
/// server counts.
const _space = r'[\t-\r \u0085\u00A0\u1680\u2000-\u200A'
    r'\u2028\u2029\u202F\u205F\u3000]';
final _spaceAround = RegExp('^$_space+|$_space+\$');

/// A character that shows something by itself. The excluded letters and symbol
/// are blank on screen.
final _visibleCharacter = RegExp(
    r'(?![\u115F\u1160\u3164\uFFA0\u2800])[\p{L}\p{N}\p{P}\p{S}]',
    unicode: true);

String trimExcuseReason(String reason) => reason.replaceAll(_spaceAround, '');

int excuseReasonLength(String reason) => trimExcuseReason(reason).runes.length;

bool hasVisibleCharacter(String reason) => _visibleCharacter.hasMatch(reason);

bool isValidExcuseReason(String reason) =>
    hasVisibleCharacter(reason) &&
    excuseReasonLength(reason) <= maxExcuseReasonLength &&
    !reason.contains('\u0000');
