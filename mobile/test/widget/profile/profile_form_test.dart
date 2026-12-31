import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/person_initial.dart';
import 'package:halaqaty_mobile/core/phone_time_zone.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/data_sources_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';
import '../../helpers/birth_date.dart';
import '../../helpers/floating_menu.dart';
import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';
import '../../helpers/stub_auth_notifier.dart';

class _StubProfileNotifier extends StateNotifier<ProfileState>
    implements ProfileController {
  _StubProfileNotifier({
    this.serverFieldErrors = const {},
    this.loadErrorMessage,
    this.hangLoad = false,
    this.saveErrorMessage,
    this.belowMinimumAge = false,
    this.birthYear = 2001,
    this.country = 'EG',
    String preferredLanguage = 'ar',
    String timezone = 'UTC',
  })  : _preferredLanguage = preferredLanguage,
        _timezone = timezone,
        super(const ProfileState());

  /// When true, [updateProfile] is refused as under 13 (T150).
  final bool belowMinimumAge;

  /// The stored birth year; null for a profile that never completed.
  final int? birthYear;

  /// The stored country code.
  final String? country;

  final Map<String, String> serverFieldErrors;

  /// When set, [loadProfile] finishes with this general error and no profile.
  final String? loadErrorMessage;

  /// When true, [loadProfile] holds the loading state forever.
  final bool hangLoad;

  /// When set, [updateProfile] fails with this general (non-field) error.
  final String? saveErrorMessage;

  final String _preferredLanguage;
  final String _timezone;

  bool updateCalled = false;
  int loadCalls = 0;
  UpdateProfileRequest? lastRequest;

  @override
  Future<void> loadProfile() async {
    loadCalls++;
    if (hangLoad) {
      state = state.copyWith(isLoading: true);
      return Completer<void>().future;
    }
    final loadError = loadErrorMessage;
    if (loadError != null) {
      state = state.copyWith(isLoading: false, errorMessage: loadError);
      return;
    }
    state = ProfileState(
      profile: _profile(_preferredLanguage, _timezone),
    );
  }

  @override
  Future<bool> updateProfile({required UpdateProfileRequest request}) async {
    updateCalled = true;
    lastRequest = request;
    if (serverFieldErrors.isNotEmpty) {
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'validation failed',
        fieldErrors: serverFieldErrors,
      );
      return false;
    }
    if (belowMinimumAge) {
      state = state.copyWith(isSaving: false, isBelowMinimumAge: true);
      return false;
    }
    final saveError = saveErrorMessage;
    if (saveError != null) {
      state = state.copyWith(isSaving: false, errorMessage: saveError);
      return false;
    }
    state = state.copyWith(
      profile: ProfileUser(
        id: 'user-1',
        firebaseUid: 'firebase-1',
        fullName: request.fullName,
        displayName: request.displayName ?? 'Ali',
        bio: request.bio,
        country: request.country,
        preferredLanguage: request.preferredLanguage ?? 'ar',
        timezone: request.timezone ?? 'UTC',
        birthYear: int.tryParse(request.birthDate?.split('-').first ?? '') ??
            birthYear,
        phone: request.phone,
        createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
      ),
    );
    return true;
  }

  ProfileUser _profile(String preferredLanguage, String timezone) =>
      ProfileUser(
        id: 'user-1',
        firebaseUid: 'firebase-1',
        fullName: 'Ali Mahmoud',
        displayName: 'Ali',
        bio: 'Bio',
        country: country,
        preferredLanguage: preferredLanguage,
        timezone: timezone,
        birthYear: birthYear,
        phone: null,
        createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
      );
}

/// Records logout so the account action can be asserted without Firebase.
class _RecordingAuthNotifier extends StubAuthNotifier {
  _RecordingAuthNotifier()
      : super(
          initialState: const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        );

  bool logoutCalled = false;

  @override
  Future<void> logout() async {
    logoutCalled = true;
  }
}

