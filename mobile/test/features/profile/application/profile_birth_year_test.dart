import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/birth_year_field.dart';

void main() {
  group('birth year on the wire (T150)', () {
    test('the profile reads the owner birth year', () {
      final profile = ProfileUser.fromJson(_profileJson(birthYear: 2001));

      expect(profile.birthYear, 2001);
    });

    test('a profile without a birth year reads null', () {
      expect(ProfileUser.fromJson(_profileJson()).birthYear, isNull);
    });

    test('the update request sends the birth year when set', () {
      const request = UpdateProfileRequest(birthYear: 2001);

      expect(request.toJson(), {'birth_year': 2001});
    });

    test('the update request never sends a picture link (T156)', () {
      const request = UpdateProfileRequest(
          fullName: 'Ali Mahmoud', country: 'EG', birthYear: 2001);

      expect(request.toJson().containsKey('avatar_url'), isFalse);
    });
  });

  group('ProfileController below the minimum age', () {
    test('a 422 ERR_BELOW_MINIMUM_AGE is flagged, not shown as an error',
        () async {
      final controller = _controller(_RefusingProfileApi());
      addTearDown(controller.dispose);

      final saved = await controller.updateProfile(
        request: const UpdateProfileRequest(
            fullName: 'Ali Mahmoud', country: 'EG', birthYear: 2020),
      );

      expect(saved, isFalse);
      expect(controller.state.isBelowMinimumAge, isTrue);
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.fieldErrors, isEmpty);
    });

    test('the next save clears the flag', () async {
      final api = _RefusingProfileApi();
      final controller = _controller(api);
      addTearDown(controller.dispose);
      await controller.updateProfile(
          request: const UpdateProfileRequest(birthYear: 2020));

      api.refuse = false;
      final saved = await controller.updateProfile(
          request: const UpdateProfileRequest(birthYear: 2001));

      expect(saved, isTrue);
      expect(controller.state.isBelowMinimumAge, isFalse);
    });
  });

  group('birth year input', () {
    TextEditingValue format(String text) => birthYearDigitsFormatter
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text));

    test('Arabic-Indic and Persian digits become Western digits', () {
      expect(format('٢٠٠١').text, '2001');
      expect(format('۱۹۹۸').text, '1998');
    });

    test('anything but digits is dropped', () {
      expect(format('20a0-1').text, '2001');
    });

    test('a year from 1900 to the current year is valid', () {
      final thisYear = DateTime.now().year;
      expect(
          birthYearError('1900', rtl: false, now: DateTime(thisYear)), isNull);
      expect(birthYearError('$thisYear', rtl: false, now: DateTime(thisYear)),
          isNull);
    });

    test('an empty, short or out-of-range year is refused in both languages',
        () {
      final now = DateTime(2026, 12, 22);
      expect(birthYearError('', rtl: false, now: now),
          'Year of birth is required');
      expect(birthYearError('', rtl: true, now: now), 'سنة الميلاد مطلوبة');
      for (final year in ['199', '1899', '2027']) {
        expect(birthYearError(year, rtl: false, now: now),
            'Enter a year from 1900 to 2026',
            reason: year);
        expect(birthYearError(year, rtl: true, now: now),
            'اكتب سنة من 1900 إلى 2026',
            reason: year);
      }
    });
  });
}

ProfileController _controller(ProfileApiClient api) => ProfileController(
      apiClient: api,
      firebaseAuth: _FakeFirebaseAuth(_FakeFirebaseUser()),
      readAuthState: () => const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
      ),
      logout: () async {},
    );

Map<String, dynamic> _profileJson({int? birthYear}) => {
      'id': 'user-1',
      'firebase_uid': 'firebase-1',
      'full_name': 'Ali Mahmoud',
      'display_name': 'Ali',
      'country': 'EG',
      'preferred_language': 'ar',
      'created_at': '2026-01-01T00:00:00Z',
      'birth_year': birthYear,
    };

class _RefusingProfileApi implements ProfileApiClient {
  bool refuse = true;

  @override
  Future<ProfileUser> updateMe({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateProfileRequest request,
  }) async {
    if (refuse) {
      final options = RequestOptions(path: '/auth/me', method: 'PUT');
      throw DioException(
        requestOptions: options,
        response: Response<Map<String, dynamic>>(
          requestOptions: options,
          statusCode: 422,
          data: {
            'error': {
              'code': 'ERR_BELOW_MINIMUM_AGE',
              'message': 'Halaqaty is for people aged 13 and over for now',
            },
          },
        ),
      );
    }
    return ProfileUser.fromJson(_profileJson(birthYear: request.birthYear));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseUser implements firebase.User {
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseAuth implements firebase.FirebaseAuth {
  _FakeFirebaseAuth(this.currentUser);

  @override
  final firebase.User? currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
