#!/usr/bin/env bash
# Rehearses backup.sh and restore_chat_files.sh on a development computer:
#   bash docs/engineering/deployment/backup_rehearsal.sh <Linux build of backend/cmd/api>
#
# One throwaway container plays the server. It has its own Docker, its own
# journal, the Compose file of DEPLOYMENT.md, and a second RustFS that plays the
# backup storage. It publishes no port and uses no volume of the project.
# `date` is shifted inside it, so many nights pass in a few minutes.
set -euo pipefail

name=halaqaty-backup-rehearsal
if [ "${1:-}" != inside ]; then
  binary=${1:?path of the API binary}
  root=$(git rev-parse --show-toplevel); cd "$root"
  export MSYS_NO_PATHCONV=1
  trap 'docker rm -fv $name > /dev/null 2>&1 || true; docker rmi $name:tmp > /dev/null 2>&1 || true' EXIT
  docker build -q -t $name:tmp - > /dev/null <<'IMAGE'
FROM rclone/rclone:1.76.1 AS rclone
FROM docker:29-cli AS docker
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      systemd docker.io curl ca-certificates iptables python3 && rm -rf /var/lib/apt/lists/*
COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/
COPY --from=docker /usr/local/libexec/docker/cli-plugins/docker-compose /usr/local/libexec/docker/cli-plugins/
IMAGE
  docker run -d --privileged --name $name -v /var/lib/docker -v /var/run/docker.sock:/outer.sock $name:tmp sleep infinity > /dev/null
  docker exec $name mkdir -p /app/src
  tar c docs/engineering/deployment backend/migrations | docker exec -i $name tar x -C /app/src
  docker exec $name find /app/src -type f -exec sed -i 's/\r$//' {} +   # a Windows checkout
  docker exec -i $name sh -c 'cat > /app/halaqaty-api && chmod +x /app/halaqaty-api' < "$binary"
  docker exec $name bash /app/src/docs/engineering/deployment/backup_rehearsal.sh inside
  exit
fi

# ---- inside the throwaway server ----
scripts=/app/src/docs/engineering/deployment
passed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { echo "FAIL $1"; exit 1; }
# check NAME WANTED GOT
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: wanted [${2:0:200}], got [${3:0:200}]"; fi; }
section() { echo; echo "== $1"; }

section "Server"
mkdir -p /run/systemd/journal /var/log/journal /etc/systemd/journald.conf.d
systemd-machine-id-setup > /dev/null 2>&1
sed -n '/^# \/etc\/systemd\/journald.conf.d\/halaqaty.conf/,/^```/p' $scripts/DEPLOYMENT.md | grep -v '^```' \
  > /etc/systemd/journald.conf.d/halaqaty.conf
/lib/systemd/systemd-journald > /dev/null 2>&1 &
dockerd > /var/log/dockerd.log 2>&1 &
for _ in $(seq 60); do docker info > /dev/null 2>&1 && break; sleep 1; done
# Only to read the images that this computer already has.
DOCKER_HOST=unix:///outer.sock docker save rustfs/rustfs:1.1.0 postgres:18-alpine debian:bookworm-slim | docker load -q > /dev/null
cd /app
sed -n '/^# \/app\/docker-compose.yml/,/^```/p' $scripts/DEPLOYMENT.md | grep -v '^```' > docker-compose.yml
# A loaded image has no registry digest.
sed -i 's/\(rustfs\/rustfs:1.1.0\)@sha256:[0-9a-f]*/\1/' docker-compose.yml
mkdir -p /build && cp halaqaty-api /build/
printf 'FROM debian:bookworm-slim\nCOPY halaqaty-api /usr/local/bin/halaqaty-api\nENTRYPOINT ["/usr/local/bin/halaqaty-api"]\n' \
  | docker build -q -t halaqaty/api:rehearsal -f - /build > /dev/null
