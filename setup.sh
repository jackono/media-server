#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$ROOT_DIR/app"
ENV_FILE="$APP_DIR/.env"
ENV_EXAMPLE="$APP_DIR/.env.example"

START_STACK=0

usage() {
  cat <<'EOF'
Usage: ./setup.sh [--start]

Prepares the media-server repository for first use:
- creates required runtime directories
- creates app/.env from app/.env.example if missing
- generates local secrets for blank secret fields
- reports variables that still need manual values

Options:
  --start    Start the Docker Compose stack after setup
  -h, --help Show this help text
EOF
}

require_command() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Missing required command: $cmd" >&2
    exit 1
  fi
}

random_hex() {
  local bytes="$1"
  openssl rand -hex "$bytes"
}

random_alnum() {
  local length="$1"
  openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c "$length"
}

random_uuid() {
  if command -v uuidgen >/dev/null 2>&1; then
    uuidgen | tr '[:upper:]' '[:lower:]'
  else
    local hex
    hex="$(openssl rand -hex 16)"
    printf '%s-%s-%s-%s-%s\n' \
      "${hex:0:8}" "${hex:8:4}" "${hex:12:4}" "${hex:16:4}" "${hex:20:12}"
  fi
}

set_env_value() {
  local key="$1"
  local value="$2"
  local file="$3"

  if grep -q "^${key}=" "$file"; then
    sed -i "s|^${key}=.*|${key}=${value}|" "$file"
  else
    printf '%s=%s\n' "$key" "$value" >>"$file"
  fi
}

get_env_value() {
  local key="$1"
  local file="$2"
  local line

  line="$(grep -E "^${key}=" "$file" || true)"
  printf '%s' "${line#*=}"
}

ensure_env_file() {
  if [[ ! -f "$ENV_EXAMPLE" ]]; then
    echo "Missing env template: $ENV_EXAMPLE" >&2
    exit 1
  fi

  if [[ ! -f "$ENV_FILE" ]]; then
    cp "$ENV_EXAMPLE" "$ENV_FILE"
    echo "Created $ENV_FILE from template."
  else
    echo "Using existing $ENV_FILE."
  fi
}

create_directories() {
  local dirs=(
    "$ROOT_DIR/aiostreams/data"
    "$ROOT_DIR/caddy/config"
    "$ROOT_DIR/caddy/data"
    "$ROOT_DIR/comet/data"
    "$ROOT_DIR/comet/postgres"
    "$ROOT_DIR/emby/config"
    "$ROOT_DIR/jellyfin/config"
    "$ROOT_DIR/mediafusion/postgres"
    "$ROOT_DIR/mediafusion/redis"
    "$ROOT_DIR/plex/config"
    "$ROOT_DIR/prowlarr/config"
    "$ROOT_DIR/radarr/config"
    "$ROOT_DIR/radarr/library/movies"
    "$ROOT_DIR/riven/data"
    "$ROOT_DIR/riven/db"
    "$ROOT_DIR/riven/frontend-data"
    "$ROOT_DIR/riven/mount"
    "$ROOT_DIR/sonarr/config"
    "$ROOT_DIR/sonarr/library/shows"
  )

  mkdir -p "${dirs[@]}"
  echo "Created runtime directories."
}

