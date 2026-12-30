#!/usr/bin/env bash
# ==============================================================================
# Demo pipeline installer: Zeek -> RITA -> Wazuh, beside a running Vigil stack
# ==============================================================================
# Turns demo/docker-compose.demo.yml from a shape into a bring-up. One command
# from the repo root stands the pipeline up next to the Vigil stack that
# ./start.sh already runs, and (with --with-backups) configures the restic
# backup destination that start.sh's schedule loop reads.
#
# What it does, in order:
#   1. Preflight: docker + compose plugin, Vigil stack up, SPAN interface.
#   2. Creates the Zeek log directory and the archive/ subdir RITA reads.
#   3. Starts the overlay (zeek, rita, rita-clickhouse, wazuh-manager).
#   4. Installs the hourly RITA import into the current user's crontab
#      (idempotent; the line is marked so a re-run updates it, not doubles it).
#   5. --with-backups: mints the restic passphrase and stores it plus
#      JWT_SECRET_KEY in the encrypted secret store, writes backups.json to
#      the State Directory and the vigil_home volume, and restarts the
#      schedule loop so the next pass snapshots.
#
# It does NOT: install Docker (scripts/bootstrap.sh does), create the Wazuh
# indexer (see demo/wazuh/README.md), or click through the Vigil UI — the
# elastic-siem integration is enabled there; the last lines tell you the
# values to type.
#
# Usage (from the repo root):
#   ./demo/install.sh [--span IFACE] [--with-backups] [--dry-run]
#
# Env overrides:
#   SPAN_INTERFACE       mirror/tap NIC for Zeek (default: eno2)
#   ZEEK_LOGS_DIR        host dir for Zeek logs (default: demo/zeek/logs)
#   WAZUH_INDEXER_URL    indexer the manager writes alerts to
#                        (default: https://host.docker.internal:9200)
#   WAZUH_INDEXER_USER   read-only indexer account Vigil reads with
#   BACKUP_INTERVAL_HOURS / BACKUP_KEEP_LAST   schedule knobs
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

SPAN="${SPAN_INTERFACE:-eno2}"
LOGS="${ZEEK_LOGS_DIR:-$REPO_ROOT/demo/zeek/logs}"
INDEXER_URL="${WAZUH_INDEXER_URL:-https://host.docker.internal:9200}"
INDEXER_USER="${WAZUH_INDEXER_USER:-admin}"
WITH_BACKUPS=0
DRY=0
CRON_TAG="# vigil-demo-rita-import"

while [ $# -gt 0 ]; do
    case "$1" in
        --span) SPAN="${2:?--span needs an interface}"; shift 2 ;;
        --with-backups) WITH_BACKUPS=1; shift ;;
        --dry-run) DRY=1; shift ;;
        -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
        *) echo "unknown argument: $1" >&2; exit 1 ;;
    esac
done

say() { printf '%s\n' "$*"; }
run() { if [ "$DRY" = 1 ]; then say "DRY: $*"; else "$@"; fi; }

# Compose files: the Vigil stack first, so bind paths resolve from infra/docker.
# dc() from scripts/lib.sh already passes infra/docker/docker-compose.yml as the
# first -f and fills every ${PASSWORD:?} the merged file interpolates — the same
# reason start.sh uses it. The demo file's `name:` pins the project to
# vigil-demo-pipeline, so only the services named below are ever created; the
# Vigil stack keeps running in its own project untouched.
DEMO_COMPOSE="demo/docker-compose.demo.yml"
DEMO_SERVICES=(zeek rita-clickhouse wazuh-manager)

# shellcheck source=../scripts/lib.sh
source "$REPO_ROOT/scripts/lib.sh"
load_env

dc_demo() { dc -f "$DEMO_COMPOSE" "$@"; }

# --- 1. Preflight -------------------------------------------------------------
say "==> [1/5] Preflight"
docker compose version >/dev/null 2>&1 || {
    say "ERROR: 'docker compose' not found. Run scripts/bootstrap.sh first." >&2; exit 1; }
[ -f "infra/docker/docker-compose.yml" ] && [ -f "$DEMO_COMPOSE" ] || {
    say "ERROR: run this from a Vigil checkout root (needs infra/docker/docker-compose.yml)." >&2; exit 1; }

# The overlay rides the Vigil network and reads its Postgres for backups.
if [ "$(docker inspect -f '{{.State.Status}}' deeptempo-postgres 2>/dev/null || echo missing)" != "running" ]; then
    say "ERROR: the Vigil stack is not running. Start it first: ./start.sh" >&2
    say "       (docker inspect, not docker ps — ps can lie about exited containers.)" >&2
    exit 1
fi

if [ ! -e "/sys/class/net/$SPAN" ]; then
    say "WARNING: interface '$SPAN' does not exist on this host."
    say "         Zeek will fail to start. Pass --span <mirror-nic> (see demo/zeek/README.md)."
fi

# --- 2. Log directories -------------------------------------------------------
say "==> [2/5] Zeek log directory: $LOGS"
run mkdir -p "$LOGS/archive"

# --- 3. Bring the pipeline up -------------------------------------------------
say "==> [3/5] Starting zeek, rita, rita-clickhouse, wazuh-manager"
export SPAN_INTERFACE="$SPAN"
export ZEEK_LOGS_DIR="$LOGS"
export WAZUH_INDEXER_URL="$INDEXER_URL"
export WAZUH_INDEXER_USER="$INDEXER_USER"
# The indexer password is never taken as an argument (it would land in shell
# history and ps). Export WAZUH_INDEXER_PASS before invoking, or set it in the
# manager later; the manager starts either way and filebeat retries.
run dc_demo up -d "${DEMO_SERVICES[@]}"

