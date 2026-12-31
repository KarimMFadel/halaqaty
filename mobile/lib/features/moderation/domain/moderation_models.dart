/// F-022 models (specs/022-account-moderation/contracts/staff-moderation.md).
library;

import 'package:halaqaty_mobile/core/server_value.dart';

/// Length limits of what app staff write, in code points after trimming.
const explanationMinLength = 10;
const explanationMaxLength = 500;
const reversalNoteMinLength = 3;
const reversalNoteMaxLength = 500;

/// Whether [text] has a length the server accepts.
bool isWithinLength(String text, int min, int max) {
  final length = text.trim().runes.length;
  return length >= min && length <= max;
}

/// Why something was reported, or why a person was warned or closed. A report
/// uses only four of these.
enum ModerationReason {
  spam('spam'),
  harassment('harassment'),
  inappropriate('inappropriate'),
  impersonation('impersonation'),
  sexualContent('sexual_content', isSerious: true),
  threats('threats', isSerious: true),
  childSafety('child_safety', isSerious: true),
  other('other'),

  /// A value that this version does not know.
  unknown('');

  const ModerationReason(this.wire, {this.isSerious = false});

  final String wire;

  /// Allows closing the account without an earlier warning (FR-007).
  final bool isSerious;

  static ModerationReason fromWire(String wire) =>
      values.firstWhere((reason) => reason.wire == wire, orElse: () => unknown);
}

enum ReportListStatus { open, reviewed }

// Each `unknown` below is a value that this version does not know.

enum ReportOutcome { dismissed, warned, closed, removed, unknown }

/// The reporter's role in a circle shared with the reported person when the
/// report was sent.
enum ReporterRole {
  teacher,
  supervisor,
  student,
  unknown;

  bool get isStaffOfCircle => this == teacher || this == supervisor;
}

enum ReportTarget { message, person, unknown }

ReportOutcome? _outcome(Object? wire) => wire == null
    ? null
    : ReportOutcome.values.byNameOr(wire, ReportOutcome.unknown);

ReporterRole? _role(Object? wire) => wire == null
    ? null
    : ReporterRole.values.byNameOr(wire, ReporterRole.unknown);

DateTime? _date(Object? wire) =>
    wire == null ? null : DateTime.parse(wire as String);

/// A person in a report. [displayName] is null when they gave no name.
class ReportPerson {
  const ReportPerson({required this.userId, this.displayName});

  final String userId;
  final String? displayName;

  factory ReportPerson.fromJson(Map<String, dynamic> json) => ReportPerson(
        userId: json['user_id'] as String,
        displayName: json['display_name'] as String?,
      );
}

/// One row of the report list.
class ReportSummary {
  const ReportSummary({
    required this.id,
    required this.createdAt,
    required this.reason,
    required this.target,
    required this.reported,
    this.reporterRole,
    this.outcome,
  });

  final String id;
  final DateTime createdAt;
  final ModerationReason reason;
  final ReportTarget target;
  final ReportPerson reported;

  /// Null when they shared no circle then.
  final ReporterRole? reporterRole;
  final ReportOutcome? outcome;

  factory ReportSummary.fromJson(Map<String, dynamic> json) => ReportSummary(
        id: json['id'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        reason: ModerationReason.fromWire(json['reason'] as String),
        target:
            ReportTarget.values.byNameOr(json['target'], ReportTarget.unknown),
        reported:
            ReportPerson.fromJson(json['reported'] as Map<String, dynamic>),
        reporterRole: _role(json['reporter_role']),
        outcome: _outcome(json['outcome']),
      );
}

enum ReportedMessageType { text, voice, image, file, unknown }

/// The reported message as the server kept it.
class ReportedMessage {
  const ReportedMessage({
    required this.type,
    required this.sentAt,
    required this.isDeleted,
    this.content,
    this.mediaUrl,
    this.fileName,
  });

  final ReportedMessageType type;
  final DateTime sentAt;
  final bool isDeleted;
  final String? content;
  final String? mediaUrl;
  final String? fileName;

  factory ReportedMessage.fromJson(Map<String, dynamic> json) =>
      ReportedMessage(
        type: ReportedMessageType.values
            .byNameOr(json['type'], ReportedMessageType.unknown),
        sentAt: DateTime.parse(json['sent_at'] as String),
        isDeleted: json['deleted'] as bool,
        content: json['content'] as String?,
        mediaUrl: json['media_url'] as String?,
        fileName: json['file_name'] as String?,
      );
}

enum AccountActionKind { warning, closure, unknown }

/// An earlier warning or closure of the reported person.
class AccountAction {
  const AccountAction({
    required this.id,
    required this.kind,
    required this.reason,
    required this.explanation,
    required this.createdAt,
    required this.counts,
    required this.isFromThisReport,
    this.expiresAt,
    this.reversedAt,
  });

