# central-opencode-server

## ADDED Requirements

### Requirement: Always-on server on the VPS

An OpenCode server SHALL run as a Docker service on the VPS, started by `docker compose`, and SHALL come back up automatically after container restart, redeploy, or VPS reboot.

#### Scenario: VPS reboot

- **WHEN** the VPS reboots
- **THEN** the OpenCode server is reachable again without manual intervention

#### Scenario: Health endpoint

- **WHEN** the server is up and `GET /api/info` is called with valid credentials
- **THEN** it responds successfully, and the Docker health check reports healthy

### Requirement: WireGuard-only reachability

The server port SHALL be published only on the VPS WireGuard interface. The server SHALL NOT be reachable from the public internet or from the local LAN outside the VPN, and no inbound port forwarding on the router SHALL be required.

#### Scenario: Access from a VPN client

- **WHEN** a device connected to the private WireGuard VPN calls the server address
- **THEN** the connection succeeds

#### Scenario: Access from outside the VPN

- **WHEN** a client that is not on the private WireGuard VPN attempts to reach the server address
- **THEN** the connection is refused

### Requirement: Password authentication

Every access to the server SHALL require the server password (HTTP Basic auth, username `opencode`). The password SHALL come from the host's `.env`, not from any versioned file.

#### Scenario: Missing or wrong password

- **WHEN** a client calls the API without credentials or with a wrong password
- **THEN** the server rejects the request with HTTP 401

### Requirement: Session persistence across redeploys

Sessions, credentials, and project state SHALL survive container replacement, image upgrades, and VPS reboots, through persistent mounts for the data directory and the workspace.

#### Scenario: Image upgrade

- **WHEN** the server container is recreated with a newer pinned image version
- **THEN** all existing sessions are still listed and continuable afterwards

### Requirement: One-time session migration

The private laptop's OpenCode session database SHALL be copied into the server's data volume so prior private sessions are reachable from all devices. The copy SHALL contain only sessions whose project directory is in the private inclusion set. The laptop's local database SHALL stay live and unmodified, because it remains the primary store for business work.

#### Scenario: Old private session from a new device

- **WHEN** the migration has completed and a client lists sessions for a private project that existed on the laptop
- **THEN** the pre-migration sessions appear alongside new ones

#### Scenario: Business work stays local

- **WHEN** the migration has completed and the laptop's local database is inspected
- **THEN** it still holds every session it held before, including business projects, and no business session exists on the server

#### Scenario: No archive step

- **WHEN** the migration has completed
- **THEN** the laptop's data directory has not been renamed, archived or emptied


### Requirement: Workspace with git authentication

Private project repositories SHALL live in a server-side workspace mount. Git operations performed by the agent inside the container (commit, push) SHALL authenticate to GitHub via a fine-grained personal access token provided through the host's `.env`, scoped to the private repositories.

#### Scenario: Agent pushes a commit

- **WHEN** the agent commits and pushes work in a workspace repository
- **THEN** the push succeeds using the token, and the token is never written into any repo or log

#### Scenario: Without token

- **WHEN** the `.env` provides no GitHub token
- **THEN** local commits still work, and push fails with an authentication error, not with data loss
