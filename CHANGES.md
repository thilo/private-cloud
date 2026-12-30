# Changelog

Versions follow [semantic versioning](https://semver.org/);
This repo versions the orchestration (compose files, `Caddyfile`, scripts, docs) only.

## [1.19.2] — 2026-12-30

### Security

- Vaultwarden `1.37.5-alpine` → `1.38.0-alpine`: fixes two security
  vulnerabilities and is required for clients 2026.12.0+. New accounts need
  clients 2026.10.1 or later.

## [1.19.1] — 2026-12-29

### Fixed

- `navidrome` `0.66.0-hidden.1` → `0.66.0-hidden.2`: the hide button now has the
  same color as the heart.

## [1.19.0] — 2026-12-29

### Changed

- `navidrome` `0.65.0-hidden.1` → `0.66.0-hidden.1`: fixes nine security
  vulnerabilities, adds album covers from Deezer, and shows the sample rate and
  bit depth of lossless tracks. The first start converts the dates in the
  database, which older versions cannot read afterwards. Smart playlists sorted
  by title, album, artist or date added may change order.

## [1.18.0] — 2026-12-29

### Changed

- Gallery `v5.12.0` → `v6.0.1` (Immich 3.4.3 → 4.0.1): adds HDR previews, pinned
  albums, bulk tag editing and album notifications through Apprise. The first
  start migrates the database and rebuilds the search indexes. New shared links
  no longer allow uploads by default.
- `navidrome-sonic` `1.1.0` → `1.2.0`: Instant Mix now varies between requests,
  and an unreadable file no longer breaks similarity for the whole library. The
  plugin changed, so Navidrome disables it until an admin enables it again.

## [1.17.0] — 2026-12-20

### Changed

- Gallery `v5.11.2` → `v5.12.0` (same Immich 3.4.3 base): adds the native
  Gallery apps for iOS and Android.

## [1.16.0] — 2026-12-20

### Changed

- `navidrome-upload` `0.1.5` → `0.1.7`: uploads can now replace tracks already
  in a library, the same song on another album now gets its own copy, uploads
  started together now stay within the staging quota, and a failed scan no
  longer shows the Subsonic login.

## [1.15.3] — 2026-12-18

### Security

- The Navidrome fail2ban filter now reads only the client's own address, so a
  forged `X-Request-Id` can no longer get another address banned.
- `verify.sh` now closes Vaultwarden signups again when a run is interrupted.
- Navidrome now trusts only Caddy's address for forwarded client IPs and
  `Remote-User` logins, no longer the whole network it shares with Caddy.
- `prod-setup.sh` now ends by printing the first-start command with the setup
  overlay.
- The setup overlay now keeps Navidrome's log out of the journal, so the admin
  password it logs once goes with the container.

## [1.15.2] — 2026-12-17

### Security

- Gallery `v5.11.1` → `v5.11.2`: fixes remote code execution through metadata
  embedded in uploaded files (Immich 3.4.3 fix).

## [1.15.1] — 2026-12-15

### Security

- fail2ban now doubles an address's sshd ban each time it is banned again, up
  to a week.

## [1.15.0] — 2026-12-14

### Security

- Navidrome now trusts `X-Forwarded-For` from Caddy, so its login limiter
  counts per client instead of one bucket shared by everyone; navidrome-upload
  now reaches Navidrome over a network of its own.
- fail2ban now bans clients after repeated failed Immich or Navidrome logins,
  Subsonic API included. Re-run `prod-setup.sh` once after deploying this
  version.
- Caddy now also joins an IPv6 network, so IPv6 clients reach it with their
  own address instead of a Docker gateway's.

## [1.14.0] — 2026-12-13

### Security

- Caddy now reaches Vaultwarden, Seafile and Navidrome each over a network of
  its own instead of the shared `proxy` bridge, which now holds only Caddy and
  Immich; `volume-init` and `immich-preview-mover` now have no network.
- `prod-setup.sh` now turns off SSH password logins. Re-run it once after
  deploying this version.
- `deploy.sh` now leaves the deploy directory owned by root.
- Every long-running service now has a `pids_limit`.

## [1.13.1] — 2026-12-13

### Security

- Caddy now drops client-sent `Forwarded`, `X-Real-IP` and similar client-IP
  headers before proxying, so no upstream can take a forged one for the client
  address.

## [1.13.0] — 2026-12-12

### Changed

- `restore.sh` is folded into `backup.sh`: `backup.sh --check` and
  `backup.sh restore [component] --yes` now replace `restore.sh --check` and
  `restore.sh [component] --yes`.
- `backup.sh` no longer writes the sha256 manifest; `--check` relies on gzip's
  own CRC, and now fails when a dump is older than two days.
- `prod-setup.sh` now links the `systemd` units from the deploy directory
  instead of copying them, and `deploy.sh` reloads them, so a deployed unit
  change takes effect without re-running `prod-setup.sh`.
- `prod-setup.sh` now makes root login shells source `scripts/prod.env`.
- Re-run `prod-setup.sh` once after deploying this version: the restore-check
  unit still calls the removed `restore.sh` until it does.

## [1.12.0] — 2026-12-06

### Changed

- `navidrome` `0.64.2-hidden.3` → `0.65.0-hidden.1`: the fork now carries
  upstream [Navidrome 0.65.0](https://github.com/navidrome/navidrome/releases/tag/v0.65.0).
- `navidrome-upload` `0.1.4` → `0.1.5`: an upload holding a track without an
  album now imports instead of failing, and imports now treat tags as untrusted
  input.

## [1.11.0] — 2026-12-06

### Changed

- Image versions are now pinned in `docker-compose.yml` instead of the env files, so a deploy always ships the committed versions.

## [1.10.3] — 2026-12-02

### Security

- Seafile `13.0.30` → `13.0.31` and notification-server `13.0.29` → `13.0.31`.

## [1.10.2] — 2026-12-02

### Security

- Caddy `2.11.4` → `2.11.9`.

### Changed

- Helper containers (volume-init, preview mover, Storage Box simulator) `alpine:3.20` → `alpine:3.24`; 3.20 is end of life.

## [1.10.1] — 2026-11-26

### Security

- Seafile `13.0.25` → `13.0.30` and notification-server `13.0.21` → `13.0.29`.
- Vaultwarden `1.37.2-alpine` → `1.37.5-alpine`.

## [1.10.0] — 2026-11-26

### Changed

- The Seafile notification server now has no internet access: it moved off the
  `proxy` bridge onto an internal network shared only with Caddy.

## [1.9.4] — 2026-11-23

### Changed

- Gallery `v5.9.0` → `v5.11.1` (Immich 3.4.2 base): faces and pets across whole
  videos, tags in the app, JPEG XL.

## [1.9.3] — 2026-11-21

### Changed

- `navidrome-sonic` `0.4.0` → `1.1.0`: mood playlists now hold 50 tracks picked at
  random from those that fit the mood, and refresh every other day instead of
  weekly.

## [1.9.2] — 2026-11-20

### Changed

- `navidrome` `0.64.2-hidden.2` → `0.64.2-hidden.3`: search results come back in
  full pages when items are hidden, and an artist is hidden only when all its
  albums in the libraries the user can see are hidden.

## [1.9.1] — 2026-11-20

### Changed

- `navidrome` `0.64.2-hidden.1` → `0.64.2-hidden.2`: an artist whose albums are
  all hidden no longer appears in artist lists and search.

## [1.9.0] — 2026-11-20

### Added

- Navidrome songs and albums can be hidden per user and shown again with an
  "Include Hidden" filter, in the web UI and the Subsonic API.

### Changed

- `navidrome` is now built on the host from the `thilo/navidrome` fork
  (`NAVIDROME_VERSION` `0.64.2` → `0.64.2-hidden.1`), not pulled as
  `deluan/navidrome`.

## [1.8.8] — 2026-11-14

### Changed

- `immich-preview-mover` now walks the whole thumbs tree once a day and on start;
  the 5-minute sweeps in between read only recently changed directories. Its
  `--once` option is gone; restarting the service runs the same full pass.

## [1.8.7] — 2026-11-05

### Changed

- `navidrome-upload` `0.1.3` → `0.1.4`: uploads now get cover art from the Cover
  Art Archive only, no longer from an iTunes name search.

## [1.8.6] — 2026-11-04

### Security

- Caddy now accepts plain TCP only, no MPTCP (CVE-2026-98432 mitigation).

## [1.8.5] — 2026-11-04

### Changed

- `navidrome-upload` `0.1.2` → `0.1.3`: uploaded tracks without an album now go
  to `Artist/Unknown Album/` instead of `Artist/Non-Album/`.

## [1.8.4] — 2026-11-04

### Changed

- `navidrome-upload` `0.1.1` → `0.1.2`: uploads are now matched against
  MusicBrainz, and empty tags are filled from the uploaded folder and file names.

## [1.8.3] — 2026-11-04

### Fixed

- The Immich server now returns the memory of a thumbnail burst to the OS instead
  of keeping it while idle.

## [1.8.2] — 2026-11-04

### Changed

- `navidrome-sonic` `0.3.0` → `0.4.0`, a Go rewrite without Python. The plugin has
  to be enabled again (see its release notes).

## [1.8.1] — 2026-11-04

### Fixed

- Navidrome no longer fills its process limit every two hours, which crashed
  library scans and made the mount watchdog restart the Storage Box services.

## [1.8.0] — 2026-11-04

### Added

- Music upload page at `https://music.…/upload/` from
  [navidrome-upload](https://github.com/thilo/navidrome-upload) `0.1.1`, for
  Navidrome admins with their Navidrome login: resumable uploads of audio files,
  folders or zip archives, tagged and filed by beets without duplicates, then
  scanned.

## [1.7.0] — 2026-11-03

### Added

- Weekly mood playlists per Navidrome user, from `navidrome-sonic` `0.2.0` →
  `0.3.0`. The first start re-analyses the library, and the plugin has to be
  enabled again, now for all users (see its release notes).

## [1.6.1] — 2026-11-02

### Changed

- `navidrome-sonic` `0.1.0` → `0.2.0`, which decodes audio for analysis with less CPU.

## [1.6.0] — 2026-10-26

### Added

- Navidrome — music streaming over the Subsonic API from the `music/` folder on
  the Storage Box, mounted read-only, one library per folder below it. Instant
  Mix and similar tracks come from what the music sounds like, through the
  `navidrome-sonic` sidecar and its plugin, which has to be enabled once after
  the first `up` (README, Music library). An existing install needs
  `NAVIDROME_DOMAIN`, `NAVIDROME_VERSION`, `NAVIDROME_SONIC_VERSION`,
  `NAVIDROME_LIBRARY` and `NAVIDROME_PASSWORD_KEY` in its env file,
  `NAVIDROME_ADMIN_PASSWORD` in its setup file for the first `up` with
  `docker-compose.setup.yml`, which seeds the admin, and a re-run of
  `prod-setup.sh`.
- `backup.sh` and `restore.sh` now cover Navidrome's database and artwork,
  `mount-watchdog.sh` its mounts, and `verify.sh` searches, fetches album art,
  streams a track and asks for similar ones.

### Changed

- `prod-setup.sh` now installs Ubuntu's HWE kernel when the running kernel lacks
  `nls_utf8`, which the music mount needs, and skips zswap parameters the kernel
  does not have.

## [1.5.3] — 2026-10-22

### Security

- Gallery `v5.8.0` → `v5.9.0`, which ships Node.js 24.22.1 (Brotli decoder RCE, CVE-2026-111497).

## [1.5.2] — 2026-10-13

### Changed

- Gallery `v5.6.0` → `v5.8.0`.
- `immich-ml` now loads the `v2` model revision.

## [1.5.1] — 2026-09-20

### Fixed

- Seafile now sets `NOTIFICATION_SERVER_URL` and `INNER_NOTIFICATION_SERVER_URL`;
  without them real-time push never worked and clients silently fell back to
  polling.

### Changed

- `verify.sh` now completes a websocket upgrade on the URL Seafile advertises and
  checks the sidecar from inside the server, instead of pinging it through Caddy.

## [1.5.0] — 2026-09-14

### Added

- `prod-setup.sh` now installs and enables fail2ban.
- `prod-setup.sh` now writes an sshd drop-in that turns off X11, TCP and agent
  forwarding.

## [1.4.2] — 2026-09-14

### Fixed

- `backup.sh` and `restore.sh` no longer fall back to copying the live SQLite files
  when `sqlite3` is absent — `prod-setup.sh` installs it, and that copy was not
  restorable.

## [1.4.1] — 2026-09-13

### Changed

- Gallery `v5.5.0` → `v5.6.0`.

## [1.4.0] — 2026-09-11

### Added

- `scripts/deploy.sh` — copies the working tree to the host and reconciles the stack.
  The host has no git, so it refuses to run from a branch other than `main`.

### Changed

- `prod-setup.sh` now caps the systemd journal at 1 GB.
- README updated about removing `/root/.env.production.setup` from the server after the first `up`.

## [1.3.3] — 2026-09-08

### Changed

- Vaultwarden `1.37.1-alpine` → `1.37.2-alpine` — required for clients 2026.8.0+.

## [1.3.2] — 2026-09-07

### Fixed

- `mount-watchdog.sh` no longer reads a container that has just started as a wedged
  mount. A container comes up before its mount does, so a deploy landing between two
  ticks looked exactly like a wedge and got bounced mid-deploy; containers younger
  than the grace period are now left alone, and a tick that skipped one keeps the
  state file instead of reporting recovery.

## [1.3.1] — 2026-09-07

### Changed

- Gallery `v5.3.0` → `v5.5.0`.

## [1.3.0] — 2026-09-06

### Added

- `immich-preview-mover`, an optional service that keeps Immich's previews on the
  Storage Box and only its thumbnails on local SSD. Immich puts both derivatives in
  one directory and separates them by filename, so no mount can split them; the
  service moves each finished preview and leaves a symlink, so the path in
  `asset_file.path` still resolves and the database is untouched. It also deletes
  previews nothing points at any more, monthly. `--once` runs a single pass, which is
  also the migration of an existing `thumbs/` tree; `--reclaim` runs the cleanup by
  hand, deleting only when given `--yes`.

### Changed

- `mount-watchdog.sh` checks and bounces `pc-immich-preview-mover` as well. It holds
  the same Storage Box mount, and that connection only drops when every container
  holding it stops.

## [1.2.4] — 2026-08-15

### Fixed

- `mount-watchdog.sh` now stops and starts the containers together instead of one at
  a time. Both mounts share one connection to the box, and the kernel keeps that
  connection alive while any container still holds it, so a container restarted on
  its own came back to the same broken connection. Its cooldown, attempt count and
  `OnFailure=` alert are now per incident rather than per container.

## [1.2.3] — 2026-08-14

### Fixed

- Both Storage Box volumes pass `addr=${SB_HOST}`, which stops Docker's local
  volume driver from replacing the hostname in `device:` with an IP. The mount
  keeps the hostname, so the kernel can resolve the box's current address when it
  reconnects.

## [1.2.2] — 2026-08-13

### Fixed

- `mount-watchdog.sh` skipped any container that was not running, so one whose
  CIFS volume failed to mount was never retried. It now starts those too; a
  container stopped by hand has no `State.Error` and is still left alone.
- `mount-watchdog.sh` mails through `OnFailure=` after three failed recovery
  attempts, once per incident. It previously exited 0 always, so no alert could
  fire.

## [1.2.1] — 2026-08-11

### Changed

- `security_headers` also removes `Via`, which named the proxy on every
  response.
- `CADDY_IMAGE` pins an exact Caddy version instead of the floating `2-alpine`
  tag, matching how the other images are pinned.

## [1.2.0] — 2026-08-11

### Added

- `prod-setup.sh` pins `docker-ce` and `containerd.io` to the majors named by
  the new `DOCKER_MAJOR`/`CONTAINERD_MAJOR` env values, and allows the Docker
  repo in `unattended-upgrades`. The engine was previously never patched
  automatically; a new major still never arrives unattended.
- `pc-docker-major-check.timer` (Mondays 06:00) mails when a `docker-ce` major
  above the pin exists. Docker patches only the current major, so the pin would
  otherwise become a silent freeze.

### Changed

- `prod-setup.sh` writes `live-restore` into `/etc/docker/daemon.json` and
  merges that file with `jq` instead of leaving it untouched when present.
  Daemon upgrades no longer bounce the stack, and re-running the script applies
  the setting without clobbering keys it does not own.

## [1.1.3] — 2026-08-08

### Changed

- `immich-ml` and `immich-server` divide the CPU by relative weight
  (`cpu_shares`) instead of fixed `cpus:` quotas. `immich-ml` keeps its previous
  share while `immich-server` is busy, but is no longer throttled against CPU
  nothing else is using.

## [1.1.2] — 2026-08-06

### Changed

- `prod-setup.sh` selects the zswap `zsmalloc` pool and the `lzo-rle`
  compressor instead of the kernel defaults `zbud`/`lzo`, and puts all three
  zswap settings on the kernel cmdline via
  `/etc/default/grub.d/99-private-cloud.cfg`. They are module parameters, so a
  runtime write alone reverts on reboot.

## [1.1.1] — 2026-08-05

### Changed

- Gallery `v5.2.3` → `v5.3.0` (Immich 3.0.3 → 3.1.0 base).
- `immich-ml` `mem_limit` `1024m` → `1280m`. Face detection, CLIP, OCR and object
  detection load as a burst when a job wakes the idle container, and that burst
  reached the old ceiling.

## [1.1.0] — 2026-08-01

### Added

- Weekly restore check: `pc-restore-check.timer` (Sundays 05:00) runs the
  existing `restore.sh --check`, so a backup that exists but does not restore is
  caught within a week instead of at the moment it is needed. It skips itself
  when `DATA_ROOT` has under 6 GB free — the scratch load needs room for a
  transient copy of the Immich DB, plus recycled WAL.
- Failed-timer email alerts: `OnFailure=` on `pc-backup.service` and
  `pc-restore-check.service` starts `pc-notify-failure@.service`, which mails the
  unit's status and journal tail with `curl` (no MTA on the host). Off unless
  both `SMTP_HOST` and the new `ALERT_EMAIL` are set — the same switch the rest
  of the mail config uses. Not wired to `pc-mount-watchdog`, whose 60s timer
  would mail on every failed check.
- `verify.sh` now checks the env files for values that `source` and Compose
  would read differently — unquoted whitespace, or `$`/backticks the shell
  expands — and refuses to run until they are quoted.
- `TimeoutStartSec=1800` on `pc-backup.service` and `pc-restore-check.service`;
  `Type=oneshot` defaults to no start timeout, so a wedged CIFS mount could hang
  a unit indefinitely.

## [1.0.1] — 2026-07-31

### Changed

- Gallery `v5.2.2` → `v5.2.3` (same Immich 3.0.3 base, so no geodata re-import).
- Vaultwarden `1.36.0-alpine` → `1.37.1-alpine` — required for clients 2026.7.0+,
  and carries the security fixes from the 1.37.0 advisories.
- Seafile `13.0-latest` → `13.0.25` and notification-server `13.0-latest` →
  `13.0.21`: both were floating tags in a block that claims pinning. Their patch
  numbers do not track each other; `13.0.21` is what `13.0-latest` resolved to.

### Fixed

- Quoted `SMTP_FROM_NAME` in the env templates. `backup.sh`, `restore.sh` and
  `prod-setup.sh` shell-`source` the env file, so the unquoted `Private Cloud`
  ran `Cloud` as a command and aborted them at exit 127.

## [1.0.0] — 2026-07-30

Initial release.

### Stack

- Seafile (file sync, MariaDB + Valkey, real-time notification server), Noodle
  Gallery (Immich fork: server + ML, Postgres + Valkey) and Vaultwarden behind a
  single Caddy reverse proxy with automatic HTTPS.
- One base `docker-compose.yml` for every environment; local and production
  differ only through overlays (`docker-compose.production.yml`,
  `docker-compose.storagebox-sim.yml`, `docker-compose.setup.yml`).
- Pinned images: Gallery `v5.2.2`, Vaultwarden `1.36.0-alpine`, Seafile
  `13.0-latest`, Caddy `2-alpine`, MariaDB `10.11`, Valkey `8-alpine`, Immich's
  Postgres by digest.

### Storage

- Bulk blobs (Immich originals, Seafile object store) on a CIFS Storage Box;
  databases, thumbnails and caches on local SSD.
- SMB3 transport encryption (sealing) plus `nostrictsync` on the mount.
- `docker-compose.storagebox-sim.yml` runs a throwaway Samba container so the
  production mount path is exercised locally.

### Hardening

- `no-new-privileges` and `cap_drop: ALL` on every service, with only the
  capabilities each image needs; read-only root filesystem on 9 of 10 services,
  most running non-root.
- Databases and immich-ml on egress-blocked internal networks; only Caddy
  publishes host ports.
- Shared Caddy security headers (HSTS, `nosniff`, `Referrer-Policy`, `Server`
  stripped) and client-supplied `X-Forwarded-For` ignored at the edge.
- Setup-only secrets separated from runtime secrets: the first Seafile admin is
  seeded from `docker-compose.setup.yml` and never enters the runtime container
  environment. Vaultwarden runs API-only (web vault and signups off) outside the
  setup overlay.
- `scripts/harden-seafile.sh` applies the Seahub settings the image won't take
  from compose — secure cookies, password and login-attempt policy, 2FA, bounded
  share links, outgoing mail.

### Operations

- `scripts/init.sh` generates the runtime and setup env files with fresh
  secrets; `scripts/prod-setup.sh` prepares the host (packages, swap,
  directories, systemd timers); `scripts/prod.env` points compose and scripts at
  production.
- `scripts/backup.sh` writes verified, consistent dumps to the Storage Box on a
  daily timer; `scripts/restore.sh` restores them and has a non-destructive
  `--check` mode.
- `scripts/mount-watchdog.sh` restarts a container whose CIFS mount has wedged,
  driven by storage-aware healthchecks on a 60s timer.
- `scripts/verify.sh` runs acceptance tests against the real client APIs,
  including a Bitwarden crypto client (`scripts/vw-test.mjs`) that registers an
  account, stores and decrypts an item and enables TOTP 2FA.

### Other

- Optional SMTP configuration for outgoing mail, off by default.
- Memory ceilings on every long-running service, sized for a 4 GB host.
- MIT license and `README.md`.
