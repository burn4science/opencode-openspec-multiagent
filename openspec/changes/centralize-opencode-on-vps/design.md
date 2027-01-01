# Design

## Context

Today the harness content is maintained twice: agent definitions exist in both `~/.agents/agents/` and `~/.config/opencode/agents/`, one skill and the custom plugins exist only in `~/.config/opencode/`, and nothing of the OpenCode config is versioned. The private laptop is the only machine with a working setup. The VPS runs Docker 24/7 and is reachable from all private devices over WireGuard (Fritzbox VPN, 192.168.178.0/24 side); the business laptop additionally joins a company VPN (10.8.0.0/24 side). `~/.agents` is already a git repo without secrets; provider keys are already env-indirected in `opencode.json`.

See proposal.md for motivation and scope.

## Goals / Non-Goals

**Goals:**

- One repo, one install script, identical harness on every private machine and the server container.
- A central OpenCode server on the VPS that is reachable only via WireGuard, authenticated, persistent, and holds the migrated session history.
- A runbook that makes deploy, migration, pairing, and upgrades repeatable operations.

**Non-Goals:**

- Automated encrypted backup of the session-data volume (deferred to a follow-up change).
- Native iOS client app (web UI first; evaluate later).
- Hermes integration beyond the existing `coder` provider and an `adapters/hermes/` placeholder.
- Anything installed globally on the business laptop.

## Decisions

### D1: Hub repo layout and symlink installation

The repo stays checked out at `~/.agents` (OpenCode loads it as the compatibility source out of the box). New layout:

```
~/.agents/
├── AGENTS.md                 # global instructions (single source)
├── agents/                   # agent definitions (single source)
├── skills/                   # skills (single source)
├── opencode/                 # binding: opencode.json, cli.json, plugins/
├── infra/vps/                # docker-compose.yml, Dockerfile, .env.example, runbook.md
├── adapters/hermes/          # placeholder, documented as such
├── scripts/install.sh        # symlink installer
└── openspec/
```

`scripts/install.sh` symlinks the canonical paths (`~/.config/opencode/{AGENTS.md,agents,skills,opencode.json,cli.json,plugins}`) to the repo, refusing to overwrite real files without confirmation. It copies nothing.

`cli.json` is the exception, confirmed during implementation: the running
OpenCode TUI owns that file and rewrites it from in-memory state, so a symlink
there is reverted to a real file within milliseconds while any TUI is open. The
installer therefore treats it as a seeded file - it writes the versioned default
only when the path is absent and otherwise leaves the live file alone. The
versioned `opencode/cli.json` stays the reference for a fresh machine; the
machine-local file is TUI state, not harness content.

Alternatives considered: a separate infra repo (rejected: version skew between compose and harness, two clones for one change); chezmoi/nix (rejected: templating machinery for a job that plain symlinks do); syncing by copy (rejected: reintroduces drift immediately).


### D2: Server runtime — compose + official image, thin Dockerfile only as needed

`infra/vps/docker-compose.yml` runs `ghcr.io/anomalyco/opencode:<pinned>` with `serve --hostname 0.0.0.0 --port 4096`, `restart: unless-stopped`, and:

