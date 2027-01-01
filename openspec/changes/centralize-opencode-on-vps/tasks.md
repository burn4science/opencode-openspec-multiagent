# Tasks

## 1. Repo restructure (design D1, D4)

- [x] 1.1 Move the unversioned `~/.config/opencode` content into the repo: `opencode.json` and `cli.json` to `opencode/`, the custom plugins (`mistral-models.ts`, `ollama-cloud-models.ts`, `orca-opencode2-status.*`) to `opencode/plugins/`, and the `opencode-skill-creator` skill into `skills/`. Verify: `git status` shows the new files; a diff of moved files against the originals is empty.
- [x] 1.2 Change the `lmstudio` provider `baseURL` to `{env:LMSTUDIO_BASE_URL}` and document `LMSTUDIO_BASE_URL` in the `.env` template. Verify: `opencode.json` parses (JSONC lint) and no literal `10.8.0.x` address remains in versioned config.
- [x] 1.3 Write `scripts/install.sh` (idempotent symlink installer with confirmation-before-overwrite for real files). Verify: run it twice in a row on the private laptop with no changes and no prompts on the second run.
- [x] 1.4 Create `adapters/hermes/` with a README stating it is a documented placeholder, and add `.env.example` at repo root (names only, no values). Verify: `grep` finds no secret values in the repo or its template.
- [x] 1.5 Update the repo README's "Setup on a new machine" and "Repository layout" sections around `install.sh` and the new layout. Verify: the documented steps, followed literally on the private laptop, succeed.

## 2. Local verification of the restructure

- [x] 2.1 Run `install.sh` on the private laptop; verify `~/.config/opencode/{AGENTS.md,agents,skills,opencode.json,cli.json,plugins}` are symlinks into the repo, the previously duplicated agent files are gone as real files, and `ls` of both trees shows identical content.
- [x] 2.2 Start a local OpenCode TUI session and verify: the agent team and skills are available, providers mistral/melious/coder work, and with `LMSTUDIO_BASE_URL` set the lmstudio provider still resolves. Verify: a short session runs an agent without errors.

- [x] 2.3 Verify the conflict guard: with a deliberately placed real file at a symlink target, `install.sh` refuses to overwrite it without confirmation. Verify: the file content is unchanged after declining.

## 3. Central server infra (design D2, D3, D5)

- [x] 3.1 Determine whether `ghcr.io/anomalyco/opencode:<pinned>` ships `git`; if absent, create `infra/vps/Dockerfile` as a thin layer installing `git` (and `uv`/`codegraph` if local MCP servers fail without them, per D4). Verify: `docker run` on the built image executes `git --version` successfully.
- [x] 3.2 Write `infra/vps/docker-compose.yml` (pinned image, `serve`, `restart: unless-stopped`, port published on the WireGuard IP only, bind mounts for repo/data/workspace, health check on `/api/info`, all values from `.env`). Verify: `docker compose config` validates and the published port binds to the WireGuard IP, not `0.0.0.0`.
- [x] 3.3 Write `infra/vps/.env.example` (`OPENCODE_PASSWORD`, provider keys, `GITHUB_PAT`, port, paths) and the git credential-helper wiring so the PAT is read from the environment only. Verify: helper script echoes the env value and writes nothing to disk.
- [x] 3.4 Verify server config tolerance: run the container locally (or on the VPS) with unset `LMSTUDIO_BASE_URL` and check that OpenCode starts and remote MCP connects while the lmstudio provider is inert. Record findings; if startup fails hard, apply the D4 fallback decision and update design.md.

## 4. VPS deployment (design D7)

