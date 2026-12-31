# Runbook: central OpenCode server on the VPS

Operational procedures for `central-opencode-on-vps`. Written so that someone
who did not build it can deploy, upgrade, migrate, roll back, and connect a new
device without asking questions.

Design references are in `openspec/changes/centralize-opencode-on-vps/design.md`
(D2 runtime, D3 plain HTTP over WireGuard, D5 git auth, D6 migration, D7 deploy).

## What runs where

| Piece | Location |
|---|---|
| Hub repo checkout (single source of truth) | VPS `~/opencode-central` |
| Compose project + `.env` | same directory, `infra/vps/.env` |
| Session database, credentials, snapshots | named volume `opencode_opencode-data` |
| Private project clones the agent works on | VPS `~/opencode-workspace` |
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

The VPS has no GitHub SSH identity by design; clone over HTTPS with the PAT once.

```bash
# on the laptop, from anywhere
export HUB_REPO=burn4science/opencode-openspec-multiagent   # adjust
ssh vps-2nd-brain "git clone https://x-access-token:<PAT>@github.com/$HUB_REPO.git ~/opencode-central"
```

Then remove the credential from the remote and store it only in `.env`:

```bash
ssh vps-2nd-brain 'cd ~/opencode-central \
  && git remote set-url origin https://github.com/burn4science/opencode-openspec-multiagent.git'
```

Never leave a PAT in `git remote -v` output; the sequence above writes it only
for the duration of one clone.

### 1.2 Create the environment file

```bash
ssh vps-2nd-brain 'cd ~/opencode-central/infra/vps \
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
| `OPENCODE_REPO_DIR` | absolute path of the checkout, e.g. `/home/<user>/opencode-central` |
| `OPENCODE_WORKSPACE_DIR` | absolute path of the workspace, e.g. `/home/<user>/opencode-workspace` |
| `OPENCODE_GIT_NAME` / `OPENCODE_GIT_EMAIL` | identity for the agent's commits |
| `OPENCODE_PASSWORD` | generated above, never typed by hand |
| `MISTRAL_API_KEY`, `MELIOUS_API_KEY`, `HERMES_API_KEY`, `CONTEXT7_API_KEY` | provider keys |
| `GITHUB_PAT` | the PAT; read only by the container's git credential helper |

`lmstudio` is not configured: it lives on the company-VPN side and is inert on
the server because `LMSTUDIO_BASE_URL` is unset (design D4).

### 1.3 Prepare the workspace and start the service

```bash
ssh vps-2nd-brain 'mkdir -p ~/opencode-workspace'
ssh vps-2nd-brain 'cd ~/opencode-central/infra/vps && docker compose up -d --build'
```

### 1.4 Verify

```bash
# health, from a VPN client (the password is read on the VPS, never printed here)
ssh vps-2nd-brain 'cd ~/opencode-central/infra/vps \
  && curl -fsS -u "opencode:$(sed -n "s/^OPENCODE_PASSWORD=//p" .env)" \
     "http://$(sed -n "s/^OPENCODE_WG_IP=//p" .env):$(sed -n "s/^OPENCODE_PORT=//p" .env)/api/info"'

# docker health state
ssh vps-2nd-brain 'docker inspect -f "{{.State.Health.Status}}" opencode-server'
```

Expected: the `/api/info` call prints JSON starting with `{"version":"<OPENCODE_TAG>"`,
and the health state is `healthy`.

### 1.5 Migrate the laptop's sessions (one time)

Do this only during the move. It is a one-way copy; the laptop's data is kept.

```bash
# 1. stop the laptop's background OpenCode service so nothing writes the DB
opencode service stop

# 2. copy the data directory into the volume, through a temporary container
docker run --rm \
  -v ~/.local/share/opencode:/src:ro \
  -v opencode_opencode-data:/dst \
  alpine sh -c 'cp -a /src/. /dst/'

# 3. start the server and list sessions from a client
opencode --server http://<wg-ip>:4096
```

Verify that a pre-migration session for an existing project is listed and can be
continued. The session list is validated before the migration is considered done.

### 1.6 Archive the laptop's original data

```bash
mv ~/.local/share/opencode ~/.local/share/opencode.pre-central-$(date +%Y%m%d)
```

Keep the archive. It is the rollback path and also holds the local credentials;
delete it only after a week of trouble-free use.

## 2. Connect the clients

### 2.1 Private laptop (TUI)

```bash
# the password comes from the host environment, never from the argument list
export OPENCODE_PASSWORD="$(...)"      # your usual secret source
opencode --server http://<wg-ip>:4096
```

Local sessions still work without `--server`, but they do not roam.

### 2.2 iPhone (web UI over WireGuard)

1. Install the official WireGuard app and import the tunnel config; `AllowedIPs`
   must cover the home network and VPN transfer ranges only (see section 4).
2. On the VPS, print a pairing link:
   ```bash
   ssh vps-2nd-brain 'cd ~/opencode-central/infra/vps && docker compose exec opencode \
     opencode pair --url "http://<wg-ip>:4096"'
   ```
3. Open the link in Safari with WireGuard active. The web UI loads signed in.
4. Share > Add to Home Screen.

A native client app is explicitly out of scope for this change.

## 3. Upgrade

The server pins `OPENCODE_TAG`; clients auto-update, so upgrade them together.

```bash
# 1. bump nothing but the pin
ssh vps-2nd-brain 'cd ~/opencode-central/infra/vps && sed -i "s/^OPENCODE_TAG=.*/OPENCODE_TAG=<new>/" .env'
# 2. pull the new base image and rebuild, then replace the container
ssh vps-2nd-brain 'cd ~/opencode-central/infra/vps && docker compose up -d --build'
# 3. update the repo checkout the server mounts
ssh vps-2nd-brain 'cd ~/opencode-central && git pull --ff-only'
# 4. verify health and that sessions survived
ssh vps-2nd-brain 'docker inspect -f "{{.State.Health.Status}}" opencode-server'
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
| Container unhealthy | `docker logs opencode-server`; the health check calls `/api/info` with the password from the container environment |
| Push fails with an auth error | `GITHUB_PAT` missing or expired; local commits still work, nothing is lost |
| MCP server `failed` | `docker compose exec opencode <binary> --version` for `codegraph`, `uvx` |

## 6. Rollback

1. `ssh vps-2nd-brain 'cd ~/opencode-central/infra/vps && docker compose down'`
2. Restore the laptop's archived data: `mv ~/.local/share/opencode.pre-central-* ~/.local/share/opencode`
3. Optional: `docker volume rm opencode_opencode-data` and delete `~/opencode-central`.

The laptop's archive and the pre-change config backup
(`~/.local/state/opencode-backups/pre-centralize-*`) restore the previous world;
nothing on the VPS is needed to get back to it.
