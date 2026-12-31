#!/usr/bin/env bash
# Nightly backup of the Phase 1 server: DEPLOYMENT.md section 8.
# Cron runs it at 2:00 AM UTC through the link /app/backup.sh.
#
# Each step runs even when another one failed. The monitoring service gets its
# ping only when all of them worked, so a missing ping means a problem. A step
# that fails deletes no old copies, so repair it within a week.
set -uo pipefail
umask 077

today=$(date -u +%Y%m%d)
started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
dir=/backups
remote=hetzner:halaqaty-backups
log_archive=hetzner:halaqaty-log-archive

here=$(dirname "$(readlink -f "$0")")
# shellcheck source=backup_common.sh
. "$here/backup_common.sh" || exit 1

# prune DAYS: read names on stdin and print those dated DAYS or more days
# before today. Names are halaqaty_YYYYMMDD.* or YYYYMMDD/; others are left alone.
prune() {
  local cutoff name
  cutoff=$(date -u -d "$today -$1 days" +%Y%m%d)
  while read -r name; do
    if [[ $name =~ ^(halaqaty_)?([0-9]{8})[./] ]] && [ "${BASH_REMATCH[2]}" -le "$cutoff" ]; then
      printf '%s\n' "$name"
    fi
  done
}

database() {
  local written rows count kind_days kind days f
  mkdir -p "$dir/daily" "$dir/weekly"
  # Under another name first: a dump cut short must never be copied.
  docker exec halaqaty-postgres-1 pg_dump -U halaqaty -Fc halaqaty > "$dir/dump.part"
  mv "$dir/dump.part" "$dir/daily/halaqaty_$today.dump"
  # People waiting for erasure, and people erased in the last 35 days: no kept
  # dump is older than 28 days, so no kept dump can hold an older erasure.
  # The time goes first and the line count last, both only after the query
  # worked, so restore step 4 can tell who cancelled later and refuses a list
  # cut short.
  written=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  rows=$(db "SELECT id, erase_after, keep_name FROM users WHERE erase_after IS NOT NULL
               AND (erased_at IS NULL OR erased_at >= NOW() - INTERVAL '35 days') ORDER BY id")
  count=$(printf '%s' "$rows" | grep -c . || true)
  { echo "# written $written"; [ -z "$rows" ] || printf '%s\n' "$rows"; echo "# end $count"; } \
    > "$dir/daily/halaqaty_$today.erased.csv"
  if [ "$(date -u +%u)" = 7 ]; then   # Sunday
    cp "$dir/daily/halaqaty_$today.dump" "$dir/daily/halaqaty_$today.erased.csv" "$dir/weekly/"
  fi
  rclone copy "$dir/daily" "$remote/daily"
  rclone copy "$dir/weekly" "$remote/weekly"

  # Keep 7 daily and 4 weekly dumps, here and in object storage.
  for kind_days in daily:7 weekly:28; do
    kind=${kind_days%:*}; days=${kind_days#*:}
    ls "$dir/$kind" | prune "$days" | while read -r f; do rm -- "$dir/$kind/$f"; done
    rclone lsf --files-only "$remote/$kind" | prune "$days" \
      | while read -r f; do rclone deletefile "$remote/$kind/$f"; done
  done
  # Lists written by the erasure worker: 35 days, like the daily lists.
  rclone delete --min-age 35d "$remote/erased-hourly"
}

# The copy follows the bucket. A file that left the bucket, or was hidden, since
# last night moves to chat-files-removed/<date> and is deleted 28 days later,
# like the oldest dump. Files of deleted messages are copied too, under their
# version name, because they stay on the server until the account is erased.
chat_files() {
  rclone sync --checksum rustfs:halaqaty-chat "$remote/chat-files" \
    --backup-dir "$remote/chat-files-removed/$today"
  rclone lsf -R --dirs-only --max-depth 2 "$remote" | sed -n 's|^chat-files-removed/||p' | prune 28 \
    | while read -r day; do rclone purge "$remote/chat-files-removed/${day%/}"; done
}

# Every file the database still uses must be in the copy. A revoked row is of a
# file that was purged or is being cleaned up. chat-files-lost.txt names files
# that are known to be gone.
chat_files_complete() {
  local count
  db "SELECT object_key FROM chat_uploads WHERE state <> 'revoked' AND created_at < '$started'" > "$tmp/rows"
  rclone lsf -R --files-only "$remote/chat-files" | strip_version > "$tmp/copied"
  touch "$dir/chat-files-lost.txt"
  sort -u "$tmp/copied" "$dir/chat-files-lost.txt" > "$tmp/known"
  sort -u "$tmp/rows" | comm -23 - "$tmp/known" > "$tmp/missing"
  count=$(wc -l < "$tmp/missing")
  if [ "$count" -gt 0 ]; then
    echo "$count chat files of the database are not in the copy, for example:"
    head -n 3 "$tmp/missing"
    return 1
  fi
}

# Audit lines of the API, one file for each full UTC day, from the host's
# journal. A night that was missed is caught up while the journal still has it.
# Today's lines so far go to a "part" file, so the archive reaches this backup.
audit_log() {
  local have ago day next name
  api_log --since -24h -n 1 > "$tmp/lines"
  if [ ! -s "$tmp/lines" ]; then
    echo "the journal has no API log line from the last 24 hours"
    return 1
  fi
  have=$(rclone lsf --files-only "$log_archive")
  for ago in $(seq 29 -1 0); do
    day=$(date -u -d "$today -$ago days" +%Y-%m-%d)
    next=$(date -u -d "$day +1 day" +%Y-%m-%d)
    name=halaqaty_${day//-/}.audit.jsonl.gz
    [ "$ago" != 0 ] || name=halaqaty_$today.audit-part-$(date -u +%H%M%S).jsonl.gz
    if grep -qxF "$name" <<< "$have"; then continue; fi
    api_log --since "$day 00:00:00 UTC" --until "$next 00:00:00 UTC" > "$tmp/lines"
    [ -s "$tmp/lines" ] || continue   # the API did not run that day
    grep -F '"msg":"audit_event"' "$tmp/lines" > "$tmp/audit" || [ $? = 1 ]
    gzip -c "$tmp/audit" > "$tmp/audit.gz"
    rclone copyto "$tmp/audit.gz" "$log_archive/$name"
  done
  # 90 days, then deleted.
  rclone lsf --files-only "$log_archive" | prune 90 \
    | while read -r name; do rclone deletefile "$log_archive/$name"; done
}

failed=()
step() {
  # Not inside `if` or `||`: bash would ignore `set -e` there.
  ( set -e; "$1" )
  local code=$?
  if [ "$code" != 0 ]; then failed+=("$1"); echo "backup step failed: $1"; fi
}

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$dir"
exec 9> "$dir/.lock"
if ! flock -n 9; then echo "backup failed: another run is still working"; exit 1; fi

step database
step chat_files
step chat_files_complete
step audit_log

if [ "${#failed[@]}" -gt 0 ]; then
  echo "backup failed: ${failed[*]}"
  exit 1
fi
ping_url=$(setting BACKUP_PING_URL)
if [ -z "$ping_url" ]; then
  echo "backup failed: BACKUP_PING_URL is empty, so nobody would notice a failed backup"
  exit 1
fi
if ! curl -fsS -m 10 --retry 3 -o /dev/null "$ping_url"; then
  echo "backup failed: the copies are complete, but the ping was not delivered"
  exit 1
fi
echo "backup complete"
