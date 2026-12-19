import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';

/// Why a progress request failed, in terms of what the reader can do next.
enum ProgressFailure {
  /// No connection: check it and retry.
  network,

  /// Not found or no access: go back, since a retry cannot help.
  unavailable,

  /// Anything else: retry.
  unknown,
}

/// What one progress section has loaded so far.
class ProgressLoadState<T> {
  const ProgressLoadState({
    this.pages = const [],
    this.nextCursor,
    this.isLoading = false,
    this.failure,
  });

  /// Loaded pages, oldest request first. A section without paging has one.
  final List<T> pages;
  final String? nextCursor;
  final bool isLoading;

  /// The latest request's failure. Loaded [pages] stay valid beside it, except
  /// that [ProgressFailure.unavailable] clears them.
  final ProgressFailure? failure;

  bool get hasMore => pages.isEmpty || nextCursor != null;
}

/// Loads one progress section page by page.
///
/// Each student, circle, and tab has its own instance, so a late answer can
/// only reach the section that asked for it.
class ProgressLoadController<T> extends StateNotifier<ProgressLoadState<T>> {
  ProgressLoadController(this._fetch) : super(const ProgressLoadState()) {
    load();
  }

  final Future<ProgressPage<T>> Function(String? cursor) _fetch;

  /// Loads the next page. Also retries after a failure, keeping loaded pages.
  Future<void> load() async {
    if (state.isLoading || !state.hasMore) return;
    final ProgressLoadState(:pages, :nextCursor) = state;
    state = ProgressLoadState(
        pages: pages, nextCursor: nextCursor, isLoading: true);
    try {
      final page = await _fetch(nextCursor);
      if (!mounted) return;
      state = ProgressLoadState(
        pages: [...pages, page.content],
        nextCursor: page.nextCursor,
      );
    } catch (error) {
      if (!mounted) return;
      final failure = _failureOf(error);
      // Lost access hides what was already loaded too.
      state = failure == ProgressFailure.unavailable
          ? ProgressLoadState(failure: failure)
          : ProgressLoadState(
              pages: pages, nextCursor: nextCursor, failure: failure);
    }
  }
}

ProgressFailure _failureOf(Object error) => switch (error) {
      DioException(response: null) => ProgressFailure.network,
      DioException(response: Response(statusCode: 401 || 403 || 404)) =>
        ProgressFailure.unavailable,
      FirebaseException(code: 'network-request-failed') =>
        ProgressFailure.network,
      _ => ProgressFailure.unknown,
    };
