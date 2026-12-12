#!/usr/bin/env bash
# Consistent backup of the latency-sensitive (attached-volume) state to the
# Storage Box, its restore check, and its restore.
#
#   source scripts/prod.env
#   sudo -E ./scripts/backup.sh                          # back up (daily timer)
#   sudo -E ./scripts/backup.sh --check                  # verify only, no changes (weekly timer)
#   sudo -E ./scripts/backup.sh restore --yes            # restore EVERYTHING
#   sudo -E ./scripts/backup.sh restore vaultwarden --yes  # restore one component
#   components: immich | seafile | vaultwarden | navidrome | caddy | all
#               (default: all; --check and restore only)
#
# The bulk blobs (Immich originals, Seafile object store, music) already live on
# the box, so they are NOT copied here — enable the box's automatic snapshots and
# they are protected in place. Likewise, a backup overwrites a single "latest"
# set under backup/backups/ and relies on those free, automatic Storage Box
# snapshots for dated history rather than keeping its own rotation.
#
# What a backup captures (all online-consistent, safe to run live):
#   - Immich Postgres      -> pg_dump (immich db), gzip
#   - Seafile MariaDB       -> mariadb-dump --single-transaction of all 3 DBs, gzip
#   - Vaultwarden           -> SQLite .backup (consistent) + data folder, tar.gz
#   - Navidrome             -> SQLite .backup (consistent) + data folder minus cache/, tar.gz
#   - Caddy TLS material    -> tar.gz (so a restore doesn't re-hit Let's Encrypt)
# Each artifact is written to a .partial file, verified, then atomically renamed,
# so a snapshot taken mid-run never captures a half-written file.
#
# --check verifies gzip, loads the Immich dump into a throwaway scratch
# DB, and runs an integrity check on the Vaultwarden and Navidrome SQLite
# snapshots, all WITHOUT changing anything live. It runs weekly on its own timer
# (scripts/systemd/pc-restore-check.*), so a backup that exists but does not
# restore surfaces within a week:
#
#   systemctl start pc-restore-check.service
#
# restore needs the stack up (docker compose up -d) so the database containers
# exist; it stops only the services it touches, restores, and starts them again.
# RESTORING OVERWRITES LIVE DATA — it prompts for confirmation (or pass --yes).
set -euo pipefail
cd "$(dirname "$0")/.."
ENV_FILE="${ENV_FILE:-.env.production}"
[[ -f "$ENV_FILE" ]] || { echo "$ENV_FILE not found — run: source scripts/prod.env" >&2; exit 1; }
set -a; . "$ENV_FILE"; set +a
# Make `docker compose` target the production stack even if prod.env wasn't sourced.
export COMPOSE_FILE="${COMPOSE_FILE:-docker-compose.yml:docker-compose.production.yml}"
export COMPOSE_ENV_FILES="${COMPOSE_ENV_FILES:-$ENV_FILE}"

[[ $EUID -eq 0 ]] || { echo "Run as root (sudo -E $0)." >&2; exit 1; }

log()  { printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >&2; }
fail() { log "ERROR: $*"; exit 1; }

# ---- parse args -------------------------------------------------------------
MODE=backup; ASSUME_YES=0; COMPONENTS=()
for a in "$@"; do
  case "$a" in
    --check) MODE=check ;;
    restore) MODE=restore ;;
    -y|--yes) ASSUME_YES=1 ;;
    immich|seafile|vaultwarden|navidrome|caddy|all) COMPONENTS+=("$a") ;;
    *) fail "unknown argument: $a" ;;
  esac