Widget _buildScreen(_StubProfileNotifier stub,
    {StubAuthNotifier? auth, TransitionBuilder? builder, String? phoneZone}) {
  return ProviderScope(
    overrides: [
      phoneTimeZoneProvider.overrideWith((_) async => phoneZone),
      profileControllerProvider.overrideWith((_) => stub),
      // ProfileScreen embeds LogoutButton, which reads the auth controller;
      // stub it so no Firebase initialization is required.
      authControllerProvider.overrideWith(
        (_) =>
            auth ??
            StubAuthNotifier(
                initialState: const AuthState(
              status: AuthStatus.authenticated,
              sessionId: 'session-1',
            )),
      ),
    ],
    child: HalaqatyTestApp(builder: builder, home: const ProfileScreen()),
  );
}

/// Mirrors `MyApp`: the root direction follows [appLocaleControllerProvider],
/// so a loaded/saved profile language drives RTL/LTR (FR-029).
Widget _buildLocalizedScreen(
  _StubProfileNotifier stub, {
  Locale platformLocale = const Locale('ar'),
  StubAuthNotifier? auth,
}) {
  return ProviderScope(
    overrides: [
      platformLocaleProvider.overrideWithValue(platformLocale),
      profileControllerProvider.overrideWith((_) => stub),
      authControllerProvider.overrideWith(
        (_) =>
            auth ??
            StubAuthNotifier(
                initialState: const AuthState(
              status: AuthStatus.authenticated,
              sessionId: 'session-1',
            )),
      ),
    ],
    child: Consumer(
      builder: (context, ref, _) {
        final locale = ref.watch(appLocaleControllerProvider);
        return MaterialApp(
          builder: (context, child) => Directionality(
            textDirection: locale.languageCode == 'ar'
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: child!,
          ),
          home: const ProfileScreen(),
        );
      },
    ),
  );
}

Widget _buildDirectedScreen(
  _StubProfileNotifier stub,
  TextDirection direction, {
  VoidCallback? onSaved,
}) =>
    ProviderScope(
      overrides: [
        profileControllerProvider.overrideWith((_) => stub),
        authControllerProvider.overrideWith((_) => StubAuthNotifier(
                initialState: const AuthState(
              status: AuthStatus.authenticated,
              sessionId: 'session-1',
            ))),
      ],
      child: HalaqatyTestApp(
        builder: (context, child) =>
            Directionality(textDirection: direction, child: child!),
        home: ProfileScreen(onSaved: onSaved),
      ),
    );

TextField _field(WidgetTester tester, Key key) => tester.widget<TextField>(
      find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
    );

