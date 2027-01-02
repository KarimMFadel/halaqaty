# GitHub Actions test workflows

The executable source of truth is
[`tests-unit-integration.yml`](../../../.github/workflows/tests-unit-integration.yml).
It runs on pull requests, pushes to `main`, and manual dispatch. The workflow
detects the Go and Flutter projects in `backend/` and `mobile/`.

## Flutter integration checks

Functional integration tests run on Linux under Xvfb. Screenshot suites use
`integration_test.takeScreenshot()` and run locally on Karim's connected
Android device/emulator. GitHub Actions intentionally does not start an
Android emulator or run those visual suites. The screenshot API is unsupported
on the Linux desktop target and would fail with `MissingPluginException` for
`captureScreenshot`.

| Job | Target and scope | Output artifact |
| --- | --- | --- |
| `flutter-unit-tests` | `flutter test test` on Ubuntu, including the fake-backed journeys without a device | Console output |
| `flutter-integration-tests` | The same journeys as one Linux desktop build (`integration_test/fake_backed_journeys.dart`) | `flutter-integration-linux-logs` |

Run these visual suites locally on the configured Android device/emulator:

- `account_deletion_visual_test.dart`
- `ux_visual_journey_test.dart`
- `wave0_shell_visual_test.dart`
- `wave1_circles_visual_test.dart`
- `wave2_sessions_visual_test.dart`

The Wave 0–2 screenshot drivers write PNGs under
`specs/019-mobile-app-shell-brand/evidence/screenshots/` when run with the
commands below. The UX journey uses the device integration-test command in the
[local runbook](../development/LOCAL_ENVIRONMENT_RUNBOOKS.md). These local
runs remain the visual evidence gate; CI reports do not imply that they ran.

## Test fixtures and limits

CI does not provision the real application backend or authenticated fixtures,
so it does not run the eleven real-backend files. A green workflow is not evidence
that those journeys passed; run them locally before merge. Follow the
[local integration runbook](../development/LOCAL_ENVIRONMENT_RUNBOOKS.md) for
those gates and the complete requirements in [DEVELOPMENT.md](../../../DEVELOPMENT.md).

Captured screenshots are review evidence, not automatic pixel-baseline
comparisons or UX/UI approval. Review Arabic RTL and English LTR, light and
dark outputs alongside the test assertions.

## Running and diagnosing CI

1. Commit and push workflow changes before starting a run. Re-running an older
   run uses its original revision, not local edits.
2. In GitHub **Actions → Tests (Unit & Integration)**, select the run for the
   updated commit. Inspect the Linux integration logs artifact if that job fails.
3. Run the five visual suites locally on Android and review their screenshots;
   their success is not represented in the GitHub workflow status.

The `flutter_webrtc: libpulse NOT found` warning concerns system-audio loopback
capture; it does not fail the Linux integration tests. If a screenshot suite
appears in the Linux job, it was added to the fake-backed bundle by mistake.

To capture Wave 0–2 screenshots locally, run from `mobile/` with the existing
drivers and a configured Android device/emulator:

```sh
flutter drive --driver=test_driver/wave0_screenshot_driver.dart --target=integration_test/wave0_shell_visual_test.dart -d emulator-5554
flutter drive --driver=test_driver/wave1_screenshot_driver.dart --target=integration_test/wave1_circles_visual_test.dart -d emulator-5554
flutter drive --driver=test_driver/wave2_screenshot_driver.dart --target=integration_test/wave2_sessions_visual_test.dart -d emulator-5554
```

When adding an integration file, add it to
`integration_test/fake_backed_journeys.dart` if it uses fakes, or to the
device-only list in `test/journeys/fake_backed_journeys_test.dart` if it needs a
real backend or screenshots. That test fails when a file is in neither. Document
the local Android command for a new screenshot suite.

For account deletion screenshots, run from `mobile/`:

```sh
flutter drive --driver=test_driver/account_deletion_screenshot_driver.dart --target=integration_test/account_deletion_visual_test.dart -d emulator-5554
```

The driver writes PNGs to `specs/001-auth-roles-profile/evidence/screenshots/`.
Stop the local API first, or add `--dart-define=API_BASE_URL=http://10.0.2.2:9/api/v1`: a running API answers
the invented person with 401, the app signs out, and the first test fails. Wake the emulator's screen too.
