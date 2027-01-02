import 'package:dio/dio.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';

/// Why a moderation request did not succeed.
enum ModerationFailure {
  /// No answer: it may or may not be saved.
  network,

  /// The person is not app staff now.
  forbidden,

  /// The report, action or warning is gone.
  missing,

  /// The report already has a decision, maybe from a lost earlier attempt.
  reviewed,

  /// Not a serious reason, and no repeat after a counting warning.
  needsWarning,

  /// The reported person is app staff.
  staffAccount,

  /// The account is already closed by staff.
  alreadyClosed,

  /// The warning or closure was already reversed, or the data was erased.
  notReversible,

  /// The server refused the reason or the text.
  invalid,

  rateLimited,
  unknown;

  /// The loaded report no longer matches the server, so it is read again and
  /// sending the same form cannot help.
  bool get isReportOutdated => switch (this) {
        reviewed ||
        needsWarning ||
        staffAccount ||
        alreadyClosed ||
        notReversible ||
        missing ||
        forbidden =>
          true,
        _ => false,
      };
}

ModerationFailure moderationFailureOf(Object error) => switch (error) {
      DioException(response: null) => ModerationFailure.network,
      DioException(response: final response?) =>
        _refusal(response.statusCode, _errorCode(response.data)),
      IdentityFailure(kind: IdentityFailureKind.offline) =>
        ModerationFailure.network,
      _ => ModerationFailure.unknown,
    };

ModerationFailure _refusal(int? status, String? code) => switch (code) {
      'ERR_REPORT_REVIEWED' => ModerationFailure.reviewed,
      'ERR_CLOSURE_NEEDS_WARNING' => ModerationFailure.needsWarning,
      'ERR_STAFF_ACCOUNT' => ModerationFailure.staffAccount,
      'ERR_ACCOUNT_CLOSED_BY_STAFF' => ModerationFailure.alreadyClosed,
      'ERR_ACTION_NOT_REVERSIBLE' => ModerationFailure.notReversible,
      _ => switch (status) {
          403 => ModerationFailure.forbidden,
          404 => ModerationFailure.missing,
          422 => ModerationFailure.invalid,
          429 => ModerationFailure.rateLimited,
          _ => ModerationFailure.unknown,
        },
    };

String? _errorCode(Object? body) => switch (body) {
      {'error': {'code': final String code}} => code,
      _ => null,
    };
