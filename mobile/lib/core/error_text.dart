import 'package:dio/dio.dart';

/// What the person reads for a failed request, as (Arabic, English).
typedef _ErrorText = (String, String);

/// Error key for a request that never reached the server.
const offlineErrorKey = 'offline';

/// Error key, and the server's code, for a request that took too long. The
/// server may still have finished it.
const requestTimeoutErrorKey = 'ERR_REQUEST_TIMEOUT';

/// Error key for a signed-in action whose session is gone.
const sessionMissingErrorKey = 'session-missing';

/// Error key for any failure the app has no specific words for.
const unknownErrorKey = 'unknown';

const _wrongPassword = (
  'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
  'The email or password is incorrect.'
);
const _emailInUse = (
  'هذا البريد الإلكتروني مستخدم في حساب آخر.',
  'This email is already used by another account.'
);
const _tooMany = (
  'محاولات كثيرة. انتظر قليلاً ثم حاول مرة أخرى.',
  'Too many attempts. Wait a little, then try again.'
);
const _offline = (
  'تعذّر الاتصال. تحقق من الإنترنت ثم حاول مرة أخرى.',
  'Could not connect. Check your internet, then try again.'
);
const _signInAgain = (
  'انتهى تسجيل دخولك. سجّل الدخول مرة أخرى.',
  'You have been signed out. Please sign in again.'
);
const _unknown =
    ('حدث خطأ. حاول مرة أخرى.', 'Something went wrong. Please try again.');

const _errors = <String, _ErrorText>{
  offlineErrorKey: _offline,
  requestTimeoutErrorKey: (
    'استغرق الطلب وقتاً أطول من المعتاد. حاول مرة أخرى.',
    'This took longer than usual. Please try again.'
  ),
  sessionMissingErrorKey: _signInAgain,
  // Firebase Auth codes. A wrong password and an unknown email read the same,
  // so the form never tells which accounts exist.
  'invalid-credential': _wrongPassword,
  'wrong-password': _wrongPassword,
  'user-not-found': _wrongPassword,
  'INVALID_LOGIN_CREDENTIALS': _wrongPassword,
  'invalid-email': (
    'البريد الإلكتروني غير صحيح.',
    'The email address is not valid.'
  ),
  'email-already-in-use': _emailInUse,
  'weak-password': (
    'كلمة المرور ضعيفة. اختر كلمة مرور أقوى.',
    'The password is too weak. Choose a stronger one.'
  ),
  'user-disabled': ('هذا الحساب موقوف.', 'This account is disabled.'),
  'too-many-requests': _tooMany,
  'network-request-failed': _offline,
  // Server error codes, and the server messages that share ERR_CONFLICT.
  'ERR_RATE_LIMIT_EXCEEDED': _tooMany,
  'ERR_UNAUTHORIZED': _signInAgain,
  'ERR_SESSION_MISSING': _signInAgain,
  'ERR_SESSION_NOT_FOUND': _signInAgain,
  'ERR_SESSION_USER_MISMATCH': _signInAgain,
  'ERR_SESSION_EXPIRED': _signInAgain,
  'ERR_SESSION_REVOKED': _signInAgain,
  'ERR_PROFILE_INCOMPLETE': (
    'أكمل ملفك الشخصي وتاريخ ميلادك أولاً.',
    'Complete your profile and date of birth first.'
  ),
  'email is already registered to another account': _emailInUse,
  'user has reached the maximum of 10 circles': (
    'وصلت إلى الحد الأقصى، وهو 10 حلقات.',
    'You have reached the maximum of 10 circles.'
  ),
};

/// The key [errorText] knows for a failed request. The server's text is
/// English, so it is only ever used as a key, never shown.
String requestErrorKey(DioException error) {
  final response = error.response;
  if (response == null) {
    return error.type == DioExceptionType.receiveTimeout
        ? requestTimeoutErrorKey
        : offlineErrorKey;
  }
  final data = response.data;
  final body = data is Map ? data['error'] : null;
  if (body is! Map) return unknownErrorKey;
  final key = body['code'] == 'ERR_CONFLICT' ? body['message'] : body['code'];
  return key is String ? key : unknownErrorKey;
}

/// The words for an error [key] in the current language. An unknown key gets a
/// general sentence instead of raw technical text.
String errorText(String key, {required bool rtl}) {
  final (arabic, english) = _errors[key] ?? _unknown;
  return rtl ? arabic : english;
}

const _fields = <String, _ErrorText>{
  'full_name': (
    'اكتب الاسم الكامل، من حرفين إلى 150 حرفاً.',
    'Enter your full name, 2 to 150 characters.'
  ),
  'display_name': (
    'الاسم المعروض من حرفين إلى 100 حرف.',
    'The display name must be 2 to 100 characters.'
  ),
  'bio': (
    'النبذة 500 حرف على الأكثر.',
    'The bio can be at most 500 characters.'
  ),
  'country': ('اختر الدولة من القائمة.', 'Choose the country from the list.'),
  'phone': (
    'رقم الهاتف 50 خانة على الأكثر.',
    'The phone number can be at most 50 characters.'
  ),
  'birth_date': ('اختر تاريخ ميلاد صحيحاً.', 'Choose a valid date of birth.'),
  'timezone': (
    'اختر منطقة زمنية من القائمة.',
    'Choose a time zone from the list.'
  ),
  'name': (
    'اسم الحلقة من حرفين إلى 100 حرف.',
    'The circle name must be 2 to 100 characters.'
  ),
  'description': (
    'الوصف 500 حرف على الأكثر.',
    'The description can be at most 500 characters.'
  ),
  'rules': (
    'القواعد 1000 حرف على الأكثر.',
    'The rules can be at most 1000 characters.'
  ),
  'max_capacity': ('السعة بين 2 و30', 'Capacity must be 2–30'),
};

/// The words under a form field the server refused, or null when [refused]
/// does not hold [field].
String? fieldErrorText(Map<String, String> refused, String field,
    {required bool rtl}) {
  if (!refused.containsKey(field)) return null;
  final (arabic, english) =
      _fields[field] ?? ('هذه القيمة غير مقبولة.', 'This value is not valid.');
  return rtl ? arabic : english;
}
