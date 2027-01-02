# Runbook: central OpenCode server on the VPS

Operational procedures for `central-opencode-on-vps`. Written so that someone
who did not build it can deploy, upgrade, migrate, roll back, and connect a new
device without asking questions.

Design references are in `openspec/changes/centralize-opencode-on-vps/design.md`
(D2 runtime, D3 plain HTTP over WireGuard, D5 git auth, D6 migration, D7 deploy).

## What runs where

| Piece | Location |
|---|---|
| Hub repo checkout (single source of truth) | VPS `~/agentfab` |
| Compose project + `.env` | same directory, `infra/vps/.env` |
| Session database, credentials, snapshots | named volume `agentfab_opencode-data` |
| Private project clones the agent works on | VPS `~/DEV`, mounted in the container at `/home/stefan/DEV` |
| Server address | `<wg-ip>:4096`, published on the WireGuard address only |

The container runs `opencode serve --hostname 0.0.0.0 --port 4096`. The port is
bound to the VPS WireGuard address, so nothing is reachable from the public
internet or from the LAN outside the VPN. Auth is HTTP Basic with username
`opencode` and the password from `.env`.

## 0. Prerequisites

On the machine you deploy from (the private laptop):

- SSH access to the VPS, as an entry in `~/.ssh/config` (this runbook uses
  `vps-2nd-brain`; substitute your host alias)
- the hub repo pushed to its private GitHub remote
- a fine-grained GitHub PAT (read/write) scoped to the private repositories

On the VPS:

- Docker with the compose plugin
- WireGuard up, with a known address (`ip -brief addr show wg0`)
- the deploy user in the `docker` group

## 1. First deploy

### 1.1 Clone the hub repo on the VPS

The VPS has no GitHub SSH identity by design. It does not need one: the clone
uses the PAT once through a one-shot credential helper.

```bash
# on the laptop; the PAT is typed, never echoed and never written to disk
HUB_REPO=burn4science/agentfab
read -r -s -p 'GitHub PAT: ' PAT; echo

# one clone with a one-shot credential helper; the helper dies with the process
ssh vps-2nd-brain \
  "PAT='$PAT' git -c credential.helper='!f() { echo username=x-access-token; echo password=\$PAT; }; f' \
     clone https://github.com/$HUB_REPO.git ~/agentfab"

unset PAT
```

How the token stays out of the durable places:

- **Laptop history** stores the literal `$PAT`, because the laptop shell expands
  it into the remote command string before `ssh` sends it. Note the quoting:
  the outer string is double-quoted, so `$PAT` expands on the laptop, while
  `\$PAT` inside the single-quoted helper stays literal for the VPS.
- **`remote.origin.url`** never contains the token: it is supplied by the helper,
  not by the URL.
- **Process lists** on both hosts show the token transiently while the clone
  runs. Run it on a machine you trust and finish it promptly.
- The token is set as a run-scoped variable (`PAT='...' git ...`), so it is not
  left in the VPS shell's environment either.

Verify the remote carries no credential:

```bash
ssh vps-2nd-brain 'git -C ~/agentfab remote -v'
# expected: https://github.com/burn4science/opencode-openspec-multiagent.git (no token)
```

If `remote -v` shows `x-access-token:` anywhere, re-run the clone as above
rather than patching the URL.

#### PAT staged as a file instead of typed

If the token is handed over as a file (for example by a second pair of hands)
rather than typed at the prompt, stage it on the laptop first, use it, then
shred it. Its only durable home afterwards is the 600-perm `.env` created in
section 1.2, so do this within one deploy session.

```bash
# stage it: 600 perms from the start, never typed on a command line
umask 077 && install -m 600 /dev/stdin ~/.cache/opencode-deploy.pat
#   (paste the token, then press Ctrl-D)

# use it exactly like the typed variant
PAT=$(cat ~/.cache/opencode-deploy.pat)
ssh vps-2nd-brain \
  "PAT='$PAT' git -c credential.helper='!f() { echo username=x-access-token; echo password=\$PAT; }; f' \
     clone https://github.com/$HUB_REPO.git ~/agentfab"
unset PAT

# once GITHUB_PAT is in infra/vps/.env (section 1.2), shred the staged copy
shred -u ~/.cache/opencode-deploy.pat
```

