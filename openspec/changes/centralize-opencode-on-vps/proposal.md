# Proposal

## Why

The agentic coding harness (agents, skills, config) currently lives and works only on the private laptop. The goal is to use it for private projects from any device: the private laptop, the business laptop (while connected to the company VPN), and the iPhone, with sessions that can be started on one device and finished on another. The always-on private VPS makes this possible as the central OpenCode server, reachable only through the existing WireGuard VPN, with no cloud relay and no third-party dependency. Business projects stay on company hardware and are out of scope for centralization.

## What Changes

- Restructure `~/.agents` into the single hub repo (private GitHub) with per-concern directories: content roots (`agents/`, `skills/`, `AGENTS.md`), `opencode/` binding (`opencode.json`, `cli.json`, custom plugins), `infra/vps/`, `adapters/hermes/` placeholder, `scripts/install.sh`, `openspec/`.
- **BREAKING** (for machine setup, not for OpenCode itself): `~/.config/opencode/` becomes derived state on every machine. `scripts/install.sh` symlinks the canonical paths (`AGENTS.md`, `agents/`, `skills/`, `opencode.json`, `cli.json`, `plugins/`) to the repo. This removes the existing duplication between `~/.agents/` and `~/.config/opencode/` (team agents exist in both trees; the `opencode-skill-creator` skill and the custom plugins exist only in the canonical tree and are currently unversioned).
- Add a central OpenCode server on the VPS, run via `docker compose`: official image (thin `Dockerfile` layer only if the image lacks `git`), running `serve`, port published only on the WireGuard interface, `OPENCODE_PASSWORD` Basic auth, bind mounts for harness config (from the repo), the session-data volume, and a project workspace, health check on `/api/info`, pinned image version with deliberate upgrades.
- One-time migration of the private laptop's existing session database into the VPS data volume, so old sessions are reachable from all devices.
- Client access per device class:
  - Private laptop: TUI via `opencode --server http://<vps-wg-ip>:<port>`, plus web UI.
  - iPhone: first-party web UI via `opencode pair` over WireGuard (iOS WireGuard app), added to the home screen; native client apps are a later, optional step.
  - Business laptop: stays stateless. No global private harness install; company projects use the employer's harness or a per-project `.opencode/` drop if allowed; private projects are accessed only through the central server, never as local clones.
- Central config variant: `lmstudio` stays defined but inert on the server (`LMSTUDIO_BASE_URL` unset; the provider is company-VPN side, unreachable and business-only); keeps `mistral`, `melious` (pending the user's terms check), and `coder` (Hermes, homelab-side, reachable over WireGuard); all secrets stay env-indirected, held per host in `.env` (server password, provider API keys, GitHub PAT for the agent's git operations).
- `infra/vps/runbook.md`: deploy, session migration, client pairing, WireGuard `AllowedIPs` hygiene (homenet-only, so it never collides with the company VPN), upgrade procedure.

## Capabilities

### New Capabilities

- `harness-distribution`: the hub repo as the single source of truth for harness content and OpenCode config, the install script that derives per-machine state, and the secrets-out-of-repo posture.
- `central-opencode-server`: the VPS server deployment, its WireGuard-only reachability, authentication, persistent data (including the migrated session DB), and health/readiness behavior.
- `device-client-access`: how each device class connects to the central server and the constraints that apply (private laptop full client, iPhone web UI, business laptop stateless).

### Modified Capabilities

(none, this is the first change in this repo)

## Impact

- `~/.agents` repo layout and README ("Setup on a new machine" section must be rewritten around `install.sh`).
- `~/.config/opencode/` on the private laptop is replaced by symlinks during install; existing local OpenCode data (session DB) is migrated to the VPS and the local DB archived.
- VPS: new `docker compose` service, port published on the WireGuard interface, named volumes/bind mounts, `.env` with `OPENCODE_PASSWORD`, provider API keys, and a fine-grained GitHub PAT (read/write, limited to private repos).
- Local MCP servers (`codegraph`, `agents-md-generator`) require tooling in the container; the design decides whether they run on the central server or are disabled there (remote MCP such as `context7` is unaffected).
- Business laptop is intentionally untouched by this change except for the WireGuard route hygiene documented in the runbook.
