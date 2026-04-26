#!/bin/sh
set -eu

SOURCE_DIR="${SOURCE_DIR:-/mount/movies}"
TARGET_DIR="${TARGET_DIR:-/movies}"
INTERVAL="${INTERVAL:-30}"

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

sync_once() {
  mkdir -p "$TARGET_DIR"

  find "$SOURCE_DIR" -mindepth 1 -maxdepth 1 -type d | while IFS= read -r src; do
    name=$(basename "$src")
    ln -sfn "$src" "$TARGET_DIR/$name"
  done

  find "$TARGET_DIR" -mindepth 1 -maxdepth 1 -type l | while IFS= read -r link; do
    name=$(basename "$link")
    [ -d "$SOURCE_DIR/$name" ] || rm -f "$link"
  done
}

log "Starting Radarr movie sync: $SOURCE_DIR -> $TARGET_DIR every ${INTERVAL}s"

while :; do
  if [ -d "$SOURCE_DIR" ]; then
    sync_once
  else
    log "Source directory not available: $SOURCE_DIR"
  fi

  sleep "$INTERVAL"
done