- Port published as `<wireguard-ip>:<port>:4096` — reachable only from the VPN. No router port forwarding, no OpenTunnel relay.
- Bind mounts: repo checkout (harness + config, symlinked inside the image user's home the same way `install.sh` does it, or mounted directly at the canonical paths), a data volume at `/root/.local/share/opencode` (sessions DB), and a workspace directory with the private project clones.
- `.env` (never committed) holds `OPENCODE_PASSWORD`, provider API keys, and `GITHUB_PAT`; all compose values reference variables, nothing hard-coded.

First task in implementation: verify whether the official image ships `git`. If not (or if local MCP servers need tooling), `infra/vps/Dockerfile` adds a thin `FROM ghcr.io/anomalyco/opencode:<tag>` layer installing what is missing. Making the container capable is preferred over fragmenting the config.

Alternative rejected: bare-metal install + systemd on the VPS (the user standardizes on Docker; the official image is maintained upstream).

### D3: Plain HTTP over WireGuard, no TLS, no relay

Traffic between clients and the server is encrypted by the WireGuard tunnel; the server is unreachable outside it. No reverse proxy, no certificates, no domain. This is the simplest configuration with no confidentiality gap. If a later native iOS client demands HTTPS, a Caddy sidecar on the same WireGuard-only port is the documented fallback.

Alternatives rejected: `opencode pair --remote` / OpenTunnel (public third-party relay, unnecessary metadata exposure, unneeded given the VPN); Caddy now (YAGNI).

### D4: One shared config; machine differences via env indirection, not config forks

`opencode/opencode.json` stays a single file. The `lmstudio` provider's `baseURL` becomes `{env:LMSTUDIO_BASE_URL}` (set only on the business laptop); on the VPS the provider is present but inert. Implementation must verify that OpenCode tolerates an unset env indirection at startup (expected: failure only when the provider is used). If local MCP servers (`codegraph`, `agents-md-generator`) fail hard on the server without their binaries, the fix is to install the tooling in the thin Dockerfile (D2), not to fork the config. A server-specific config file is explicitly rejected: two config files is the drift we are eliminating.

### D5: Git authentication in the container

Git inside the container authenticates via a fine-grained GitHub PAT (read/write, scoped to the private repos) from `.env`, wired through a git credential helper that echoes the env var — the token never lands on disk in a repo, in `.git/config`, or in logs. Commit identity comes from the container environment (`GIT_AUTHOR_*` / `GIT_COMMITTER_*`, set by compose from `.env`), so no gitconfig file is mounted. The image marks workspace checkouts safe (`safe.directory = *`) because they are owned by the host deploy user while the container runs as root.

### D6: Session migration — private-only copy, laptop DB stays live
The business/private boundary is the deciding constraint: **business projects stay
on the laptop**, so the laptop's local OpenCode database stays live and is never
archived, renamed or emptied. Only private project work moves to the server.

Migration is a one-way **copy** of the laptop's `~/.local/share/opencode` into the
server's data volume, performed while the laptop's local OpenCode service is
stopped (a consistent snapshot; it is started again afterwards and keeps serving
business work locally). The copy is filtered to **private** content: sessions are
kept only when their `directory` is in `infra/vps/private-dirs.txt` (the private
project paths under `/home/stefan/DEV`, plus `/home/stefan/DEV` itself and
`/home/stefan/.agents`). Everything else - company projects, one-off scratch
directories - never reaches the server.

Consequence: business content never lands on the VPS, so there is nothing to
purge at an employer transition and no reason for a separate cleanup procedure.
A session created under a non-included path is simply absent on the server and
stays available in the laptop's live database.

Storage caveat that shapes the implementation: sessions are rows in a SQLite
database, and the table differs by database age - a fresh server keeps them in
`session_v2`, while the laptop's long-lived database also carries a legacy
`session` table. Child rows live in `message`, `part`, `todo`, `session_inbox`,
`session_asset`, `session_share` and `tool_state`. Neither table is a safe
editing target: filtering by SQL would have to track the v1/v2 split and every
child table. The prune therefore goes through the **HTTP API only**, which the
same binary uses to read both. Verified end to end on a copy of the real laptop
database: 756 sessions read, 656 pruned, 100 private kept.


Rollback remains trivial: the laptop's data directory is never modified.

The real server is stopped for the duration of the copy, because its open
SQLite handle would otherwise see a torn database mid-copy; the rehearsal
container is stopped for the same reason before its volume is read.

**The safety property is structural, not signal-based.** A rehearsal volume is
promotable only when stage 1 has written `infra/vps/.migrate-verified` naming that
exact volume, and that file is written only after the private-only assertion has
passed and the rehearsal server has been stopped to freeze its content. Each run
uses its own project/volume name (PID-scoped), so a run that dies at any point -
Ctrl-C, a dropped SSH session, a sleeping laptop - leaves at most a volume whose
name no other run knows: nothing can promote it, and the next run sweeps it.
Signal traps remain as prompt best-effort cleanup, but bash defers trap handlers
while a foreground child or `wait` is outstanding, so correctness may not rest on
them. A side benefit of stopping the rehearsal server before recording it: a
server left running could keep accepting sessions in arbitrary directories after
the assertion, so the volume could drift away from what was verified.

### D7: Deployment path

The private laptop (this machine) has SSH access to the VPS. Deployment is executed from here following the runbook: clone the hub repo on the VPS, place `.env`, `docker compose up -d`, verify health check, run migration, then pair clients. The runbook also documents WireGuard hygiene for the business laptop (`AllowedIPs` = home network + transfer ranges only) and the upgrade procedure (bump pin, `docker compose pull && up -d`, keep clients current).

## Risks / Trade-offs

- [Official image lacks `git`/tooling for local MCP servers] → thin Dockerfile layer; verified by the health check plus a smoke session in deployment.
- [Unset env indirection or failing local MCP might break server startup] → explicit verification task; fallback is tooling in the image (D2) or, as a last resort, a documented config exception — decided only with evidence.
- [Session migration could surface schema/version skew between laptop and server OpenCode versions] → migrate between matching pinned versions; verify session list before treating migration as done; local archive is the rollback.
- [Server/client version skew over time (clients auto-update)] → runbook pins the server and lists client upgrade as part of the same procedure.
- [PAT theft from VPS] → fine-grained token scoped to private repos only, stored in `.env` with strict permissions, revocable in one step.
- [Melious data-processing terms unverified] → user action item; provider remains enabled but nothing centralizes business data, so exposure is limited to private project content.
- [Single container = single user] → acceptable; this is a personal server. Multi-identity is out of scope.

## Migration Plan

1. Restructure repo (D1), including moving the currently unversioned `~/.config/opencode` content (`opencode.json`, `cli.json`, plugins, missing skill) into it; run `install.sh` on the private laptop; verify a local session sees the same harness.
2. Build infra (D2), deploy on the VPS via SSH, verify health and WireGuard-only reachability.
3. Migrate sessions (D6), verify from the laptop via `opencode --server`.
4. Pair the iPhone web UI; document pairing in the runbook.
5. Business laptop: no install; apply WireGuard route hygiene; verify coexistence of both VPNs.

Rollback: stop the VPS service, remove the compose project; the laptop's archived data and (pre-D1) config backup restore the old world.

## Open Questions

- Native iOS client choice (web UI suffices for now; evaluate after two weeks of use).
- Encrypted backup target and schedule for the data volume (follow-up change).
- Whether Hermes should eventually consume `agents/` directly (adapter placeholder only).
