# Disposable Android integration stack

This is a local test stack, not a deployment. It uses real Firebase services;
the disposable database and object store do not make Firebase state disposable.
Use only the authorized local integration flow and test identities. Follow
[Local Environment Runbooks](LOCAL_ENVIRONMENT_RUNBOOKS.md) for the standing
authorization, Firebase app ID/client key comparison before tests, device
checks, test commands, and evidence rules. Run one
emulator and one integration process at a time.

From the repository root in a fresh private PowerShell session, with Docker Desktop,
Go, `migrate.exe`, ADB, the image
`halaqaty/api:phase11` (runtime includes ffmpeg and qpdf), and an already
running emulator available. The three host ports below must be free. Never
print or commit credentials, container inspection output, or command history
containing secrets. Docker administrators can inspect container environments.
The local Firebase service account must be readable by the runtime's nonroot
user; do not change its repository permissions or copy it into an image.

```powershell
$ErrorActionPreference = 'Stop'
$repo = (Get-Location).Path
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$serial = 'emulator-5554' # select the one healthy emulator for this run
$migrate = (Get-Command migrate.exe -ErrorAction Stop).Source
$serviceAccount = Join-Path $repo '.firebase\service-account.json'
$mobileConfig = Join-Path $repo 'mobile\android\app\google-services.json'
$project = (Get-Content -Raw $serviceAccount | ConvertFrom-Json).project_id
$mobileProject = (Get-Content -Raw $mobileConfig | ConvertFrom-Json).project_info.project_id
if (!$project -or $project -ne $mobileProject) { throw 'Firebase project mismatch; stop.' }
if ((& $adb -s $serial shell getprop sys.boot_completed).Trim() -ne '1') { throw 'Emulator unavailable.' }
if ((& $adb -s $serial reverse --list) -match 'tcp:19000') { throw 'Existing reverse mapping; select a free emulator.' }

$reverseCreated = $false
$rustfsImage = 'rustfs/rustfs:1.1.0@sha256:2b7ab5b97481d4670de29826b09999ec809ad94e1825cec39642023477742620' # same pin as docker-compose.yml
$id = [guid]::NewGuid().ToString('N').Substring(0, 12)
$network = "hlq-android-$id"; $pg = "$network-pg"; $lk = "$network-lk"
$rustfs = "$network-rustfs"; $api = "$network-api"; $db = "uitest_$id"
$binary = Join-Path $env:TEMP "$network-api-linux"
function New-RandomHex { param([int]$Count = 24) $b = New-Object byte[] $Count; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); return [BitConverter]::ToString($b).Replace('-', '').ToLowerInvariant() }
$env:POSTGRES_USER = 'uitest'; $env:POSTGRES_PASSWORD = New-RandomHex
$env:POSTGRES_DB = $db
$env:RUSTFS_ACCESS_KEY = "test$id"; $env:RUSTFS_SECRET_KEY = New-RandomHex
$env:CHAT_MEDIA_ACCESS_KEY_ID = $env:RUSTFS_ACCESS_KEY
$env:CHAT_MEDIA_SECRET_ACCESS_KEY = $env:RUSTFS_SECRET_KEY
$env:CHAT_MEDIA_BUCKET = 'uitest'; $env:CHAT_MEDIA_ENDPOINT = '127.0.0.1:19000'
$bytes = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$env:SESSION_MEDIA_ROOM_HMAC_KEY = [Convert]::ToBase64String($bytes)
$env:FIREBASE_PROJECT_ID = $project; $env:GOOGLE_APPLICATION_CREDENTIALS = '/run/firebase.json'
$env:LIVEKIT_ENDPOINT = 'ws://127.0.0.1:7880'; $env:LIVEKIT_API_KEY = 'devkey'; $env:LIVEKIT_API_SECRET = 'secret'
$hostDb = "postgres://uitest:$($env:POSTGRES_PASSWORD)@127.0.0.1:15438/$($db)?sslmode=disable"
$env:DATABASE_URL = "postgres://uitest:$($env:POSTGRES_PASSWORD)@127.0.0.1:5432/$($db)?sslmode=disable"

docker network create $network | Out-Null
if ($LASTEXITCODE) { throw 'Network creation failed.' }
docker run -d --rm --name $pg --network $network -p 127.0.0.1:15438:5432 -p 127.0.0.1:8080:8080 -p 127.0.0.1:19000:19000 -e POSTGRES_USER -e POSTGRES_PASSWORD -e POSTGRES_DB postgres:18-alpine | Out-Null
if ($LASTEXITCODE) { throw 'PostgreSQL start failed.' }
for ($i = 0; $i -lt 30; $i++) {
  docker exec $pg pg_isready -h 127.0.0.1 -U uitest -d $db *> $null
  if ($LASTEXITCODE -eq 0) { break }; Start-Sleep -Seconds 1
}
if ($LASTEXITCODE) { throw 'PostgreSQL not ready.' }
& $migrate -path backend/migrations -database $hostDb up
if ($LASTEXITCODE) { throw 'Migration failed.' }
docker run -d --rm --name $lk --network "container:$pg" livekit/livekit-server:v1.14.1 --dev --bind 127.0.0.1 | Out-Null
if ($LASTEXITCODE) { throw 'LiveKit start failed.' }
docker run -d --rm --name $rustfs --network "container:$pg" -e RUSTFS_ACCESS_KEY -e RUSTFS_SECRET_KEY -e RUSTFS_ADDRESS=:19000 -e RUSTFS_CONSOLE_ENABLE=false -e RUSTFS_OBS_LOG_DIRECTORY= $rustfsImage | Out-Null
if ($LASTEXITCODE) { throw 'RustFS start failed.' }
# Retry while RustFS starts. The shell expands credentials inside the container.
docker run --rm --network "container:$pg" -e RUSTFS_ACCESS_KEY -e RUSTFS_SECRET_KEY --entrypoint /bin/sh $rustfsImage -c 'i=0; until curl -fsS http://127.0.0.1:19000/health/ready >/dev/null 2>&1; do i=$((i+1)); [ "$i" -ge 30 ] && exit 1; sleep 1; done; rc alias set local http://127.0.0.1:19000 "$RUSTFS_ACCESS_KEY" "$RUSTFS_SECRET_KEY" >/dev/null && rc bucket create local/uitest && rc bucket version enable local/uitest'
if ($LASTEXITCODE) { throw 'Bucket setup failed.' }
& $adb -s $serial reverse tcp:19000 tcp:19000
if ($LASTEXITCODE) { throw 'ADB reverse failed.' }
$reverseCreated = $true
$env:CGO_ENABLED = '0'; $env:GOOS = 'linux'; $env:GOARCH = 'amd64'
Push-Location backend
try { go build -o $binary ./cmd/api; if ($LASTEXITCODE) { throw 'API build failed.' } } finally { Pop-Location }
docker run -d --rm --name $api --network "container:$pg" --mount "type=bind,source=$binary,target=/usr/local/bin/halaqaty-api,readonly" --mount "type=bind,source=$serviceAccount,target=/run/firebase.json,readonly" -e DATABASE_URL -e FIREBASE_PROJECT_ID -e GOOGLE_APPLICATION_CREDENTIALS -e SESSION_MEDIA_ROOM_HMAC_KEY -e LIVEKIT_ENDPOINT -e LIVEKIT_API_KEY -e LIVEKIT_API_SECRET -e CHAT_MEDIA_ENDPOINT -e CHAT_MEDIA_ACCESS_KEY_ID -e CHAT_MEDIA_SECRET_ACCESS_KEY -e CHAT_MEDIA_BUCKET halaqaty/api:phase11 | Out-Null
if ($LASTEXITCODE) { throw 'API start failed.' }
$healthy = $false
for ($i = 0; $i -lt 30; $i++) {
  try {
    $response = Invoke-WebRequest http://127.0.0.1:8080/health -UseBasicParsing -TimeoutSec 1
    if ($response.StatusCode -eq 200) { $healthy = $true; break }
  } catch { }
  Start-Sleep -Seconds 1
}
if (!$healthy) { throw 'API health check failed.' }
```

