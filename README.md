# OpenCode OpenSpec Multi-Agent

This is my AI coding harness: a multi-agent team combined with the [OpenSpec](https://openspec.dev) specification framework, driven by specialized skills. It is built for [OpenCode](https://opencode.ai) (other agent tools that read `~/.agents/` can run it too, but that is untested).

It requires current tooling, no legacy: the latest `openspec` program (2.x) and OpenCode V2. Keep the `openspec-*` skills current with `openspec update`.

OpenSpec is the source of truth for product and architecture requirements. The agents work in a fixed loop:

```
clarify requirements > write specs > implement > review > verify > document
```
Code never gets written before a spec exists.

My agents are all female.

The primary agent `@architect` is the single coordinator. She orchestrates the subagents in the team. Every dispatch, report, piece of feedback, and escalation passes through her, so every decision lands in the main conversation where one can see and veto it. The only direct channel between (sub-)agents is `@repo-scout`: a stateless, read-only repository scanner that any (sub-)agent may call as a lookup.

You, however, may call any agent directly at any time (e.g. `@documenter <change-name>`).

This repo is a fork of `pbarvinko/opencode-openspec-multiagent` - credits at the end.

## Table of Contents

- [The 3 layers](#the-three-layers)
- [What this repo is](#what-this-repo-is)
- [Setup on a new machine](#setup-on-a-new-machine)
- [Usage](#usage)
- [Repository layout](#repository-layout)
- [Adding and updating skills](#adding-and-updating-skills)
- [What this repo does not cover](#what-this-repo-does-not-cover)
- [Credits](#credits)

## The 3 layers

The harness separates 3 concerns.

### 1. Workflow: OpenSpec

OpenSpec defines *what* happens:
- the loop,
- the artifacts of a change (proposal, specs, design, tasks),
- and the gates between the phases: your approval before implementation, review and verification before archiving.

The workflow itself is not implemented here - it comes from the `openspec` program, a command installed on the machine that manages the `openspec/` folder in each project. The `openspec-*` skills package is what each workflow phase is linked to, so an agent can run it.

To update them:

```
openspec update
```

### 2. Execution: the agent team

The multi-agent team defines *who* does it. Each agent owns one responsibility in the workflow:

| Agent | Responsibility |
|---|---|
| `@architect` | Your point of contact. Orchestrates the whole loop: explores, proposes, verifies, archives. Owns the specs. |
| `@developer` | Implements the change. Runs the checks. |
| `@code-reviewer` | Reviews the implementation. Approves or requests changes. |
| `@documenter` | Documents what was implemented. |
| `@repo-scout` | The repository intelligence (read-only). |

They talk to each other in a defined way: every subagent reports to and receives its tasks from the central orchestrating primary agent `@architect` - apart from the read-only `@repo-scout` lookup described next. So every step, report, and decision shows up in the main chat, where you can see it and stop it.

One exception: any agent (and you) may ask `@repo-scout` a question about the codebase. That is a read-only lookup, not a decision.

The sequence diagram in [Usage](#usage) shows the exact flow.

Who can call whom directly:

| Caller | May call directly |
|---|---|
| You | any agent, including `@documenter <change-name>` and `@repo-scout` |
| `@architect` | every subagent |
| Any subagent | `@architect`, and `@repo-scout` as a read-only lookup - no other subagent |

### 3. Know How: the skills

The skills define *how well* the work is done. A skill is a set of expert instructions - best practices of coding languages, testing patterns, tool and API conventions - that an agent loads when a task matches. This helps to keep the quality of the work high and consistent.

The `openspec-*` skills come with the official `openspec` CLI.

## What this repo is

OpenCode reads `~/.agents/` on its own. On start it picks up:

- `AGENTS.md` as global instructions for every session
- `agents/*.md` as the agent definitions you can call
- `skills/*/SKILL.md` as the skills the agents can load

So this directory *is* the configuration. It only needs to sit at `~/.agents`. The agent files carry the behavior and the skills carry the know-how. Anything you change here is active in every project the next time OpenCode starts.

## Setup on a new machine

### Prerequisites

- [OpenCode](https://opencode.ai) v2.4.5 or newer
- Node.js, e.g. with nvm (Node Version Manager):

  ```bash
  curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.41.0/install.sh | bash
  # restart the shell, then:
  nvm install --lts        # or a specific major: nvm install 26
  node --version
  ```

  - Node is needed because the `openspec` program and the skills installer (`npx skills`) are npm packages.
- [OpenSpec CLI](https://openspec.dev) (= the `openspec` commands to create and manage specs and changes):

  ```bash
  npm install -g @fission-ai/openspec
  ```

### Installation

Clone the repo straight into `~/.agents`:

```bash
git clone https://github.com/burn4science/opencode-openspec-multiagent.git ~/.agents
```

Start OpenCode anywhere and see the agents and skills.

### Configure OpenCode itself

This repo version-codes the agents, the skills, and the global instructions. It does not version-code the OpenCode application config. Provider, model, and API settings live in `~/.config/opencode/opencode.json`, a separate location. That file references API keys through environment variables. On a new machine, set up `~/.config/opencode/opencode.json` and the environment variables it needs by hand. The `model:` values in `agents/*.md` (for example `mistral/glm-5.3`) must resolve against the providers you configure there.

## Usage

Open OpenCode in a project directory and talk to `@architect`. It is the primary agent and the only one you need to address.

If the project has no OpenSpec setup yet, run this once in the project root:

```bash
openspec init
```

Then describe what you want. `@architect` follows the same loop every time. Each step names all three layers at once: the OpenSpec workflow step, the agent responsible for it, and the skill that guides it:

1. **Explore.** `@architect` asks questions until the intent is clear, using the `openspec-explore` skill. If the repo is unfamiliar, it calls `@repo-scout`, which scans the project and writes `ARCHITECTURE.md`.
2. **Propose.** Once the intent is clear, `@architect` writes the change spec with the `openspec-propose` skill.
3. **Approval gate.** Implementation starts only after you type `approved`.
4. **Implement.** `@developer` implements the change with the `openspec-apply-change` skill and runs the project's checks.
5. **Review.** `@code-reviewer` reviews the change and either approves or sends change requests back to `@architect`. `@architect` evaluates them, forwards the feedback to `@developer`, and the loop repeats until the review passes.
6. **Verify.** `@architect` runs the `openspec-verify-change` skill: a report-only check of the implementation against the change's artifacts (completeness, correctness, coherence). CRITICAL issues go back to `@developer` through `@architect` and the loop repeats; warnings and suggestions are recommendations, not blockers. On top of the report, `@architect` keeps its own final judgment that the solution is architecturally sound.
7. **Document.** `@architect` calls `@documenter`, which updates the `README.md` and `AGENTS.md` files of the touched modules.
8. **Archive.** `@architect` suggests archiving the change with the `openspec-archive-change` skill, then returns control to you.

You can call any agent directly at any time, outside the loop - for example `@documenter <change-name>` or `@repo-scout`.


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

## Repository layout

| Path | What it is |
|---|---|
| `AGENTS.md` | Global instructions for every session. My conventions: language, tooling, config handling, and the rule to never commit without my go-ahead. |
| `agents/` | The agent definitions in Markdown with YAML frontmatter: `architect` (primary), and `developer`, `code-reviewer`, `documenter`, `repo-scout` (subagents). The frontmatter uses V1-style fields (`mode`, `model`, `temperature`, `tools`); OpenCode V2 translates them automatically. Note that `temperature` has no effect in V2 - set it on a model variant instead if you want it. |
| `agents-vibe/` | The same agents as TOML files, for the Mistral Vibe app. That tool reads TOML definitions, not Markdown with YAML frontmatter, so the definitions were copied here. One TOML file per agent, with display name, description, an `active_model`, and the full instructions. |
| `skills/` | The installed skills, each in its own folder with a `SKILL.md`. |
| `.skill-lock.json` | Lock file written by the skills installer. It records which skills were downloaded from which GitHub source. |

## Adding and updating skills

Three methods are in use here. Pick the one that fits the source.

### From the skills.sh registry

The skills installer (`npx skills`, from [skills.sh](https://skills.sh/)) works like a package manager for skills: it downloads them from GitHub into `skills/`.

Three things work together here:

- **The installer** (`npx skills`) downloads skills from GitHub. Each download is recorded in `.skill-lock.json`.
- **`find-skills`** is a skill that teaches an agent how to use the installer. Ask an agent "is there a skill for X?" and it loads `find-skills` and runs the commands below.
- **`.skill-lock.json`** is the record of what the installer has downloaded.

```bash
npx skills find <query>
npx skills add <owner>/<repo>
npx skills update
```

Every skill the installer downloads gets an entry in the lock, with its name and GitHub source - for example `adhd` from `UditAkhourii/adhd`, or the `openspec-*` family from `Fission-AI/OpenSpec`. Read `.skill-lock.json` for the current set.

### The `openspec-*` skills: updated by the `openspec` program itself

The `openspec-*` skill folders belong to the `openspec` program, not to the skills installer. Pick which workflow steps you want with `openspec config profile`, then apply the choice with `openspec update`: it installs the selected ones and removes the rest. Do not add or remove `openspec-*` skills with `npx skills` - the two tools would overwrite each other. The lock entries only record where the skills originally came from; `npx skills update` sees they are already current and leaves them alone.

### Copy a skill folder by hand

Most skills were added this way. Copy the skill folder into `skills/` so that it contains a `SKILL.md`. Skills added by hand are not in `.skill-lock.json`, so `npx skills update` does not touch them.

### Write your own skill

Use the `opencode-skill-creator` skill inside OpenCode. It scaffolds, tests, and packs a new skill. Put the result in `skills/<name>/SKILL.md` like the rest.

## What this repo does not cover

- The OpenCode application config in `~/.config/opencode/`. Set it up separately, see [Setup on a new machine](#setup-on-a-new-machine).
- API keys or tokens. These come from environment variables. They never go into this repo.

## Credits

This agent setup is based on the workflow described in [How I Write Software With LLMs](https://www.stavros.io/posts/how-i-write-software-with-llms/) by Stavros Korokithakis.

Forked from [pbarvinko/opencode-openspec-multiagent](https://github.com/pbarvinko/opencode-openspec-multiagent). The original OpenSpec prompts and the agent team come from there.
