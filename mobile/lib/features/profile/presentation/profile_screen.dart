import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/person_initial.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_hub_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/auth_screens.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_tiles.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/birth_date_field.dart';
import 'package:halaqaty_mobile/features/profile/presentation/country_field.dart';
import 'package:halaqaty_mobile/features/profile/presentation/data_sources_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/former_circles_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_routes.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/time_zone_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

/// Each language is named in itself, so its speakers can always find it.
const _languages = {'ar': 'العربية', 'en': 'English'};

enum _LanguageSave { idle, saving, saved, failed }

/// Where a signed-in person without a date of birth is held until the profile
/// is complete (OQ-069, ADR-040).
const profileCompletionPath = '/complete-profile';

/// Profile screen: the existing F-001 profile form grouped into profile
/// details, preferences, and account sections.
///
/// Approved future-intended settings (appearance, privacy, support) stay
/// visible but invoke only the shared under-implementation
/// notice (FR-032/FR-033). The first save completes sign-up and needs the
/// date of birth, checked to the day; only its year is kept (OQ-069). There
/// is no picture, only the first letter of the name (T157).
///
/// With [isCompletion] the same form is the first step after sign-up: no way
/// back and no links into the app, only the form, closing the account and
/// signing out. The router opens home once the date of birth is saved.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, this.onSaved, this.isCompletion = false});

  final VoidCallback? onSaved;

  /// The person has not completed the profile yet (ADR-040).
  final bool isCompletion;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _displayNameController = TextEditingController();
  final _bioController = TextEditingController();
  final _phoneController = TextEditingController();

  /// The two-letter code; the person sees only the country's name.
  String? _country;
  BirthDateParts _birthDate = const BirthDateParts();

  /// The zone chosen on this screen, or null while it is untouched.
  String? _timezone;
  String _selectedLanguage = 'ar';
  _LanguageSave _languageSave = _LanguageSave.idle;
  bool _didSeedFromProfile = false;
  bool _saveSucceeded = false;

  /// The chosen date is under 13, found here before any request.
  bool _isBelowMinimumAgeHere = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(
        () => ref.read(profileControllerProvider.notifier).loadProfile());
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _displayNameController.dispose();
    _bioController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(profileControllerProvider);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final profile = state.profile;
    final savedZone = profile?.timezone ?? unchosenTimeZone;
    // A person who never chose a zone gets the phone's, shown before saving.
    final phoneZone = savedZone == unchosenTimeZone
        ? ref.watch(phoneCityTimeZoneProvider)
        : null;

    // A loaded profile replaces the locale with its preferred language
    // (FR-029).
    ref.listen(
      profileControllerProvider.select((s) => s.profile?.preferredLanguage),
      (previous, next) {
        if (next != null && next != previous) {
          ref
              .read(appLocaleControllerProvider.notifier)
              .applyProfileLanguage(next);
        }
      },
    );

    if (state.profile != null && !_didSeedFromProfile) {
      _seedFromProfile(state.profile!);
    }

    final isCompletion = widget.isCompletion;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !isCompletion,
        title: Text(isCompletion
            ? (isRtl ? 'أكمل ملفك الشخصي' : 'Complete your profile')
            : (isRtl ? 'الملف الشخصي' : 'Profile')),
      ),
      body: SafeArea(
        child: state.isLoading && state.profile == null
            ? const HalaqatyLoading(words: (
                ar: 'جارٍ تحميل ملفك الشخصي...',
                en: 'Loading your profile...'
              ))
            : state.profile == null && state.errorMessage != null
                ? _LoadError(
                    message: errorText(state.errorMessage!, rtl: isRtl),
                    onRetry: () => ref
                        .read(profileControllerProvider.notifier)
                        .loadProfile(),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isCompletion) ...[
                            Text(
                              isRtl
                                  ? 'قبل أن تبدأ، اكتب اسمك واختر بلدك وتاريخ ميلادك. حلقاتي حاليًا لمن عمره 13 سنة فأكثر، ونحفظ سنة الميلاد فقط.'
                                  : 'Before you start, add your name, country and date of birth. Halaqaty is for people aged 13 and over for now, and only the year is kept.',
                              key: const Key('profileCompletionIntro'),
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                            const SizedBox(height: 20),
                          ],
                          if (profile != null && !isCompletion) ...[
                            Card(
                              key: const Key('profileIdentitySummary'),
                              margin: EdgeInsets.zero,
                              child: ListTile(
                                leading: PersonInitial(profile.displayName),
                                title: Text(
                                  profile.fullName?.trim().isNotEmpty == true
                                      ? profile.fullName!.trim()
                                      : profile.displayName,
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                                subtitle: Text(
                                  '${profile.displayName} · ${_languages[profile.preferredLanguage] ?? unknownValueLabel(isRtl)}',
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Card(
                              margin: EdgeInsets.zero,
                              child: ListTile(
                                key: const Key('profileProgressEntry'),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                leading: Icon(
                                  Icons.insights,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                title: Text(isRtl ? 'تقدمي' : 'My progress'),
                                // Material mirrors this icon once for RTL.
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => context.push(profileProgressPath),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Card(
                              margin: EdgeInsets.zero,
                              child: ListTile(
                                key: const Key('profileFormerCirclesEntry'),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                leading: Icon(
                                  Icons.history,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                title: Text(isRtl
                                    ? 'الحلقات السابقة'
                                    : 'Former circles'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const FormerCirclesScreen(),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                          ],
                          SectionHeader(
                            title: isRtl
                                ? 'تفاصيل الملف الشخصي'
                                : 'Profile details',
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            key: const Key('profileFullNameField'),
                            controller: _fullNameController,
                            textInputAction: TextInputAction.next,
                            textDirection:
                                isRtl ? TextDirection.rtl : TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: isRtl ? 'الاسم الكامل' : 'Full Name',
                              errorText: fieldErrorText(
                                  state.fieldErrors, 'full_name',
                                  rtl: isRtl),
                            ),
                            validator: (value) {
                              final v = value?.trim() ?? '';
                              if (v.isEmpty) {
                                return isRtl
                                    ? 'الاسم الكامل مطلوب'
                                    : 'Full name is required';
                              }
                              if (v.length < 2) {
                                return isRtl
                                    ? 'الاسم الكامل يجب أن يكون حرفين على الأقل'
                                    : 'Full name must be at least 2 characters';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const Key('profileDisplayNameField'),
                            controller: _displayNameController,
                            textInputAction: TextInputAction.next,
                            textDirection:
                                isRtl ? TextDirection.rtl : TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText:
                                  isRtl ? 'الاسم المعروض' : 'Display Name',
                              errorText: fieldErrorText(
                                  state.fieldErrors, 'display_name',
                                  rtl: isRtl),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const Key('profileBioField'),
                            controller: _bioController,
                            maxLines: 3,
                            textDirection:
                                isRtl ? TextDirection.rtl : TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: isRtl ? 'نبذة' : 'Bio',
                              hintText: isRtl ? 'اختياري' : 'Optional',
                              errorText: fieldErrorText(
                                  state.fieldErrors, 'bio',
                                  rtl: isRtl),
                            ),
                          ),
                          const SizedBox(height: 16),
                          CountryField(
                            key: const Key('profileCountryField'),
                            code: _country,
                            onChanged: (code) =>
                                setState(() => _country = code),
                            errorText: fieldErrorText(
                                state.fieldErrors, 'country',
                                rtl: isRtl),
                          ),
                          const SizedBox(height: 16),
                          BirthDateField(
                            key: const Key('profileBirthDateField'),
                            parts: _birthDate,
                            onChanged: (parts) =>
                                setState(() => _birthDate = parts),
                            savedYear: profile?.birthYear,
                            errorText: fieldErrorText(
                                state.fieldErrors, 'birth_date',
                                rtl: isRtl),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const Key('profilePhoneField'),
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.done,
                            decoration: InputDecoration(
                              labelText: isRtl ? 'الهاتف' : 'Phone',
                              hintText: isRtl ? 'اختياري' : 'Optional',
                              errorText: fieldErrorText(
                                  state.fieldErrors, 'phone',
                                  rtl: isRtl),
                            ),
                          ),
                          const SizedBox(height: 32),
                          SectionHeader(
                            title: isRtl ? 'التفضيلات' : 'Preferences',
                          ),
                          FloatingMenuField(
                            key: const Key('profileLanguageDropdown'),
                            label:
                                isRtl ? 'اللغة المفضلة' : 'Preferred Language',
                            value: _languages[_selectedLanguage] ??
                                unknownValueLabel(isRtl),
                            itemCount: _languages.length,
                            selectedIndex:
                                _languages.containsKey(_selectedLanguage)
                                    ? _languages.keys
                                        .toList()
                                        .indexOf(_selectedLanguage)
                                    : null,
                            choiceAt: (index) => (
                              title: _languages.values.elementAt(index),
                              detail: null
                            ),
                            onSelected: (index) =>
                                _saveLanguage(_languages.keys.elementAt(index)),
                            isEnabled: !state.isSaving,
                          ),
                          if (_languageNotice(isRtl) case final notice?)
                            Semantics(
                              liveRegion: true,
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 4, 12, 0),
                                child: Text(
                                  notice,
                                  key: const Key('profileLanguageNotice'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                          color: _languageSave ==
                                                  _LanguageSave.failed
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .error
                                              : null),
                                ),
                              ),
                            ),
                          const SizedBox(height: 16),
                          // F-006: the stored IANA timezone drives calendar
                          // display; the server re-validates the name.
                          TimeZoneField(
                            key: const Key('profileTimezoneField'),
                            value: _timezone ?? phoneZone ?? savedZone,
                            onChanged: (zone) =>
                                setState(() => _timezone = zone),
                            errorText: fieldErrorText(
                                state.fieldErrors, 'timezone',
                                rtl: isRtl),
                          ),
                          const SizedBox(height: 8),
                          _NoticeTile(
                            icon: Icons.palette_outlined,
                            label: isRtl ? 'المظهر' : 'Appearance',
                          ),
                          if (!isCompletion)
                            ListTile(
                              key: const Key('profileNotificationsEntry'),
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.notifications_outlined),
                              title:
                                  Text(isRtl ? 'الإشعارات' : 'Notifications'),
                              trailing:
                                  const Icon(Icons.arrow_forward_ios, size: 16),
                              onTap: () =>
                                  context.push('/notification-settings'),
                            ),
                          const SizedBox(height: 24),
                          FilledButton(
                            key: const Key('profileSaveButton'),
                            onPressed: state.isSaving
                                ? null
                                : () => _submit(phoneZone),
                            child: state.isSaving
                                ? SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onPrimary,
                                    ),
                                  )
                                : Text(isCompletion
                                    ? (isRtl ? 'متابعة' : 'Continue')
                                    : (isRtl ? 'حفظ' : 'Save')),
                          ),
                          if (state.isBelowMinimumAge ||
                              _isBelowMinimumAgeHere) ...[
                            const SizedBox(height: 12),
                            _MinimumAgeNotice(
                              message: isRtl
                                  ? 'حلقاتي حاليًا لمن عمره 13 سنة فأكثر'
                                  : 'Halaqaty is for people aged 13 and over for now',
                            ),
                          ],
                          if (_saveSucceeded) ...[
                            const SizedBox(height: 12),
                            _SaveSuccessBanner(
                                message: isRtl
                                    ? 'تم تحديث الملف الشخصي'
                                    : 'Profile updated'),
                          ],
                          if (_languageSave != _LanguageSave.failed &&
                              state.errorMessage != null &&
                              state.fieldErrors.isEmpty) ...[
                            const SizedBox(height: 12),
                            _InlineError(
                                message:
                                    errorText(state.errorMessage!, rtl: isRtl)),
                          ],
                          const SizedBox(height: 32),
                          SectionHeader(
                            title:
                                isRtl ? 'الحساب والدعم' : 'Account & support',
                          ),
                          if (!isCompletion)
                            ModerationTiles(isStaff: profile?.isStaff ?? false),
                          ListTile(
                            key: const Key('profileLegalEntry'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.lock_outline),
                            title: Text(isRtl
                                ? 'الشروط والخصوصية'
                                : 'Terms and privacy'),
                            trailing:
                                const Icon(Icons.arrow_forward_ios, size: 16),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const LegalHubScreen(),
                              ),
                            ),
                          ),
                          _NoticeTile(
                            icon: Icons.help_outline,
                            label: isRtl ? 'المساعدة والدعم' : 'Help & support',
                          ),
                          ListTile(
                            key: const Key('profileDataSourcesEntry'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title:
                                Text(isRtl ? 'مصادر البيانات' : 'Data sources'),
                            trailing:
                                const Icon(Icons.arrow_forward_ios, size: 16),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const DataSourcesScreen(),
                              ),
                            ),
                          ),
                          ListTile(
                            key: const Key('deleteAccountTile'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.manage_accounts_outlined),
                            title: Text(isRtl
                                ? 'إيقاف الحساب أو حذفه'
                                : 'Deactivate or delete account'),
                            trailing:
                                const Icon(Icons.arrow_forward_ios, size: 16),
                            onTap: () => context.push(accountClosurePath),
                          ),
                          const SizedBox(height: 24),
                          const LogoutButton(),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }

  void _seedFromProfile(ProfileUser profile) {
    _fullNameController.text = profile.fullName ?? '';
    _displayNameController.text = profile.displayName;
    _bioController.text = profile.bio ?? '';
    final country = profile.country?.trim().toUpperCase() ?? '';
    _country = country.isEmpty ? null : country;
    _phoneController.text = profile.phone ?? '';
    _selectedLanguage = profile.preferredLanguage;
    _didSeedFromProfile = true;
  }

  String? _languageNotice(bool isRtl) => switch (_languageSave) {
        _LanguageSave.idle => null,
        _LanguageSave.saving => isRtl ? 'جارٍ الحفظ...' : 'Saving...',
        _LanguageSave.saved => isRtl
            ? 'تم تغيير اللغة إلى العربية.'
            : 'Language changed to English.',
        _LanguageSave.failed => isRtl
            ? 'تعذر تغيير اللغة. حاول مرة أخرى.'
            : 'Could not change the language. Try again.',
      };

  /// Saves only the language, so it needs no other field. The app switches
  /// when the saved profile comes back; unsaved edits stay in the form.
  Future<void> _saveLanguage(String language) async {
    final previous = _selectedLanguage;
    if (language == previous) return;
    setState(() {
      _selectedLanguage = language;
      _languageSave = _LanguageSave.saving;
      _saveSucceeded = false;
    });
    final isSaved = await ref
        .read(profileControllerProvider.notifier)
        .updateProfile(
            request: UpdateProfileRequest(preferredLanguage: language));
    if (!mounted) return;
    setState(() {
      if (!isSaved) _selectedLanguage = previous;
      _languageSave = isSaved ? _LanguageSave.saved : _LanguageSave.failed;
    });
  }

  /// An untouched zone is sent only as [phoneZone], for a person without one.
  Future<void> _submit(String? phoneZone) async {
    setState(() {
      _saveSucceeded = false;
      _languageSave = _LanguageSave.idle;
      _isBelowMinimumAgeHere = false;
    });
    final invalidFields = _formKey.currentState!.validateGranularly();
    if (invalidFields.isNotEmpty) {
      // Save sits below the fields, so the message may be off screen.
      await Scrollable.ensureVisible(
        invalidFields.first.context,
        alignment: 0.1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
      );
      return;
    }
    // The same day rule as the server, so the gentle message shows before
    // any request; the server still decides (OQ-069).
    final birthDate = _birthDate.date;
    if (birthDate != null && isBelowMinimumAge(birthDate)) {
      setState(() => _isBelowMinimumAgeHere = true);
      return;
    }

    final success =
        await ref.read(profileControllerProvider.notifier).updateProfile(
              request: UpdateProfileRequest(
                fullName: _fullNameController.text.trim(),
                displayName: _displayNameController.text.trim(),
                bio: _bioController.text.trim(),
                country: _country,
                preferredLanguage: _selectedLanguage,
                timezone: _timezone ?? phoneZone,
                phone: _phoneController.text.trim(),
                birthDate: birthDate == null ? null : birthDateToIso(birthDate),
              ),
            );

    if (!mounted || !success) {
      return;
    }
    // Consequential success stays visible in context (FR-008) — retained
    // until the next save attempt, not a transient snackbar.
    setState(() => _saveSucceeded = true);
    widget.onSaved?.call();
  }
}

/// Branded load-error state: explains the failure and retries in place.
class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 48, color: scheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(isRtl ? 'إعادة المحاولة' : 'Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Retained in-context save confirmation (key `profileSaveSuccess`).
class _SaveSuccessBanner extends StatelessWidget {
  const _SaveSuccessBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    // secondaryContainer/onSecondaryContainer: ≥4.5:1 in both themes (the
    // Wave 2 token amendment); primaryContainer/onPrimaryContainer measures
    // only ~3.2:1.
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      label: message,
      child: Container(
        key: const Key('profileSaveSuccess'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The gentle refusal under 13 (OQ-069): neutral colors, not an error, and
/// announced once. The save stays refused, so sign-up does not complete.
class _MinimumAgeNotice extends StatelessWidget {
  const _MinimumAgeNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('profileMinimumAgeNotice'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// In-context general save/load error (icon + copy, not color alone).
class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: scheme.error),
            ),
          ),
        ],
      ),
    );
  }
}

/// An approved future-intended action that has no behavior yet: tapping it
/// shows only the shared under-implementation notice (FR-032/FR-033).
class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
      onTap: () => showHalaqatyUnderImplementationNotice(context),
    );
  }
}
