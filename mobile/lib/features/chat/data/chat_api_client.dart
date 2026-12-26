import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_protocol_constants.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

export 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';

abstract interface class ChatModerationApi {
  Future<void> deleteCircleMessage(
      {required String token,
      required String sessionId,
      required String circleId,
      required String messageId});
  Future<void> deleteDirectMessage(
      {required String token,
      required String sessionId,
      required String userId,
      required String messageId});
}

/// Report and block (F-004 T102, ADR-042).
abstract interface class ChatSafetyApi {
  Future<void> reportMessage(
      {required String token,
      required String sessionId,
      required String messageId,
      required ChatReportReason reason,
      String note});
  Future<void> reportPerson(
      {required String token,
      required String sessionId,
      required String userId,
      required ChatReportReason reason,
      String note});
  Future<List<ChatBlockedPerson>> listBlocks(
      {required String token, required String sessionId});
  Future<void> blockUser(
      {required String token,
      required String sessionId,
      required String userId});
  Future<void> unblockUser(
      {required String token,
      required String sessionId,
      required String userId});
}

/// Contract error envelope (`{error: {code, message}}`) surfaced as a typed
/// exception; presentation maps it to localized copy, never raw strings.
class ChatApiException implements Exception {
  const ChatApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.retryAfterSeconds,
  });

  final int? statusCode;
  final String code;
  final String message;

  /// Parsed `Retry-After` header from a `429`, in seconds, when present.
  final int? retryAfterSeconds;

  @override
  String toString() => '$code: $message';
}

/// Maps a [DioException] (contract error envelope or transport failure) to
/// the typed [ChatApiException]; shared by all F-004 chat API clients.
ChatApiException mapChatApiException(DioException error) {
  final body = error.response?.data;
  final envelope =
      body is Map<String, dynamic> ? body[ChatJsonKeys.error] : null;
  final details = envelope is Map<String, dynamic> ? envelope : const {};
  final retryAfterRaw = error.response?.headers.value(ChatHeaders.retryAfter);
  return ChatApiException(
    statusCode: error.response?.statusCode,
    code: details[ChatJsonKeys.code] as String? ?? ChatApiErrors.requestFailed,
    message: details[ChatJsonKeys.message] as String? ??
        ChatApiErrors.requestFailedMessage,
    retryAfterSeconds:
        retryAfterRaw == null ? null : int.tryParse(retryAfterRaw),
  );
}

/// Dio client for the F-004 group chat REST surface. Reuses the shared
/// authenticated `dioProvider` and session headers; it owns no transport.
class ChatApiClient implements ChatModerationApi, ChatSafetyApi {
  ChatApiClient(this._dio);

  final Dio _dio;

  @override
  Future<void> reportMessage({
    required String token,
    required String sessionId,
    required String messageId,
    required ChatReportReason reason,
    String note = '',
  }) =>
      _report(token, sessionId, {
        ChatJsonKeys.messageId: messageId,
        ChatJsonKeys.reason: reason.wire,
        if (note.trim().isNotEmpty) ChatJsonKeys.note: note.trim(),
      });

  @override
  Future<void> reportPerson({
    required String token,
    required String sessionId,
    required String userId,
    required ChatReportReason reason,
    String note = '',
  }) =>
      _report(token, sessionId, {
        ChatJsonKeys.userId: userId,
        ChatJsonKeys.reason: reason.wire,
        if (note.trim().isNotEmpty) ChatJsonKeys.note: note.trim(),
      });

