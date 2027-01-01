import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/features/circles/application/edit_circle_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';

/// Lets a teacher change a circle's details (G-15), using `PUT /circles/{id}`.
class EditCircleScreen extends ConsumerStatefulWidget {
  const EditCircleScreen({super.key, required this.circle});

  final CircleResponse circle;

  @override
  ConsumerState<EditCircleScreen> createState() => _EditCircleScreenState();
}

class _EditCircleScreenState extends ConsumerState<EditCircleScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.circle.name);
  late final _description =
      TextEditingController(text: widget.circle.description ?? '');
  late final _rules = TextEditingController(text: widget.circle.rules ?? '');
  late final _capacity = TextEditingController(
    text:
        '${widget.circle.maxCapacity.clamp(circleMinCapacity, circleMaxCapacity)}',
  );
  late bool _isPrivate = widget.circle.isPrivate;
  late String _gender = widget.circle.genderRestriction;
  late String _language = widget.circle.language;
  late String _joinPolicy = widget.circle.joinPolicy;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _rules.dispose();
    _capacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(editCircleControllerProvider);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final fields = state.fieldErrors;
    return Scaffold(
      appBar: AppBar(
        title:
            Text(rtl ? CircleDetailLabels.editAr : CircleDetailLabels.editEn),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('editCircleNameField'),
                  controller: _name,
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: rtl ? 'اسم الحلقة' : 'Circle name',
                    errorText: fieldErrorText(fields, 'name', rtl: rtl),
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 2
                      ? (rtl
                          ? 'اسم الحلقة حرفان على الأقل'
                          : 'Use at least 2 characters')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('editCircleDescriptionField'),
                  controller: _description,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: rtl ? 'الوصف' : 'Description',
                    errorText: fieldErrorText(fields, 'description', rtl: rtl),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('editCircleRulesField'),
                  controller: _rules,
                  maxLength: 1000,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: rtl
                        ? CircleDetailLabels.rulesAr
                        : CircleDetailLabels.rulesEn,
                    errorText: fieldErrorText(fields, 'rules', rtl: rtl),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('editCircleCapacityField'),
                  controller: _capacity,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText:
                        rtl ? 'السعة القصوى (2–30)' : 'Maximum capacity (2–30)',
                    errorText: fieldErrorText(fields, 'max_capacity', rtl: rtl),
                  ),
                  validator: (value) => _capacityError(value, rtl),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('editCircleGenderField'),
                  initialValue: _gender,
                  decoration: InputDecoration(
                    labelText: rtl
                        ? CircleDetailLabels.audienceAr
                        : CircleDetailLabels.audienceEn,
                    errorText:
                        fieldErrorText(fields, 'gender_restriction', rtl: rtl),
                  ),
                  items: [
                    for (final value in {
                      'unspecified',
                      'male',
                      'female',
                      'mixed',
                      _gender,
                    })
                      DropdownMenuItem(
                        value: value,
                        child: Text(circleAudienceLabel(value, rtl)),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _gender = value ?? _gender),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('editCircleLanguageField'),
                  initialValue: _language,
                  decoration: InputDecoration(
                    labelText: rtl
                        ? CircleDetailLabels.languageAr
                        : CircleDetailLabels.languageEn,
                    errorText: fieldErrorText(fields, 'language', rtl: rtl),
                  ),
                  items: [
                    for (final value in {'ar', 'en', _language})
                      DropdownMenuItem(
                        value: value,
                        child: Text(circleLanguageLabel(value, rtl)),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _language = value ?? _language),
                ),
                SwitchListTile(
                  key: const Key('editCirclePrivateField'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(rtl ? 'حلقة خاصة' : 'Private circle'),
                  subtitle: Text(rtl
                      ? 'لا تظهر في البحث عن الحلقات'
                      : 'Not listed when people look for circles'),
                  value: _isPrivate,
                  onChanged: (value) => setState(() => _isPrivate = value),
                ),
                SwitchListTile(
                  key: const Key('editCircleJoinApprovalField'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(joinApprovalTitle(rtl)),
                  subtitle: Text(joinApprovalHint(rtl)),
                  value: _joinPolicy == joinPolicyApproval,
                  onChanged: (value) => setState(() => _joinPolicy =
                      value ? joinPolicyApproval : joinPolicyOpen),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('editCircleSaveButton'),
                  onPressed: state.isSaving ? null : _save,
                  child: state.isSaving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(rtl ? 'حفظ التغييرات' : 'Save changes'),
                ),
                if (state.failed && fields.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      circleMutationErrorLabel(rtl),
                      key: const Key('editCircleError'),
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _capacityError(String? value, bool rtl) {
    final capacity = int.tryParse(value?.trim() ?? '');
    if (capacity != null &&
        capacity >= circleMinCapacity &&
        capacity <= circleMaxCapacity) {
      return null;
    }
    return rtl ? 'السعة بين 2 و30' : 'Capacity must be 2–30';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    String? optional(TextEditingController controller) {
      final text = controller.text.trim();
      return text.isEmpty ? null : text;
    }

    final saved = await ref.read(editCircleControllerProvider.notifier).save(
          widget.circle.id,
          UpdateCircleRequest(
            name: _name.text.trim(),
            description: optional(_description),
            rules: optional(_rules),
            maxCapacity: int.parse(_capacity.text.trim()),
            isPrivate: _isPrivate,
            genderRestriction: _gender,
            language: _language,
            joinPolicy: _joinPolicy,
          ),
        );
    if (saved && mounted) Navigator.of(context).pop();
  }
}