populate_generated_secrets() {
  local generated=()

  local -A generated_values=(
    [RIVEN_BACKEND_API_KEY]="$(random_alnum 32)"
    [RIVEN_FRONTEND_AUTH_SECRET]="$(random_alnum 48)"
    [MEDIAFUSION_SECRET_KEY]="$(random_hex 16)"
    [MEDIAFUSION_API_PASSWORD]="$(random_hex 16)"
    [RIVEN_MEDIAFUSION_API_PASSWORD]="$(random_hex 16)"
    [AIOSTREAMS_SECRET_KEY]="$(random_hex 32)"
    [AIOSTREAMS_UUID]="$(random_uuid)"
    [AIOSTREAMS_PASSWORD]="$(random_hex 32)"
    [COMET_ADMIN_DASHBOARD_PASSWORD]="$(random_hex 12)"
  )

  local key current
  for key in "${!generated_values[@]}"; do
    current="$(get_env_value "$key" "$ENV_FILE")"
    if [[ -z "$current" ]]; then
      set_env_value "$key" "${generated_values[$key]}" "$ENV_FILE"
      generated+=("$key")
    fi
  done

  if [[ " ${generated[*]} " == *" MEDIAFUSION_API_PASSWORD "* ]]; then
    set_env_value "RIVEN_MEDIAFUSION_API_PASSWORD" "$(get_env_value "MEDIAFUSION_API_PASSWORD" "$ENV_FILE")" "$ENV_FILE"
  elif [[ -z "$(get_env_value "RIVEN_MEDIAFUSION_API_PASSWORD" "$ENV_FILE")" ]]; then
    set_env_value "RIVEN_MEDIAFUSION_API_PASSWORD" "$(get_env_value "MEDIAFUSION_API_PASSWORD" "$ENV_FILE")" "$ENV_FILE"
  fi

  if ((${#generated[@]} > 0)); then
    echo "Generated local secret values for:"
    printf '  - %s\n' "${generated[@]}"
  else
    echo "No secret values needed generation."
  fi
}

report_manual_values() {
  local required=(
    RIVEN_RD_API_KEY
  )

  local recommended=(
    RIVEN_JELLYFIN_API_KEY
    PROWLARR_API_KEY
    RIVEN_ORIGIN
    COMET_PUBLIC_BASE_URL
    MEDIAFUSION_HOST_URL
    MEDIAFUSION_POSTER_HOST_URL
    MEDIAFUSION_CONTACT_EMAIL
    AIOSTREAMS_BASE_URL
  )

  local optional=(
    RIVEN_SONARR_API_KEY
    RIVEN_EMBY_API_KEY
    RIVEN_PLEX_API_KEY
    RIVEN_PLEX_TOKEN
    CLOUDFLARED_TUNNEL_TOKEN
    CF_DNS_API_TOKEN
    PLEX_CLAIM
    TRAKT_API_KEY
    TRAKT_CLIENT_ID
    TRAKT_CLIENT_SECRET
  )

  local missing_required=()
  local missing_recommended=()
  local missing_optional=()
  local key value

  for key in "${required[@]}"; do
    value="$(get_env_value "$key" "$ENV_FILE")"
    if [[ -z "$value" ]]; then
      missing_required+=("$key")
    fi
  done

  for key in "${recommended[@]}"; do
    value="$(get_env_value "$key" "$ENV_FILE")"
    if [[ -z "$value" || "$value" == *"example.com"* ]]; then
      missing_recommended+=("$key")
    fi
  done

  for key in "${optional[@]}"; do
    value="$(get_env_value "$key" "$ENV_FILE")"
    if [[ -z "$value" ]]; then
      missing_optional+=("$key")
    fi
  done

  if ((${#missing_required[@]} > 0)); then
    echo
    echo "Required manual values in $ENV_FILE:"
    printf '  - %s\n' "${missing_required[@]}"
  fi

  if ((${#missing_recommended[@]} > 0)); then
    echo
    echo "Recommended values to review before production use:"
    printf '  - %s\n' "${missing_recommended[@]}"
  fi

  if ((${#missing_optional[@]} > 0)); then
    echo
    echo "Optional values, depending on enabled services:"
    printf '  - %s\n' "${missing_optional[@]}"
  fi
}

start_stack() {
  require_command docker
  (
    cd "$APP_DIR"
    docker compose up -d
  )
}

main() {
  require_command openssl

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --start)
        START_STACK=1
        shift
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

  create_directories
  ensure_env_file
  populate_generated_secrets
  report_manual_values

  echo
  echo "Setup complete."
  echo "Review $ENV_FILE before using this stack."

  if ((START_STACK == 1)); then
    echo "Starting Docker Compose stack..."
    start_stack
  else
    echo "Run 'cd $APP_DIR && docker compose up -d' when ready."
  fi
}

main "$@"