  Future<void> _report(
      String token, String sessionId, Map<String, Object> body) async {
    try {
      await _dio.post<void>(ChatApiPaths.reports,
          data: body,
          options: Options(headers: sessionRequestHeaders(token, sessionId)));
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  @override
  Future<List<ChatBlockedPerson>> listBlocks(
      {required String token, required String sessionId}) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(ChatApiPaths.blocks,
          options: Options(headers: sessionRequestHeaders(token, sessionId)));
      final data = response.data?[ChatJsonKeys.data] as List<dynamic>? ?? [];
      return [
        for (final item in data)
          ChatBlockedPerson.fromJson(item as Map<String, dynamic>)
      ];
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  @override
  Future<void> blockUser(
      {required String token,
      required String sessionId,
      required String userId}) async {
    try {
      await _dio.put<void>(ChatApiPaths.block(userId),
          options: Options(headers: sessionRequestHeaders(token, sessionId)));
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  @override
  Future<void> unblockUser(
      {required String token,
      required String sessionId,
      required String userId}) async {
    try {
      await _dio.delete<void>(ChatApiPaths.block(userId),
          options: Options(headers: sessionRequestHeaders(token, sessionId)));
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Lists the current eligible unordered-pair conversation.
  Future<ChatMessagePage> listDirectMessages({
    required String token,
    required String sessionId,
    required String userId,
    int? limit,
    String? before,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ChatApiPaths.directMessages(userId),
        queryParameters: {
          if (limit != null) ChatJsonKeys.limit: limit,
          if (before != null) ChatJsonKeys.before: before,
        },
        options: Options(headers: sessionRequestHeaders(token, sessionId)),
      );
      return ChatMessagePage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Sends one idempotent direct text message.
  Future<ChatMessage> sendDirectTextMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String content,
    required String idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ChatApiPaths.directMessages(userId),
        data: {
          ChatJsonKeys.messageType: ChatRealtimeTypes.text,
          ChatJsonKeys.content: content,
        },
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: idempotencyKey,
        }),
      );
      return ChatMessage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Sends a text reply to a message of the same pair (FR-025). Media
  /// replies are unsupported, as in group chat.
  Future<ChatMessage> sendDirectReplyMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String content,
    required String replyToId,
    required String idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ChatApiPaths.directMessages(userId),
        data: {
          ChatJsonKeys.messageType: ChatRealtimeTypes.text,
          ChatJsonKeys.content: content,
          ChatJsonKeys.replyToId: replyToId,
        },
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: idempotencyKey,
        }),
      );
      return ChatMessage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Authoritative newest-first history page (`listCircleMessages`).
  Future<ChatMessagePage> listMessages({
    required String token,
    required String sessionId,
    required String circleId,
    int? limit,
    String? before,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ChatApiPaths.circleMessages(circleId),
        queryParameters: {
          if (limit != null) ChatJsonKeys.limit: limit,
          if (before != null) ChatJsonKeys.before: before,
        },
        options: Options(headers: sessionRequestHeaders(token, sessionId)),
      );
      return ChatMessagePage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Searches retained group history using the server's normalized index.
  Future<ChatMessagePage> searchMessages({
    required String token,
    required String sessionId,
    required String circleId,
    required String query,
    int? limit,
    String? before,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ChatApiPaths.searchCircleMessages(circleId),
        queryParameters: {
          ChatJsonKeys.query: query,
          if (limit != null) ChatJsonKeys.limit: limit,
          if (before != null) ChatJsonKeys.before: before,
        },
        options: Options(headers: sessionRequestHeaders(token, sessionId)),
      );
      return ChatMessagePage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Records durable read facts for messages of an active circle, at most
  /// [ChatLimits.maxReadBatch] in one request.
  Future<void> markMessagesRead({
    required String token,
    required String sessionId,
    required String circleId,
    required List<String> messageIds,
    required String idempotencyKey,
  }) =>
      _markRead(ChatApiPaths.markCircleMessagesRead(circleId), token, sessionId,
          messageIds, idempotencyKey);

  /// Does the same for direct messages from [userId].
  Future<void> markDirectMessagesRead({
    required String token,
    required String sessionId,
    required String userId,
    required List<String> messageIds,
    required String idempotencyKey,
  }) =>
      _markRead(ChatApiPaths.markDirectMessagesRead(userId), token, sessionId,
          messageIds, idempotencyKey);

  Future<void> _markRead(String path, String token, String sessionId,
      List<String> messageIds, String idempotencyKey) async {
    try {
      await _dio.post<void>(
        path,
        data: {ChatJsonKeys.messageIds: messageIds},
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: idempotencyKey,
        }),
      );
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Soft-deletes a group message; authority and the ten-minute deadline are
  /// enforced by the backend using server time.
  @override
  Future<void> deleteCircleMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String messageId,
  }) async {
    try {
      await _dio.delete<void>(
        '${ChatApiPaths.circleMessages(circleId)}/$messageId',
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: newChatIdempotencyKey(),
        }),
      );
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Soft-deletes an own direct message; authority and deadline are backend
  /// decisions and conflicts remain safe to retry after refreshing history.
  @override
  Future<void> deleteDirectMessage({
    required String token,
    required String sessionId,
    required String userId,
    required String messageId,
  }) async {
    try {
      await _dio.delete<void>(
        ChatApiPaths.deleteDirectMessage(userId, messageId),
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: newChatIdempotencyKey(),
        }),
      );
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Sends one idempotent text message (`sendCircleMessage`). The
  /// idempotency key is stable per logical send so retries converge on one
  /// durable message.
  Future<ChatMessage> sendTextMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ChatApiPaths.circleMessages(circleId),
        data: {
          ChatJsonKeys.messageType: ChatRealtimeTypes.text,
          ChatJsonKeys.content: content,
        },
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: idempotencyKey,
        }),
      );
      return ChatMessage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  Future<ChatMessage> sendReplyMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required String content,
    required String replyToId,
    required String idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ChatApiPaths.circleMessages(circleId),
        data: {
          ChatJsonKeys.messageType: ChatRealtimeTypes.text,
          ChatJsonKeys.content: content,
          ChatJsonKeys.replyToId: replyToId,
        },
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: idempotencyKey,
        }),
      );
      return ChatMessage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Sends one staged direct media message for the currently eligible pair.
  Future<ChatMessage> sendDirectMediaMessage({
    required String token,
    required String sessionId,
    required String userId,
    required ChatMessageType type,
    required String uploadId,
    required String idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ChatApiPaths.directMessages(userId),
        data: {
          ChatJsonKeys.messageType: type.name,
          ChatJsonKeys.uploadId: uploadId,
        },
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: idempotencyKey,
        }),
      );
      return ChatMessage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }

  /// Attaches one staged upload as a media message (`sendCircleMessage`
  /// with `upload_id`). Retries MUST reuse [idempotencyKey]: the upload
  /// attaches exactly once and a fresh key re-attaching a consumed upload
  /// is rejected with `409` by the server.
  Future<ChatMessage> sendMediaMessage({
    required String token,
    required String sessionId,
    required String circleId,
    required ChatMessageType type,
    required String uploadId,
    required String idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ChatApiPaths.circleMessages(circleId),
        data: {
          ChatJsonKeys.messageType: type.name,
          ChatJsonKeys.uploadId: uploadId,
        },
        options: Options(headers: {
          ...sessionRequestHeaders(token, sessionId),
          ChatHeaders.idempotencyKey: idempotencyKey,
        }),
      );
      return ChatMessage.fromJson(response.data!);
    } on DioException catch (error) {
      throw mapChatApiException(error);
    }
  }
}

final chatApiClientProvider = Provider<ChatApiClient>(
  (ref) => ChatApiClient(ref.watch(dioProvider)),
);