touch firebase-service-account.json nginx.conf cloudflare-ips.conf
cat > .env <<'SETTINGS'
API_TAG=rehearsal
SERVER_PUBLIC_IP=203.0.113.10
DB_PASSWORD=dummy
FIREBASE_PROJECT_ID=dummy
METRICS_TOKEN=dummy
LIVEKIT_API_KEY=dummy
LIVEKIT_API_SECRET=dummy
SESSION_MEDIA_ROOM_HMAC_KEY=dummy
RUSTFS_ACCESS_KEY=rehearsal
RUSTFS_SECRET_KEY=rehearsal-dummy
ERASED_LIST_EXPORT_ENDPOINT=dummy
ERASED_LIST_EXPORT_ACCESS_KEY_ID=dummy
ERASED_LIST_EXPORT_SECRET_ACCESS_KEY=dummy
BACKUP_PING_URL=http://127.0.0.1:8099/ping
SETTINGS
chmod 600 .env
ln -s src/docs/engineering/deployment/backup.sh backup.sh
docker compose config --quiet
start_stores() { docker compose up -d --wait postgres rustfs > /dev/null 2>&1; docker compose up rustfs-init > /dev/null 2>&1; }
start_stores

docker run -d --name storage -p 127.0.0.1:9100:9000 -e RUSTFS_ACCESS_KEY=backup -e RUSTFS_SECRET_KEY=backup-dummy \
  -e RUSTFS_CONSOLE_ENABLE=false rustfs/rustfs:1.1.0 > /dev/null
mkdir -p ~/.config/rclone
cat > ~/.config/rclone/rclone.conf <<'REMOTE'
[hetzner]
type = s3
provider = Other
endpoint = http://127.0.0.1:9100
access_key_id = backup
secret_access_key = backup-dummy
REMOTE
for _ in $(seq 30); do curl -fsS http://127.0.0.1:9100/health/ready > /dev/null 2>&1 && break; sleep 1; done
rclone mkdir hetzner:halaqaty-backups; rclone mkdir hetzner:halaqaty-log-archive

# The monitoring service: writes one line for each ping.
mkdir -p /monitor; (cd /monitor && touch ping && python3 -m http.server 8099 > /dev/null 2> /monitor/hits) &
pings() { grep -c 'GET /ping' /monitor/hits || true; }

# Nights: `date` without -d answers $night days later.
mkdir -p /shift
cat > /shift/date <<'SHIFT'
#!/bin/sh
case " $* " in *" -d "*) exec /bin/date "$@" ;; esac
exec /bin/date -d "+$(cat /shift/night) days" "$@"
SHIFT
chmod +x /shift/date
backup() { echo "$1" > /shift/night; PATH=/shift:$PATH systemd-cat -t halaqaty-backup /app/backup.sh; }
said() { journalctl -q -t halaqaty-backup -o cat -n 8; }
day() { /bin/date -u -d "+$1 days" +%Y%m%d; }

. $scripts/backup_common.sh
export RCLONE_CONFIG_W_TYPE=s3 RCLONE_CONFIG_W_PROVIDER=Other RCLONE_CONFIG_W_ENDPOINT=http://127.0.0.1:9000 \
  RCLONE_CONFIG_W_ACCESS_KEY_ID=rehearsal RCLONE_CONFIG_W_SECRET_ACCESS_KEY=rehearsal-dummy
