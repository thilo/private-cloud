#!/usr/bin/env bash
# One-time (idempotent) host preparation for the PRODUCTION server. Run as root
# on the server, from the deployed repo directory, AFTER .env.production exists:
#
#   source scripts/prod.env
#   sudo -E ./scripts/prod-setup.sh
#
# It:
#   1. installs cifs-utils (needed to mount the Storage Box over SMB/CIFS) and,
#      when the kernel lacks nls_utf8, Ubuntu's HWE kernel,
#   2. adds a 2 GB swap file if the host has none (safety net on a 4 GB box),
#   3. creates the per-volume directories on the attached volume (${DATA_ROOT}),
#   4. creates + validates the immich/ and seafile/ subfolders on the Storage Box
#      (a CIFS mount of a missing subpath fails, so they must exist first),
#   5. enables zswap with the zsmalloc pool and the lzo-rle compressor
#      (compresses swap pages in RAM before hitting the swapfile, cutting disk
#      I/O under memory pressure; persisted via GRUB cmdline),
#   6. writes /etc/docker/daemon.json for log rotation and live-restore,
#   7. pins the Docker engine to ${DOCKER_MAJOR}.x and lets unattended-upgrades
#      apply that line's patch releases,
#   8. installs + enables the systemd timers (daily backup, weekly restore check,
#      mount watchdog, weekly Docker-major check),
#   9. caps the systemd journal at 1 GB,
#  10. installs fail2ban with jails for failed Immich and Navidrome logins, and
#      turns off password logins and X11, TCP and agent forwarding in sshd,
#  11. points root login shells at production (sources scripts/prod.env).
set -euo pipefail
cd "$(dirname "$0")/.."
ENV_FILE="${ENV_FILE:-.env.production}"
[[ -f "$ENV_FILE" ]] || { echo "$ENV_FILE not found — run: source scripts/prod.env" >&2; exit 1; }
set -a; . "$ENV_FILE"; set +a

if [[ $EUID -ne 0 ]]; then echo "Run as root (sudo -E $0)." >&2; exit 1; fi

