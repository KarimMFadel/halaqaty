#!/usr/bin/env bash
# A throwaway backend for the web app: PostgreSQL, object storage, LiveKit, the
# Firebase Auth emulator and the API, in containers named hlq-web-*. It shares
# nothing with the development database or the real Firebase project.
#
#   tool/backend.sh up      start it, API on http://127.0.0.1:18080
#   tool/backend.sh api     rebuild and restart only the API
#   tool/backend.sh down    remove it with all its data
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/../.."
root=$(pwd -W 2>/dev/null || pwd)

pod=hlq-web-pg # The other containers share its network, so 127.0.0.1 is the same place inside and outside.
db='postgres://web:web@127.0.0.1:5432/web?sslmode=disable'
binary=backend/bin/api-web-linux
rustfs=rustfs/rustfs:1.1.0@sha256:2b7ab5b97481d4670de29826b09999ec809ad94e1825cec39642023477742620 # same pin as docker-compose.yml

down() {
  docker rm -f hlq-web-api hlq-web-firebase hlq-web-livekit hlq-web-rustfs "$pod" >/dev/null 2>&1 || true
}

wait_for() {
  for _ in $(seq 60); do
    curl -s --max-time 2 "$1" >/dev/null && return
    sleep 1
  done
  echo "$1 did not answer" >&2
  return 1
}

build_api() {
  (cd backend && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o ../"$binary" ./cmd/api)
}

start_api() {
  docker rm -f hlq-web-api >/dev/null 2>&1 || true
  # The emulator never checks this credential.
  docker run -d --name hlq-web-api --network "container:$pod" --entrypoint /bin/sh \
    -v "$root/$binary:/usr/local/bin/halaqaty-api:ro" \
    -e DATABASE_URL="$db" -e FIREBASE_PROJECT_ID=demo-halaqaty \
    -e FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:19099 -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/none.json \
    -e SESSION_MEDIA_ROOM_HMAC_KEY="$(head -c32 /dev/urandom | base64)" \
    -e CLOSED_EMAIL_KEY="$(head -c32 /dev/urandom | base64)" \
    -e LIVEKIT_ENDPOINT=ws://127.0.0.1:17880 -e LIVEKIT_API_KEY=devkey -e LIVEKIT_API_SECRET=secret \
    -e CHAT_MEDIA_ENDPOINT=127.0.0.1:19000 -e CHAT_MEDIA_USE_SSL=false -e CHAT_MEDIA_BUCKET=web \
    -e CHAT_MEDIA_ACCESS_KEY_ID=webweb -e CHAT_MEDIA_SECRET_ACCESS_KEY=webwebweb \
    -e AUTH_WS_MAX_CONNECTIONS_PER_USER=10 \
    halaqaty/api:phase11 -c 'echo "{\"type\":\"authorized_user\",\"client_id\":\"none\",\"client_secret\":\"none\",\"refresh_token\":\"none\"}" >/tmp/none.json; exec /usr/local/bin/halaqaty-api' >/dev/null
  wait_for http://127.0.0.1:18080/health
}

up() {
  down
  build_api &
  local build=$!
  docker run -d --name "$pod" -e POSTGRES_USER=web -e POSTGRES_PASSWORD=web -e POSTGRES_DB=web \
    -p 127.0.0.1:15439:5432 -p 127.0.0.1:18080:8080 -p 127.0.0.1:19000:19000 -p 127.0.0.1:19099:19099 \
    -p 127.0.0.1:17880:17880 -p 127.0.0.1:17881:17881 -p 127.0.0.1:17882:17882/udp \
    postgres:18-alpine >/dev/null
  docker run -d --name hlq-web-rustfs --network "container:$pod" \
    -e RUSTFS_ACCESS_KEY=webweb -e RUSTFS_SECRET_KEY=webwebweb -e RUSTFS_ADDRESS=:19000 \
    -e RUSTFS_CONSOLE_ENABLE=false -e RUSTFS_OBS_LOG_DIRECTORY= -e RUSTFS_CORS_ALLOWED_ORIGINS="*" "$rustfs" >/dev/null
  docker run -d --name hlq-web-livekit --network "container:$pod" livekit/livekit-server:v1.14.1 --config-body '
port: 17880
bind_addresses: ["0.0.0.0"]
rtc: {tcp_port: 17881, udp_port: 17882, use_external_ip: false, node_ip: 127.0.0.1}
keys: {devkey: secret}
webhook: {api_key: devkey, urls: ["http://127.0.0.1:8080/api/v1/webhooks/livekit"]}
' --dev >/dev/null
  docker run -d --name hlq-web-firebase --network "container:$pod" --entrypoint /bin/sh halaqaty-flutter-tools:local -c '
mkdir -p /tmp/fb && cd /tmp/fb &&
echo "{\"emulators\":{\"auth\":{\"host\":\"0.0.0.0\",\"port\":19099},\"ui\":{\"enabled\":false}}}" >firebase.json &&
exec firebase emulators:start --only auth --project demo-halaqaty' >/dev/null
  until docker exec "$pod" pg_isready -h 127.0.0.1 -U web -d web >/dev/null 2>&1; do sleep 0.5; done
  migrate -path backend/migrations -database 'postgres://web:web@127.0.0.1:15439/web?sslmode=disable' up
  docker run --rm --network "container:$pod" --entrypoint /bin/sh "$rustfs" -c \
    'until curl -fsS http://127.0.0.1:19000/health/ready >/dev/null 2>&1; do sleep 1; done; rc alias set s http://127.0.0.1:19000 webweb webwebweb && rc bucket create --ignore-existing s/web && rc bucket version enable s/web' >/dev/null
  wait_for http://127.0.0.1:19099
  wait "$build"
  start_api
  echo 'API: http://127.0.0.1:18080'
}

case "${1:-}" in
  up) up ;;
  api) build_api; start_api ;;
  down) down ;;
  *) echo "usage: $0 up|api|down" >&2; exit 2 ;;
esac