Never put the literal token on a command line, in a `KEY=VALUE` argument, or in
`git clone https://<token>@...`; every one of those leaves it in history or in
`ps`. Keep the staged file out of any synced or backed-up directory.

### 1.2 Create the environment file

```bash
ssh vps-2nd-brain 'cd ~/agentfab/infra/vps \
  && install -m 600 .env.example .env \
  && printf "OPENCODE_PASSWORD=%s\n" "$(openssl rand -base64 32)" >> .env'
```

Fill in the rest without echoing secrets (`$EDITOR .env` on the VPS, or send
values with `ssh ... "umask 077; sed -i ..."`). Required keys:

| Key | Value |
|---|---|
| `OPENCODE_TAG` | pinned image version, no leading `v` (matches the clients) |
| `OPENCODE_WG_IP` | WireGuard address of the VPS, for example `192.168.178.207` |
| `OPENCODE_PORT` | host port, default `4096` |
| `OPENCODE_REPO_DIR` | absolute path of the checkout, e.g. `/home/<user>/agentfab` |
| `OPENCODE_WORKSPACE_DIR` | absolute host path of the workspace, convention `~/DEV` |
| `OPENCODE_WORKSPACE_TARGET` | container mount path, default `/home/stefan/DEV`; must match the laptop's project root so sessions line up |
| `OPENCODE_GIT_NAME` / `OPENCODE_GIT_EMAIL` | identity for the agent's commits |
| `OPENCODE_PASSWORD` | generated above, never typed by hand |
| `MISTRAL_API_KEY`, `MELIOUS_API_KEY`, `HERMES_API_KEY`, `CONTEXT7_API_KEY` | provider keys |
| `GITHUB_PAT` | the PAT; read only by the container's git credential helper |

`lmstudio` stays defined in the shared config but is inert on the server:
`LMSTUDIO_BASE_URL` is unset, and the provider is only evaluated when used
(design D4). Do not set it there.

### 1.3 Prepare the workspace and start the service

```bash
ssh vps-2nd-brain 'mkdir -p ~/DEV'
ssh vps-2nd-brain 'cd ~/agentfab/infra/vps && docker compose up -d --build'
```

### 1.4 Verify

```bash
# health, from a VPN client (the password is read on the VPS, never printed here)
ssh vps-2nd-brain 'cd ~/agentfab/infra/vps \
  && curl -fsS -u "opencode:$(sed -n "s/^OPENCODE_PASSWORD=//p" .env)" \
     "http://$(sed -n "s/^OPENCODE_WG_IP=//p" .env):$(sed -n "s/^OPENCODE_PORT=//p" .env)/api/info"'

# docker health state
ssh vps-2nd-brain 'docker inspect -f "{{.State.Health.Status}}" agentfab-server'
```

Expected: the `/api/info` call prints JSON starting with `{"version":"<OPENCODE_TAG>"`,
and the health state is `healthy`.

### 1.5 Migrate the laptop's sessions (one time)

Do this only during the move, and run it while **no OpenCode is running on the
laptop**. The orchestrating session that planned this deployment counts as
running: close every TUI first, then run the block in a plain terminal.

It is a one-way copy; the laptop's data is never modified and it stays live
afterwards as the business realm. The copy is meant to contain **private
sessions only**: the inclusion set is `infra/vps/private-dirs.txt`, and
sessions outside it must not reach the server.

> **Proven end to end** on the VPS against a copy of the real laptop database
> (756 sessions, 656 pruned, 100 private kept) and against an all-business
> fixture (146 pruned, commit refused). No staging warning applies.

> **Done, no action needed:** the server's data volume was reset to pristine on
> 2027-01-01 as a one-time pre-migration step (developer, after the prune tests
> left test residue in it). The volume now holds a fresh empty database, so the
> migration below starts from a clean server.


The VPS side runs `infra/vps/migrate.sh`, which rehearses the migration before
touching the real data.

What the rehearsal does, in order:

1. copies the staged tree into a throwaway rehearsal volume;
2. starts the rehearsal server (port 4097) and reads the session list back
   through the API - a copy the same binary cannot read aborts here;
3. deletes every session whose directory is outside `private-dirs.txt`, via the
   API (`2xx` expected, `404` tolerated as already gone);
4. re-lists and refuses to continue unless every remaining session is inside
   the inclusion set and at least one survived.

