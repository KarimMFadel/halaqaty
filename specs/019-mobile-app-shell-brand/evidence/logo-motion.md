# Evidence: Logo Motion (Phase 9)

Date: 2026-12-24. Branch `019-logo-motion`.

## Tests and gates (T064)

- Full Flutter suite at `15f0621c`: 2283 passed, 1 failed. The failure is
  `notification_history_controller_test.dart`, "a delayed stale hint reconciles the count
  after mark read". It waits 300 real milliseconds and the computer was at 100% CPU. It
  passed when run again with less load. This change does not touch that code.
- After three small later fixes (`269799aa`): 73 affected tests passed. CI runs the full
  suite again.
- After merging `main` at `6ae86752` (the legal texts, whose page now uses this loader):
  the full suite passed, 2321 tests.
- `flutter analyze`: no issues. `dart format`: no changes. gitleaks: no leaks.
- `wave0_shell_visual_test.dart` on the emulator (Android 15): passed. The journeys that
  need no real backend run in CI. Tests that need a live backend were not run.

## Compared with the approved sample (T065)

- The app's painter at eight moments, two sizes, light and dark
  ([picture](logo-motion-app-strip.png)) against the approved strip
  `docs/engineering/design/previews/logo-motion/final-pen-strip.png`: no pixel differs by
  more than 31 of 255.
- Launch hand-over on a Galaxy J7 (Android 9), filmed on the phone
  ([recording](logo-motion-j7.gif)): the logo stays in place within one pixel of 1920 and
  the background colour is identical.
- Launch hand-over on the emulator (Android 15), light with gesture navigation and dark
  with three buttons: the logo stays in place within one pixel, the background colour is
  identical, and the system's exit animation does not show.
- Android 12 to 14 with three-button navigation: not tried. There the page sits between the
  system bars, so the logo may move up by about 12dp when the app takes over.

## Galaxy J7, Android 9, 32-bit, profile build (T066)

| Measure | Before | After |
|---|---|---|
| Time to first frame, 5 starts | 4.90 to 5.06 s | 4.90 to 4.97 s |
| App file size, profile build | 78.7 MB | 79.0 MB |
| Loading logo, 8 s, 128dp and 72dp | none | 477 to 486 frames, about 59 a second |
| Build time per frame, middle / 90% | none | 1.1 ms / 2.2 ms |

The 5 seconds before the first frame are the app's own start and were there before.

## Attack reviews (T067)

Two independent AI reviewers read the code and scored it again after the fixes.

| Reviewer | First | After fixes, checks that need no device |
|---|---|---|
| Tech Lead | 71% | 97% (18 met, 1 partial of 19) |
| UX and UI | 66% | 94% (16 met, 2 partial of 18) |

Fixed among others: audio could stay live behind the error page when entering the room
timed out, and the 30 second limit could stop a room already entered.

Left open:

- Suspected, not proven: after the 30 second stop, an old LiveKit connect that is still
  waiting could disturb a quick Retry. Needs a try on a weak network.
- Three older account and ownership bars and "load more" show a spinner without words.
