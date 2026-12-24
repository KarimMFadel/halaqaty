import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';

/// Offered for a part that has no range yet.
const _firstRange = (surahId: 1, fromAyah: 1, toSurahId: 1, toAyah: 7);

/// What staff have changed in one student's assignment, before it is saved.
class NextAssignmentDraft {
  const NextAssignmentDraft({
    this.changes = const {},
    this.opened,
    this.openedRange,
    this.isSending = false,
    this.failure,
    this.isSaved = false,
  });

  /// Parts that were confirmed, accepted, or cleared (null). Only these are
  /// sent, so that saving never undoes someone else's change.
  final Map<AssignmentPart, RecitationRange?> changes;

  /// The part whose range is being chosen. It is no change until it is
  /// confirmed.
  final AssignmentPart? opened;
  final RecitationRange? openedRange;
  final bool isSending;

  /// Why the latest save failed. The changes stay.
  final ProgressFailure? failure;

  /// Whether the changes were saved and nothing changed since.
  final bool isSaved;

  /// A range that is still being chosen would be left out without notice, so it
  /// has to be confirmed or closed first.
  bool get canSave => changes.isNotEmpty && opened == null && !isSending;
}

/// Collects staff's changes to one student's assignment and saves them
/// together.
class NextAssignmentController extends StateNotifier<NextAssignmentDraft> {
  NextAssignmentController({
    required Future<void> Function(
            Map<AssignmentPart, RecitationRange?> changes)
        send,
  })  : _send = send,
        super(const NextAssignmentDraft());

  final Future<void> Function(Map<AssignmentPart, RecitationRange?>) _send;

  /// Opens [part] starting from [current], or closes it unchanged. While
  /// another part is open nothing happens, so its range is not lost.
  void toggle(AssignmentPart part, RecitationRange? current) {
    final opened = state.opened;
    if (opened != null && opened != part) return;
    state = opened == part
        ? NextAssignmentDraft(changes: state.changes)
        : NextAssignmentDraft(
            changes: state.changes,
            opened: part,
            openedRange: current ?? _firstRange,
          );
  }

  void chooseRange(RecitationRange? range) => state = NextAssignmentDraft(
      changes: state.changes, opened: state.opened, openedRange: range);

  void confirmRange() {
    final NextAssignmentDraft(:opened, :openedRange) = state;
    if (opened == null || openedRange == null) return;
    set(opened, openedRange);
  }

  void set(AssignmentPart part, RecitationRange range) =>
      _change(part, {...state.changes, part: range});

  /// Clears [part]. One that was never stored only loses its new range.
  void clear(AssignmentPart part, {required bool isStored}) => _change(part, {
        for (final MapEntry(:key, :value) in state.changes.entries)
          if (key != part) key: value,
        if (isStored) part: null,
      });

  /// Another part may still be open.
  void _change(
      AssignmentPart part, Map<AssignmentPart, RecitationRange?> changes) {
    final isOpened = state.opened == part;
    state = NextAssignmentDraft(
      changes: changes,
      opened: isOpened ? null : state.opened,
      openedRange: isOpened ? null : state.openedRange,
    );
  }

  Future<void> save() async {
    if (!state.canSave) return;
    final changes = state.changes;
    state = NextAssignmentDraft(changes: changes, isSending: true);
    try {
      await _send(changes);
      if (mounted) state = const NextAssignmentDraft(isSaved: true);
    } catch (error) {
      if (!mounted) return;
      state = NextAssignmentDraft(
          changes: changes, failure: progressFailureOf(error));
    }
  }
}
