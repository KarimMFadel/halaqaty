import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_screen.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_management_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_management_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_members_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_name_text.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_retirement_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_progress_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/schedule_editor_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/one_off_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/circle_sessions_section.dart';

class CircleDetailScreen extends ConsumerWidget {
  const CircleDetailScreen({
    super.key,
    required this.circleId,
    this.currentUserId,
  });

  final String circleId;
  final String? currentUserId;

  String _privacyLabel(bool isPrivate, bool rtl) => isPrivate
      ? (rtl ? CircleDetailLabels.privateAr : CircleDetailLabels.privateEn)
      : (rtl ? CircleDetailLabels.publicAr : CircleDetailLabels.publicEn);

  CircleRole? _currentRole(List<CircleMember> members, String? userId) {
    for (final member in members) {
      if (member.userId == userId) return member.role;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final circleAsync = ref.watch(circleDetailProvider(circleId));
    final userId = currentUserId ?? ref.watch(authControllerProvider).user?.id;
    final members = userId == null
        ? const <CircleMember>[]
        : ref.watch(circleMembersProvider(circleId)).valueOrNull ??
            const <CircleMember>[];
    final currentRole = _currentRole(members, userId);
    final isStaff = currentRole == CircleRole.teacher ||
        currentRole == CircleRole.supervisor;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return Scaffold(
      appBar: AppBar(
        title:
            Text(rtl ? CircleDetailLabels.titleAr : CircleDetailLabels.titleEn),
      ),
      body: circleAsync.when(
        data: (circle) {
          final scheme = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              if (circle.isArchived)
                Container(
                  key: const Key('circleArchivedBanner'),
                  padding: const EdgeInsets.all(12),
                  color: scheme.secondaryContainer,
                  child: Row(
                    children: [
                      Icon(
                        Icons.archive,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          rtl
                              ? CircleDetailLabels.archivedAr
                              : CircleDetailLabels.archivedEn,
                          style: TextStyle(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Card(
                key: const Key('circleIdentityHeader'),
                margin: EdgeInsets.zero,
                color: scheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: (scheme.brightness == Brightness.dark
                            ? scheme.primaryContainer
                            : scheme.secondaryContainer),
                        foregroundColor: (scheme.brightness == Brightness.dark
                            ? scheme.primary
                            : scheme.onSecondaryContainer),
                        child: Icon(Icons.auto_stories,
                            color: (scheme.brightness == Brightness.dark
                                ? scheme.primary
                                : scheme.onSecondaryContainer)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: CircleNameText(
                          name: circle.name,
                          maxLines: 2,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (circle.description != null) ...[
                const SizedBox(height: 8),
                Text(circle.description!),
              ],
              // FR-030: keep current and available sessions prominent before
              // secondary circle metadata and management actions.
              CircleSessionsSection(
                key: const Key('circleSessionsSection'),
                circleId: circle.id,
                isManager: isStaff,
                isArchived: circle.isArchived,
                canCorrectAttendance: isStaff && !circle.isArchived,
              ),
              const SizedBox(height: 16),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.group),
                      title: Text(rtl
                          ? CircleDetailLabels.capacityAr
                          : CircleDetailLabels.capacityEn),
                      subtitle: Text('${circle.maxCapacity}'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.lock_outline),
                      title: Text(rtl
                          ? CircleDetailLabels.visibilityAr
                          : CircleDetailLabels.visibilityEn),
                      subtitle: Text(_privacyLabel(circle.isPrivate, rtl)),
                    ),
                    ListTile(
                      leading: const Icon(Icons.wc),
                      title: Text(rtl
                          ? CircleDetailLabels.audienceAr
                          : CircleDetailLabels.audienceEn),
                      subtitle: Text(
                        circleAudienceLabel(circle.genderRestriction, rtl),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.language),
                      title: Text(rtl
                          ? CircleDetailLabels.languageAr
                          : CircleDetailLabels.languageEn),
                      subtitle: Text(circleLanguageLabel(circle.language, rtl)),
                    ),
                    if (circle.rules != null && circle.rules!.isNotEmpty)
                      ListTile(
                        leading: const Icon(Icons.rule),
                        title: Text(rtl
                            ? CircleDetailLabels.rulesAr
                            : CircleDetailLabels.rulesEn),
                        subtitle: Text(circle.rules!),
                      ),
                  ],
                ),
              ),
              const Divider(height: 32),
              ListTile(
                leading: const Icon(Icons.people),
                title: Text(rtl
                    ? CircleDetailLabels.membersAr
                    : CircleDetailLabels.membersEn),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CircleMembersScreen(
                        circleId: circle.id,
                        currentUserId: userId,
                      ),
                    ),
                  );
                },
              ),
              if (!circle.isArchived && userId != null && currentRole != null)
                ListTile(
                  key: const Key('openCircleInvitations'),
                  leading: const Icon(Icons.person_add_alt_1),
                  title: Text(rtl ? 'دعوة عضو' : 'Invite a member'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CircleInvitationManagementScreen(
                        circleId: circle.id,
                        canInviteTeacher: currentRole == CircleRole.teacher ||
                            currentRole == CircleRole.supervisor,
                        canRevokeInvitations:
                            currentRole == CircleRole.teacher ||
                                currentRole == CircleRole.supervisor,
                      ),
                    ),
                  ),
                ),
              // Archived circles keep their retained-read chat entry (US8 /
              // FR-032): the chat opens read-only, mutations are denied
              // server-side.
              ListTile(
                key: const Key('openCircleChat'),
                leading: const Icon(Icons.chat_bubble_outline),
                title: Text(rtl
                    ? CircleDetailLabels.chatAr
                    : CircleDetailLabels.chatEn),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => GroupChatScreen(
                      circleId: circle.id,
                      circleName: circle.name,
                      readOnly: circle.isArchived,
                    ),
                  ),
                ),
              ),
              if (isStaff) ...[
                ListTile(
                  key: const Key('openCircleProgress'),
                  leading: const Icon(Icons.insights),
                  title: Text(rtl
                      ? CircleDetailLabels.progressAr
                      : CircleDetailLabels.progressEn),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CircleProgressScreen(
                        circleId: circle.id,
                        circleName: circle.name,
                      ),
                    ),
                  ),
                ),
                ListTile(
                  key: const Key('openCircleExcuses'),
                  leading: const Icon(Icons.event_busy_outlined),
                  title: Text(rtl
                      ? CircleDetailLabels.excusesAr
                      : CircleDetailLabels.excusesEn),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CircleExcusesScreen(
                        circleId: circle.id,
                        circleName: circle.name,
                        isArchived: circle.isArchived,
                      ),
                    ),
                  ),
                ),
              ],
              // F-006 US1: the circle schedule manager. Every member can
              // read; teachers and supervisors get the mutation affordances,
              // and archived circles open read-only.
              ListTile(
                key: const Key('openCircleSchedule'),
                leading: const Icon(Icons.calendar_month_outlined),
                title: Text(rtl
                    ? CircleDetailLabels.scheduleAr
                    : CircleDetailLabels.scheduleEn),
                // Material mirrors this direction-aware icon once for RTL.
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  // The viewer's stored timezone seeds the schedule form's
                  // planning-zone default (FR-006); read lazily on tap so
                  // the auth stack is only needed when the entry is used.
                  final viewerTimezone =
                      ref.read(authControllerProvider).user?.timezone ?? 'UTC';
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ScheduleEditorScreen(
                        circleId: circle.id,
                        circleName: circle.name,
                        canManage: currentRole == CircleRole.teacher ||
                            currentRole == CircleRole.supervisor,
                        isArchived: circle.isArchived,
                        initialTimezone: viewerTimezone,
                      ),
                    ),
                  );
                },
              ),
              if (!circle.isArchived &&
                  (currentRole == CircleRole.teacher ||
                      currentRole == CircleRole.supervisor))
                ListTile(
                  key: const Key('createOneOffSession'),
                  leading: const Icon(Icons.event_available_outlined),
                  title: Text(
                      rtl ? 'إنشاء جلسة لمرة واحدة' : 'Plan one-off session'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    final viewerTimezone =
                        ref.read(authControllerProvider).user?.timezone ??
                            'UTC';
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => OneOffScreen(
                          circleId: circle.id,
                          circleName: circle.name,
                          initialTimezone: viewerTimezone,
                        ),
                      ),
                    );
                  },
                ),
              if (!circle.isArchived &&
                  userId != null &&
                  (currentRole == CircleRole.teacher ||
                      currentRole == CircleRole.supervisor))
                ListTile(
                  key: const Key('openCircleManagement'),
                  leading: const Icon(Icons.manage_accounts),
                  title: Text(rtl
                      ? CircleDetailLabels.manageAr
                      : CircleDetailLabels.manageEn),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CircleManagementScreen(
                        circleId: circle.id,
                        currentUserId: userId,
                      ),
                    ),
                  ),
                ),
              if (!circle.isArchived &&
                  userId != null &&
                  currentRole == CircleRole.teacher)
                ListTile(
                  key: const Key('openCircleRetirement'),
                  leading: const Icon(Icons.archive_outlined),
                  title: Text(rtl
                      ? CircleDetailLabels.archiveAr
                      : CircleDetailLabels.archiveEn),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CircleRetirementScreen(
                        circleId: circle.id,
                        currentUserId: userId,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
        loading: () => const HalaqatyLoading(),
        error: (error, stack) {
          // 403/404 mean access lost or the circle is gone: terminal — state
          // the reason and do not offer a retry that cannot succeed.
          final terminal = error is DioException &&
              (error.response?.statusCode == 403 ||
                  error.response?.statusCode == 404);
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    terminal
                        ? (rtl
                            ? CircleDetailLabels.goneAr
                            : CircleDetailLabels.goneEn)
                        : (rtl
                            ? CircleDetailLabels.loadErrorAr
                            : CircleDetailLabels.loadErrorEn),
                    textAlign: TextAlign.center,
                  ),
                ),
                if (!terminal) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('circleDetailRetry'),
                    onPressed: () =>
                        ref.invalidate(circleDetailProvider(circleId)),
                    icon: const Icon(Icons.refresh),
                    label: Text(
                      rtl
                          ? CircleDetailLabels.retryAr
                          : CircleDetailLabels.retryEn,
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 8),
                  Text(
                    rtl
                        ? CircleDetailLabels.goneHelpAr
                        : CircleDetailLabels.goneHelpEn,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('circleDetailExit'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back),
                    label: Text(
                      rtl
                          ? CircleDetailLabels.exitAr
                          : CircleDetailLabels.exitEn,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
