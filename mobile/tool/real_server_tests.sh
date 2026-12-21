#!/usr/bin/env bash
# Runs the real-server integration tests inside a throwaway container.
# Setup and cleanup: "Real-server tests on Linux" in
# docs/engineering/development/LOCAL_ENVIRONMENT_RUNBOOKS.md
set -euo pipefail

: "${DATABASE_URL:?Set DATABASE_URL to a throwaway database}"

export DEBIAN_FRONTEND=noninteractive
export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099

install_desktop_services() {
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends \
    dbus network-manager pulseaudio pulseaudio-utils >/dev/null
  # The LiveKit client asks NetworkManager whether there is a network.
  printf '[main]\nplugins=keyfile\n[keyfile]\nunmanaged-devices=*\n' \
    >/etc/NetworkManager/NetworkManager.conf
  mkdir -p /run/dbus
  dbus-daemon --system --fork
  NetworkManager
  # A silent microphone, so that audio can be published.
  pulseaudio --exit-idle-time=-1 -D 2>/dev/null
  pactl load-module module-null-sink sink_name=silence >/dev/null
}

start_firebase_emulator() {
  mkdir -p /tmp/firebase
  cd /tmp/firebase
  echo '{"emulators":{"auth":{"host":"127.0.0.1","port":9099},"ui":{"enabled":false}}}' \
    >firebase.json
  firebase emulators:start --only auth --project demo-halaqaty >firebase.log 2>&1 &
}

start_api() {
  # The Firebase emulator never checks this credential.
  echo '{"type":"authorized_user","client_id":"none","client_secret":"none","refresh_token":"none"}' \
    >/tmp/no-credential.json
  GOOGLE_APPLICATION_CREDENTIALS=/tmp/no-credential.json \
    FIREBASE_PROJECT_ID=demo-halaqaty \
    SESSION_MEDIA_ROOM_HMAC_KEY="$(head -c32 /dev/urandom | base64)" \
    LIVEKIT_ENDPOINT=ws://127.0.0.1:7880 \
    LIVEKIT_API_KEY=devkey LIVEKIT_API_SECRET=secret \
    /src/backend/bin/api-linux >/tmp/api.log 2>&1 &
}

wait_for() {
  for _ in $(seq 60); do
    curl -sf "$1" >/dev/null && return
    sleep 1
  done
  echo "$1 did not answer; see /tmp/api.log and /tmp/firebase/firebase.log" >&2
  return 1
}

copy_app() {
  mkdir -p /app/mobile
  tar -C /src/mobile -cf - --exclude=./build --exclude=./.dart_tool \
    --exclude=./linux/flutter/ephemeral --exclude=./android . |
    tar -xf - -C /app/mobile
}

if ! curl -sf http://127.0.0.1:8080/health >/dev/null; then
  install_desktop_services
  start_firebase_emulator
  start_api
  wait_for http://127.0.0.1:9099
  wait_for http://127.0.0.1:8080/health
fi
copy_app
cd /app/mobile
flutter pub get >/dev/null
for test_file in teacher_round_journey_test.dart livekit_media_session_test.dart; do
  # Newer compilers reject a warning inside a plugin's bundled code.
  CXXFLAGS=-Wno-error=deprecated-literal-operator \
    xvfb-run -a flutter test "integration_test/$test_file" -d linux --no-pub
done