`--commit` then promotes that **pruned rehearsal volume** (not the staging
tree), restarts the real server, and repeats the assertion before cleaning up.

Note on the database: a fresh server schema keeps the list in `session_v2`
while the laptop's long-lived database also has a legacy `session` table. The
API is the only supported read path across both, which is why the prune goes
through it instead of editing tables.



**Stage A - stage the data on the laptop:**

```bash
# --- on the LAPTOP ---
# 1. quiescence guard: abort if anything OpenCode-related is still running
pgrep -af opencode && { echo "ABORT: close all OpenCode sessions first"; exit 1; }

# 2. stop the background service so nothing writes the database
opencode service stop || true
pgrep -af opencode && { echo "ABORT: OpenCode still running"; exit 1; }

# 3. stage the data on the VPS (one-way copy, laptop source stays untouched)
#    The VPS has no rsync, so stream a tar archive over the existing ssh channel.
ssh vps-2nd-brain 'mkdir -p ~/opencode-migration'
tar -C ~/.local/share/opencode -cf - . \
  | ssh vps-2nd-brain 'tar -C ~/opencode-migration -xf -'
```

Verify the transfer before going on: the staging tree must be roughly the same
size as `du -sh ~/.local/share/opencode` (a silently empty copy is the failure
mode this step guards against).

```bash
ssh vps-2nd-brain 'du -sh ~/opencode-migration; ls ~/opencode-migration | head'
```

**Stage B - rehearsal (non-destructive):**

```bash
# --- on the VPS ---
cd ~/agentfab/infra/vps
./migrate.sh
```

This copies the staged data into a per-run rehearsal project (its own project
name and volume, own container, port 4097 on the same WireGuard address), waits
until it is healthy, prunes everything outside `private-dirs.txt`, and - only if
the private-only assertion passes - stops that server to freeze the content and
writes `infra/vps/.migrate-verified` naming the exact volume it verified.

Verify the rehearsal before committing:

```bash
# from a VPN client: the rehearsal is stopped after verification, so read the
# printed session list, or restart it to browse:
#   docker compose -p agentfab-rehearsal-<pid> --env-file .env up -d
```

A rehearsal that fails, or a prompt you decline, aborts with the real data
volume untouched and removes the state file, so a later `--commit` cannot
promote a copy you rejected.

**If stage 1 dies part-way** - Ctrl-C, a dropped SSH session, a laptop that
sleeps - nothing is promotable. Promotion requires the state file, and the state
file is only written after the assertion passes. What a dead run leaves behind is
a garbage volume whose name no other run knows; the next `./migrate.sh` sweeps it
automatically. Just re-run stage 1.

**Stage C - commit:**

```bash
# --- on the VPS, after the rehearsal looked right ---
cd ~/agentfab/infra/vps
./migrate.sh --commit
```

This promotes **exactly the volume named in `.migrate-verified`** (not the
staging tree, not "whatever volume exists"). It stops the real server first,
copies with both servers quiesced, starts the server again, waits for a healthy
`/api/info` (HTTP 200), repeats the private-only assertion, and only then removes
the state file, the rehearsal volume and the staging directory.

Without the state file it refuses: `stage 1 did not complete or was interrupted -
re-run it`. That is the structural guarantee: no interrupted stage 1 can reach a
promotion, because an interrupted stage 1 never wrote the state file.

A re-run after a failed commit is **additive**: the copy merges into the real
volume and never deletes, so sessions already on the server survive and nothing
that leaked earlier is removed. If you need a truly clean target, reset the data
volume first (see the note above).

```bash
# --- on the LAPTOP, after the commit ---
# list sessions against the real server
opencode --server http://<wg-ip>:4096
```

Verify that a pre-migration session for an existing project is listed and can be
continued. Sessions are keyed by absolute project path, which is why the
workspace is mounted at the laptop's own project root (`/home/stefan/DEV`); a
session created under a different path will not line up.

<!-- no archive step: design D6 keeps the laptop database live -->

### 1.6 The laptop keeps its database

There is **no archive step**. Design D6 decides that business projects stay on
the laptop, so its `~/.local/share/opencode` stays live and unmodified: do not
rename, archive, empty or delete it after the migration.

