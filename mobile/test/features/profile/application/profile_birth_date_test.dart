import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/birth_date_field.dart';

void main() {
  group('date of birth on the wire (T150)', () {
    test('the profile reads the owner birth year', () {
      final profile = ProfileUser.fromJson(_profileJson(birthYear: 2001));

      expect(profile.birthYear, 2001);
    });

    test('a profile without a birth year reads null', () {
      expect(ProfileUser.fromJson(_profileJson()).birthYear, isNull);
    });

    test('the update request sends the full date of birth when set', () {
      const request = UpdateProfileRequest(birthDate: '2001-04-17');

      expect(request.toJson(), {'birth_date': '2001-04-17'});
    });

    test('the update request never sends a picture link (T156)', () {
      const request = UpdateProfileRequest(
          fullName: 'Ali Mahmoud', country: 'EG', birthDate: '2001-04-17');

      expect(request.toJson().containsKey('avatar_url'), isFalse);
      expect(request.toJson().containsKey('birth_year'), isFalse);
    });
  });

  group('ProfileController below the minimum age', () {
    test('a 422 ERR_BELOW_MINIMUM_AGE is flagged, not shown as an error',
        () async {
      final controller = _controller(_RefusingProfileApi());
      addTearDown(controller.dispose);

      final saved = await controller.updateProfile(
        request: const UpdateProfileRequest(
            fullName: 'Ali Mahmoud', country: 'EG', birthDate: '2020-01-01'),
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
          request: const UpdateProfileRequest(birthDate: '2020-01-01'));

      api.refuse = false;
      final saved = await controller.updateProfile(
          request: const UpdateProfileRequest(birthDate: '2001-04-17'));

      expect(saved, isTrue);
      expect(controller.state.isBelowMinimumAge, isFalse);
    });
  });

  group('date of birth input', () {
    TextEditingValue format(String text) => birthDateDigitsFormatter
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text));

    BirthDateInput input(String day, String month, String year) {
      final value = BirthDateInput();
      addTearDown(value.dispose);
      value.day.text = day;
      value.month.text = month;
      value.year.text = year;
      return value;
    }

    test('Arabic-Indic and Persian digits become Western digits', () {
      expect(format('٢٠٠١').text, '2001');
      expect(format('۱۹۹۸').text, '1998');
    });

    test('anything but digits is dropped', () {
      expect(format('20a0-1').text, '2001');
    });

    test('a real date reads as YYYY-MM-DD', () {
      final date = input('5', '4', '2001').date;
      expect(date, DateTime.utc(2001, 4, 5));
      expect(birthDateToIso(date!), '2001-04-05');
    });

    test('an impossible date reads as null', () {
      expect(input('30', '2', '2001').date, isNull);
      expect(input('29', '2', '2001').date, isNull);
      expect(input('1', '13', '2001').date, isNull);
      expect(input('1', '1', '201').date, isNull);
      expect(input('29', '2', '2000').date, DateTime.utc(2000, 2, 29));
    });

    test('a date from 1900 to today is valid', () {
      final now = DateTime.utc(2026, 12, 22, 10);
      expect(
          birthDateError(input('1', '1', '1900'),
              rtl: false, required: true, now: now),
          isNull);
      expect(
          birthDateError(input('22', '12', '2026'),
              rtl: false, required: true, now: now),
          isNull);
    });

    test('an empty date is refused only when required', () {
      final now = DateTime.utc(2026, 12, 22);
      expect(
          birthDateError(input('', '', ''),
              rtl: false, required: true, now: now),
          'Date of birth is required');
      expect(
          birthDateError(input('', '', ''),
              rtl: true, required: true, now: now),
          'تاريخ الميلاد مطلوب');
      expect(
          birthDateError(input('', '', ''),
              rtl: false, required: false, now: now),
          isNull);
    });

    test(
        'a partial, impossible, early or future date is refused in both languages',
        () {
      final now = DateTime.utc(2026, 12, 22);
      for (final parts in [
        ['', '4', '2001'],
        ['31', '4', '2001'],
        ['31', '12', '1899'],
        ['23', '12', '2026'],
      ]) {
        final value = input(parts[0], parts[1], parts[2]);
        expect(birthDateError(value, rtl: false, required: false, now: now),
            'Enter a real date from 1900 to today',
            reason: '$parts');
        expect(birthDateError(value, rtl: true, required: false, now: now),
            'اكتب تاريخًا صحيحًا من سنة 1900 حتى اليوم',
            reason: '$parts');
      }
    });

    test('13 is reached exactly on the 13th birthday, in UTC', () {
      final born = DateTime.utc(2013, 6, 1);
      expect(isBelowMinimumAge(born, now: DateTime.utc(2026, 5, 31, 23, 59)),
          isTrue);
      expect(isBelowMinimumAge(born, now: DateTime.utc(2026, 6, 1)), isFalse);
      expect(
          isBelowMinimumAge(DateTime.utc(2013, 6, 2),
              now: DateTime.utc(2026, 6, 1, 23)),
          isTrue);
    });

    test('a 29 February birthday is reached on 1 March', () {
      final born = DateTime.utc(2012, 2, 29);
      expect(
          isBelowMinimumAge(born, now: DateTime.utc(2025, 2, 28, 12)), isTrue);
      expect(isBelowMinimumAge(born, now: DateTime.utc(2025, 3, 1)), isFalse);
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
    return ProfileUser.fromJson(_profileJson(
        birthYear: int.tryParse(request.birthDate?.split('-').first ?? '')));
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