uuid() { cat /proc/sys/kernel/random/uuid; }
# About 450 KB: RustFS keeps tiny files inside a binary file that the search for
# leftover bytes cannot read.
text_of() { awk -v label="$1" 'BEGIN { for (i = 0; i < 20000; i++) print "synthetic file " label }'; }
put() { text_of "$1" | rclone rcat --header-upload 'Content-Type: audio/ogg' "w:halaqaty-chat/$2"; }
hide() { rclone deletefile "w:halaqaty-chat/$1"; }              # what the API does: a delete marker
purge() { rclone_rc "rc object remove --versions --force --quiet chatmedia/halaqaty-chat/$1"; }
rclone_rc() {
  docker compose run --rm -T --no-deps --entrypoint /bin/sh rustfs-init -ec \
    "rc alias set chatmedia http://rustfs:9000 rehearsal rehearsal-dummy > /dev/null; $1" > /dev/null 2>&1 < /dev/null
}
# add OWNER LABEL: a file with its row and message; prints the key.
add() {
  local key; key=chat/$(uuid)
  [ "$2" = lost ] || put "$2" "$key"
  db "WITH u AS (INSERT INTO chat_uploads (uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, duration_seconds, state)
        VALUES ('$1', '$circle', '$key', 'audio/ogg', 'x.ogg', 10, 1, 'attached') RETURNING id)
      INSERT INTO messages (circle_id, sender_id, idempotency_key, message_type, upload_id) SELECT '$circle', '$1', '$key', 'voice', id FROM u" > /dev/null
  echo "$key"
}
bucket() { rclone lsf -R --files-only rustfs:halaqaty-chat; }
copies() { rclone lsf -R --files-only hetzner:halaqaty-backups; }
holds() { if grep -qE "$2" <<< "$1"; then echo yes; else echo no; fi; }
audit() { docker compose run --rm -T --no-deps --entrypoint echo api "{\"msg\":\"audit_event\",\"action\":\"$1\"}" > /dev/null 2>&1 < /dev/null; }
archived() { rclone cat hetzner:halaqaty-log-archive | gunzip; }

for f in src/backend/migrations/*.up.sql; do
  docker exec -i halaqaty-postgres-1 psql -q -U halaqaty -d halaqaty -v ON_ERROR_STOP=1 -1 < "$f" > /dev/null 2>&1
done
amal=$(uuid); bilal=$(uuid); circle=$(uuid); bilal_circle=$(uuid)
db "INSERT INTO users (id, firebase_uid, email) VALUES ('$amal', 'uid-a', 'a@example.test'), ('$bilal', 'uid-b', 'b@example.test');
    INSERT INTO circles (id, name, teacher_id, invite_code) VALUES ('$circle', 'one', '$amal', 'AAA-1'), ('$bilal_circle', 'two', '$bilal', 'BBB-1')" > /dev/null

section "Night 0: copy"
keep=$(add "$amal" keep); later=$(add "$amal" later); hidden=$(add "$amal" hidden); erased=$(add "$bilal" erased)
hide "$hidden"
db "UPDATE messages SET deleted_at = NOW() WHERE idempotency_key = '$hidden'" > /dev/null
if backup 0; then bad "a server without API logs must fail"; fi
check "no API log in the journal is reported" yes "$(holds "$(said)" 'no API log line')"
check "and sends no ping" 0 "$(pings)"
audit first.night
backup 0 || { said; bad "night 0"; }
check "a complete backup sends one ping" 1 "$(pings)"
c=$(copies)
check "visible file copied" yes "$(holds "$c" "^chat-files/$keep\$")"
check "hidden file copied under its version name" yes "$(holds "$c" "^chat-files/$hidden-v")"
check "dump copied" yes "$(holds "$c" "^daily/halaqaty_$(day 0).dump")"
check "audit lines so far archived" yes "$(holds "$(archived)" first.night)"
cp "/backups/daily/halaqaty_$(day 0).dump" /old.dump

section "Night 1: a file purged with its account, a message deleted, a new file"
purge "$erased"
db "UPDATE users SET deleted_at = NOW(), erase_after = NOW() - INTERVAL '1 minute', erased_at = NOW(), keep_name = FALSE WHERE id = '$bilal';
    UPDATE chat_uploads SET state = 'revoked', purged_at = NOW() WHERE object_key = '$erased'" > /dev/null 2>&1 \
  || bad "erase the account"
hide "$later"; db "UPDATE messages SET deleted_at = NOW() WHERE idempotency_key = '$later'" > /dev/null
new=$(add "$amal" new)
audit second.night
backup 1 || { said; bad "night 1"; }
c=$(copies)
check "purged file left the current copy" no "$(holds "$c" "^chat-files/$erased")"
check "and waits under the date" yes "$(holds "$c" "^chat-files-removed/$(day 1)/$erased\$")"
check "newly hidden file is still in the current copy" yes "$(holds "$c" "^chat-files/$later-v")"
check "the full day is archived" yes "$(holds "$(rclone lsf hetzner:halaqaty-log-archive)" "halaqaty_$(day 0).audit.jsonl.gz")"
check "with lines of containers that are gone" yes "$(holds "$(archived)" second.night)"

section "Failures"
before=$(pings)
docker compose stop rustfs > /dev/null 2>&1
if backup 2; then bad "backup without the file store must fail"; fi
check "file store down: named" yes "$(holds "$(said)" 'backup failed: chat_files')"
check "the dump of that night is still copied" yes "$(holds "$(copies)" "^daily/halaqaty_$(day 2).dump")"
check "and nothing left the current copy" yes "$(holds "$(copies)" "^chat-files/$keep\$")"
docker compose up -d --wait rustfs > /dev/null 2>&1
docker stop storage > /dev/null
if backup 2; then bad "backup without the storage must fail"; fi
check "backup storage down: reported" yes "$(holds "$(said)" 'backup failed: database chat_files')"
docker start storage > /dev/null
for _ in $(seq 30); do curl -fsS http://127.0.0.1:9100/health/ready > /dev/null 2>&1 && break; sleep 1; done
purge "$keep"
if backup 2; then bad "a lost file must fail"; fi
check "a file lost from the store is reported" yes "$(holds "$(said)" '1 chat files of the database are not in the copy')"
sed -i 's/^BACKUP_PING_URL=.*/BACKUP_PING_URL=/' .env
# The command of "File Storage Backups" for a missing file.
RCLONE_CONFIG_RUSTFS_VERSIONS=false rclone copyto \
  "hetzner:halaqaty-backups/chat-files-removed/$(day 2)/$keep" "rustfs:halaqaty-chat/$keep"
