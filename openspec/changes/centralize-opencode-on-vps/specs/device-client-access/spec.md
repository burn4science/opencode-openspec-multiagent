# device-client-access

## ADDED Requirements

### Requirement: Session roaming across devices

A session SHALL be continuable from any device that connects to the central server for the same project, because sessions live on the server, not on the client device.

#### Scenario: Start on one device, finish on another

- **WHEN** a session is started on one device and the user opens the same project on another device connected to the same server
- **THEN** the session is listed there and can be continued with full context

### Requirement: Private laptop client

The private laptop SHALL connect to the central server with the TUI (`opencode --server <url>`), using the password from the host environment, and work on server-side project clones. Local laptop sessions remain possible but do not roam.

#### Scenario: TUI against the central server

- **WHEN** the private laptop runs the TUI against the server address and opens a workspace project
- **THEN** it lists the server's sessions for that project and edits files on the server

### Requirement: iPhone web access

The iPhone SHALL access the central server through the first-party web UI over the private WireGuard VPN, without any terminal and without any third-party relay or cloud service. A native client app is optional and out of scope for this behavior.

#### Scenario: Pairing from the iPhone

- **WHEN** the server prints a pairing link (`opencode pair`) and it is opened on the iPhone while its WireGuard connection is active
- **THEN** the web UI loads, is signed in, and can start and continue sessions

### Requirement: Business laptop stays stateless

The business laptop SHALL NOT have the private harness installed in its global scope. Company projects SHALL run with the employer's harness or, where permitted, with a per-project `.opencode/` drop from the hub repo. Private projects SHALL NOT be cloned onto company hardware; private work from the business laptop happens only through the central server.

#### Scenario: Company project on the business laptop

- **WHEN** work starts on a company project on the business laptop
- **THEN** no private global agents, skills, or provider configuration are installed there, and company code is processed with company-approved tooling only

#### Scenario: Private project from the business laptop

- **WHEN** the user works on a private project from the business laptop
- **THEN** it happens via the central server (web UI or client TUI), and no private repository is checked out on the company machine

### Requirement: VPN coexistence on the business laptop

The business laptop SHALL reach the central server while the company VPN is connected. The private WireGuard config SHALL restrict `AllowedIPs` to the home network and VPN transfer ranges so it never collides with company VPN routes.

#### Scenario: Both VPNs active

- **WHEN** the business laptop is connected to both the company VPN and the private WireGuard VPN
- **THEN** company services (10.8.0.0/24 side) and the central server are reachable at the same time
