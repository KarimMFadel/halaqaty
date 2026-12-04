# F-008 T053 local evidence — 2026-12-04

This report records the confirmed local findings available for review on 2026-12-04. It is diagnostic evidence, not proof of live notification delivery or completion of T053.

## Repository and task status

- Inspected revision: `bd0223b` on branch `008-notification-system`.
- The task list contained 55 top-level tasks: 54 complete and one open. It contained 66 tasks when subtasks were included.
- Generated Spec-Kit artifacts were not updated as part of this report.

## Prior local test and visual evidence

- The previously recorded functional run had 29 passes, 10 skips, and zero failures; five visual suites had also run. These are prior results, not new runs on this date.
- API health was unavailable. Journey prerequisites were missing: isolated credentials and sessions, a local API, and optional LiveKit fixtures. Cleanup was considered dangerous because teardown is registered after several signups; for example, attendance accounts can be created before teardown registration and their deletion is best effort.
- Review of two flagged visual screenshots found that a tab indicator touches the create button. The supposed LTR profile fixture selects `ar`, which the profile applies, so that screenshot is not valid LTR acceptance evidence.
- The wave 1 manager screenshot shows a backend error. The wave 2 loaded fixture shows sessions, but is not evidence of a live backend.
- The reviewed screenshots are in `%TEMP%/halaqaty-f008-visual/`: `ux_circles_rtl_light.png`, `ux_shell_profile_ltr_light.png`, `wave1_detail_manager_en_light.png`, and `wave2_circle_sessions_loaded_manager_en_light.png`.

## Live-run assessment

An independent runner review recommended not running the current runner: it uses synthetic tables instead of migrations, its standalone probe does not exercise the application flow, and its ownership and recovery safeguards received only static review. It cannot provide acceptance evidence. No live attempt was made during this turn.

The latest FCM evidence does not establish provider acceptance, receipt, or notification tap behavior. Cleanup was previously recorded. iOS remains deferred, no deployment was performed, and manager deletion remains unwired.

## Firebase channel diagnostic

The channel names in Dart `firebase_core_platform_interface` 5.4.2 and native `firebase_core` 3.15.0 differ: Dart uses `dev.flutter.pigeon.FirebaseCoreHostApi.initializeCore`, while Android uses `dev.flutter.pigeon.firebase_core_platform_interface.FirebaseCoreHostApi.initializeCore`. The exact official archive matches the local lock and cache; the evidence does not demonstrate cache corruption. A candidate upgrade to `firebase_core` 3.15.2 and interface 6.x remains untested; no upgrade was performed. This finding is diagnostic and does not prove live delivery.
