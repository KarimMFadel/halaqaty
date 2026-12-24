import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/circles/application/create_circle_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';

class CreateCircleScreen extends ConsumerStatefulWidget {
  const CreateCircleScreen({super.key, this.onCreated});

  final ValueChanged<CircleResponse>? onCreated;

  @override
  ConsumerState<CreateCircleScreen> createState() => _CreateCircleScreenState();
}

class _CreateCircleScreenState extends ConsumerState<CreateCircleScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _rules = TextEditingController();
  final _capacity = TextEditingController(text: '$circleMaxCapacity');
  final _userSearch = TextEditingController();
  List<CircleUser> _results = const [];
  CircleUser? _backupSupervisor;
  bool _isPrivate = false;
  bool _needsApproval = false;
  String _gender = 'unspecified';
  String _language = 'ar';

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _rules.dispose();
    _capacity.dispose();
    _userSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(createCircleControllerProvider);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      appBar: AppBar(title: Text(rtl ? 'إنشاء حلقة' : 'Create circle')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('createCircleNameField'),
                  controller: _name,
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: rtl ? 'اسم الحلقة' : 'Circle name',
                    errorText:
                        fieldErrorText(state.fieldErrors, 'name', rtl: rtl),
                  ),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? (rtl ? 'اسم الحلقة مطلوب' : 'Circle name is required')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('createCircleUserSearchField'),
                  controller: _userSearch,
                  decoration: InputDecoration(
                    labelText: rtl ? 'ابحث عن مستخدم' : 'Search users',
                    hintText: rtl
                        ? 'اكتب حرفين على الأقل'
                        : 'Type at least 2 characters',
                  ),
                  onChanged: _searchUsers,
                ),
                for (final user in _results)
                  ListTile(
                    title:
                        Text(localizedPersonName(user.displayName, rtl: rtl)),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        Semantics(
                          container: true,
                          button: true,
                          label: rtl
                              ? 'اختيار ${localizedPersonName(user.displayName, rtl: rtl)} مشرفاً'
                              : 'Select ${localizedPersonName(user.displayName, rtl: rtl)} as supervisor',
                          onTap: () => _setSupervisor(user),
                          child: ExcludeSemantics(
                            child: TextButton(
                              onPressed: () => _setSupervisor(user),
                              child: Text(rtl ? 'مشرف' : 'Supervisor'),
                            ),
                          ),
                        )
                      ],
                    ),
                  ),
                if (_backupSupervisor != null)
                  Wrap(
                    spacing: 8,
                    children: [
                      InputChip(
                        label: Text(
                          '${rtl ? 'مشرف' : 'Supervisor'}: ${localizedPersonName(_backupSupervisor!.displayName, rtl: rtl)}',
                        ),
                        onDeleted: () =>
                            setState(() => _backupSupervisor = null),
                      )
                    ],
                  ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _description,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: rtl ? 'الوصف' : 'Description',
                    errorText: fieldErrorText(state.fieldErrors, 'description',
                        rtl: rtl),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _rules,
                  maxLength: 1000,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: rtl ? 'القواعد' : 'Rules',
                    errorText:
                        fieldErrorText(state.fieldErrors, 'rules', rtl: rtl),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('createCircleCapacityField'),
                  controller: _capacity,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: rtl ? 'السعة' : 'Capacity',
                    errorText: fieldErrorText(state.fieldErrors, 'max_capacity',
                        rtl: rtl),
                  ),
                  validator: (value) {
                    final capacity = int.tryParse(value ?? '');
                    return capacity == null ||
                            capacity < circleMinCapacity ||
                            capacity > circleMaxCapacity
                        ? (rtl ? 'السعة بين 2 و30' : 'Capacity must be 2–30')
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('createCircleGenderField'),
                  initialValue: _gender,
                  decoration: InputDecoration(
                    labelText: rtl ? 'الفئة' : 'Student audience',
                    errorText: fieldErrorText(
                        state.fieldErrors, 'gender_restriction',
                        rtl: rtl),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'unspecified',
                      child: Text(rtl ? 'غير محدد' : 'Unspecified'),
                    ),
                    DropdownMenuItem(
                      value: 'male',
                      child: Text(rtl ? 'ذكور' : 'Male'),
                    ),
                    DropdownMenuItem(
                      value: 'female',
                      child: Text(rtl ? 'إناث' : 'Female'),
                    ),
                    DropdownMenuItem(
                      value: 'mixed',
                      child: Text(rtl ? 'مختلط' : 'Mixed'),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _gender = value ?? 'unspecified'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _language,
                  decoration: InputDecoration(
                    labelText: rtl ? 'لغة الحلقة' : 'Circle language',
                    errorText:
                        fieldErrorText(state.fieldErrors, 'language', rtl: rtl),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'ar', child: Text('العربية')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                  ],
                  onChanged: (value) =>
                      setState(() => _language = value ?? 'ar'),
                ),
                SwitchListTile(
                  key: const Key('createCirclePrivateField'),
                  title: Text(rtl ? 'حلقة خاصة' : 'Private circle'),
                  value: _isPrivate,
                  onChanged: (value) => setState(() => _isPrivate = value),
                ),
                SwitchListTile(
                  key: const Key('createCircleJoinApprovalField'),
                  title: Text(joinApprovalTitle(rtl)),
                  subtitle: Text(joinApprovalHint(rtl)),
                  value: _needsApproval,
                  onChanged: (value) => setState(() => _needsApproval = value),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('createCircleSubmitButton'),
                  onPressed: state.isSaving ? null : _submit,
                  child: state.isSaving
                      ? const CircularProgressIndicator()
                      : Text(rtl ? 'إنشاء الحلقة' : 'Create circle'),
                ),
                if (state.errorMessage != null && state.fieldErrors.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(errorText(state.errorMessage!, rtl: rtl),
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ),
                if (state.circle?.inviteLink case final link?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(rtl ? 'تم إنشاء الحلقة' : 'Circle created'),
                        SelectableText(link),
                        TextButton(
                          onPressed: () => _copyInviteLink(link),
                          child: Text(
                              rtl ? 'نسخ رابط الدعوة' : 'Copy invite link'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final created = await ref
        .read(createCircleControllerProvider.notifier)
        .create(
          CreateCircleRequest(
            name: _name.text.trim(),
            description: _description.text.trim().isEmpty
                ? null
                : _description.text.trim(),
            rules: _rules.text.trim().isEmpty ? null : _rules.text.trim(),
            maxCapacity: int.parse(_capacity.text),
            isPrivate: _isPrivate,
            genderRestriction: _gender,
            language: _language,
            backupSupervisorUserId: _backupSupervisor?.id,
            joinPolicy: _needsApproval ? joinPolicyApproval : joinPolicyOpen,
          ),
        );
    if (mounted && created) {
      widget.onCreated?.call(
        ref.read(createCircleControllerProvider).circle!,
      );
    }
  }

  Future<void> _searchUsers(String query) async {
    if (query.trim().length < 2) {
      setState(() => _results = const []);
      return;
    }
    final results = await ref
        .read(createCircleControllerProvider.notifier)
        .searchUsers(query);
    if (mounted && _userSearch.text == query) {
      setState(() => _results = results);
    }
  }

  void _setSupervisor(CircleUser user) {
    setState(() => _backupSupervisor = user);
  }

  Future<void> _copyInviteLink(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(rtl ? 'تم نسخ رابط الدعوة' : 'Invite link copied')),
      );
    }
  }
}