  final String id;
  final AccountActionKind kind;
  final ModerationReason reason;
  final String explanation;
  final DateTime createdAt;

  /// Whether it is still in force.
  final bool counts;
  final bool isFromThisReport;
  final DateTime? expiresAt;
  final DateTime? reversedAt;

  factory AccountAction.fromJson(Map<String, dynamic> json) => AccountAction(
        id: json['id'] as String,
        kind: AccountActionKind.values
            .byNameOr(json['kind'], AccountActionKind.unknown),
        reason: ModerationReason.fromWire(json['reason'] as String),
        explanation: json['explanation'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        counts: json['counts'] as bool,
        isFromThisReport: json['from_this_report'] as bool,
        expiresAt: _date(json['expires_at']),
        reversedAt: _date(json['reversed_at']),
      );
}

/// Everything app staff see before they decide.
class StaffReport {
  const StaffReport({
    required this.id,
    required this.createdAt,
    required this.reason,
    required this.target,
    required this.reported,
    required this.history,
    required this.otherReports,
    required this.ownedCircles,
    required this.canWarn,
    required this.canCloseForRepeat,
    this.note,
    this.reporter,
    this.reporterRole,
    this.message,
    this.outcome,
    this.reviewedAt,
  });

  final String id;
  final DateTime createdAt;
  final ModerationReason reason;
  final ReportTarget target;
  final ReportPerson reported;
  final String? note;

  /// Null when the reporter's account was erased.
  final ReportPerson? reporter;

  /// Stays after the reporter is erased.
  final ReporterRole? reporterRole;
  final ReportedMessage? message;
  final ReportOutcome? outcome;
  final DateTime? reviewedAt;
  final List<AccountAction> history;
  final int otherReports;
  final int ownedCircles;

  /// False when the person is app staff or already closed by staff.
  final bool canWarn;
  final bool canCloseForRepeat;

  bool get canRemoveMessage => !(message?.isDeleted ?? true);

  /// Whether the account may be closed for [reason] (FR-007).
  bool canCloseFor(ModerationReason? reason) =>
      canWarn && (canCloseForRepeat || (reason?.isSerious ?? false));

  factory StaffReport.fromJson(Map<String, dynamic> json) => StaffReport(
        id: json['id'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        reason: ModerationReason.fromWire(json['reason'] as String),
        target:
            ReportTarget.values.byNameOr(json['target'], ReportTarget.unknown),
        note: json['note'] as String?,
        reporter: switch (json['reporter']) {
          final Map<String, dynamic> reporter =>
            ReportPerson.fromJson(reporter),
          _ => null,
        },
        reporterRole: _role(json['reporter_role']),
        reported:
            ReportPerson.fromJson(json['reported'] as Map<String, dynamic>),
        message: switch (json['message']) {
          final Map<String, dynamic> message =>
            ReportedMessage.fromJson(message),
          _ => null,
        },
        outcome: _outcome(json['outcome']),
        reviewedAt: _date(json['reviewed_at']),
        history: [
          for (final action in json['history'] as List<dynamic>)
            AccountAction.fromJson(action as Map<String, dynamic>),
        ],
        otherReports: json['other_reports'] as int,
        ownedCircles: json['owned_circles'] as int,
        canWarn: json['can_warn'] as bool,
        canCloseForRepeat: json['can_close_for_repeat'] as bool,
      );
}

enum BreachDecision { warn, close }

/// A confirmed breach, as it is sent.
class ConfirmedBreach {
  const ConfirmedBreach({
    required this.decision,
    required this.reason,
    required this.explanation,
    required this.removesMessage,
  });

  final BreachDecision decision;
  final ModerationReason reason;
  final String explanation;
  final bool removesMessage;

  Map<String, dynamic> toJson() => {
        'decision': decision.name,
        'reason': reason.wire,
        'explanation': explanation.trim(),
        'remove_message': removesMessage,
      };
}

/// A warning that still counts, as the warned person sees it.
class AccountWarning {
  const AccountWarning({
    required this.id,
    required this.reason,
    required this.explanation,
    required this.createdAt,
    required this.expiresAt,
    required this.ownedCircles,
    this.acknowledgedAt,
  });

  final String id;
  final ModerationReason reason;
  final String explanation;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int ownedCircles;
  final DateTime? acknowledgedAt;

  factory AccountWarning.fromJson(Map<String, dynamic> json) => AccountWarning(
        id: json['id'] as String,
        reason: ModerationReason.fromWire(json['reason'] as String),
        explanation: json['explanation'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        expiresAt: DateTime.parse(json['expires_at'] as String),
        ownedCircles: json['owned_circles'] as int,
        acknowledgedAt: _date(json['acknowledged_at']),
      );
}
