#!/usr/bin/env bash
# ==============================================================================
# Hourly RITA import for the demo pipeline (the crontab target)
# ==============================================================================
# RITA has no scheduler of its own, and the overlay's rita service is one-shot.
# This wrapper is what the crontab line installed by demo/install.sh calls.
#
# It rides the repo's own dc() from scripts/lib.sh, the same wrapper start.sh
# uses: dc fills the ${POSTGRES_PASSWORD:?} / ${REDIS_PASSWORD:?} interpolations
# the Vigil compose file demands, so a bare `docker compose run rita` from a
# cron shell (which would fail on those) never happens.
#
# The alternative — an installed rita binary against the archive dir — is in
# demo/rita/rita.cron. Use one or the other, not both.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# shellcheck source=../scripts/lib.sh
source "$REPO_ROOT/scripts/lib.sh"
load_env

# The overlay's rita command already carries the import arguments
# (--rolling --database=demo --logs=/zeek-logs/archive).
dc -f demo/docker-compose.demo.yml -p vigil-demo-pipeline run --rm --no-deps rita