if backup 2; then bad "no ping address must fail"; fi
check "a missing ping address is reported" yes "$(holds "$(said)" 'BACKUP_PING_URL is empty')"
sed -i 's|^BACKUP_PING_URL=.*|BACKUP_PING_URL=http://127.0.0.1:8099/ping|' .env
check "no ping during any failure" "$before" "$(pings)"
backup 2 || { said; bad "night 2"; }

restore_database() {
  docker compose rm -sf postgres > /dev/null 2>&1; docker volume rm halaqaty_postgres_data > /dev/null
  start_stores
  docker exec -i halaqaty-postgres-1 pg_restore -U halaqaty --no-owner -d halaqaty < /old.dump
  rclone cat "hetzner:halaqaty-backups/daily/halaqaty_$(day 2).erased.csv" \
    | docker compose run --rm -T --no-deps api reapply-erased-list 2> /dev/null
}

db "INSERT INTO chat_uploads (uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, duration_seconds, state)
      VALUES ('$amal', '$circle', 'chat/$(uuid)', 'audio/ogg', 'x.ogg', 10, 1, 'revoked')" > /dev/null
backup 2 || { said; bad "a row left by an interrupted cleanup must not fail the check"; }
ok "a row left by an interrupted cleanup raises no alert"

section "Restore 1: only the database is damaged, dump of night 0"
extra=$(add "$amal" extra); extra_hidden=$(add "$amal" extra-hidden); hide "$extra_hidden"
marker_only=chat/$(uuid); put marker "$marker_only"; hide "$marker_only"
rclone deletefile "rustfs:halaqaty-chat/$(bucket | grep "^$marker_only")"
check "a key with only a delete marker is prepared" "no yes" \
  "$(holds "$(bucket)" "$marker_only") $(holds "$(RCLONE_CONFIG_RUSTFS_VERSION_DELETED=true bucket)" "$marker_only")"
