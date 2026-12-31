#!/usr/bin/env bash
# Restore step 5 (DEPLOYMENT.md section 8): makes the chat bucket match the
# restored database, while the API is stopped.
#
#   restore_chat_files.sh           shows what it would do and changes nothing
#   restore_chat_files.sh --apply   does it
#
# 1. Brings back from the nightly copy every file that a row names and the
#    bucket no longer has. Files of people due for erasure stay out.
# 2. Deletes every file that has no row: it was sent after the dump, so no
#    message shows it and no erasure would ever find it.
# 3. Hides again the files of messages that the database shows as deleted.
set -euo pipefail
umask 077

copies=hetzner:halaqaty-backups
bucket=rustfs:halaqaty-chat
here=$(dirname "$(readlink -f "$0")")
# shellcheck source=backup_common.sh
. "$here/backup_common.sh"
# The same bucket for writing: rclone refuses to write while it shows versions.
export RCLONE_CONFIG_RUSTFSWRITE_TYPE=s3 RCLONE_CONFIG_RUSTFSWRITE_PROVIDER=Other \
  RCLONE_CONFIG_RUSTFSWRITE_ENDPOINT=$RCLONE_CONFIG_RUSTFS_ENDPOINT \
  RCLONE_CONFIG_RUSTFSWRITE_ACCESS_KEY_ID=$RCLONE_CONFIG_RUSTFS_ACCESS_KEY_ID \
  RCLONE_CONFIG_RUSTFSWRITE_SECRET_ACCESS_KEY=$RCLONE_CONFIG_RUSTFS_SECRET_ACCESS_KEY

apply=no
case "${1:-}" in
  --apply) apply=yes ;;
  '') ;;
  *) echo "usage: $0 [--apply]"; exit 2 ;;
esac

if [ -n "$(docker ps -q --filter label=com.docker.compose.project=halaqaty --filter label=com.docker.compose.service=api)" ]; then
  echo "stop the API first: people could be sending files now"; exit 1
fi

mkdir -p /backups   # a new server has none yet
exec 9> /backups/.lock
if ! flock -n 9; then echo "wait: a backup is still working"; exit 1; fi

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

db "SELECT object_key FROM chat_uploads" | sort -u > "$tmp/rows"
if [ ! -s "$tmp/rows" ]; then
  echo "the database names no chat file. Restore the dump first (step 3)."; exit 1
fi
db "SELECT c.object_key FROM chat_uploads c JOIN users o ON o.id = c.uploader_id
      WHERE c.state <> 'revoked' AND o.erased_at IS NULL
        AND (o.erase_after IS NULL OR o.erase_after > NOW())" | sort -u > "$tmp/wanted"
rclone lsf -R --files-only "$bucket" | strip_version | sort -u > "$tmp/stored"
db "SELECT c.object_key FROM chat_uploads c JOIN messages m ON m.upload_id = c.id
      WHERE m.deleted_at IS NOT NULL" | sort -u > "$tmp/deleted"
comm -23 "$tmp/wanted" "$tmp/stored" > "$tmp/missing"
# Keys with nothing left but a delete marker count too.
stored_or_marked() {
  RCLONE_CONFIG_RUSTFS_VERSION_DELETED=true rclone lsf -R --files-only "$bucket" | strip_version | sort -u
}
stored_or_marked | comm -13 "$tmp/rows" - > "$tmp/no_row"

# Where each missing file is in the copies: "<path><TAB><key>". The current copy
# wins over the removed ones, and a later removal over an earlier one.
rclone lsf -R --files-only "$copies" --include '/chat-files/**' --include '/chat-files-removed/**' \
  | sort -r > "$tmp/paths"
sed -E 's|^chat-files/||; s|^chat-files-removed/[0-9]{8}/||' "$tmp/paths" | strip_version \
  | paste "$tmp/paths" - \
  | awk -F '\t' 'NR == FNR { missing[$1]; next } ($2 in missing) && !seen[$2]++' "$tmp/missing" - \
  > "$tmp/found"
cut -f 2 "$tmp/found" | sort | comm -23 "$tmp/missing" - > "$tmp/lost"

echo "bring back: $(wc -l < "$tmp/found")"
echo "in no copy: $(wc -l < "$tmp/lost")"
echo "delete, no row: $(wc -l < "$tmp/no_row")"
if [ "$apply" = no ]; then echo "nothing changed; run again with --apply"; exit 0; fi

tr '\t' '\n' < "$tmp/found" | COPIES=$copies xargs -r -d '\n' -n 2 -P 8 \
  sh -c 'rclone copyto "$COPIES/$1" "rustfswrite:halaqaty-chat/$2"' sh

# The nightly check stops asking for files that no copy has.
cat "$tmp/lost" >> /backups/chat-files-lost.txt

# remove ARGS: rc, the client inside the RustFS image, removes the keys on stdin.
remove() {
  # shellcheck disable=SC2016
  docker compose --progress quiet -f /app/docker-compose.yml run --rm -T --no-deps --entrypoint /bin/sh rustfs-init -ec '
    rc alias set chatmedia http://rustfs:9000 "$RUSTFS_ACCESS_KEY" "$RUSTFS_SECRET_KEY" > /dev/null
    sed "s|^|chatmedia/halaqaty-chat/|" | xargs -n 100 rc object remove "$@" --force --quiet
  ' sh "$@"
}
# --versions also deletes what is behind a delete marker.
[ ! -s "$tmp/no_row" ] || remove --versions < "$tmp/no_row"

# visible_deleted: files of deleted messages that are not behind a marker.
visible_deleted() { rclone lsf -R --files-only rustfswrite:halaqaty-chat | sort | comm -12 "$tmp/deleted" -; }
visible_deleted > "$tmp/to_hide"
[ ! -s "$tmp/to_hide" ] || remove < "$tmp/to_hide"

# Look again.
rclone lsf -R --files-only "$bucket" | strip_version | sort -u > "$tmp/stored"
still_missing=$(comm -23 "$tmp/wanted" "$tmp/stored" | comm -23 - "$tmp/lost" | wc -l)
still_no_row=$(stored_or_marked | comm -13 "$tmp/rows" - | wc -l)
still_visible=$(visible_deleted | wc -l)
if [ "$still_missing" != 0 ] || [ "$still_no_row" != 0 ] || [ "$still_visible" != 0 ]; then
  echo "not finished: $still_missing files missing, $still_no_row files without a row," \
    "$still_visible files of deleted messages visible"; exit 1
fi
echo "done"