done
[[ "$MODE" == backup && ${#COMPONENTS[@]} -gt 0 ]] && fail "a backup always covers every component"
[[ ${#COMPONENTS[@]} -eq 0 ]] && COMPONENTS=(all)
printf '%s\n' "${COMPONENTS[@]}" | grep -qx all && COMPONENTS=(immich seafile vaultwarden navidrome caddy)
want() { printf '%s\n' "${COMPONENTS[@]}" | grep -qx "$1"; }

require_running() {
  [[ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" == "true" ]] \
    || fail "$1 is not running — bring the stack up first (docker compose up -d)"
}

for v in DATA_ROOT SB_HOST SB_SHARE SB_USER SB_PASSWORD SB_SMB_VERS \
         IMMICH_DB_USER IMMICH_DB_NAME SEAFILE_DB_ROOT_PASSWORD; do
  [[ -n "${!v:-}" && "${!v}" != "CHANGEME" ]] || fail "$v is not set in ${ENV_FILE}"
done

FILES=(immich-db.sql.gz seafile-db.sql.gz vaultwarden.tar.gz navidrome.tar.gz caddy_data.tar.gz)

# ---- mount the Storage Box --------------------------------------------------
MNT="$(mktemp -d)"; WORK="$(mktemp -d)"; SCRATCH_DB=""
cleanup() {
  [[ -n "$SCRATCH_DB" ]] && docker exec -i pc-immich-db psql -U "$IMMICH_DB_USER" -d postgres -q \
    -c "DROP DATABASE IF EXISTS \"$SCRATCH_DB\" WITH (FORCE);" >/dev/null 2>&1 || true
  umount "$MNT" 2>/dev/null || true; rmdir "$MNT" 2>/dev/null || true; rm -rf "$WORK" 2>/dev/null || true
}
trap cleanup EXIT
log "mounting //${SB_HOST}/${SB_SHARE} ..."
mount -t cifs "//${SB_HOST}/${SB_SHARE}" "$MNT" \
  -o "username=${SB_USER},password=${SB_PASSWORD},vers=${SB_SMB_VERS},uid=0,gid=0,file_mode=0600,dir_mode=0700,seal" \
  || fail "could not mount the Storage Box"
DEST="$MNT/backups"

# ---- backup -----------------------------------------------------------------
if [[ "$MODE" == backup ]]; then
  # Containers must be running for the online dumps.
  for c in pc-immich-db pc-seafile-db pc-vaultwarden pc-navidrome; do require_running "$c"; done
  mkdir -p "$DEST"

  # Stream a producer command to a gzip'd .partial, verify it, then atomically
  # rename over the live file. $1=final filename, rest=command to run.
  put_gz() {
    local name="$1"; shift
    local tmp="$DEST/.$name.partial"
    log "dumping $name ..."
    if ! { "$@" | gzip -9 > "$tmp"; }; then rm -f "$tmp"; fail "$name: dump command failed"; fi
    gzip -t "$tmp" 2>/dev/null || { rm -f "$tmp"; fail "$name: gzip verification failed"; }
    [[ -s "$tmp" ]] || { rm -f "$tmp"; fail "$name: produced an empty dump"; }
    mv -f "$tmp" "$DEST/$name"
  }

  # Tar a data folder with a consistent copy of its SQLite DB (online backup API)
  # in place of the live file and its -wal/-shm. $1=folder, $2=DB file name,
  # rest=extra excludes. The exclude is anchored to the folder's own "./" members,
  # so it skips the live files but not the snapshot added from $WORK.
  # A running Navidrome scan adds images to artwork/hashed/ while tar reads it;
  # tar reports that as exit 1, which leaves every other file intact, so only 2+
  # fails.
  tar_sqlite() {
    local dir="$1" db="$2"; shift 2
    sqlite3 "$dir/$db" ".backup '$WORK/$db'" || { log "$db: sqlite .backup failed"; return 1; }
    tar cf - --warning=no-file-changed --anchored --exclude="./$db*" "$@" \
      -C "$dir" . -C "$WORK" "$db" || [[ $? -eq 1 ]]
  }

  # 1. Immich Postgres — plain SQL, no owner/privs (restores cleanly into a fresh immich db).
  put_gz immich-db.sql.gz \
    docker exec pc-immich-db pg_dump -U "$IMMICH_DB_USER" -d "$IMMICH_DB_NAME" --no-owner --no-privileges

  # 2. Seafile MariaDB — all three databases, transaction-consistent.
  put_gz seafile-db.sql.gz \
    docker exec -e MYSQL_PWD="$SEAFILE_DB_ROOT_PASSWORD" pc-seafile-db \
    mariadb-dump -u root --single-transaction --routines --events \
    --databases ccnet_db seafile_db seahub_db

  # 3. Vaultwarden — consistent SQLite snapshot + the rest of the data folder.
  put_gz vaultwarden.tar.gz tar_sqlite "$DATA_ROOT/vaultwarden_data" db.sqlite3

  # 4. Navidrome — users, playlists, play counts and stars in the DB, plus artwork/,
  # which holds uploaded images the music folder has no copy of. cache/ is rebuilt.
  put_gz navidrome.tar.gz tar_sqlite "$DATA_ROOT/navidrome_data" navidrome.db --exclude=./cache

  # 5. Caddy TLS material (certs/keys) — small; spares a Let's Encrypt re-issue on restore.
  put_gz caddy_data.tar.gz tar cf - -C "$DATA_ROOT/caddy_data" .

  log "backup complete -> //${SB_HOST}/${SB_SHARE}/backups/"
  ( cd "$DEST" && du -h "${FILES[@]}" ) | sed 's/^/  /'
  exit 0
fi

# ---- integrity verification (used by --check and before any restore) --------
[[ -d "$DEST" ]] || fail "no backups/ directory on the Storage Box"
verify_integrity() {
  local f
  for f in "${FILES[@]}"; do
    [[ -s "$DEST/$f" ]] || fail "$f missing or empty in backups/"
    gzip -t "$DEST/$f" 2>/dev/null || fail "$f failed gzip integrity check"
  done
  ( cd "$DEST" && ls -l "${FILES[@]}" ) | sed 's/^/    /' >&2
  log "all artifacts present and gzip-valid."
}

# ---- --check: prove restorability without changing anything -----------------
if [[ "$MODE" == check ]]; then
  # The backup runs daily, so a dump older than two days means it stopped, even
  # when its timer stopped firing and so never failed. Checked before the
  # disk-space skip below, which would otherwise hide it.
  stale=$(find "$DEST" -maxdepth 1 -name '*.gz' -mmin +2880 -printf '%f ')
  [[ -z "$stale" ]] || fail "older than two days: $stale"
  # The scratch load needs room for a transient copy of the Immich DB, and
  # Postgres holds recycled WAL up to max_wal_size before checkpoints wind it
  # back down. Skipping (exit 0) rather than failing keeps a tight disk from
  # mailing an alert every week; the reason lands in the journal.
  avail=$(df -k --output=avail "$DATA_ROOT" | tail -1)
  if [[ "$avail" -lt 6291456 ]]; then
    log "SKIPPED — only $((avail / 1024)) MB free on $DATA_ROOT, need 6 GB for the scratch restore."
    exit 0
  fi
  verify_integrity
  if want immich; then
    require_running pc-immich-db
    SCRATCH_DB="${IMMICH_DB_NAME}_restorecheck"     # dropped by cleanup() on exit
    log "loading Immich dump into scratch DB '$SCRATCH_DB' (non-destructive) ..."
    docker exec -i pc-immich-db psql -U "$IMMICH_DB_USER" -d postgres -q -v ON_ERROR_STOP=1 \
      -c "DROP DATABASE IF EXISTS \"$SCRATCH_DB\" WITH (FORCE);" -c "CREATE DATABASE \"$SCRATCH_DB\";" >/dev/null
    if gunzip -c "$DEST/immich-db.sql.gz" | docker exec -i pc-immich-db psql -U "$IMMICH_DB_USER" -d "$SCRATCH_DB" -q -v ON_ERROR_STOP=1 >/dev/null 2>"$WORK/pg.err"; then
      tbls=$(docker exec pc-immich-db psql -U "$IMMICH_DB_USER" -d "$SCRATCH_DB" -tAc \
        "select count(*) from information_schema.tables where table_schema='public';")
      log "  Immich dump restores cleanly into scratch DB ($tbls tables)."
    else
      log "  Immich scratch restore FAILED:"; sed 's/^/    /' "$WORK/pg.err"; fail "Immich dump is not restorable"
    fi
  fi
  if want vaultwarden; then
    log "checking Vaultwarden SQLite snapshot ..."
    mkdir -p "$WORK/vw"; tar xzf "$DEST/vaultwarden.tar.gz" -C "$WORK/vw"
    res=$(sqlite3 "$WORK/vw/db.sqlite3" "PRAGMA integrity_check;" 2>&1 || true)
    [[ "$res" == "ok" ]] && log "  db.sqlite3 integrity_check: ok" || fail "Vaultwarden db.sqlite3 integrity_check: $res"
  fi
  if want navidrome; then
    log "checking Navidrome SQLite snapshot ..."
    mkdir -p "$WORK/nd"; tar xzf "$DEST/navidrome.tar.gz" -C "$WORK/nd"
    res=$(sqlite3 "$WORK/nd/navidrome.db" "PRAGMA integrity_check;" 2>&1 || true)
    [[ "$res" == "ok" ]] && log "  navidrome.db integrity_check: ok" || fail "Navidrome navidrome.db integrity_check: $res"
  fi
  log "CHECK PASSED — the backup is restorable."
  exit 0
fi

# ---- restore (destructive) --------------------------------------------------
verify_integrity
log "about to OVERWRITE live data for: ${COMPONENTS[*]}"
if [[ "$ASSUME_YES" != 1 ]]; then
  if [[ -t 0 ]]; then
    read -rp "Type RESTORE to proceed: " ans
    [[ "$ans" == "RESTORE" ]] || { log "aborted."; exit 1; }
  else
    fail "refusing to restore without confirmation — re-run with --yes"
  fi
fi

if want immich; then
  log "restore: Immich Postgres"
  require_running pc-immich-db
  docker compose stop immich-server immich-ml >/dev/null 2>&1 || true
  docker exec -i pc-immich-db psql -U "$IMMICH_DB_USER" -d postgres -q -v ON_ERROR_STOP=1 \
    -c "DROP DATABASE IF EXISTS \"$IMMICH_DB_NAME\" WITH (FORCE);" -c "CREATE DATABASE \"$IMMICH_DB_NAME\";" >/dev/null
  gunzip -c "$DEST/immich-db.sql.gz" | docker exec -i pc-immich-db psql -U "$IMMICH_DB_USER" -d "$IMMICH_DB_NAME" -q -v ON_ERROR_STOP=1
  docker compose start immich-server immich-ml >/dev/null
  log "  done (run Generate Thumbnails / Transcode Videos on 'Missing' to rebuild derivatives)"
fi

if want seafile; then
  log "restore: Seafile MariaDB (ccnet_db, seafile_db, seahub_db)"
  require_running pc-seafile-db
  docker compose stop seafile-server >/dev/null 2>&1 || true
  gunzip -c "$DEST/seafile-db.sql.gz" | docker exec -i -e MYSQL_PWD="$SEAFILE_DB_ROOT_PASSWORD" pc-seafile-db mariadb -u root
  docker compose start seafile-server >/dev/null
  log "  done"
fi

if want vaultwarden; then
  log "restore: Vaultwarden data folder"
  d="$DATA_ROOT/vaultwarden_data"; [[ -d "$d" ]] || fail "$d does not exist"
  docker compose stop vaultwarden >/dev/null 2>&1 || true
  find "$d" -mindepth 1 -delete            # also clears any stale db.sqlite3-wal/-shm
  tar xzf "$DEST/vaultwarden.tar.gz" -C "$d"
  chown -R 1000:1000 "$d"                  # vaultwarden runs as uid 1000
  docker compose up -d vaultwarden >/dev/null
  log "  done"
fi

if want navidrome; then
  log "restore: Navidrome data folder"
  d="$DATA_ROOT/navidrome_data"; [[ -d "$d" ]] || fail "$d does not exist"
  docker compose stop navidrome >/dev/null 2>&1 || true
  find "$d" -mindepth 1 -delete            # also clears any stale navidrome.db-wal/-shm
  tar xzf "$DEST/navidrome.tar.gz" -C "$d"
  chown -R 1002:1002 "$d"                  # navidrome runs as uid 1002
  docker compose up -d navidrome >/dev/null
  log "  done"
fi

if want caddy; then
  log "restore: Caddy TLS material"
  d="$DATA_ROOT/caddy_data"; [[ -d "$d" ]] || fail "$d does not exist"
  docker compose stop caddy >/dev/null 2>&1 || true
  find "$d" -mindepth 1 -delete
  tar xzf "$DEST/caddy_data.tar.gz" -C "$d"
  docker compose up -d caddy >/dev/null
  log "  done"
fi

log "restore complete for: ${COMPONENTS[*]}"
docker compose ps --format "table {{.Name}}\t{{.Status}}"
