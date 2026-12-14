#!/usr/bin/env bash
# Copy this working tree to the production host and reconcile the stack.
#
#   ./scripts/deploy.sh root@<server>
#
# The host has no git checkout, so whatever is in the working tree at copy time
# is what ships, committed or not. The branch check below is the only guard;
# uncommitted edits deploy the same as committed ones.
#
# Image versions are pinned in docker-compose.yml and ship with the tree.
# .env.production here holds only secrets and site settings; this script copies
# it to /root/.env.production (outside the deploy dir, so a re-copy never exposes
# it) and Compose reads it from there. Editing the host's copy by hand would
# make the next deploy silently revert it.
set -euo pipefail
cd "$(dirname "$0")/.."

TARGET="${1:-}"
[[ -n "$TARGET" ]] || { echo "usage: $0 root@<server>" >&2; exit 1; }
DEPLOY_DIR="${DEPLOY_DIR:-/opt/private-cloud}"
ENV_FILE="${ENV_FILE:-.env.production}"

[[ -f "$ENV_FILE" ]] || { echo "$ENV_FILE not found -- see the README" >&2; exit 1; }

branch="$(git rev-parse --abbrev-ref HEAD)"
[[ "$branch" == "main" ]] || { echo "on '$branch', not main -- the working tree is what ships" >&2; exit 1; }

if grep -qn 'CHANGEME' "$ENV_FILE"; then
  echo "$ENV_FILE still contains CHANGEME placeholders" >&2
  exit 1
fi

echo "==> $ENV_FILE -> $TARGET:/root/.env.production"
# Keep one generation back: a bad value here takes the whole stack down, and the
# host's copy is the only one that was known to boot.
ssh "$TARGET" 'cp -a /root/.env.production /root/.env.production.bak 2>/dev/null || true'
scp -q "$ENV_FILE" "$TARGET:/root/.env.production"
ssh "$TARGET" 'chmod 600 /root/.env.production'

echo "==> working tree -> $TARGET:$DEPLOY_DIR"
# The deploy dir matches the tracked tree minus the env templates: excluded
# files never ship, and --delete-excluded removes them from the host too. The
# host's only env file is /root/.env.production, copied above.
# -rlpt is -a without owner and group: root's systemd units run these scripts, so
# they must not keep the laptop user's uid. The chown fixes files an earlier -a
# copy left behind.
rsync -rlpt --delete --delete-excluded \
  --exclude-from=.gitignore \
  --exclude '*.example' \
  --exclude '.claude' \
  --exclude '.git' \
  ./ "$TARGET:$DEPLOY_DIR/"
ssh "$TARGET" "chown -R root:root $DEPLOY_DIR"

echo "==> systemctl daemon-reload"
# The units are linked from the deploy dir (prod-setup.sh step 8), so this
# applies any unit change that just shipped.
ssh "$TARGET" 'systemctl daemon-reload'

echo "==> docker compose up -d"
ssh "$TARGET" "cd $DEPLOY_DIR && . scripts/prod.env && docker compose up -d"

echo "==> fail2ban reload"
# Linked like the units (prod-setup.sh step 10). After the stack is up, so a
# rejected jail file cannot stop the deploy halfway.
ssh "$TARGET" 'fail2ban-client reload >/dev/null' || echo "    fail2ban reload failed — check: fail2ban-client -t" >&2

echo "==> running images"
ssh "$TARGET" 'docker ps --format "{{.Names}}\t{{.Image}}" | sort'
