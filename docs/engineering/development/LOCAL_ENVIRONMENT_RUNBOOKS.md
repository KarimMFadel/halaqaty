# Local Environment Runbooks (on-demand recipes)

The local Docker services, images, and emulator this project uses, and
step-by-step commands for running tests with them.
This file is read on demand — it is deliberately NOT part of the always-injected
agent instructions (token budget; see `AGENT_WORKFLOW_HARNESS.md` §6A).

Read the section you need before running the command for the first time in a
session.

## Environment inventory: what exists, reuse it

Checked against the running machine on 2026-12-20. Use these names. Do not
create another emulator, database container, image tag, or cache volume when
one below does the job. If you change one, update this section in the same
commit. Ports, default credentials, and volumes come from
[`docker-compose.yml`](../../../docker-compose.yml) and `.env.example`; those
files win if this table disagrees.

### Emulator

There is one project emulator. Android Studio shows it as "Halaqaty API 35";
started from a terminal it is the same device, not a second one.

| Item | Value |
|---|---|
| AVD name | `Halaqaty_API35` |
| ADB serial | `emulator-5554` |
| System | Android 15 (`system-images;android-35;google_apis_playstore;x86_64`) |
| Screen | 1080 x 2400, 420 dpi (`medium_phone`) |
| Resources | 4 cores, 4 GB RAM, host GPU, quick boot |
| NDK for builds | 28.2.13676358 (Flutter's default) |
| Host address from the app | `10.0.2.2` |

See [Start the project emulator](#start-the-project-emulator). Older evidence
files name `emulator-5556` or `FcmAndroid35`; that emulator no longer exists.

### Long-lived services (Compose project `halaqaty-dev`)

| Service | Container | Image | Host ports | Data volume | Used for |
|---|---|---|---|---|---|
| `postgres` | `halaqaty-postgres` | `postgres:18-alpine` | 5432 | `halaqaty-dev_halaqaty-postgres18-data` | Development database `halaqaty`, Go integration tests |
| `rustfs` | `halaqaty-rustfs` | `rustfs/rustfs:1.1.0`, pinned by digest | 9000 | `halaqaty-dev_halaqaty-rustfs-data` | Chat media |
| `rustfs-init` | `halaqaty-rustfs-init` | `rustfs/rustfs:1.1.0`, pinned by digest | none | none | Creates the `halaqaty-chat` bucket, then exits. `Exited (0)` is normal |
| `livekit` (profile `media`) | `halaqaty-livekit` | `livekit/livekit-server:v1.14.1` | 7880, 7881, 7882/udp | none | Live sessions, development keys |
| `flutter-tools` | `halaqaty-dev-tools` | `halaqaty-flutter-tools:local` | none | `halaqaty-dev_halaqaty-pub-cache`, `halaqaty-dev_halaqaty-firebase-cli` | Firebase and FlutterFire CLI |

**Coming from MinIO (ADR-047).** An older checkout left `halaqaty-minio`
running on port 9000, and `rustfs` cannot start while it does. Stop it once.
Its files stay in the volume `halaqaty-dev_halaqaty-minio-data` and are not
moved to RustFS, so old local chat files stop opening:

```powershell
docker stop halaqaty-minio
```

**Coming from PostgreSQL 16.** PostgreSQL 18 cannot open the old files, so it
uses a new, empty volume. Copy the development database once. The old volume
`halaqaty-dev_halaqaty-postgres-data` stays as it was. Do this before any
`make dev` on the new checkout, from the repository root, while no test is
running. The first line must print 16; stop if any line fails:

```powershell
docker exec halaqaty-postgres psql -U postgres -tAc "SHOW server_version"
docker exec halaqaty-postgres pg_dump -U postgres -Fc -f /tmp/halaqaty.dump halaqaty
docker cp halaqaty-postgres:/tmp/halaqaty.dump "$env:TEMP\halaqaty.dump"
docker compose up -d --wait postgres
docker cp "$env:TEMP\halaqaty.dump" halaqaty-postgres:/tmp/halaqaty.dump
docker exec halaqaty-postgres pg_restore -U postgres --no-owner --exit-on-error -d halaqaty /tmp/halaqaty.dump
Remove-Item "$env:TEMP\halaqaty.dump"
```

If the first line already prints 18, the new database started empty. Take the
dump from the old volume, replace the new database, then continue from the
second `docker cp` above:

```powershell
docker run -d --name halaqaty-old-pg -v halaqaty-dev_halaqaty-postgres-data:/var/lib/postgresql/data postgres:16-alpine
do { Start-Sleep 1; docker exec halaqaty-old-pg pg_isready -U postgres } until ($LASTEXITCODE -eq 0)
docker exec halaqaty-old-pg pg_dump -U postgres -Fc -f /tmp/halaqaty.dump halaqaty
docker cp halaqaty-old-pg:/tmp/halaqaty.dump "$env:TEMP\halaqaty.dump"
docker rm -f halaqaty-old-pg
docker exec halaqaty-postgres dropdb -U postgres halaqaty
docker exec halaqaty-postgres createdb -U postgres halaqaty
```

An older branch or worktree still names PostgreSQL 16, and all of them share
one Compose project. `docker compose up` there goes back to the old volume;
run it again on a current checkout to return.

```powershell
docker compose up -d                          # everything except LiveKit (same as: make dev)
docker compose --profile media up -d livekit  # LiveKit
docker compose --profile media ps -a          # status
docker compose --profile media stop           # stop and keep all data
```

Never run `docker compose down -v`, `docker volume prune`, or
`docker system prune --volumes`: they can delete the development database.

The API is not a Compose service. It runs on the host at port 8080 with
`go run ./cmd/api` from `backend/`. It reads environment variables only and does
not load `.env` by itself.

### Temporary test stack (one per Android run)

[ANDROID_DISPOSABLE_STACK.md](ANDROID_DISPOSABLE_STACK.md) creates containers
named `hlq-android-<id>-pg`, `-rustfs`, `-lk`, and `-api`, on host ports 15438,
8080, and 19000. They belong to the session that started them and are removed
by its cleanup step. If they are running, a test is probably in progress: do
not stop them or Docker.

### Web app backend

`frontend/tool/backend.sh up` creates containers named `hlq-web-pg`, `-rustfs`,
`-livekit`, `-firebase` and `-api` on host ports 15439, 18080, 19000, 19099 and
17880-17882, from the images below. It uses the Firebase Auth emulator, never a
real project. `frontend/tool/seed.mjs` adds test people,
`frontend/tool/journey.mjs` walks a whole lesson in Chrome, and
`frontend/tool/backend.sh down` removes everything. It needs port 19000, so it
cannot run beside the temporary Android stack.

### Images used by the recipes

| Image | Used for | If it is missing |
|---|---|---|
| `halaqaty/api:phase11` | API runtime in the temporary stack (ffmpeg, qpdf). The recipe mounts a fresh binary over the old one | `docker build -f docker/api.Dockerfile -t halaqaty/api:phase11 .` |
| `rustfs/rustfs:1.1.0` | RustFS, Compose and temporary stack | Pulled automatically |
| `halaqaty-flutter-ci:local` | Linux integration tests; base of `flutter-tools` | See the build command below |
| `halaqaty-flutter-tools:local` | `halaqaty-dev-tools` | `docker compose build flutter-tools` |
| `ghcr.io/cirruslabs/flutter:stable` | Flutter fallback | Pulled automatically |
| `golangci/golangci-lint:v2.16.0` | Go lint at the CI version | Pulled automatically |
| `node:22-alpine` | Spectral | Pulled automatically |

`halaqaty-flutter-ci:local` has no Dockerfile in the repository. Build it with:

```powershell
@'
FROM ghcr.io/cirruslabs/flutter:stable
RUN apt-get update && apt-get install -y --no-install-recommends clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev xvfb && rm -rf /var/lib/apt/lists/*
'@ | docker build -t halaqaty-flutter-ci:local -
```

### Cache volumes used by the recipes

| Volume | Used for |
|---|---|
| `halaqaty-pub-cache` | Dart packages for `docker run` Flutter commands |
| `halaqaty-npm-cache` | Spectral |
| `halaqaty-go-mod-cache`, `halaqaty-go-build-cache` | Go lint in Docker |

### Tool versions: local and CI

| Tool | Local | CI |
|---|---|---|
| Flutter | 3.47.4 | 3.47.4 |
| Flutter in the Docker images | 3.44.0 | not used |
| golangci-lint | 1.64.8 | 2.16.0 |
| PostgreSQL | 18-alpine | 18-alpine |

The local golangci-lint is older than CI, so a local pass does not prove that
the CI lint job passes. To run the CI version from the repository root:

```powershell
docker run --rm -v "${PWD}/backend:/app" -v halaqaty-go-mod-cache:/go/pkg/mod -v halaqaty-go-build-cache:/root/.cache -w /app golangci/golangci-lint:v2.16.0 golangci-lint run ./...
```

### Check the environment

```powershell
docker compose --profile media ps -a
docker exec halaqaty-postgres pg_isready -U postgres -d halaqaty
(Invoke-WebRequest http://localhost:9000/health/ready -UseBasicParsing).StatusCode
(Invoke-WebRequest http://localhost:7880 -UseBasicParsing).StatusCode
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s emulator-5554 emu avd name
```

Expected: the four services are up and `halaqaty-rustfs-init` shows
`Exited (0)`; PostgreSQL accepts connections; both requests return 200; the
last command prints `Halaqaty_API35`.

## Authorized disposable Firebase Android integration

Karim grants standing authorization for the Halaqaty workspace and the Firebase project identified by this checkout's Android configuration, for local integration testing with **new disposable synthetic accounts only**. Within that scope, use the ignored repository `.firebase/service-account.json` read-only as the backend's `GOOGLE_APPLICATION_CREDENTIALS`; do not request permission again for each run. This does not authorize using, modifying, or deleting existing users, other projects, production resources, or changing Firebase configuration, and does not override platform approval controls. Use the existing ignored `.env` only for its intended local test token/session configuration; do not print or commit its contents. Never log credentials, tokens, session identifiers or private define content.

Before starting the backend, compare the Admin service account project ID, `mobile/android/app/google-services.json` project ID and app ID, and `DefaultFirebaseOptions.android` in `mobile/lib/firebase_options.dart`. Stop on mismatch; never guess the project. Supply the matching project ID as `FIREBASE_PROJECT_ID`, set `GOOGLE_APPLICATION_CREDENTIALS` to the absolute ignored file path in the backend process, and do not copy that file into Flutter or Docker images. See [Firebase test setup](../guides/firebase-livekit-testing-setup.md) and the [isolated Android stack recipe](ANDROID_DISPOSABLE_STACK.md) for the disposable database, media services, API process and cleanup. Never use the shared local `halaqaty` database. After verifying the project match as described below, set the backend process environment without printing either file:

```powershell
$env:GOOGLE_APPLICATION_CREDENTIALS = (Resolve-Path -LiteralPath '.firebase/service-account.json').Path
$env:FIREBASE_PROJECT_ID = (Get-Content -Raw -LiteralPath 'mobile/android/app/google-services.json' | ConvertFrom-Json).project_info.project_id
```

Run the following from the repository root **after** preparing that isolated stack, verifying its API `/health` returns 200, and ensuring one Android emulator and one integration process. Reuse the `$serial` selected by the stack setup (for example, `$serial = 'emulator-5554'`); never run a second emulator concurrently. The Android emulator reaches the local API at the exact fixture default `http://10.0.2.2:8080/api/v1`; do not point this fixture at a remote API. Verify the project and app IDs against the generated Android Firebase options before running. This command reads the Android public client key from its configuration without displaying it, creates a current-user-only temporary directory, and writes a private define file; it supplies no email/password pair. The test generates disposable accounts and registers cleanup. A successful run alone does not prove cleanup after interruption.

```powershell
$repoRoot = (Get-Location).Path
if ([string]::IsNullOrWhiteSpace($serial)) { throw 'Select the same healthy emulator serial used by the isolated stack.' }
$androidConfig = Get-Content -Raw -LiteralPath (Join-Path $repoRoot 'mobile/android/app/google-services.json') | ConvertFrom-Json
$adminConfig = Get-Content -Raw -LiteralPath (Join-Path $repoRoot '.firebase/service-account.json') | ConvertFrom-Json
$optionsText = Get-Content -Raw -LiteralPath (Join-Path $repoRoot 'mobile/lib/firebase_options.dart')
$androidOptions = [regex]::Match($optionsText, '(?s)static const FirebaseOptions android = FirebaseOptions\((.*?)\);').Groups[1].Value
$projectMatch = [regex]::Match($androidOptions, "projectId:\s*'([^']+)'")
$appMatch = [regex]::Match($androidOptions, "appId:\s*'([^']+)'")
$keyMatch = [regex]::Match($androidOptions, "apiKey:\s*'([^']+)'")
$client = @($androidConfig.client | Where-Object { $_.client_info.android_client_info.package_name -eq 'com.halaqaty.mobile' })
if ($client.Count -ne 1 -or !$projectMatch.Success -or !$appMatch.Success -or !$keyMatch.Success) { throw 'Android Firebase configuration is missing or ambiguous.' }
$publicKey = $client[0].api_key[0].current_key
if (!$publicKey -or $publicKey -ne $keyMatch.Groups[1].Value -or
    $adminConfig.project_id -ne $androidConfig.project_info.project_id -or
    $projectMatch.Groups[1].Value -ne $adminConfig.project_id -or
    $appMatch.Groups[1].Value -ne $client[0].client_info.mobilesdk_app_id) {
  throw 'Firebase project, Android app or client key mismatch; stop.'
}

$runDir = Join-Path $env:TEMP ('halaqaty-integration-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $runDir | Out-Null
$acl = Get-Acl -LiteralPath $runDir
$acl.SetAccessRuleProtection($true, $false)
$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
$rule = New-Object System.Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
$acl.AddAccessRule($rule)
Set-Acl -LiteralPath $runDir -AclObject $acl
$defineFile = Join-Path $runDir 'defines.json'
$runLog = Join-Path $runDir 'integration.log'
try {
  $defines = @{
    T024_DISPOSABLE_ANDROID = 'true'
    T024_FIREBASE_WEB_API_KEY = $publicKey
    T037_MEDIA_ENABLED = 'true'
    F001_DELETE_REGISTER = 'true'
  }
  [System.IO.File]::WriteAllText($defineFile, ($defines | ConvertTo-Json -Compress), [System.Text.UTF8Encoding]::new($false))
  Push-Location (Join-Path $repoRoot 'mobile')
  try {
    $expectedFiles = @(Get-ChildItem integration_test -Recurse -File -Filter '*_test.dart' | ForEach-Object { $_.FullName.Substring((Get-Location).Path.Length + 1).Replace('\', '/') })
    if (!$expectedFiles.Count) { throw 'No integration test files found.' }
    $loadedFiles = @{}; $passedCount = 0; $skipCount = 0; $success = $false; $failure = $false
    $runStartUtc = [DateTimeOffset]::UtcNow
    Write-Host "Run start UTC: $($runStartUtc.ToString('o'))"
    # Store only fixed, sanitized markers, never raw tool output.
    & flutter test integration_test/ -d $serial --no-pub -r expanded "--dart-define-from-file=$defineFile" 2>&1 | ForEach-Object {
      $line = $_.ToString()
      if ($line -match '\[E\]|Some tests failed') { $failure = $true }
      if ($line -match '(?:^|\s)~([0-9]+)(?:\s|:|$)') { $skipCount = [Math]::Max($skipCount, [int]$Matches[1]) }
      if ($line -match '\b[Ss]kip(ped)?\b') { $skipCount = [Math]::Max($skipCount, 1) }
      if ($line -match 'All tests passed!') { $success = $true }
      if ($line -match '^\s*\d+:\d+\s+\+([0-9]+)(?:\s|:|$)') { $passedCount = [Math]::Max($passedCount, [int]$Matches[1]) }
      if ($line.Replace('\', '/') -match 'loading\s+.*?(integration_test/[^\r\n:]+_test\.dart)') { $loadedFiles[$Matches[1]] = $true }
    }
    $testExit = $LASTEXITCODE
  } finally {
    $runEndUtc = [DateTimeOffset]::UtcNow
    Write-Host "Run end UTC: $($runEndUtc.ToString('o'))"
    Pop-Location
  }
  $missingFiles = @($expectedFiles | Where-Object { !$loadedFiles.ContainsKey($_) })
  "Files loaded: $($loadedFiles.Count)/$($expectedFiles.Count); passed: $passedCount; skipped: $skipCount; success marker: $success; failure marker: $failure; exit: $testExit" | Set-Content -LiteralPath $runLog
  if ($testExit -ne 0 -or $failure -or $skipCount -ne 0 -or !$success -or !$passedCount -or $missingFiles.Count) { throw 'Integration gate incomplete or failed; review safely before retrying.' }
  Write-Host "Flutter exit code: $testExit; files: $($loadedFiles.Count)/$($expectedFiles.Count); passed: $passedCount; skipped: $skipCount. No raw output was retained."
  Write-Host "Private log: $runLog"
} finally {
  Remove-Item -LiteralPath $defineFile -Force -ErrorAction SilentlyContinue
  $publicKey = $null; $defines = $null; $adminConfig = $null; $androidConfig = $null; $optionsText = $null
}
```

Check the private log safely: the verified baseline was all **28 integration files and 51 tests**, exit 0 and **zero skips/failures**. Check the current tree's file count and actual result; do not treat a partial, skipped, or aborted run as a clean gate. The log contains only fixed markers and an extracted numeric pass count, not raw tool output; failures require a separately scoped, safely redacted diagnosis. Remove the private run directory after verification; retain no credentials or account details.

On success, verify cleanup using Firebase Admin in the pinned project, restricted to synthetic fixtures created by this run, and remove only confirmed leftovers from that run. Use the run start/end UTC values recorded above, including any separately recorded interruption window. Use the existing Go Firebase Admin SDK in `backend` on the host, with `GOOGLE_APPLICATION_CREDENTIALS` set to the absolute host path `(Join-Path $repoRoot '.firebase/service-account.json')`, never the container path `/run/firebase.json`, and the explicit checked project ID. Iterate Auth `Users` in memory, filtering creation timestamps to that precise window and the exact fixture email schemas in the current `mobile/integration_test/` source (including `t024-<role>-<run-id>@example.com`, `t024-<test>-<role>-<random>@example.com`, and `f001-delete-<random>@example.com`). A time-and-pattern match is a candidate, not proof of ownership. Correlate it with run-specific evidence before acting. For each confirmed run-owned UID only, call Admin `GetUser` and recheck project, email and creation time, then `DeleteUser` and recheck that exact UID returns user-not-found. If ownership cannot be established, leave the candidate untouched and report the unresolved cleanup. Keep identities and raw Admin responses out of logs. If the run or signup is interrupted, cleanup callbacks may not execute or a response may be lost: verify the narrowly bounded run time and synthetic fixture identities before another run, and delete only identities established as belonging to that run. Never bulk-delete by prefix or act on pre-existing identities. The F-001 synthetic deletion path creates its own disposable user and must not be supplied another user's credentials. Clean up only this run's temporary API and isolated infrastructure using the linked stack recipe. Record counts and results, not identities, tokens or credentials.

## Flutter unit/widget tests, analyze, format (Docker fallback)

A local Flutter SDK exists (`C:\myPersonalData\programs\flutterSDK\flutter`,
3.47.4) with the Android SDK at `C:\Users\karim.fadel\AppData\Local\Android\Sdk`
— use it for builds, tests, and emulator runs. It is the same version CI uses.
The Docker fallback below has an older Flutter (3.44.0). Use it only when the
local SDK is unavailable, and do not treat it as a match for CI:

```powershell
docker run --rm -e FLUTTER_SUPPRESS_ANALYTICS=true -v "<repo-root>:/workspace" -v halaqaty-pub-cache:/root/.pub-cache -w /workspace/mobile ghcr.io/cirruslabs/flutter:stable <cmd>
```

- Image: `ghcr.io/cirruslabs/flutter:stable` (Flutter 3.44.0 / Dart 3.12.0).
- Run `flutter pub get` first. `build_runner` is currently a no-op (no
  `@riverpod` annotations).
- Wrap `<repo-root>` in quotes; keep the `halaqaty-pub-cache` volume so
  packages are not re-fetched per run.
- Token rule: pipe suite output to a file and grep failures — do not stream
  thousands of lines into the agent context.

## Flutter integration tests (current Android emulator first)

Use the existing Android emulator when it is already running and reachable.
This is the most useful local path for validating the real Android renderer,
Firebase/session startup, backend connectivity, touch targets, navigation, and
screenshots. It is not a substitute for the full integration gate: the run
still requires the configured backend and fixtures, and a screenshot review
does not prove every integration-test assertion.

### Start the project emulator

Use the permanent `Halaqaty_API35` AVD (Android 15, host GPU, 4 GB RAM, quick
boot). Start it without `-no-snapshot` or a software `-gpu` mode; both make runs
slower.

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd Halaqaty_API35 -port 5554
```

### Select the execution path

Use the Android path only when all of these checks pass:

```powershell
$adb = "C:\Users\<user>\AppData\Local\Android\Sdk\platform-tools\adb.exe"
$appPackage = "com.halaqaty.mobile"

& $adb start-server
& $adb devices -l
& $adb shell getprop sys.boot_completed
& $adb shell pm path $appPackage
```

Expected results are one device in `device` state, `1` for
`sys.boot_completed`, and an installed package path. If ADB, the emulator,
the package, or the backend is unavailable, use the Docker/Xvfb recipe below
for functional integration checks. Screenshot suites require the connected
Android device/emulator and remain unrun until it is available.

For the Halaqaty Android emulator, the default development API URL is
`http://10.0.2.2:8080/api/v1`. Start exactly one temporary API dispatcher and
verify the host API before launching the app:

```powershell
Invoke-WebRequest http://localhost:8080/health -UseBasicParsing
```

If the app was built with another API URL, rebuild or launch it with the
matching `--dart-define=API_BASE_URL=...`. `localhost` inside the Android
emulator refers to the emulator itself, not the Windows host.

### Autonomous Android run, screenshot, and log workflow

Run from the repository root. Keep one output directory per run and never
write Firebase tokens, session IDs, or other fixture secrets into its logs.

```powershell
$adb = "C:\Users\<user>\AppData\Local\Android\Sdk\platform-tools\adb.exe"
$appPackage = "com.halaqaty.mobile"
$runDir = Join-Path (Get-Location) ("artifacts\android-integration-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
New-Item -ItemType Directory -Force $runDir | Out-Null

# Start from a known app state without clearing users, Firebase data, or app data.
& $adb shell am force-stop $appPackage
& $adb shell monkey -p $appPackage 1 | Out-File (Join-Path $runDir "launch.txt")
Start-Sleep -Seconds 3

# Capture the initial screen and inspectable Flutter/UI hierarchy.
& $adb exec-out screencap -p > (Join-Path $runDir "01-start.png")
& $adb shell uiautomator dump /sdcard/window.xml | Out-File (Join-Path $runDir "uiautomator-dump.txt")
& $adb shell cat /sdcard/window.xml | Out-File (Join-Path $runDir "01-start.xml")

# Perform one interaction at a time, then capture the resulting state.
& $adb shell input tap <x> <y>
& $adb exec-out screencap -p > (Join-Path $runDir "02-after-tap.png")
& $adb shell input text "<url-encoded-text>"
& $adb shell input keyevent ENTER
& $adb exec-out screencap -p > (Join-Path $runDir "03-after-submit.png")

# Save app-only diagnostics plus the crash buffer.
$appPid = (& $adb shell pidof $appPackage).Trim()
if ($appPid) {
  & $adb logcat -d --pid=$appPid -v threadtime | Out-File (Join-Path $runDir "app.log")
}
& $adb logcat -d -b crash -v threadtime | Out-File (Join-Path $runDir "crash.log")
```

For a real integration test, run the test file on the connected Android
device and retain the same screenshot/log collection around the journey:

```powershell
Set-Location mobile
flutter test integration_test/<file>.dart -d emulator-5554
# UX screenshot matrix: Home, Circles, Profile, and offline error in RTL/LTR.
flutter test integration_test/ux_visual_journey_test.dart -d emulator-5554
```

During feature work, select only the integration files covering changed flows.
Run them sequentially on one emulator, with no concurrent `flutter test`
process. Record an unavailable emulator or backend as an unrun focused gate
and continue independent work. CI runs the full functional integration suite;
its result is still required before merge. A failure in another flow does not
turn a focused run into a failure or a pass of the full suite.

The UX matrix uses deterministic fixtures and emits named screenshots such as
`ux_home_rtl`, `ux_circles_ltr`, `ux_profile_rtl`, and `ux_error_ltr` through
the integration-test screenshot channel. Keep the emulator/device run as the
visual evidence source; the test must still pass its widget assertions.

When the test fails, classify the evidence before changing code:

- `DioExceptionType.connectionError` with no HTTP status: backend address,
  host binding, emulator routing, firewall, or API process problem.
- HTTP `401`/`403`: Firebase/session fixture or authorization problem, not an
  emulator transport failure.
- `FATAL EXCEPTION`, `AndroidRuntime`, or a non-empty crash buffer: Android
  process crash; preserve the complete app and crash logs.
- A screenshot-only visual defect with no app error: UI/UX regression; attach
  the screenshot and the exact interaction sequence.
- Repeated system messages such as Wi-Fi, satellite, emulator GPU, or
  `system_server` diagnostics: record them separately unless they correlate
  with the app failure.

Do not use coordinate taps as a permanent test assertion when a semantic
Flutter finder or integration-test action can express the behavior. Use
coordinates only for exploratory black-box checks or when validating the
actual touch target. Review screenshots in both expected RTL/LTR states where
the tested flow supports them.

## Flutter integration tests (Linux scaffold + xvfb)

This path covers functional integration tests only. The workflow intentionally
excludes the account deletion, UX journey, and Wave 0–2 screenshot suites; run those locally on the
connected Android device/emulator using the existing device instructions above
and screenshot drivers. GitHub Actions does not start an emulator for them.
See [GitHub Actions test workflows](../deployment/GITHUB_ACTIONS.md) for the
suite list and exact local commands.

Use this path when no healthy Android emulator is available, when the test
needs a deterministic Linux runner. It validates integration behavior but
does not validate Android-specific rendering, Android back navigation, or
emulator network routing.

1. Use the locally built image `halaqaty-flutter-ci:local`
   (cirruslabs/flutter:stable + `clang cmake ninja-build pkg-config
   libgtk-3-dev libsecret-1-dev xvfb`; build command in
   [Images used by the recipes](#images-used-by-the-recipes)).
2. Copy `mobile/` into a temporary directory outside the checkout. In that
   copy, run `flutter create --platforms=linux --project-name halaqaty_mobile .`.
   Restore any overwritten application/configuration files from the checkout
   (including `lib/main.dart`, `analysis_options.yaml`, and existing tests).
   Keep the generated Linux scaffold only in the temporary copy; never delete
   or replace the checkout's application files to prepare this gate.
3. Run each file sequentially, up to 3 retries each (batch launches flake on
   the debug connection):
   `xvfb-run -a flutter test integration_test/<file> -d linux`

Practical traps when reproducing the Linux gate from a Windows checkout:

- Delete `linux/flutter/ephemeral/` and `.dart_tool/` in the container copy
  before `flutter pub get`/`flutter test` — the checkout's plugin symlinks
  were created on Windows and the Linux tool fails with
  `Cannot create link ... .plugin_symlinks/<plugin> (OS Error: File exists)`.
- Do not bind-mount the Windows checkout for the build; the first Linux build
  on a mounted volume can exceed 30 minutes. `docker cp` the project into a
  long-lived container (`docker create ... sleep infinity`) and reuse its
  `build/` cache across iterations; keep `halaqaty-pub-cache` mounted.
- Screenshot suites (`wave*_visual_test.dart`, `ux_visual_journey_test.dart`,
  `account_deletion_visual_test.dart`) can never pass on Linux:
  `takeScreenshot` throws `MissingPluginException (captureScreenshot)`. Run
  them on `emulator-5554` only. If the emulator shows `offline` and relaunch
  fails with `Running multiple emulators with the same AVD`, kill stuck
  `emulator.exe`/`qemu-system-x86_64.exe` processes, delete `*.lock` under
  `%USERPROFILE%\.android\avd\<avd>.avd\`, then restart `adb` and relaunch.

Real-stack fixtures must be configured before the run; a skipped fixture is
not a passing gate. `chat_direct_flow_test.dart` needs four distinct isolated
accounts with `T064_{TEACHER,STUDENT,SUPERVISOR,OPERATOR}_{TOKEN,SESSION,USER_ID}`.
The operator performs role changes without attempting forbidden self-role
changes. `chat_media_flow_test.dart` needs
`T052_{MEMBER,OUTSIDER}_{TOKEN,SESSION,USER_ID}`. Configure `T064_API_BASE_URL`
and `T052_API_BASE_URL` to the API with chat media enabled and a versioned
RustFS bucket. Real queue tests also need their `T048_*` and `T062_*` fixtures
and the API's configured LiveKit service. Use disposable accounts so existing
memberships and rolling upload quotas cannot contaminate the results. Never
print fixture tokens or session identifiers in gate logs.

Run only one API dispatcher against the fixture database. Multiple local API
processes have separate in-memory WebSocket hubs and can consume each other's
outbox events, causing targeted realtime checks to time out despite successful
REST requests. Stop only a verified temporary API process before the gate;
never stop an unrelated service or weaken the realtime assertions.

## Real-server tests on Linux

Runs `teacher_round_journey_test.dart` and `livekit_media_session_test.dart`
against a real API, database, and LiveKit. Accounts come from the Firebase Auth
emulator, so nothing touches the real Firebase project. No port of the computer
is used, so a server already running on 8080 is not disturbed.

It needs `halaqaty-postgres` running and the `halaqaty-flutter-tools:local`
image. Run from the repository root:

```powershell
docker exec halaqaty-postgres createdb -U postgres halaqaty_real_tests
$env:DATABASE_URL = "postgres://postgres:postgres@localhost:5432/halaqaty_real_tests?sslmode=disable"
migrate -path backend/migrations -database $env:DATABASE_URL up
$env:CGO_ENABLED = "0"; $env:GOOS = "linux"; go -C backend build -o bin/api-linux ./cmd/api
Remove-Item Env:GOOS, Env:CGO_ENABLED, Env:DATABASE_URL
docker run -d --name halaqaty-real-tests --network halaqaty-dev_default -v "${PWD}:/src:ro" -v halaqaty-pub-cache:/root/.pub-cache -e "DATABASE_URL=postgres://postgres:postgres@halaqaty-postgres:5432/halaqaty_real_tests?sslmode=disable" --entrypoint sleep halaqaty-flutter-tools:local infinity
docker run -d --name halaqaty-real-tests-livekit --network container:halaqaty-real-tests livekit/livekit-server:v1.14.1 --dev --bind 127.0.0.1
docker exec halaqaty-real-tests sh -c "tr -d '\r' < /src/mobile/tool/real_server_tests.sh > /tmp/run.sh && bash /tmp/run.sh"
```

The last line also removes Windows line endings. Repeat only that line after changing app code. After changing the server,
clean up and start again. Clean up:

```powershell
docker rm -f halaqaty-real-tests-livekit halaqaty-real-tests
docker exec halaqaty-postgres dropdb -U postgres halaqaty_real_tests
```

The setup lives in
[`real_server_tests.sh`](../../../mobile/tool/real_server_tests.sh). The
`dataChannelCloseFailed` lines during the LiveKit test come from the LiveKit
client and are harmless.

## Spectral (OpenAPI lint) via Docker

```powershell
docker run --rm -v "<repo-root>:/workspace" -v halaqaty-npm-cache:/root/.npm -w /workspace node:22-alpine npx --yes @stoplight/spectral-cli lint docs/contracts/openapi.yaml --ruleset .spectral.yaml
```

## Focused / single-package test examples

Focused targets are for fast iteration only — they apply `-run` filters and
are NOT gates. Gates run unfiltered (`make test` / `test-contract` /
`test-integration` / `coverage`).

```powershell
# Backend: one package
cd backend; go test -short ./internal/auth
# Backend: single test by name
cd backend; go test -run TestName ./internal/auth
# Backend: feature-001 scoped dev subsets (not gates; needs DATABASE_URL for integration)
cd backend; make test-feature-001-unit
cd backend; make test-feature-001-contract
cd backend; make test-feature-001-integration

# Mobile: one widget test dir or single file
cd mobile; flutter test test/widget/auth
cd mobile; flutter test test/widget/auth/some_test.dart
```

Contract tests run with `-tags=contract`; integration tests use
`-tags=integration`. Feature-001 targets add a `-run` regex filter
(`Auth|Profile|CircleAssignRole|ResponseSafety` /
`AuthFlow|ProfileFlow|CircleRoleAccess|RateLimitPolicy|PasswordStorageSafety`)
— never mirror filtered subsets as gates or use them as coverage evidence.
