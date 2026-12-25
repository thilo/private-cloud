# AGENTS.md

Context for anyone — human or agent — changing this repo, limited to what the
files themselves don't tell you.

## Scope

A single-user, single-node stack on a 4 GB VPS. That is a constraint, not an
accident: multi-node orchestration, HA, secret managers and tuning knobs nobody
sets are out of scope. When a change adds operational surface, the bar is "does
this one box need it?".

No speculative configuration — no unused env vars, no "nice to have" toggles, no
options with a single caller. Build what is asked for or what is actually used.

## Documentation convention

- **Details live where they take effect.** A mount option is explained in the
  `volumes:` block that sets it, a memory ceiling next to the `mem_limit`, a
  header policy in the `Caddyfile`, a script's behaviour in its own header. If
  you change a flag, update the comment beside it.
- **The README stays high-level:** what the stack does, how to run it, and the
  properties a user cares about. It links to the file carrying the reasoning
  instead of repeating it — don't move explanations back into it. Its "Files"
  section is the map of which file to open; keep it accurate, don't duplicate it
  here.
- **Comments are factual and terse** — what the setting does and why it is set
  that way. No editorializing.
- **Committed `*.example` files use placeholders** (`example.com`, `CHANGEME`).
  Real domains, hosts and passwords belong only in the gitignored `.env`,
  `.env.production` and `*.setup` files.
- **Env values that need quoting must have it.** Compose reads the file as plain
  `KEY=VALUE`; `backup.sh`, `prod-setup.sh` and `verify.sh`
  `source` it as shell. Anything with whitespace, `$` or a backtick reads
  differently to the two, and the shell reading wins silently. `verify.sh` lints
  for it — run it after editing an env file or template.

## Committed text (comments, README, CHANGES.md, commit messages)

- No grading adjectives ("generous", "robust", "matters more here"), no selling.
- Nothing unique to one deployment: no incident dates, measured sizes, asset counts,
  host specs, hostnames, IPs, addresses. Describe the defect and the fix, or the
  mechanism.
- Measurements go in one terse line beside the setting they justify, never in the
  README.
- One place per rationale. Search for an explanation before writing it; if it exists,
  point at it.
- No decision history: no "as discussed", "we considered X", "X was rejected".
  Exception: this file may name a rejected design so it isn't proposed again.
- Only actors act. Docs never do anything, and a docs-only change is never phrased as
  system behaviour.
- Before committing, scan the whole diff for grading adjectives, dates, measured
  numbers, host facts and duplicated rationale.

## CHANGES.md

- One line for the change; changed entries mark the delta with "now". Add a reason only
  when the reader can't infer it and no comment beside the setting already carries it.
- Keep it high-level: what changed for the reader; the mechanism stays in commits and
  comments. Fixes made while a feature was still unreleased fold into its entry.
- No non-changes ("X was already current"); report those in the reply instead.
- A version bump is old version → new version. Don't copy older entries as precedent;
  they predate these rules.

## Commit messages

- Subject: one imperative line, no trailing period.
- Body: one paragraph of three or four lines: what was wrong and why the fix works.
  More mechanism belongs in a comment beside the code.
- No `Co-Authored-By` trailer for an AI assistant unless asked.

## Deployment reality

- The production host has **no git checkout**. `scripts/deploy.sh` copies the
  repo there, so **whatever is in the working tree at copy time is what
  ships** — be on `main` and clean before running it.
- Runtime secrets live **outside** the deploy directory in `/root/.env.production`.
  `deploy.sh` replaces it with the local `.env.production` and keeps the previous
  one, secrets included, as `/root/.env.production.bak`.
  `/root/.env.production.setup` exists only until the first `up`. Every
  production command needs `scripts/prod.env` sourced; without it Compose
  targets the local stack and the wrong env file. Root login shells source it
  once `prod-setup.sh` has run; a non-interactive `ssh host cmd` does not.
- Overlays are how local and production differ. Never fork
  `docker-compose.yml` per environment.

## Operating

- Prefer the small fix over a refactor that doesn't remove the constraint behind the bug.
- Never print whole config blobs, env files or `docker inspect` output; assume they hold
  credentials. Immich's `system-config` stores the SMTP password in cleartext; query a
  subtree or strip the path with `#-`.
- Connect to production only when asked for production work. Anything irreversible gets
  a rollback copy first.

## Testing

- `scripts/verify.sh` **cannot run unattended**: the Immich test prompts for the
  admin email and password (that account is created in the browser and stored
  nowhere on disk). A run that stalls there is not a regression.
- The local stack needs `node` and `python3` on the host. The Samba simulator
  exercises the same mount path as production, so mount-option changes can and
  should be tested locally before they ship.
- **Immich upload speed: tuning stopped at the CIFS mount options.** A
  local-first write path (staging uploads on local SSD behind a storage-template
  loopback, or a mergerfs union over the mount) was rejected: too much machinery
  and failure surface for one user's camera roll.
- **Seafile sync throughput is CPU-bound, not storage-bound.** Measured: the ML
  worker competes for the two cores during a large sync. Optimising the storage
  path further won't move it.
