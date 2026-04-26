# Media Server Stack

Docker Compose stack for a self-hosted media server built around Real-Debrid, Riven, Riven VFS, and common media apps.

## TL;DR

This repo runs a Linux-first media stack where Riven mounts Real-Debrid content through FUSE, then Jellyfin, Plex, Emby, Radarr, and Sonarr can see that mounted library. Prowlarr, Comet, MediaFusion, AIOStreams, Caddy, Cloudflared, and dnsmasq are included for indexing, scraping, streaming add-ons, and optional public/private routing.

The stack is designed for Docker on Linux. It uses `/dev/fuse`, `SYS_ADMIN`, and shared mount propagation, so it is not expected to work reliably on plain Docker Desktop without a Linux VM or WSL-style Linux environment.

## Requirements

Required:

- Linux host or Linux VM with Docker Engine and the Docker Compose plugin
- FUSE available at `/dev/fuse`
- Real-Debrid account and API key
- Enough disk space for app databases, cache, and metadata
- One media server app enabled: Jellyfin, Plex, or Emby

Recommended:

- Prowlarr for indexers
- Radarr for movies
- Sonarr for shows

Optional:

- Caddy for reverse proxy and HTTPS
- Cloudflare Tunnel and Cloudflare DNS token for public ingress
- dnsmasq for local wildcard DNS
- Comet, MediaFusion, AIOStreams, and FlareSolverr add-ons
- Plex claim token if you use Plex
- Trakt credentials if you use the helper script

## Platform Notes

Linux is the primary target because Riven VFS needs FUSE and mount propagation.

On macOS, use a Linux VM or a Docker environment that supports the needed Linux features. OrbStack is one option because it can run Docker containers and Linux machines on macOS. Start with the OrbStack Quick Start: https://docs.orbstack.dev/quick-start

On Windows, use a WSL 2 based Linux environment. Docker documents the Docker Desktop WSL 2 backend here: https://docs.docker.com/desktop/features/wsl/

Native Windows Docker without WSL 2 is not recommended for this stack.

## Repository Layout

- `app/docker-compose.yml`: main Docker Compose stack
- `app/.env.example`: environment variable template
- `setup.sh`: creates local runtime directories and initializes `app/.env`
- `caddy/Caddyfile`: example reverse proxy routes
- `caddy/Dockerfile`: Caddy image with Cloudflare DNS support
- `dnsmasq/dnsmasq.conf`: example local wildcard DNS config
- `radarr-sync-movies.sh`: syncs Riven movie folders into Radarr's library path
- `sonarr-sync-shows.sh`: syncs Riven show folders into Sonarr's library path
- `check-trakt-lists.sh`: optional helper for checking Trakt lists

## Setup

Clone the repo to `/opt/media-server`:

```bash
sudo mkdir -p /opt/media-server
sudo chown "$USER":"$USER" /opt/media-server
git clone https://github.com/jackono/media-server.git /opt/media-server
cd /opt/media-server
```

Run the setup script:

```bash
./setup.sh
```

The script creates runtime directories, copies `app/.env.example` to `app/.env` if needed, and generates local-only secrets for blank generated secret fields.

Edit `app/.env`:

```bash
nano app/.env
```

At minimum, set:

- `RIVEN_RD_API_KEY`
- `TZ`
- `PUID`
- `PGID`
- API keys for whichever media apps and integrations you enable

Review public/private routing before starting:

- Replace `example.com` in `caddy/Caddyfile` with your domain if using Caddy.
- Replace `192.0.2.10` in `dnsmasq/dnsmasq.conf` with your LAN or Tailscale IP if using dnsmasq.
- Set `DNSMASQ_BIND_IP` in `app/.env` to the host IP that should listen on port 53 if using dnsmasq.
- Disable optional services in `app/docker-compose.yml` if you do not need them.

Start the stack:

```bash
cd /opt/media-server/app
docker compose up -d
```

Check status:

```bash
docker compose ps
docker logs --tail 100 riven
```

You can also run setup and start the stack in one command:

```bash
cd /opt/media-server
./setup.sh --start
```

## Environment Variables

Use `app/.env.example` as the source of truth. Keep `app/.env` local and never commit it.

Core values:

- `TZ`: server timezone, for example `Asia/Manila`
- `PUID` and `PGID`: host user and group IDs used by LinuxServer containers
- `RIVEN_RD_API_KEY`: Real-Debrid API key
- `RIVEN_BACKEND_API_KEY`: generated local secret for the Riven frontend
- `RIVEN_FRONTEND_AUTH_SECRET`: generated local auth secret
- `RIVEN_ORIGIN`: public Riven frontend URL if using reverse proxy
- `RIVEN_BACKEND_URL`: keep `http://riven:8080` unless you change the compose network

Media app integration values:

- `RIVEN_JELLYFIN_URL`, `RIVEN_JELLYFIN_API_KEY`
- `RIVEN_PLEX_URL`, `RIVEN_PLEX_TOKEN`
- `RIVEN_EMBY_URL`, `RIVEN_EMBY_API_KEY`
- `RIVEN_SONARR_URL`, `RIVEN_SONARR_API_KEY`
- `PROWLARR_API_KEY`
- `PLEX_CLAIM`

Optional public routing values:

- `CF_DNS_API_TOKEN`
- `CLOUDFLARED_TUNNEL_TOKEN`
- `DNSMASQ_BIND_IP`

Optional add-on values:

- `COMET_*`
- `MEDIAFUSION_*`
- `AIOSTREAMS_*`
- `TRAKT_*`

## First Boot Notes

Configure Prowlarr indexers after first boot. Riven and add-on scrapers can connect to Prowlarr only after indexers are configured.

Generate Jellyfin, Sonarr, Radarr, Plex, or Emby API keys from each app before enabling those integrations in Riven.

If you change secrets or integration values, recreate the affected containers:

```bash
cd /opt/media-server/app
docker compose up -d riven riven-frontend jellyfin plex emby prowlarr sonarr radarr
```

## What Is Safe To Commit

Safe:

- Compose files
- Dockerfiles
- example proxy and DNS config
- `app/.env.example`
- setup and helper scripts
- documentation

Never commit:

- `app/.env`
- API keys, tokens, passwords, or claim tokens
- service databases and generated config
- Caddy runtime state
- mounted Riven media
- generated Radarr/Sonarr library folders

Before publishing changes, check:

```bash
git status --ignored --short
```
