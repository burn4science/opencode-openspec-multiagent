# harness-distribution

## ADDED Requirements

### Requirement: Single-source hub repo

All harness content (agent definitions, skills, global instructions) and OpenCode configuration (`opencode.json`, `cli.json`, custom plugins) SHALL live in the hub repo. No harness content SHALL be maintained as a copy outside the repo on any machine.

#### Scenario: Content updated once

- **WHEN** a skill or agent definition is edited in the hub repo
- **THEN** the change is effective for OpenCode on every machine that installed the repo (after `git pull`), without editing files in any other location

#### Scenario: Duplicated trees are gone

- **WHEN** the install script has run on a machine
- **THEN** the canonical global paths (`~/.config/opencode/AGENTS.md`, `agents/`, `skills/`, `opencode.json`, `plugins/`) are symlinks into the repo checkout, and no divergent copies of the same content exist on that machine

`~/.config/opencode/cli.json` is excluded: the running TUI owns and rewrites
that file, so the installer seeds it from `opencode/cli.json` only when absent.

### Requirement: Idempotent machine install

An install script in the repo SHALL set up a machine by symlinking the canonical global paths to the repo checkout. Running it repeatedly SHALL be safe and SHALL produce the same result. It SHALL NOT delete or overwrite unrelated files in `~/.config/opencode/`, and SHALL NOT overwrite an existing non-symlink file at a target path without an explicit confirmation.

#### Scenario: Fresh machine install

- **WHEN** the script runs on a machine that has the repo cloned and OpenCode installed, but no global config
- **THEN** afterwards OpenCode offers the same agents, skills, and providers as on the original machine

#### Scenario: Conflicting existing file

- **WHEN** the script finds a real (non-symlink) file at a symlink target path
- **THEN** it stops and asks for confirmation before replacing that file

### Requirement: Secrets stay out of the repo

The repo SHALL NOT contain secrets (API keys, passwords, tokens). All credential references in versioned config SHALL be environment-variable indirections. Actual values SHALL live in per-host `.env` files that are never committed.

#### Scenario: Repo is cloned to a new machine

- **WHEN** the repo is cloned to a new machine and OpenCode is started there
- **THEN** no provider works until the host's `.env` provides the referenced keys, and the repo history contains no credential values

### Requirement: Server-side harness parity

The central server SHALL use the same harness content and OpenCode config as the private laptop; `lmstudio` stays defined but inert on the server (`LMSTUDIO_BASE_URL` unset).

#### Scenario: Agent team on the server

- **WHEN** a session runs on the central server
- **THEN** the same named agents and skills are available as in a local session on the private laptop