echo "==> [1/11] cifs-utils + sqlite3 + jq (sqlite3 = consistent Vaultwarden backups) + nls_utf8"
need=()
command -v mount.cifs >/dev/null 2>&1 || need+=(cifs-utils)
command -v sqlite3   >/dev/null 2>&1 || need+=(sqlite3)
# jq merges daemon.json in step 6 rather than clobbering keys this script does
# not own.
command -v jq        >/dev/null 2>&1 || need+=(jq)
if [[ ${#need[@]} -eq 0 ]]; then
  echo "    already installed."
else
  apt-get update -qq && apt-get install -y -qq "${need[@]}"
  echo "    installed: ${need[*]}"
fi

# navidrome_music mounts with iocharset=utf8 (docker-compose.yml says why), which fails
# without the kernel's nls_utf8. Ubuntu's GA cloud kernel keeps it in
# linux-modules-extra; the HWE kernel ships it in its base modules and its meta
# package follows kernel updates.
has_nls_utf8() { modinfo -k "$1" nls_utf8 >/dev/null 2>&1; }
newest_kernel() { ls /lib/modules | sort -V | tail -n1; }
reboot_needed=0
if has_nls_utf8 "$(uname -r)"; then
  echo "    nls_utf8 available."
else
  if ! has_nls_utf8 "$(newest_kernel)"; then
    hwe="linux-image-virtual-hwe-$(. /etc/os-release && echo "$VERSION_ID")"
    apt-get update -qq
    if ! apt-cache show "$hwe" >/dev/null 2>&1; then
      echo "    kernel $(uname -r) has no nls_utf8 and there is no $hwe;" >&2
      echo "    install a kernel that ships the module, then re-run." >&2
      exit 1
    fi
    apt-get install -y -qq "$hwe"
    has_nls_utf8 "$(newest_kernel)" || { echo "    $hwe installed but has no nls_utf8." >&2; exit 1; }
    echo "    installed $hwe."
  fi
  reboot_needed=1
fi

echo "==> [2/11] swap"
if [[ -n "$(swapon --show --noheadings 2>/dev/null)" ]]; then
  echo "    swap already active — leaving as is."
else
  fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
  chmod 600 /swapfile
  mkswap /swapfile >/dev/null
  swapon /swapfile
  grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  echo "    created /swapfile (2G) and enabled it."
fi

echo "==> [3/11] data directories on the attached volume (${DATA_ROOT})"
for d in caddy_data vaultwarden_data immich_db immich_modelcache \
         immich_thumbs immich_encoded seafile_db seafile_data navidrome_data; do
  mkdir -p "${DATA_ROOT}/${d}"
done
echo "    created: ${DATA_ROOT}/{caddy_data,vaultwarden_data,immich_db,immich_modelcache,immich_thumbs,immich_encoded,seafile_db,seafile_data,navidrome_data}"

echo "==> [4/11] Storage Box subfolders (//${SB_HOST}/${SB_SHARE}/{immich,seafile,music/${NAVIDROME_LIBRARY}})"
if [[ -z "${SB_PASSWORD:-}" || "$SB_PASSWORD" == "CHANGEME" ]]; then
  echo "    SB_PASSWORD is not set in ${ENV_FILE} — set it, then re-run." >&2
  exit 1
fi
tmpmnt="$(mktemp -d)"
trap 'umount "$tmpmnt" 2>/dev/null || true; rmdir "$tmpmnt" 2>/dev/null || true' EXIT
mount -t cifs "//${SB_HOST}/${SB_SHARE}" "$tmpmnt" \
  -o "username=${SB_USER},password=${SB_PASSWORD},vers=${SB_SMB_VERS},seal"
mkdir -p "$tmpmnt/immich" "$tmpmnt/seafile" "$tmpmnt/music/${NAVIDROME_LIBRARY:?}"
echo "    Storage Box reachable; immich/, seafile/ and music/${NAVIDROME_LIBRARY}/ present."

echo "==> [5/11] zswap (compress swap pages in RAM, reduce swapfile I/O)"
# zswap's zpool/compressor are module params, not sysctls: this write covers the
# running kernel, the cmdline below covers every boot after.
# Kernels from 6.15 on have no zpool parameter: zsmalloc is their only pool.
zswap_params=(enabled=Y zpool=zsmalloc compressor=lzo-rle)
cmdline=()
for p in "${zswap_params[@]}"; do
  key="${p%%=*}"; want="${p#*=}"
  sysfs="/sys/module/zswap/parameters/${key}"
  [[ -e "$sysfs" ]] || { echo "    zswap.${key} not in this kernel — skipping."; continue; }
  if [[ "$want" == Y ]]; then cmdline+=("zswap.${key}=1"); else cmdline+=("zswap.${key}=${want}"); fi
  [[ -w "$sysfs" ]] || { echo "    $sysfs not writable — skipping." >&2; continue; }
  if [[ "$(cat "$sysfs")" == "$want" ]]; then
    echo "    zswap.${key} already $want."
  else
    echo "$want" > "$sysfs"
    echo "    zswap.${key} set to $want for this boot."
  fi
done

# Persist the same parameters on the kernel cmdline. grub-mkconfig sources
# /etc/default/grub.d/*.cfg after /etc/default/grub, so a drop-in appends to the
# cmdline without editing the distro's file. Params repeat harmlessly if that
# file already sets one — for module params the last occurrence wins.
grub_dropin=/etc/default/grub.d/99-private-cloud.cfg
grub_before="$(cat "$grub_dropin" 2>/dev/null || true)"
mkdir -p "$(dirname "$grub_dropin")"
cat > "$grub_dropin" <<EOF
# zsmalloc packs more than two compressed pages per frame and lzo-rle handles
# byte runs; together they measured ~20% less pool than the kernel's zbud/lzo.
GRUB_CMDLINE_LINUX_DEFAULT="\$GRUB_CMDLINE_LINUX_DEFAULT ${cmdline[*]}"
EOF
if [[ "$grub_before" == "$(cat "$grub_dropin")" ]]; then
  echo "    $grub_dropin unchanged."
else
  update-grub 2>&1 | grep -E 'Generating|done|error' || true
  echo "    written $grub_dropin — zswap settings will persist across reboots."
fi

echo "==> [6/11] Docker daemon.json (log rotation + live-restore)"
# live-restore keeps containers running while dockerd restarts, so the upgrades
# step 7 hands to unattended-upgrades do not bounce the stack.
daemon_json=/etc/docker/daemon.json
mkdir -p "$(dirname "$daemon_json")"
# Merge rather than overwrite: keys this script does not own are preserved.
before="$(jq -S . "$daemon_json" 2>/dev/null || echo '{}')"
after="$(jq -S '. + {
  "log-driver": "local",
  "log-opts": {"max-size": "10m", "max-file": "3"},
  "live-restore": true
}' <<<"$before")"
if [[ "$before" == "$after" ]]; then
  echo "    $daemon_json already has the wanted settings."
else
  printf '%s\n' "$after" > "$daemon_json"
  echo "    written $daemon_json."
  # reload picks up log-opts and live-restore without stopping containers;
  # a restart is only needed when the daemon is not running yet.
  if systemctl is-active --quiet docker; then
    systemctl reload docker && echo "    reloaded docker (containers untouched)."
  fi
fi

echo "==> [7/11] Docker upgrade policy (pin ${DOCKER_MAJOR:-?}.x, patch it unattended)"
: "${DOCKER_MAJOR:?not set in ${ENV_FILE}}"
: "${CONTAINERD_MAJOR:?not set in ${ENV_FILE}}"
codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"

pin=/etc/apt/preferences.d/docker-major.pref
cat > "$pin" <<EOF
# Managed by scripts/prod-setup.sh — edit DOCKER_MAJOR/CONTAINERD_MAJOR in the
# env file (which explains the policy) and re-run, instead of changing this file.
Package: docker-ce docker-ce-cli docker-ce-rootless-extras
Pin: version 5:${DOCKER_MAJOR}.*
Pin-Priority: 1000

Package: containerd.io
Pin: version ${CONTAINERD_MAJOR}.*
Pin-Priority: 1000
EOF
echo "    pinned docker-ce to ${DOCKER_MAJOR}.x, containerd.io to ${CONTAINERD_MAJOR}.x."

uu=/etc/apt/apt.conf.d/52unattended-upgrades-docker
installed="$(dpkg-query -W -f='${Version}' docker-ce 2>/dev/null | sed 's/^[0-9]*://' | cut -d. -f1 || true)"

# Withhold the allowed-origin file while the installed major is behind the pin:
# together they would let unattended-upgrades cross the major on its own. The
# pin above is already written (it only ever constrains), so the manual upgrade
# below resolves to the newest ${DOCKER_MAJOR}.x without naming a version.
if [[ -n "$installed" && "$installed" != "$DOCKER_MAJOR" ]]; then
  rm -f "$uu"
  echo "    docker-ce ${installed}.x is installed, but the pin targets ${DOCKER_MAJOR}.x."
  echo "    NOT handing Docker to unattended-upgrades yet — it would cross that major"
  echo "    unwatched. With a fresh backup, in a window you are watching, run:"
  echo "      apt-get install -y docker-ce docker-ce-cli docker-ce-rootless-extras containerd.io"
  echo "    then re-run this script to finish enabling automatic patch upgrades."
else
  cat > "$uu" <<EOF
// Managed by scripts/prod-setup.sh.
//
// Docker's repo is o=Docker, which the stock Allowed-Origins list does not
// cover — without this the engine would never be patched automatically. A
// second declaration APPENDS to the list, so the Ubuntu origins still apply.
Unattended-Upgrade::Allowed-Origins {
        "Docker:${codename}";
};
EOF
  echo "    unattended-upgrades may now patch Docker within ${DOCKER_MAJOR}.x."
fi

echo "==> [8/11] systemd timers (daily backup, weekly restore check, mount watchdog, docker-major check)"
# Links rather than copies the unit files, so a deploy that changes one takes
# effect at deploy.sh's daemon-reload; only a new unit needs this step again.
# A regular file left by an older copy-based install blocks the link, so it goes.
# pc-notify-failure@.service is a template pulled in by OnFailure= — linked,
# never enabled. enable --now is idempotent.
for unit in scripts/systemd/*; do
  dest="/etc/systemd/system/$(basename "$unit")"
  [[ -L "$dest" ]] || rm -f "$dest"
  systemctl link "$PWD/$unit" >/dev/null
done
systemctl daemon-reload
systemctl enable --now pc-backup.timer pc-restore-check.timer pc-mount-watchdog.timer \
  pc-docker-major-check.timer
echo "    installed + enabled: pc-backup.timer, pc-restore-check.timer, pc-mount-watchdog.timer, pc-docker-major-check.timer"

echo "==> [9/11] journald size cap"
# journald's default cap is 10% of the filesystem (at most 4 GB); on the root
# filesystem that space is shared with Docker's images.
journald_dropin=/etc/systemd/journald.conf.d/size.conf
journald_want=$'[Journal]\nSystemMaxUse=1G'
if [[ "$(cat "$journald_dropin" 2>/dev/null)" == "$journald_want" ]]; then
  echo "    $journald_dropin unchanged."
else
  mkdir -p "$(dirname "$journald_dropin")"
  printf '%s\n' "$journald_want" > "$journald_dropin"
  systemctl restart systemd-journald
  echo "    written $journald_dropin and restarted journald."
fi

echo "==> [10/11] fail2ban + sshd forwarding"
if command -v fail2ban-client >/dev/null 2>&1; then
  echo "    fail2ban already installed."
else
  apt-get update -qq && apt-get install -y -qq fail2ban
  echo "    installed fail2ban."
fi
# The Debian packaging enables the sshd jail on its own.
# The app jails and filters are linked from the deploy dir, as the units are in
# step 8. A rejected file must not stop the sshd hardening below.
for f in scripts/fail2ban/*/*.conf; do
  ln -sfn "$PWD/$f" "/etc/fail2ban/${f#scripts/fail2ban/}"
done
systemctl enable fail2ban >/dev/null 2>&1
if systemctl restart fail2ban; then
  echo "    fail2ban enabled, app jails linked."
else
  echo "    fail2ban failed to start — check: fail2ban-client -t" >&2
fi

# sshd here carries admin shells and the rsync deploy, none of which forward,
# and all log in with keys. sshd takes the FIRST occurrence of a keyword and
# Ubuntu's sshd_config includes this directory above its own lines, so the
# drop-in wins unless an earlier drop-in sets the same keyword.
sshd_dropin=/etc/ssh/sshd_config.d/99-private-cloud.conf
sshd_want=$'X11Forwarding no\nAllowTcpForwarding no\nAllowAgentForwarding no\nPasswordAuthentication no'
if [[ "$(cat "$sshd_dropin" 2>/dev/null)" == "$sshd_want" ]]; then
  echo "    $sshd_dropin unchanged."
else
  mkdir -p "$(dirname "$sshd_dropin")"
  printf '%s\n' "$sshd_want" > "$sshd_dropin"
  # Validate before reloading: reload on a rejected file would drop sshd.
  sshd -t || { rm -f "$sshd_dropin"; echo "    sshd rejected the drop-in — removed." >&2; exit 1; }
  systemctl reload ssh
  echo "    written $sshd_dropin and reloaded sshd."
fi

echo "==> [11/11] login shells target production"
# Without these exports Compose targets the base file and the wrong env file.
printf '%s\n' ". $PWD/scripts/prod.env" > /etc/profile.d/private-cloud.sh
echo "    written /etc/profile.d/private-cloud.sh; takes effect at the next login."

echo
if (( reboot_needed )); then
  echo "Host prepared. Reboot onto kernel $(newest_kernel) first: the music mount needs its nls_utf8."
else
  echo "Host prepared."
fi
# The first `up` needs the setup overlay: without it Navidrome starts with no
# admin and serves its open first-user page.
echo "First start (later ones are just: docker compose up -d):"
echo "  source scripts/prod.env"
echo "  docker compose -f docker-compose.yml -f docker-compose.production.yml \\"
echo "    -f docker-compose.setup.yml \\"
echo "    --env-file $ENV_FILE --env-file $ENV_FILE.setup up -d"