After the copy, the laptop's local service is the business realm (company
projects, local-only work) and the server is the private realm. Every session
whose directory was outside `infra/vps/private-dirs.txt` still exists on the
laptop and only there.

If the central server is ever rolled back, nothing on the laptop needs
restoring: it was never changed. See section 6.

## 2. Connect the clients

### 2.1 Private laptop (TUI)

The daily client is the `fab` alias (defined once in `~/.zshrc`):

```bash
alias fab='OPENCODE_PASSWORD="$(ssh vps-2nd-brain "grep ^OPENCODE_PASSWORD= ~/agentfab/infra/vps/.env" | cut -d= -f2-)" opencode --server http://192.168.178.207:4096'
```

It fetches the password from the VPS at invocation, so nothing is stored on the
laptop, then starts the TUI against the central server. Without the alias:

```bash
export OPENCODE_PASSWORD="$(...)"      # your usual secret source
opencode --server http://<wg-ip>:4096
```

Local sessions still work without `--server`, but they do not roam.

### 2.2 iPhone (web UI over WireGuard)

1. Install the official WireGuard app and import the tunnel config; `AllowedIPs`
   must cover the home network and VPN transfer ranges only (see section 4).
2. On the VPS, print a pairing link:
   ```bash
   ssh vps-2nd-brain 'cd ~/agentfab/infra/vps && docker compose exec opencode \
     opencode pair --url "http://<wg-ip>:4096"'
   ```
3. Open the link in Safari with WireGuard active. The web UI loads signed in.
4. Share > Add to Home Screen.

A native client app is explicitly out of scope for this change.

## 3. Upgrade

The server pins `OPENCODE_TAG`; clients auto-update, so upgrade them together.

```bash
# 1. update the repo checkout the server mounts (config, agents, skills)
ssh vps-2nd-brain 'git -C ~/agentfab pull --ff-only'
# 2. bump the pin
ssh vps-2nd-brain 'cd ~/agentfab/infra/vps && sed -i "s/^OPENCODE_TAG=.*/OPENCODE_TAG=<new>/" .env'
# 3. pull the new base image and rebuild, then replace the container
ssh vps-2nd-brain 'cd ~/agentfab/infra/vps && docker compose up -d --build'
# 4. verify health and that sessions survived
ssh vps-2nd-brain 'docker inspect -f "{{.State.Health.Status}}" agentfab-server'
```

Update the laptop client (`opencode upgrade`) in the same session. Sessions live
in the named volume, so a container replacement keeps them (verified by the
"Image upgrade" scenario in the spec).

## 4. WireGuard hygiene on the business laptop

The business laptop joins the company VPN as well. Restrict the private tunnel so
its routes never collide with the company side (`10.8.0.0/24`):

```ini
[Peer]
# home network + VPN transfer ranges only, never 0.0.0.0/0
AllowedIPs = 192.168.178.0/24, <vpn-transfer-ranges>
```

The private harness is not installed globally on the business laptop. Company
projects use the employer's tooling; private projects are reached only through
the central server (web UI or a client pointed at it), never as a local clone.

## 5. Troubleshooting

| Symptom | Check |
|---|---|
| Connection refused from a VPN client | `docker compose ps`; is the port bound to `OPENCODE_WG_IP`? `ss -tlnp \| grep <port>` on the VPS |
| Port bound to `0.0.0.0` | `OPENCODE_WG_IP` is empty in `.env`; compose refuses to start without it |
| HTTP 401 | `OPENCODE_PASSWORD` differs between `.env` and the client |
| Container unhealthy | `docker logs agentfab-server`; the health check calls `/api/info` with the password from the container environment |
| Push fails with an auth error | `GITHUB_PAT` missing or expired; local commits still work, nothing is lost |
| MCP server `failed` | `docker compose exec opencode <binary> --version` for `codegraph`, `uvx` |

## 6. Rollback

1. `ssh vps-2nd-brain 'cd ~/agentfab/infra/vps && docker compose down'`
2. The laptop's data directory was never modified if the archive step is still pending; if it was archived, move it back
3. Optional: `docker volume rm agentfab_opencode-data` and delete `~/agentfab`.

The laptop's own data directory and the pre-change config backup
(`~/.local/state/opencode-backups/pre-centralize-*`) restore the previous world;
nothing on the VPS is needed to get back to it.