void main() {
  testWidgets('a language this version does not know is kept and named so',
      (tester) async {
    final stub = _StubProfileNotifier(preferredLanguage: 'xx');
    await tester.pumpWidget(_buildScreen(stub));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Unknown'), findsWidgets);
    expect(find.textContaining('null'), findsNothing);
  });

  for (final direction in TextDirection.values) {
    testWidgets('data sources fit 200% text (${direction.name})',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Directionality(
              textDirection: direction, child: const DataSourcesScreen()),
        ),
      ));

      expect(tester.takeException(), isNull);
    });
  }

  group('ProfileScreen form behavior', () {
    testWidgets('shows a profile summary before editable fields',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      expect(find.byKey(const Key('profileIdentitySummary')), findsOneWidget);
      final summaryName = find.descendant(
        of: find.byKey(const Key('profileIdentitySummary')),
        matching: find.text('Ali Mahmoud'),
      );
      expect(summaryName, findsOneWidget);
      expect(
        tester.getTopLeft(summaryName).dy,
        lessThan(tester
            .getTopLeft(find.byKey(const Key('profileFullNameField')))
            .dy),
      );
    });

    testWidgets('optional profile fields explain that they are optional',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      for (final key in [
        const Key('profileBioField'),
        const Key('profilePhoneField'),
      ]) {
        final decorator = tester.widget<InputDecorator>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(InputDecorator),
          ),
        );
        expect(decorator.decoration.hintText, 'Optional');
      }
    });

    testWidgets('full_name and country are required', (tester) async {
      final stub = _StubProfileNotifier(country: null);
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await tester.enterText(find.byKey(const Key('profileFullNameField')), '');
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pump();

      expect(find.text('Full name is required'), findsOneWidget);
      expect(find.text('Country is required'), findsOneWidget);
      expect(stub.updateCalled, isFalse);
    });

    testWidgets('a refused save shows the first field to complete',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();
      final fullName = find.byKey(const Key('profileFullNameField'));
      await tester.ensureVisible(fullName);
      await tester.enterText(fullName, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();
      expect(fullName.hitTestable(), findsNothing);

      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();

      expect(fullName.hitTestable(), findsOneWidget);
      expect(find.text('Full name is required').hitTestable(), findsOneWidget);
    });

    testWidgets('maps server error.fields into field-level messages',
        (tester) async {
      final stub = _StubProfileNotifier(
        serverFieldErrors: const {
          'full_name': 'full_name is required for first profile completion',
          'country': 'country must be a 2-letter ISO country code',
        },
      );

      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await tester.enterText(
          find.byKey(const Key('profileFullNameField')), 'Ali Mahmoud');
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pump();

      expect(stub.updateCalled, isTrue);
      expect(
        find.text('Enter your full name, 2 to 150 characters.'),
        findsOneWidget,
      );
      expect(
        find.text('Choose the country from the list.'),
        findsOneWidget,
      );
    });

    testWidgets('shows save success feedback after a successful update',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profileSaveSuccess')), findsOneWidget);
      expect(find.text('Profile updated'), findsOneWidget);
    });
  });

  group('ProfileScreen timezone (F-006)', () {
    testWidgets('the timezone field is seeded from the stored profile timezone',
        (tester) async {
      await tester.pumpWidget(
        _buildScreen(_StubProfileNotifier(timezone: 'Africa/Cairo')),
      );
      await tester.pump();

      expect(menuValue(tester, 'Time zone'), startsWith('Cairo · UTC+'));
    });

    testWidgets(
        'a profile loaded without a stored timezone shows the UTC '
        'fallback (old payload compatibility)', (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      expect(menuValue(tester, 'Time zone'), 'Universal time');
    });

    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();
    }

    testWidgets('a person without a zone sees the phone zone and saves it',
        (tester) async {
      final stub = _StubProfileNotifier();
      await tester.pumpWidget(_buildScreen(stub, phoneZone: 'Africa/Cairo'));
      await tester.pumpAndSettle();

      expect(menuValue(tester, 'Time zone'), startsWith('Cairo · UTC+'));
      await save(tester);
      expect(stub.lastRequest?.timezone, 'Africa/Cairo');
    });

    testWidgets('a zone chosen here wins over the phone zone', (tester) async {
      final stub = _StubProfileNotifier();
      await tester.pumpWidget(_buildScreen(stub, phoneZone: 'Africa/Cairo'));
      await tester.pumpAndSettle();

      await searchInMenu(tester, 'Time zone', 'berlin', 'Berlin');
      await save(tester);
      expect(stub.lastRequest?.timezone, 'Europe/Berlin');
    });

    for (final (name, stored, phone) in [
      ('a saved zone', 'Asia/Riyadh', 'Africa/Cairo'),
      ('no zone on a silent phone', 'UTC', null),
    ]) {
      testWidgets('$name is not sent again by other edits', (tester) async {
        final stub = _StubProfileNotifier(timezone: stored);
        await tester.pumpWidget(_buildScreen(stub, phoneZone: phone));
        await tester.pumpAndSettle();

        await save(tester);
        expect(stub.updateCalled, isTrue);
        expect(stub.lastRequest?.timezone, isNull);
      });
    }

    testWidgets('an edited timezone is saved with the profile request',
        (tester) async {
      final stub = _StubProfileNotifier();
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await searchInMenu(tester, 'Time zone', 'berlin', 'Berlin');
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();

      expect(stub.updateCalled, isTrue);
      expect(stub.lastRequest?.timezone, 'Europe/Berlin');
    });

    testWidgets('a server-side timezone rejection maps to the field',
        (tester) async {
      final stub = _StubProfileNotifier(
        serverFieldErrors: const {'timezone': 'unknown IANA timezone'},
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pump();

      expect(find.text('Choose a time zone from the list.'), findsOneWidget);
    });
  });

  group('changing the language alone', () {
    testWidgets('saves only the language and keeps unsaved edits',
        (tester) async {
      final stub = _StubProfileNotifier(country: null);
      await tester.pumpWidget(_buildLocalizedScreen(stub));
      await tester.pump();
      await tester.enterText(
          find.byKey(const Key('profileFullNameField')), 'Ali Hassan');
      await tester.pumpAndSettle();

      await chooseInMenu(tester, 'اللغة المفضلة', 'English');

      expect(stub.lastRequest?.toJson(), {'preferred_language': 'en'});
      expect(Directionality.of(tester.element(find.byType(ProfileScreen))),
          TextDirection.ltr);
      expect(find.text('Language changed to English.'), findsOneWidget);
      expect(menuValue(tester, 'Preferred Language'), 'English');
      expect(_field(tester, const Key('profileFullNameField')).controller?.text,
          'Ali Hassan');
      expect(find.text('Country is required'), findsNothing);
    });

    testWidgets('a failure returns to the old language and says so once',
        (tester) async {
      final stub = _StubProfileNotifier(saveErrorMessage: 'offline');
      await tester.pumpWidget(_buildLocalizedScreen(stub));
      await tester.pump();

      await chooseInMenu(tester, 'اللغة المفضلة', 'English');

      expect(menuValue(tester, 'اللغة المفضلة'), 'العربية');
      expect(find.text('تعذر تغيير اللغة. حاول مرة أخرى.'), findsOneWidget);
      expect(find.text('offline'), findsNothing);
      expect(Directionality.of(tester.element(find.byType(ProfileScreen))),
          TextDirection.rtl);
    });
  });

  group('country', () {
    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();
    }

    testWidgets('is chosen by name and sent as its code', (tester) async {
      final stub = _StubProfileNotifier();
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();
      expect(menuValue(tester, 'Country'), 'Egypt');

      await searchInMenu(tester, 'Country', 'فلسطين', 'Palestine');
      await save(tester);

      expect(stub.lastRequest?.country, 'PS');
    });

    testWidgets('an unknown saved code is sent back unchanged', (tester) async {
      final stub = _StubProfileNotifier(country: 'XK');
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await save(tester);

      expect(stub.lastRequest?.country, 'XK');
    });
  });

  group('date of birth (T150)', () {
    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();
    }

    testWidgets('a saved account sees its year and may leave the date empty',
        (tester) async {
      final stub = _StubProfileNotifier(birthYear: 1998);
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(find.textContaining('1998'), findsOneWidget);
      await save(tester);

      expect(stub.updateCalled, isTrue);
      expect(stub.lastRequest?.birthDate, isNull);
      expect(stub.lastRequest?.toJson().containsKey('avatar_url'), isFalse);
    });

    testWidgets('a profile that never completed must give a real date',
        (tester) async {
      final stub = _StubProfileNotifier(birthYear: null);
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await save(tester);

      expect(find.text('Date of birth is required'), findsOneWidget);
      expect(stub.updateCalled, isFalse);

      await chooseBirthMonth(tester, 2);
      await save(tester);

      expect(find.text('Choose the day, month and year'), findsOneWidget);
      expect(stub.updateCalled, isFalse);
    });

    testWidgets('a date chosen in Arabic is saved as YYYY-MM-DD',
        (tester) async {
      final stub = _StubProfileNotifier(birthYear: null);
      await tester.pumpWidget(_buildLocalizedScreen(stub));
      await tester.pump();

      await chooseBirthDate(tester, 5, 4, 2005);

      expect(find.text('تاريخ الميلاد'), findsOneWidget);
      expect(menuValue(tester, 'الشهر'), 'أبريل');
      await save(tester);
      expect(stub.lastRequest?.birthDate, '2005-04-05');
    });

    testWidgets('a server field error shows under the date', (tester) async {
      const message =
          'birth_date must be a past date in YYYY-MM-DD form from 1900 on';
      final stub = _StubProfileNotifier(
        serverFieldErrors: const {'birth_date': message},
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await save(tester);

      expect(find.text('Choose a valid date of birth.'), findsOneWidget);
    });

    for (final (direction, message) in [
      (TextDirection.ltr, 'Halaqaty is for people aged 13 and over for now'),
      (TextDirection.rtl, 'حلقاتي حاليًا لمن عمره 13 سنة فأكثر'),
    ]) {
      testWidgets(
          'under 13 shows the gentle message before any request '
          '(${direction.name})', (tester) async {
        var saved = false;
        final stub = _StubProfileNotifier(birthYear: null);
        await tester.pumpWidget(
            _buildDirectedScreen(stub, direction, onSaved: () => saved = true));
        await tester.pump();

        // One day short of the 13th birthday, in UTC.
        final now = DateTime.now().toUtc();
        final born = DateTime.utc(now.year - 13, now.month, now.day + 1);
        await chooseBirthDate(tester, born.day, born.month, born.year);
        await save(tester);

        expect(stub.updateCalled, isFalse);
        final notice = find.byKey(const Key('profileMinimumAgeNotice'));
        expect(notice, findsOneWidget);
        expect(find.descendant(of: notice, matching: find.text(message)),
            findsOneWidget);
        expect(
          find.ancestor(
            of: find.text(message),
            matching: find.byWidgetPredicate((widget) =>
                widget is Semantics && widget.properties.liveRegion == true),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('profileSaveSuccess')), findsNothing);
        expect(saved, isFalse);
      });

      testWidgets(
          'a server refusal under 13 shows the same message '
          '(${direction.name})', (tester) async {
        var saved = false;
        final stub = _StubProfileNotifier(belowMinimumAge: true);
        await tester.pumpWidget(
            _buildDirectedScreen(stub, direction, onSaved: () => saved = true));
        await tester.pump();

        await chooseBirthDate(tester, 1, 1, 2000);
        await save(tester);

        expect(stub.lastRequest?.birthDate, '2000-01-01');
        final notice = find.byKey(const Key('profileMinimumAgeNotice'));
        expect(find.descendant(of: notice, matching: find.text(message)),
            findsOneWidget);
        expect(saved, isFalse);
      });
    }
  });

  group('first letter instead of a picture (T157)', () {
    testWidgets('the summary shows the first letter of the display name',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      final initial = find.descendant(
        of: find.byKey(const Key('profileIdentitySummary')),
        matching: find.byType(PersonInitial),
      );
      expect(initial, findsOneWidget);
      expect(find.descendant(of: initial, matching: find.text('A')),
          findsOneWidget);
    });
  });

  group('ProfileScreen — US5 structure and states', () {
    testWidgets(
        'groups existing fields under profile, preferences, and '
        'account sections', (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      expect(find.text('Profile details'), findsOneWidget);
      expect(find.text('Preferences'), findsOneWidget);
      expect(find.text('Account & support'), findsOneWidget);
    });

    testWidgets('preserves every existing field key', (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      for (final key in [
        const Key('profileFullNameField'),
        const Key('profileDisplayNameField'),
        const Key('profileBioField'),
        const Key('profileCountryField'),
        const Key('profileLanguageDropdown'),
        const Key('profileBirthDateField'),
        const Key('profileBirthDayField'),
        const Key('profileBirthMonthField'),
        const Key('profileBirthYearField'),
        const Key('profilePhoneField'),
        const Key('profileSaveButton'),
        const Key('logoutButton'),
      ]) {
        expect(find.byKey(key), findsOneWidget, reason: 'missing $key');
      }
    });

    testWidgets('shows branded loading while the profile loads',
        (tester) async {
      await tester
          .pumpWidget(_buildScreen(_StubProfileNotifier(hangLoad: true)));
      await tester.pump();

      expect(find.byType(HalaqatyLoading), findsOneWidget);
    });

    testWidgets('load failure explains the error and offers retry',
        (tester) async {
      final stub = _StubProfileNotifier(
        loadErrorMessage: 'offline',
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      expect(
        find.text('Could not connect. Check your internet, then try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(
        find.ancestor(
          of: find
              .text('Could not connect. Check your internet, then try again.'),
          matching: find.byWidgetPredicate((widget) =>
              widget is Semantics && widget.properties.liveRegion == true),
        ),
        findsOneWidget,
      );
      expect(stub.loadCalls, 1);

      await tester.tap(find.text('Retry'));
      await tester.pump();

      expect(stub.loadCalls, 2);
    });

    testWidgets('Arabic load error is a live region with retry',
        (tester) async {
      const message = 'حدث خطأ. حاول مرة أخرى.';
      await tester.pumpWidget(_buildLocalizedScreen(
        _StubProfileNotifier(loadErrorMessage: 'internal server error'),
      ));
      await tester.pump();
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text(message),
          matching: find.byWidgetPredicate((widget) =>
              widget is Semantics && widget.properties.liveRegion == true),
        ),
        findsOneWidget,
      );
    });

    testWidgets('English preferred language renders the form LTR',
        (tester) async {
      // English profile wins over the Arabic platform fallback (FR-029).
      await tester.pumpWidget(_buildLocalizedScreen(
        _StubProfileNotifier(preferredLanguage: 'en'),
      ));
      await tester.pump();

      expect(
        Directionality.of(tester.element(find.byType(ProfileScreen))),
        TextDirection.ltr,
      );
      expect(find.text('Full Name'), findsOneWidget);
    });

    testWidgets('Arabic preferred language renders the form RTL',
        (tester) async {
      await tester.pumpWidget(_buildLocalizedScreen(
        _StubProfileNotifier(preferredLanguage: 'ar'),
      ));
      await tester.pump();

      expect(
        Directionality.of(tester.element(find.byType(ProfileScreen))),
        TextDirection.rtl,
      );
      expect(find.text('الاسم الكامل'), findsOneWidget);
    });

    testWidgets(
        'save success remains visible in context, not only in a '
        'transient snackbar', (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profileSaveSuccess')), findsOneWidget);

      // Well past any snackbar duration (incl. exit animation), the
      // confirmation must remain in context (FR-008).
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profileSaveSuccess')), findsOneWidget);
    });

    testWidgets('save failure keeps edits and explains the error in context',
        (tester) async {
      final stub = _StubProfileNotifier(
        saveErrorMessage: 'offline',
      );
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      await tester.enterText(
          find.byKey(const Key('profileFullNameField')), 'Ali Hassan');
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pump();

      expect(stub.updateCalled, isTrue);
      expect(
        find.text('Could not connect. Check your internet, then try again.'),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find
              .text('Could not connect. Check your internet, then try again.'),
          matching: find.byWidgetPredicate((widget) =>
              widget is Semantics && widget.properties.liveRegion == true),
        ),
        findsOneWidget,
      );
      expect(
        _field(tester, const Key('profileFullNameField')).controller?.text,
        'Ali Hassan',
      );
    });

    testWidgets(
        'save is the single dominant filled action and save/logout '
        'meet 48dp', (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        tester.widget(find.byKey(const Key('profileSaveButton'))),
        isA<FilledButton>(),
      );
      expect(
        tester.getSize(find.byKey(const Key('profileSaveButton'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.byKey(const Key('logoutButton'))).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('keyboard flow follows the profile field order',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      expect(
        _field(tester, const Key('profileFullNameField')).textInputAction,
        TextInputAction.next,
      );
      expect(
        _field(tester, const Key('profileDisplayNameField')).textInputAction,
        TextInputAction.next,
      );
      expect(
        _field(tester, const Key('profilePhoneField')).textInputAction,
        TextInputAction.done,
      );
    });

    testWidgets('save button exposes its label to screen readers',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      final semantics =
          tester.getSemantics(find.byKey(const Key('profileSaveButton')));
      expect(semantics.label, 'Save');
    });

    testWidgets(
        'logout stays in the account section below the save action '
        'and completes on tap', (tester) async {
      final auth = _RecordingAuthNotifier();
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier(), auth: auth));
      await tester.pump();

      final saveY =
          tester.getCenter(find.byKey(const Key('profileSaveButton'))).dy;
      final accountHeaderY =
          tester.getCenter(find.text('Account & support')).dy;
      final logoutY =
          tester.getCenter(find.byKey(const Key('logoutButton'))).dy;
      expect(accountHeaderY, greaterThan(saveY));
      expect(logoutY, greaterThan(accountHeaderY));

      await tester.ensureVisible(find.byKey(const Key('logoutButton')));
      await tester.tap(find.byKey(const Key('logoutButton')));
      await tester.pump();

      expect(auth.logoutCalled, isTrue);
    });

    testWidgets(
        'planned settings actions show only the shared '
        'under-implementation notice', (tester) async {
      final stub = _StubProfileNotifier();
      await tester.pumpWidget(_buildScreen(stub));
      await tester.pump();

      for (final label in [
        'Appearance',
        'Help & support',
      ]) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pump();

        expect(
          find.byKey(const Key('halaqatyUnderImplementationSnackBar')),
          findsOneWidget,
          reason: '$label must surface the shared notice',
        );
        expect(
          find.text(
            'This feature is under implementation and is not available yet.',
          ),
          findsOneWidget,
        );
        // No navigation, no controller call, no state mutation (FR-032).
        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(stub.updateCalled, isFalse);

        // Let the notice expire before the next action.
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
      }
    });

    testWidgets('the shared notice uses the exact Arabic copy in RTL',
        (tester) async {
      await tester.pumpWidget(
        _buildLocalizedScreen(_StubProfileNotifier()),
      );
      await tester.pump();

      await tester.ensureVisible(find.text('المظهر'));
      await tester.tap(find.text('المظهر'));
      await tester.pump();

      expect(
        find.byKey(const Key('halaqatyUnderImplementationSnackBar')),
        findsOneWidget,
      );
      expect(
        find.text('هذه الميزة قيد التنفيذ وغير متاحة حالياً.'),
        findsOneWidget,
      );
    });

    testWidgets('avatar upload stays omitted and closing is a neutral entry',
        (tester) async {
      await tester.pumpWidget(_buildScreen(_StubProfileNotifier()));
      await tester.pump();

      expect(find.text('Change photo'), findsNothing);
      expect(find.byKey(const Key('profileAvatarUrlField')), findsNothing);
      expect(find.text('تغيير الصورة'), findsNothing);
      final label = find.descendant(
          of: find.byKey(const Key('deleteAccountTile')),
          matching: find.text('Deactivate or delete account'));
      expect(label, findsOneWidget);
      expect(tester.widget<Text>(label).style?.color, isNull);
    });

    for (final direction in TextDirection.values) {
      testWidgets('entries and form fit 320dp at 200% text (${direction.name})',
          (tester) async {
        await useSmallPhone(tester);
        await tester.pumpWidget(_buildScreen(_StubProfileNotifier(),
            builder: largeText(direction)));
        await tester.pump();

        for (final entry in [
          'profileProgressEntry',
          'profileFormerCirclesEntry',
        ]) {
          await expectReachable(tester, find.byKey(Key(entry)));
        }
        await tapReachable(tester, find.byKey(const Key('profileSaveButton')));
        expect(find.byKey(const Key('profileSaveSuccess')), findsOneWidget);
      });
    }
  });
}
