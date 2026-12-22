import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_media_picker.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_moderation_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/direct_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/media_attachment_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/voice_note_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_media_api.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_ui_labels.dart';
import 'package:halaqaty_mobile/features/chat/presentation/direct_chat_screen.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_screen.dart';
import '../test/helpers/halaqaty_test_app.dart';
import '../test/helpers/stub_auth_notifier.dart';

const _circle = 'visual-circle';
Future<({String token, String sessionId, String userId})>
    _credentials() async =>
        (token: 'fixture-token', sessionId: 'fixture-session', userId: 'me');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture conversation and attachment sheet', (tester) async {
    await binding.convertFlutterSurfaceToImage();
    for (final brightness in Brightness.values) {
      for (final direction in TextDirection.values) {
        final rtl = direction == TextDirection.rtl;
        final voice = _Voice();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => StubAuthNotifier()),
            groupChatControllerProvider(_circle).overrideWith((_) => _Group()),
            chatDiscoveryControllerProvider(_circle)
                .overrideWith((_) => _Discovery()),
            voiceNoteControllerProvider(_circle).overrideWith((_) => voice),
            circleMembersProvider(_circle).overrideWith((_) async => []),
            chatModerationControllerProvider.overrideWith((_) =>
                ChatModerationController(ChatApiClient(Dio()), _credentials)),
            mediaAttachmentControllerProvider(_circle).overrideWith((_) =>
                MediaAttachmentController(
                    picker: _Picker(),
                    uploadImage: (_, __) async => _upload,
                    uploadFile: (_, __) async => _upload,
                    attach: (_, __, ___) async =>
                        _message('attachment', 'Attachment'))),
          ],
          child: HalaqatyTestApp(
            brightness: brightness,
            builder: (context, child) =>
                Directionality(textDirection: direction, child: child!),
            home: const GroupChatScreen(
                circleId: _circle, circleName: 'حلقة الفجر'),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.text('السلام عليكم'), findsOneWidget);
        final tag = '${brightness.name}_${direction.name}';
        await binding.takeScreenshot('chat_conversation_$tag');
        final record =
            rtl ? ChatUiLabels.recordVoiceNote : ChatUiLabels.recordVoiceNoteEn;
        expect(find.bySemanticsLabel(record), findsOneWidget);
        voice.showRecording();
        await tester.pumpAndSettle();
        final stop =
            rtl ? ChatUiLabels.stopRecording : ChatUiLabels.stopRecordingEn;
        final stopButton = find.ancestor(
            of: find.text(stop), matching: find.byType(TextButton));
        expect(tester.getSize(stopButton).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(stopButton).width, greaterThanOrEqualTo(48));
        await binding.takeScreenshot('chat_voice_recording_$tag');
        voice.showRecorded();
        await tester.pumpAndSettle();
        for (final label in [
          rtl ? ChatUiLabels.previewVoiceNote : ChatUiLabels.previewVoiceNoteEn,
          rtl ? ChatUiLabels.sendRecording : ChatUiLabels.sendRecordingEn,
          rtl ? ChatUiLabels.discardVoiceNote : ChatUiLabels.discardVoiceNoteEn,
        ]) {
          final button = find.ancestor(
              of: find.text(label), matching: find.byType(TextButton));
          expect(button, findsOneWidget);
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
        }
        await binding.takeScreenshot('chat_voice_recorded_$tag');
        voice.showIdle();
        await tester.pumpAndSettle();
        final attach = rtl ? ChatUiLabels.attach : ChatUiLabels.attachEn;
        await tester.tap(find.bySemanticsLabel(attach));
        await tester.pumpAndSettle();
        for (final label in [
          rtl ? ChatUiLabels.attachImage : ChatUiLabels.attachImageEn,
          rtl ? ChatUiLabels.attachPdf : ChatUiLabels.attachPdfEn,
        ]) {
          final button = find.ancestor(
              of: find.text(label), matching: find.byType(TextButton));
          expect(button, findsOneWidget);
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
        }
        await binding.takeScreenshot('chat_attachment_sheet_$tag');

        // T100: the direct chat carries the same composer and reply.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => StubAuthNotifier()),
            directChatControllerProvider(_peer).overrideWith((_) => _Direct()),
            directVoiceNoteControllerProvider(_peer)
                .overrideWith((_) => _Voice()),
            directMediaAttachmentControllerProvider(_peer).overrideWith((_) =>
                MediaAttachmentController(
                    picker: _Picker(),
                    uploadImage: (_, __) async => _upload,
                    uploadFile: (_, __) async => _upload,
                    attach: (_, __, ___) async =>
                        _message('attachment', 'Attachment'))),
            chatModerationControllerProvider.overrideWith((_) =>
                ChatModerationController(ChatApiClient(Dio()), _credentials)),
          ],
          child: HalaqatyTestApp(
            brightness: brightness,
            builder: (context, child) =>
                Directionality(textDirection: direction, child: child!),
            home: const DirectChatScreen(peerId: _peer),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(record), findsOneWidget);
        await tester.longPress(find.text('السلام عليكم'));
        await tester.pumpAndSettle();
        await binding.takeScreenshot('direct_chat_reply_$tag');
      }
    }
  });
}

