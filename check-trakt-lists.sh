#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$ROOT_DIR/app/.env"
RIVEN_CONTAINER="${RIVEN_CONTAINER:-riven}"
WAIT_ON_RATE_LIMIT=0
MAX_RETRIES=3

LIST_PATHS=(
  "users/rmangaha/lists/movies-for-library/items/movies"
  "users/tvgeniekodi/lists/trending-shows/items/shows"
  "users/otakuwatcher1/lists/2026-winter-anime/items/shows"
)

usage() {
  cat <<'EOF'
Usage: ./check-trakt-lists.sh [--wait] [--retries N]

Checks the Trakt lists configured for Riven by calling the Trakt API from
inside the riven container.

Options:
  --wait       Respect Retry-After and retry when Trakt rate-limits the request
  --retries N  Maximum attempts per list when --wait is enabled (default: 3)
  -h, --help   Show this help text
EOF
}

require_command() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Missing required command: $cmd" >&2
    exit 1
  fi
}

get_env_value() {
  local key="$1"
  local line

  line="$(grep -E "^${key}=" "$ENV_FILE" || true)"
  printf '%s' "${line#*=}"
}

api_request() {
  local path="$1"

  docker exec "$RIVEN_CONTAINER" /bin/sh -lc "
    curl -sS -D /tmp/trakt.headers -o /tmp/trakt.body \
      -H 'Content-Type: application/json' \
      -H 'trakt-api-version: 2' \
      -H 'trakt-api-key: $TRAKT_CLIENT_ID' \
      'https://api.trakt.tv/$path' >/dev/null
    printf 'STATUS='
    awk 'toupper(\$1) ~ /^HTTP\\// { code=\$2 } END { print code }' /tmp/trakt.headers
    printf 'RETRY_AFTER='
    awk 'tolower(\$1) == \"retry-after:\" { print \$2 }' /tmp/trakt.headers | tr -d '\r' | tail -n1
    printf 'BODY='
    tr '\n' ' ' </tmp/trakt.body | sed 's/[[:space:]]\\+/ /g' | cut -c1-240
  "
}

check_path() {
  local path="$1"
  local attempt=1

  while true; do
    local output status retry_after body item_count
    output="$(api_request "$path")"
    status="$(printf '%s\n' "$output" | awk -F= '/^STATUS=/{print $2}')"
    retry_after="$(printf '%s\n' "$output" | awk -F= '/^RETRY_AFTER=/{print $2}')"
    body="$(printf '%s\n' "$output" | sed -n 's/^BODY=//p')"

    printf '[%s] attempt %s: HTTP %s\n' "$path" "$attempt" "${status:-unknown}"

    if [[ "$status" == "200" ]]; then
      item_count="$(docker exec "$RIVEN_CONTAINER" /bin/sh -lc "python3 - <<'PY'
import json
from pathlib import Path
data = json.loads(Path('/tmp/trakt.body').read_text() or '[]')
print(len(data) if isinstance(data, list) else 0)
PY")"
      printf '  items: %s\n' "$item_count"
      return 0
    fi

    if [[ "$status" == "404" ]]; then
      printf '  result: list not found or not publicly accessible\n'
      [[ -n "$body" ]] && printf '  body: %s\n' "$body"
      return 1
    fi

    if [[ "$status" == "429" ]]; then
      printf '  result: rate limited'
      [[ -n "$retry_after" ]] && printf ' (retry after %ss)' "$retry_after"
      printf '\n'
      [[ -n "$body" ]] && printf '  body: %s\n' "$body"

      if ((WAIT_ON_RATE_LIMIT == 1)) && ((attempt < MAX_RETRIES)); then
        sleep "${retry_after:-60}"
        attempt=$((attempt + 1))
        continue
      fi

      return 2
    fi

    printf '  result: unexpected response\n'
    [[ -n "$body" ]] && printf '  body: %s\n' "$body"
    return 1
  done
}

main() {
  require_command docker
  require_command grep

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --wait)
        WAIT_ON_RATE_LIMIT=1
        shift
        ;;
      --retries)
        MAX_RETRIES="${2:-}"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        echo "Unknown argument: $1" >&2
        usage >&2
        exit 1
        ;;
    esac
  done

  if [[ ! -f "$ENV_FILE" ]]; then
    echo "Missing env file: $ENV_FILE" >&2
    exit 1
  fi

  TRAKT_CLIENT_ID="$(get_env_value TRAKT_CLIENT_ID)"
  if [[ -z "$TRAKT_CLIENT_ID" ]]; then
    echo "TRAKT_CLIENT_ID is not set in $ENV_FILE" >&2
    exit 1
  fi

  local failures=0
  local rate_limited=0
  local path rc

  for path in "${LIST_PATHS[@]}"; do
    if check_path "$path"; then
      :
    else
      rc=$?
      if [[ "$rc" -eq 2 ]]; then
        rate_limited=1
      else
        failures=1
      fi
    fi
    echo
  done

  if ((rate_limited == 1)); then
    echo "One or more requests were rate-limited by Trakt."
    echo "Run './check-trakt-lists.sh --wait' to retry after the throttle window."
    exit 2
  fi

  if ((failures == 1)); then
    echo "One or more lists failed validation."
    exit 1
  fi

  echo "All configured Trakt lists responded successfully."
}

main "$@"