# --- 4. Hourly RITA import ----------------------------------------------------
say "==> [4/5] RITA import crontab"
CRON_LINE="5 * * * * ZEEK_LOGS_DIR=$LOGS $REPO_ROOT/demo/rita-import.sh >> $LOGS/rita-import.log 2>&1 $CRON_TAG"
if [ "$DRY" = 1 ]; then
    say "DRY: would install: $CRON_LINE"
else
    existing="$(crontab -l 2>/dev/null || true)"
    { printf '%s\n' "$existing" | grep -v -F "$CRON_TAG" || true
      printf '%s\n' "$CRON_LINE"; } | crontab -
    say "    installed (five past the hour; log: $LOGS/rita-import.log)"
fi

# --- 5. Backups (opt-in) ------------------------------------------------------
if [ "$WITH_BACKUPS" = 1 ]; then
    say "==> [5/5] Backup destination"
    STATE_DIR="$(vigil_state_dir)"
    BACKUP_NAME="local-disk"
    PASSPHRASE_SECRET="backup_restic_passphrase"

    # The passphrase and the JWT live in the encrypted secret store, which only
    # the backend container can open. Mint and store both inside containers so
    # no secret value ever touches the host shell.
    if [ "$DRY" = 1 ]; then
        say "DRY: would mint $PASSPHRASE_SECRET and store JWT_SECRET_KEY in the secret store"
        say "DRY: would write backups.json to $STATE_DIR and the vigil_home volume"
    else
        docker exec -i deeptempo-backend python - <<'PY'
import secrets
from core.secrets import get_secret, set_secret
if not get_secret("backup_restic_passphrase"):
    assert set_secret("backup_restic_passphrase", secrets.token_urlsafe(48))
    print("minted backup_restic_passphrase")
else:
    print("backup_restic_passphrase already present")
# The wrapping-key snapshot reads JWT_SECRET_KEY from the store, but the
# schedule loop's container never has it in its env. Copy it from this
# container's own env into the store; the value never leaves the container.
if not get_secret("JWT_SECRET_KEY"):
    import os
    jwt = os.environ.get("JWT_SECRET_KEY", "")
    if jwt:
        assert set_secret("JWT_SECRET_KEY", jwt)
        print("stored JWT_SECRET_KEY")
    else:
        print("WARNING: JWT_SECRET_KEY not in backend env; no wrapping-key snapshot")
else:
    print("JWT_SECRET_KEY already present")
PY

        # backups.json: the State Directory copy is what start.sh's
        # start_backup_loop looks for; the volume copy is what the always-on
        # backup service mounts at /home/vigil/.vigil.
        cat > "$STATE_DIR/backups.json" <<JSON
[
  {
    "name": "$BACKUP_NAME",
    "repo": "/backup/repo",
    "passphrase_secret": "$PASSPHRASE_SECRET",
    "interval_hours": ${BACKUP_INTERVAL_HOURS:-24},
    "keep_last": ${BACKUP_KEEP_LAST:-14},
    "default": true
  }
]
JSON
        chmod 600 "$STATE_DIR/backups.json"
        # Write through the running backup container into the vigil_home volume.
        vol_ctr="$(docker ps --format '{{.Names}}' | grep -E '^(vigil-backup|vigil-backup-loop|deeptempo-backup)' | head -1 || true)"
        if [ -n "$vol_ctr" ]; then
            docker cp "$STATE_DIR/backups.json" "$vol_ctr:/home/vigil/.vigil/backups.json"
        else
            say "    note: no backup container running; the volume copy will come from the next ./start.sh"
        fi
        # The restic repo volume is created root-owned; the loop runs as uid 1000.
        repo_vol="$(docker volume ls --format '{{.Name}}' | grep -E 'vigil_backup_repo$' | head -1 || true)"
        if [ -n "$repo_vol" ]; then
            docker run --rm -v "${repo_vol}:/repo" alpine:3 sh -c 'chown -R 1000:1000 /repo' >/dev/null
        fi
        # (Re)start the schedule loop; start.sh starts it when backups.json exists.
        docker rm -f vigil-backup-loop >/dev/null 2>&1 || true
        ./start.sh >/dev/null 2>&1 || say "    note: ./start.sh reported a problem; check it before trusting the schedule"
        say "    backups.json installed; the loop snapshots every ${BACKUP_INTERVAL_HOURS:-24}h into the vigil_backup_repo volume"
    fi
else
    say "==> [5/5] Backups: skipped (pass --with-backups to configure the restic destination)"
fi

# --- Handoff ------------------------------------------------------------------
cat <<EOF

Pipeline is up. Remaining steps are in the Vigil UI, not here:

  1. Settings -> Integrations -> elastic-siem
       indexer URL:    $INDEXER_URL
       account:        $INDEXER_USER  (read-only)
       index_pattern:  wazuh-alerts-4.x-*
       min_rule_level: 7
  2. First import (then hourly from cron):  ./demo/rita-import.sh
  3. Enroll agents against this manager (127.0.0.1:1515 from the manager host).
  4. Verify the mirror before trusting findings:
       sudo tcpdump -ni $SPAN -c 50 tcp

Sanitized sample data for a demo without live traffic: demo/data/ (upload
demo/data/rita-beacons.csv through the CSV importer to get findings immediately).

EOF
