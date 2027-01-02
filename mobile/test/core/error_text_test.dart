import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';

DioException _failure([Object? body]) {
  final options = RequestOptions(path: '/');
  return DioException(
    requestOptions: options,
    message: 'raw technical text',
    response: body == null
        ? null
        : Response(requestOptions: options, statusCode: 400, data: body),
  );
}

void main() {
  final arabic = RegExp(r'[\u0600-\u06FF]');

  test('a failed request reads in the current language', () {
    for (final (failure, ar, en) in [
      (
        _failure(),
        'تعذّر الاتصال. تحقق من الإنترنت ثم حاول مرة أخرى.',
        'Could not connect. Check your internet, then try again.'
      ),
      (
        DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.receiveTimeout),
        'استغرق الطلب وقتاً أطول من المعتاد. حاول مرة أخرى.',
        'This took longer than usual. Please try again.'
      ),
      (
        _failure({
          'error': {
            'code': 'ERR_CONFLICT',
            'message': 'user has reached the maximum of 10 circles'
          }
        }),
        'وصلت إلى الحد الأقصى، وهو 10 حلقات.',
        'You have reached the maximum of 10 circles.'
      ),
      (
        _failure({
          'error': {'code': 'ERR_PROFILE_INCOMPLETE', 'message': 'raw'}
        }),
        'أكمل ملفك الشخصي وتاريخ ميلادك أولاً.',
        'Complete your profile and date of birth first.'
      ),
    ]) {
      final key = requestErrorKey(failure);
      expect(errorText(key, rtl: true), ar);
      expect(errorText(key, rtl: false), en);
    }
  });

  test('text the app does not know is never shown raw', () {
    for (final body in <Object>[
      '<html>502</html>',
      {'error': 'text'},
      {
        'error': {'code': 'ERR_FUTURE', 'message': 'raw server text'}
      },
      {
        'error': {'code': 'ERR_CONFLICT'}
      },
    ]) {
      final key = requestErrorKey(_failure(body));
      expect(errorText(key, rtl: true), 'حدث خطأ. حاول مرة أخرى.');
      expect(errorText(key, rtl: false),
          'Something went wrong. Please try again.');
    }
  });

  test('a refused field never shows the server text', () {
    const refused = {'country': 'country must be a code', 'future': 'raw'};
    for (final field in refused.keys) {
      expect(fieldErrorText(refused, field, rtl: true), matches(arabic));
      final english = fieldErrorText(refused, field, rtl: false)!;
      expect(english, isNot(matches(arabic)));
      expect(english, isNot(refused[field]));
    }
    expect(fieldErrorText(refused, 'name', rtl: true), isNull);
  });

  test('every failure of the sign-in provider has its words', () {
    for (final kind in IdentityFailureKind.values) {
      expect(
          errorText(kind.name, rtl: false),
          switch (kind) {
            IdentityFailureKind.offline =>
              'Could not connect. Check your internet, then try again.',
            IdentityFailureKind.wrongCredentials =>
              'The email or password is incorrect.',
            IdentityFailureKind.invalidEmail =>
              'The email address is not valid.',
            IdentityFailureKind.weakPassword =>
              'The password is too weak. Choose a stronger one.',
            IdentityFailureKind.emailInUse =>
              'This email is already used by another account.',
            IdentityFailureKind.tooManyRequests =>
              'Too many attempts. Wait a little, then try again.',
            IdentityFailureKind.disabled => 'This account is disabled.',
            IdentityFailureKind.ended ||
            IdentityFailureKind.otherAccount ||
            IdentityFailureKind.unknown =>
              'Something went wrong. Please try again.',
          });
    }
  });
}
