# Agentfab

> My multi-agent coding harness: an OpenCode + OpenSpec multi-agent team that executes the OpenSpec workflow, guided by specialized skills. The daily client is the `fab` alias.

> **Built for OpenCode V2.** This harness targets the current OpenCode V2 agent layout and the latest `openspec` CLI (2.x). V1 setups are not supported. Concrete versions in [Setup](#setup-on-a-new-machine).

Built for [OpenCode](https://opencode.ai) (other agent tools that read `~/.agents/` may run it too, untested).

## Table of Contents

- [The 3 layers](#the-3-layers)
- [Setup on a new machine](#setup-on-a-new-machine)
- [Repository layout](#repository-layout)
- [Usage](#usage)
- [Managing skills](#managing-skills)
- [Credits](#credits)

## The 3 layers

The harness separates three concerns.

### 1. Workflow: OpenSpec

Defines *what* happens. The loop:

```
clarify requirements > write specs > implement > review > verify > document
```

OpenSpec also prescribes the artifacts of a change (proposal, specs, design, tasks) and the gates between phases: your approval before implementation, review and verification before archiving. Code is never written before a spec exists. The workflow comes from the `openspec` CLI, which manages the `openspec/` folder in each project. Its workflow phases are packaged as skills so an agent can run them (see [The skills](#know-how-the-skills) and [Managing skills](#managing-skills)).

### 2. Execution: the agent team

Defines *who* does it:

| Agent | Type | Responsibility |
|---|---|---|
| `@architect` | Primary agent | Your point of contact. Orchestrates the loop: explores, proposes, verifies, archives. Owns the specs. |
| `@developer` | Subagent | Implements the change. Runs checks. |
| `@code-reviewer` | Subagent | Reviews the implementation. Approves or requests changes. |
| `@documenter` | Subagent | Documents what was implemented. |
| `@repo-scout` | Subagent | The repository intelligence (read-only). |

Each subagent runs in its own isolated session with a fresh context window: it only sees what its task needs, and the main conversation stays clean and readable.

Who can call whom:

| Caller | May call directly |
|---|---|
| You | any agent, e.g. `@architect (...)` or `@documenter <change-name>` |
| `@architect` | every subagent |
| Any subagent | `@architect`, plus `@repo-scout` as a read-only lookup - no other subagent! |

Every dispatch, report, and decision therefore lands in the main conversation, where you can see and veto it. The exact flow is the sequence diagram in [Usage](#usage).

**Note:** my agents are all female. 🤖💁🏼‍♀️ But I've got no good reason for that.

### 3. Know-how: the skills

A skill is a set of expert instructions that an agent loads on demand when a task needs it - that is the know-how of this harness: no agent needs to know everything, it pulls in exactly the expertise the task requires, which keeps quality high and consistent.

The `openspec-*` skills are essential here: they are the workflow phases themselves, packaged so an agent can execute them (maintained by the `openspec` CLI, see [Managing skills](#managing-skills)). Every other skill enriches the harness further - language best practices, testing patterns, tool and API conventions. The generic `tdd` skill sets the order of work for new behavior and bug fixes in any stack; stack-specific testing skills such as `python-testing` supply the concrete mechanics.


## Setup on a new machine

### Prerequisites

- OpenCode v2.4.5 or newer
- Node.js, via nvm (Node Version Manager, both `openspec` and `npx skills` are npm packages):

  ```bash
  curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.41.0/install.sh | bash
  # restart the shell, then:
  nvm install --lts        # or a specific major: nvm install 26
  node --version
  ```

- The [OpenSpec CLI](https://openspec.dev) (= the `openspec` commands to create and manage specs and changes):

  ```bash
  npm install -g @fission-ai/openspec
  ```

### Installation

```bash
git clone git@github.com:burn4science/agentfab.git ~/.agents
~/.agents/scripts/install.sh
```

`install.sh` is the only setup step for the harness. It makes these global paths
point into the checkout with symlinks and copies nothing:

| Global path | Points to |
|---|---|
| `~/.config/opencode/AGENTS.md` | `AGENTS.md` |
| `~/.config/opencode/agents` | `agents/` |
| `~/.config/opencode/skills` | `skills/` |
| `~/.config/opencode/opencode.json` | `opencode/opencode.json` |
| `~/.config/opencode/plugins` | `opencode/plugins` |

It is safe to run again at any time; on an up-to-date machine the second run
changes nothing and asks nothing. Flags:

| Flag | Effect |
|---|---|
| (none) | repair the symlinks, ask before replacing a real file |
| `--yes` | replace conflicting real files without asking |
| `--check` | report the state and exit non-zero on conflicts, change nothing |

`~/.config/opencode/cli.json` is the one exception. The running TUI owns that
file and rewrites it, so the installer seeds it from `opencode/cli.json` only when
it is missing and never touches an existing one.

Provider keys are **not** in the repo. Copy `.env.example` to `~/.env` (loaded by
your shell at login) and fill in the values there; see
[Secrets](#secrets). Run the installer again whenever the repo gains a new
canonical path.

### Secrets

Every credential in the versioned config is an environment-variable
indirection (`{env:MISTRAL_API_KEY}`, and so on). The names are documented in
`.env.example` at the repo root; the values live in per-host `.env` files that
are never committed. A machine with a fresh clone and no `.env` starts OpenCode
fine, but no provider works until the keys are present.

### Central server

The same repo also runs as a central OpenCode server on the private VPS, so
sessions can be started on one device and continued on another. Deployment,
migration, pairing, upgrade and rollback are documented in
[`infra/vps/runbook.md`](infra/vps/runbook.md).

## Repository layout

| Path | What it is |
|---|---|
| `AGENTS.md` | Global instructions for every chat session: language, tooling, config handling, etc. |
| `agents/` | Agent definitions in Markdown with OpenCode V2 frontmatter: `mode`, `model`, and a `permissions` list scoping each agent to its role. |
| `agents-vibe/` | The same agents as TOML files, for the Mistral Vibe app, which reads TOML instead of Markdown frontmatter. One file per agent. |
| `skills/*/SKILL.md` | The installed skills, one folder per skill, each with a `SKILL.md`. |
| `opencode/` | The OpenCode binding: `opencode.json`, `cli.json`, custom plugins and the plugin dependency manifests. Versioned here, installed by `install.sh`. |
| `infra/vps/` | Central server (Agentfab): `docker-compose.yml`, `Dockerfile`, `.env.example`, `runbook.md`. |
| `adapters/hermes/` | Documented placeholder for a Hermes harness adapter. |
| `scripts/install.sh` | The symlink installer described above, with its tests in `scripts/tests/`. |
| `.env.example` | The environment-variable names the config references. Values never live here. |
| `.skill-lock.json` | Lock file written by the skills installer. It records which skills were downloaded from which GitHub source. |

## Usage

Open OpenCode in a project and talk to `@architect` - the only agent you need to address. If the project has no OpenSpec setup yet, run once in the project root:

```bash
openspec init
```

Then describe what you want. Every change runs the same loop:

1. **Explore** - `@architect` clarifies the intent (`openspec-explore` skill); calls `@repo-scout` if the repo is unfamiliar (writes `ARCHITECTURE.md`).
2. **Propose** - writes the change spec (`openspec-propose` skill).
3. **Approval gate** - implementation starts only after your approval.
4. **Implement** - `@developer` implements (`openspec-apply-change` skill) and runs checks. For new behavior and bug fixes she follows generic TDD, runs targeted and aggregate checks, and reports cycle/final/exception evidence for the reviewer.
5. **Review** - `@code-reviewer` approves or sends change requests to `@architect`, who forwards them to `@developer`. Repeats until approved.
6. **Verify** - `@architect` runs `openspec-verify-change`, a report-only check of the implementation against the change's artifacts (completeness, correctness, coherence). CRITICAL issues loop back to `@developer` via `@architect`. Warnings and suggestions are recommendations, not blockers. `@architect` adds her own architectural judgment on top of the report.
7. **Document** - `@documenter` updates the touched modules' `README.md` and `AGENTS.md`.
8. **Archive** - `@architect` suggests `openspec-archive-change`, then hands control back to you.

The same loop as a message sequence:

```mermaid
sequenceDiagram
    actor You
    participant A as @architect
    participant S as @repo-scout
    participant Dev as @developer
    participant R as @code-reviewer
    participant Doc as @documenter
    You->>A: task: describe the change
    opt repo unknown
        A->>S: scan repo
        S-->>A: ARCHITECTURE.md
    end
    A->>A: explore / propose spec
    A-->>You: ask for approval
    You-->>A: approved
    A->>Dev: task: implement (openspec-apply-change)
    Dev-->>A: completion report
    A->>R: task: review
    loop until approved
        R-->>A: change requests
        A->>Dev: forward feedback
        Dev-->>A: completion report
        A->>R: re-review
    end
    R-->>A: approved
    A->>A: openspec-verify-change (report-only) + final judgment
    opt CRITICAL verification issues
        A->>Dev: forward critical issues
        Dev-->>A: completion report
        A->>R: re-review
    end
    A->>Doc: task: document
    Doc-->>A: report
    A-->>You: suggest archive, done
```

## Managing skills

Three ways to add a skill:

1. **skills.sh installer** (`npx skills`) - a package manager for skills, downloads from GitHub into `skills/`:

   ```bash
   npx skills find <query>
   npx skills add <owner>/<repo>
   npx skills update
   ```

   Every download is recorded in `.skill-lock.json` (see [Repository layout](#repository-layout)). The `find-skills` skill teaches agents to use this CLI.
2. **The `openspec-*` skills** - owned by the `openspec` CLI. Pick the workflow steps with `openspec config profile`, apply with `openspec update` (installs the selected ones, prunes the rest). Never add or remove them via `npx skills` - the two tools would overwrite each other.
3. **By hand** - copy a folder containing a `SKILL.md` into `skills/`. Not tracked in the lock, so `npx skills update` ignores it. To write a new skill from scratch, use the `opencode-skill-creator` skill.

## Credits

Based on [How I Write Software With LLMs](https://www.stavros.io/posts/how-i-write-software-with-llms/) by Stavros Korokithakis. Forked from [pbarvinko/opencode-openspec-multiagent](https://github.com/pbarvinko/opencode-openspec-multiagent) (the original project; this repo is now Agentfab).
