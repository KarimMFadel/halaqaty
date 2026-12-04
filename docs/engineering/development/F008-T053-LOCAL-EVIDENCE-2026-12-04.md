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

## Continuation results

The subsequent dependency update selected `firebase_core` 5.2.0, `firebase_auth` 7.1.0, and `firebase_messaging` 17.1.0. The user explicitly raised the iOS minimum to 15; an actual iOS build remains deferred. A disposable synthetic Android probe without the INTERNET permission initialized offline. The implementer reported passing the full Flutter unit/widget suite (820 tests), the focused suite (56 tests), Flutter analyze, Dart formatting, and the Android debug app build.

The independently reviewed revised temporary runner used a uniquely named, migrated disposable database, actual backend authentication and token endpoints, and a generated test identity. On 2026-12-04, the live FCM probe recorded provider acceptance at `12:02:24.42557Z`, device receipt at `12:02:24.6942116Z`, and a notification tap callback at `12:02:50.7771684Z`. The run reported completion and `cleanup_verified: true`; the protected ledger had zero entries and the disposable app was absent. The probe does not demonstrate product tap navigation.

Earlier quickstart claims that prior attempts used a migrated database are not supported by the inspected prior runner. The journeys and pre-commit gates remain unfinished. No live deployment was performed, and manager deletion remains unwired. Generated Spec-Kit artifacts were not edited for this report.

## Additional isolated Android journeys

On Android emulator `emulator-5556`, isolated fixtures using the Auth emulator, local backend, and migrated PostgreSQL produced these reported results: scheduling overlap **1 passed**, schedule management **1 passed**, calendar **2 passed, 0 skipped** with isolated LiveKit, and attendance **1 passed**. Temporary test copies redirected the identity endpoint to the local emulator; these results do not establish real Firebase behavior. Initial host-mode and routing attempts failed before the corrected Android runs passed. Cleanup of the owned containers, network, and app was verified. These focused results do not complete the full journey suite or the remaining pre-commit gates.

Additional isolated continuation results were reported: queue grading/history T062 **1 passed**; queue late join/opt-out T048 **1 passed**, including duplicate and reconnect behavior; and chat media T052 **1 passed** with versioned disposable MinIO. The unchanged direct-chat T064 fixture failed with HTTP 409 because the teacher role required an invitation. A modified temporary copy using invitation and acceptance **passed 1**; the tracked fixture was updated equivalently, but that exact tracked test was not rerun.

An initial account-deletion attempt failed before sign-in with `[core/duplicate-app]`; no identity was created in that attempt. These fixtures do not establish real Firebase behavior. All owned containers and the network were removed, ADB reverse port 19000 was removed, and `com.halaqaty.mobile` was absent; other reverse mappings were left untouched.

The subsequent isolated Android deletion copy **passed 1** using named demo Firebase Auth, the local emulator, fake messaging, debug-only cleartext, and a separate migrated database/backend. After deletion, emulator sign-in was rejected with HTTP 400. Earlier attempts encountered duplicate-app and then HTTP cleartext failures before the successful run. No live Firebase identities were used. All owned fixture containers, network, and app were cleaned. Automatic policy rejected deletion of `%TEMP%/halaqaty-deletion-fixture-1204`; the temporary project folder remains and may contain ignored local configuration, so treat it as sensitive.

Together, the 10 cases skipped in the earlier run have isolated passing results. The test copies were altered, and the full original integration suite was not rerun; this is not a full integration-gate pass.

## Scoped visual continuation

On offline synthetic Android emulator `emulator-5556`, the UX visual drive reported **3 passed**, including teardown, and the wave 1 drive reported **3 passed**, including teardown. The profile LTR fixture was fixed; the wave 1 session view used fake empty sessions. Review found the circle tab indicator touching the create button. A regression initially failed with both positions at `y=186`; a minimal 8 dp spacing fix followed. The focused widget suite passed **18 tests**, Android `circle_join_flow` passed **3 tests**, and the UX visual rerun reported **3 passed**; its screenshot confirms a gap. Independent static review found no actionable findings. This was a representative visual review, not full visual acceptance.