restore_database
docker compose run -d --rm --no-deps --entrypoint sleep api 300 > /cid 2> /dev/null
if $scripts/restore_chat_files.sh > /out 2>&1; then bad "must refuse while the API runs"; fi
check "refuses while the API runs" yes "$(holds "$(cat /out)" 'stop the API first')"
docker rm -f "$(cat /cid)" > /dev/null
b=$(bucket)
$scripts/restore_chat_files.sh | tee /out
check "without --apply nothing changes" "$b" "$(bucket)"
check "four keys have no row, one of them only a marker" yes "$(holds "$(cat /out)" '^delete, no row: 4$')"
$scripts/restore_chat_files.sh --apply > /out || { cat /out; bad "restore 1"; }
b=$(RCLONE_CONFIG_RUSTFS_VERSION_DELETED=true bucket)
check "files newer than the dump are gone, hidden ones too" no "$(holds "$b" "$new|$extra|$extra_hidden|$marker_only")"
check "files with a row stay" yesyesyes "$(holds "$b" "$keep")$(holds "$b" "$later")$(holds "$b" "$hidden")"
check "the erased person's file does not come back" no "$(holds "$b" "$erased")"
check "the archived circle is in the audit log" yes "$(holds "$(api_log)" 'circle.archive.*')"

section "Restore 2: the whole disk is lost, dump of night 0"
docker compose rm -sf rustfs > /dev/null 2>&1; docker volume rm halaqaty_rustfs_data > /dev/null
rm -rf /backups   # a new server
restore_database
nowhere=$(add "$amal" lost)
$scripts/restore_chat_files.sh --apply > /out || { cat /out; bad "restore 2"; }
cat /out
check "three files come back" yes "$(holds "$(cat /out)" '^bring back: 3$')"
for pair in "keep $keep" "later $later" "hidden $hidden"; do
  read -r label key <<< "$pair"
  path=$(bucket | grep "^$key")
  check "$label: same content" "$(text_of "$label")" "$(rclone cat "rustfs:halaqaty-chat/$path")"
  check "$label: same type" audio/ogg "$(rclone lsf --format m "rustfs:halaqaty-chat/$path")"
done
visible=$(rclone lsf -R --files-only w:halaqaty-chat)
check "the file of a message deleted in the dump is hidden again" no "$(holds "$visible" "$hidden")"
check "the others are visible" yesyes "$(holds "$visible" "$keep")$(holds "$visible" "$later")"
check "the erased person's file does not come back" no "$(holds "$(bucket)" "$erased")"
check "a file in no copy is written down" "$nowhere" "$(cat /backups/chat-files-lost.txt)"

section "Later nights"
# The API is not started here, so this does what its workers do after step 5.
db "UPDATE users SET erased_at = NOW() WHERE id = '$bilal';
    UPDATE chat_uploads SET state = 'revoked', purged_at = NOW() WHERE object_key = '$erased'" > /dev/null
hide "$later"
for night in 3 28; do backup $night || { said; bad "night $night"; }; done
check "night 28: the purged file is still there" yes "$(holds "$(copies)" "$erased")"
bytes() { if docker exec storage grep -rq "synthetic file $1" /data; then echo yes; else echo no; fi; }
check "and its bytes are found in the storage" yes "$(bytes erased)"
backup 29 || { said; bad "night 29"; }
RCLONE_S3_VERSIONS=true RCLONE_S3_VERSION_DELETED=true
export RCLONE_S3_VERSIONS RCLONE_S3_VERSION_DELETED
check "night 29: no trace of the purged file" no "$(holds "$(copies)" "$erased")"
unset RCLONE_S3_VERSIONS RCLONE_S3_VERSION_DELETED
check "its bytes are nowhere in the storage" no "$(bytes erased)"
check "the same search still finds a living file" yes "$(bytes keep)"
check "living files are still there" yesyesyes "$(holds "$(copies)" "^chat-files/$keep\$")$(holds "$(copies)" "^chat-files/$later-v")$(holds "$(copies)" "^chat-files/$hidden-v")"
backup 89 || { said; bad "night 89"; }
check "night 89: the audit line of day 0 is kept" yes "$(holds "$(archived)" first.night)"
backup 90 || { said; bad "night 90"; }
check "night 90: it is gone" no "$(holds "$(archived)" first.night)"

echo; echo "$passed checks passed"