- [x] 4.1 Via SSH from the private laptop: clone the hub repo on the VPS, place `.env` (permissions 600), prepare the workspace with the private project clones, and `docker compose up -d`. Verify: `curl -u opencode:<pw> http://<wg-ip>:<port>/api/info` returns success from a VPN client.
- [x] 4.2 Verify WireGuard-only reachability: the endpoint is unreachable from outside the VPN (connection refused/timeout), and the server survives a `docker compose restart` and a simulated reboot (`systemctl restart docker`). Verify: session list still empty-but-valid and health check green after restarts.
  - Evidence basis: `systemctl restart docker` was NOT executable (no sudo on the VPS). Reboot resilience is evidenced by `docker compose restart` and a SIGKILL of PID 1 inside the container -> auto-recovery to healthy plus `/api/info` 200, together with `restart: unless-stopped` and Docker starting on boot covering the reboot scenario. Public-IP probe on the same port timed out (exit 28), WireGuard access returned 200.
- [x] 4.3 Run a smoke session on the server (web UI or client TUI) that edits a file and pushes a commit in a workspace repo. Verify: commit and push succeed via the PAT, and no token appears in container logs or the repo.

## 5. Session migration (design D6: private-only copy, laptop DB stays live)

- [ ] 5.1 (pending user execution) Copy only the private sessions: stage `~/.local/share/opencode` to the VPS, run `infra/vps/migrate.sh` (rehearsal with the private-only purge, then `--commit`), and verify from the laptop via `opencode --server` that pre-migration sessions for a private project are listed and continuable.
  - Deferred: the orchestrating OpenCode session runs on this laptop, so the quiescence guard (`pgrep -af opencode`) would correctly abort. Run the three stages in `runbook.md` §1.5 from a plain terminal after closing this session.
  - Tested so far on the VPS with a synthetic staging tree: rehearsal healthy on 4097 -> `--commit` -> real server healthy with `/api/info` 200 -> rehearsal project, volume and staging dir removed; abort path (stdin closed) left the real volume at its previous file count and removed all rehearsal state.
  - NOT YET IMPLEMENTED: the private-only purge. Sessions are SQLite rows (`session` on the laptop schema, `session_v2` on a fresh server) with child rows in `message`, `part`, `todo`, `session_inbox`, `session_asset`, `session_share`, `tool_state` - not per-session files, so pruning is schema work and was stopped for an architect ruling (see `infra/vps/private-dirs.txt` for the agreed inclusion set).
- [ ] 5.2 (pending user execution) Keep the laptop's database live as the business realm: after the copy, the laptop's `~/.local/share/opencode` stays unmodified and unarchived, and the local service keeps serving business projects.
  - Verify: the laptop's database still holds every pre-migration session, and no business session exists on the server.
  - No archive step exists (design D6); the runbook's §1.6 placeholder stays until this task is executed.

## 6. Client access and runbook (design D7, specs device-client-access)

- [ ] 6.1 (pending user execution) Pair the iPhone: `opencode pair` on the VPS, open the link in Safari over WireGuard, add to home screen. Verify: a session started on the iPhone is visible in the laptop TUI and continuable there (roaming scenario).
  - Deferred: pairing links are one-time and expire after 5 minutes, so they cannot be pre-generated. Command and steps are in `runbook.md` §2.2 and in the completion report of the deployment round.
- [x] 6.2 Finalize `infra/vps/runbook.md`: deploy steps, migration procedure, client pairing (laptop TUI, iPhone), upgrade procedure (bump pin, pull, restart, keep clients current), WireGuard `AllowedIPs` hygiene for the business laptop, and the rollback path. Verify: a reader other than the implementer can follow the deploy section without asking questions.

## Workflow follow-up

- Review the implementation (@code-reviewer), then verify the change (openspec-verify-change).
- After approval: document in README/AGENTS.md (@documenter), then archive the change.
- Deferred follow-up changes: encrypted backup of the data volume; native iOS client evaluation; Hermes adapter.
- Follow-up (user decision, per project): relocate GitLab-hosted private projects to private GitHub so the central server can push and pull them. Current status: no private project is GitLab-hosted (all git remotes point at github.com or have none), so this is tracked for projects that move later, not for an existing set.