const _peer = 'visual-peer';

class _Direct extends DirectChatController {
  _Direct() : super(ChatApiClient(Dio()), _credentials) {
    state = DirectChatControllerState(
        status: DirectChatStatus.ready,
        messages: [_message('dm-one', 'السلام عليكم')]);
  }
  @override
  Future<void> open(String peerId) async {}
}

const _upload =
    ChatUploadResult(url: 'https://example.test/fixture', uploadId: 'fixture');
ChatMessage _message(String id, String content) => ChatMessage(
    id: id,
    senderId: 'other',
    senderName: 'مريم',
    circleId: _circle,
    content: content,
    type: ChatMessageType.text,
    sentAt: DateTime.utc(2026, 9, 3),
    deliveryStatus: ChatDeliveryStatus.delivered);

class _Voice extends VoiceNoteController {
  _Voice()
      : super(
            recorder: _Recorder(),
            player: _Player(),
            upload: (_, __) async => _upload);
  void showRecording() => state = const VoiceNoteState(
      phase: VoiceNotePhase.recording,
      duration: Duration(seconds: 12),
      amplitudes: [-35, -20, -25, -12, -30]);
  void showRecorded() => state = const VoiceNoteState(
      phase: VoiceNotePhase.recorded,
      duration: Duration(seconds: 12),
      amplitudes: [-35, -20, -25, -12, -30]);
  void showIdle() => state = const VoiceNoteState();
}

class _Group extends GroupChatController {
  _Group() : super(ChatApiClient(Dio()), _credentials, realtime: _Realtime()) {
    state = GroupChatControllerState(status: GroupChatStatus.ready, messages: [
      _message('one', 'السلام عليكم'),
      _message('two', 'بارك الله فيكم')
    ]);
  }
  @override
  Future<void> open(String circleId) async {}
}

class _Discovery extends ChatDiscoveryController {
  _Discovery() : super(DioChatDiscoveryApi(Dio()), _credentials);
  @override
  Future<void> loadPinned(String circleId) async {}
}

class _Realtime implements ChatRealtimeClient {
  @override
  Stream<ChatRealtimeEvent> circleChatEvents(String circleId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();
  @override
  Future<void> dispose() async {}
}

class _Picker implements ChatAttachmentPicker {
  @override
  Future<String?> pickImage() async => null;
  @override
  Future<String?> pickPdf() async => null;
}

class _Recorder implements VoiceRecorder {
  @override
  Stream<double> amplitudeStream() => const Stream.empty();
  @override
  Future<void> dispose() async {}
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<void> start(String filePath) async {}
  @override
  Future<String?> stop() async => null;
}

class _Player implements PreviewPlayer {
  @override
  Future<void> dispose() async {}
  @override
  Future<void> playToCompletion(String filePath) async {}
  @override
  Future<void> playUrlToCompletion(String url) async {}
  @override
  Stream<Duration> get positionStream => const Stream.empty();
}