Before any tests, complete the Android app ID and client key comparison in the
linked runbook. The project comparison above is only one part of that check.
Confirm the health response is HTTP 200 before running tests. `10.0.2.2:8080`
reaches the API from the emulator; the reverse mapping makes the presigned
object-store `127.0.0.1:19000` endpoint reachable from that emulator. This
setup does not expose LiveKit media ports to the emulator, so it does not by
itself establish a real media session. Health alone does not establish the
integration gate. If bucket initialization times out, inspect the service
without exposing credentials.

After the run, or after any failed step, clean up **only** this session's
resources, using the same PowerShell variables. If the session was lost, first
identify the exact names created by this run; never use broad prune commands.

```powershell
if ($reverseCreated) { & $adb -s $serial reverse --remove tcp:19000 }
docker stop $api $rustfs $lk $pg 2>$null
docker network rm $network
Remove-Item -LiteralPath $binary -ErrorAction SilentlyContinue
Remove-Item Env:POSTGRES_USER,Env:POSTGRES_PASSWORD,Env:POSTGRES_DB,Env:RUSTFS_ACCESS_KEY,Env:RUSTFS_SECRET_KEY,Env:CHAT_MEDIA_ACCESS_KEY_ID,Env:CHAT_MEDIA_SECRET_ACCESS_KEY,Env:CHAT_MEDIA_BUCKET,Env:CHAT_MEDIA_ENDPOINT,Env:SESSION_MEDIA_ROOM_HMAC_KEY,Env:FIREBASE_PROJECT_ID,Env:GOOGLE_APPLICATION_CREDENTIALS,Env:LIVEKIT_ENDPOINT,Env:LIVEKIT_API_KEY,Env:LIVEKIT_API_SECRET,Env:DATABASE_URL,Env:CGO_ENABLED,Env:GOOS,Env:GOARCH -ErrorAction SilentlyContinue
$hostDb = $null; $bytes = $null
```

Containers use `--rm` and no named volumes; stopping PostgreSQL removes this
run's database and stopping RustFS removes its bucket. Firebase test identities
and any Firebase-side effects require their own authorized handling. Verify
the named containers, network, temporary binary, and reverse mapping are gone.
