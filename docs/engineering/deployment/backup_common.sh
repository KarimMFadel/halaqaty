# shellcheck shell=bash
# Shared by backup.sh and restore_chat_files.sh. Not run by itself.

export LC_ALL=C   # one sort order for sort and comm

# setting NAME: one value from the server's settings file.
setting() { sed -n "s/^$1=//p" /app/.env | tail -n 1; }

# db SQL: rows of the live database, fields separated by commas.
db() { docker exec halaqaty-postgres-1 psql -U halaqaty -d halaqaty -At -F, -v ON_ERROR_STOP=1 -c "$1"; }

# api_log ARGS: raw log lines of the API from the host's journal.
api_log() { journalctl -q CONTAINER_TAG=halaqaty-api -o cat "$@"; }

# Report a store that is down in minutes: by default rclone tries much longer.
export RCLONE_LOW_LEVEL_RETRIES=3

# rustfs: is the chat bucket for reading, with hidden files. rclone shows a
# file behind a delete marker as <key>-v<time>.
export RCLONE_CONFIG_RUSTFS_TYPE=s3 RCLONE_CONFIG_RUSTFS_PROVIDER=Other \
  RCLONE_CONFIG_RUSTFS_ENDPOINT=http://127.0.0.1:9000 RCLONE_CONFIG_RUSTFS_VERSIONS=true
RCLONE_CONFIG_RUSTFS_ACCESS_KEY_ID=$(setting RUSTFS_ACCESS_KEY)
RCLONE_CONFIG_RUSTFS_SECRET_ACCESS_KEY=$(setting RUSTFS_SECRET_KEY)
export RCLONE_CONFIG_RUSTFS_ACCESS_KEY_ID RCLONE_CONFIG_RUSTFS_SECRET_ACCESS_KEY

# strip_version: <key>-v2026-12-31-020000-123 on stdin becomes <key>.
strip_version() { sed -E 's/-v[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}-[0-9]{3}$//'; }
