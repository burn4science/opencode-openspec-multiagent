# OpenCode OpenSpec Multi-Agent

This repository holds my OpenCode setup: the global agent instructions, agent definitions, and skills.

The workflow uses [OpenSpec](https://openspec.dev) as the source of truth for product and architecture requirements. The agents talk to each other in a fixed loop: clarify the requirements, agree on a spec, implement it, review it, verify it, then document it. Code never gets written before a spec exists.

`@architect` is the single coordinator. Every dispatch, report, piece of feedback, and escalation passes through it, so every decision lands in the main conversation where you can see and veto it. The only direct channel between agents is `@repo-scout`: a stateless, read-only repository scan that any agent may call as a lookup.

This repo is a fork of `pbarvinko/opencode-openspec-multiagent`, rewritten for the current OpenCode layout. Credits are at the end.

## Table of Contents

- [What this repo is](#what-this-repo-is)
- [Setup on a new machine](#setup-on-a-new-machine)
- [Usage](#usage)
- [Repository layout](#repository-layout)
- [Adding and updating skills](#adding-and-updating-skills)
- [What this repo does not cover](#what-this-repo-does-not-cover)
- [Credits](#credits)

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

  - Node is needed because the OpenSpec CLI and the skills CLI (`npx skills`) below are npm packages.
- The [OpenSpec CLI](https://openspec.dev), which provides the `openspec` command the workflow uses:

  ```bash
  npm install -g @fission-ai/openspec
  ```

### Install

Clone the repo straight into `~/.agents`:

```bash
git clone https://github.com/burn4science/opencode-openspec-multiagent.git ~/.agents
```

Start OpenCode anywhere. Nothing else to configure.

### Configure OpenCode itself

This repo version-codes the agents, the skills, and the global instructions. It does not version-code the OpenCode application config. Provider, model, and API settings live in `~/.config/opencode/opencode.json`, a separate location. That file references API keys through environment variables. On a new machine, set up `~/.config/opencode/opencode.json` and the environment variables it needs by hand. The `model:` values in `agents/*.md` (for example `mistral/glm-5.3`) must resolve against the providers you configure there.

## Usage

Open OpenCode in a project directory and talk to `@architect`. It is the primary agent and the only one you need to address.

If the project has no OpenSpec setup yet, run this once in the project root:

```bash
openspec init
```

Then describe what you want. `@architect` follows the same loop every time:

1. **Explore.** `@architect` asks questions until the intent is clear, using the `openspec-explore` skill. If the repo is unfamiliar, it calls `@repo-scout`, which scans the project and writes `ARCHITECTURE.md`.
2. **Propose.** Once the intent is clear, `@architect` writes the change spec with the `openspec-propose` skill.
3. **Approval gate.** Implementation starts only after you type `approved`.
4. **Implement.** `@developer` implements the change with the `openspec-apply-change` skill and runs the project's checks.
5. **Review.** `@code-reviewer` reviews the change and either approves or sends change requests back to `@architect`. `@architect` evaluates them, forwards the feedback to `@developer`, and the loop repeats until the review passes.
6. **Verify.** `@architect` runs the `openspec-verify-change` skill: a report-only check of the implementation against the change's artifacts (completeness, correctness, coherence). CRITICAL issues go back to `@developer` through `@architect` and the loop repeats; warnings and suggestions are recommendations, not blockers. On top of the report, `@architect` keeps its own final judgment that the solution is architecturally sound.
7. **Document.** `@architect` calls `@documenter`, which updates the `README.md` and `AGENTS.md` files of the touched modules.
8. **Archive.** `@architect` suggests archiving the change with the `openspec-archive-change` skill, then returns control to you.

You can also call `@documenter <change-name>` or `@repo-scout` directly at any time.

The same loop as a message sequence (who talks to whom, in order). Everything routes through `@architect`; the only direct subagent channel is the `@repo-scout` lookup (any agent may call it; the diagram shows the architect's call for brevity):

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
| `agents-vibe/` | The same agents as TOML files for the Mistral Vibe CLI. That CLI takes agent definitions in TOML, not in Markdown with YAML frontmatter, so the agents were transferred here. One TOML file per agent, with display name, description, an `active_model`, and the full instructions. |
| `skills/` | The installed skills, each in its own folder with a `SKILL.md`. |
| `.skill-lock.json` | Lock file for the skills.sh CLI. It tracks the skills installed from GitHub sources. |

## Adding and updating skills

Three methods are in use here. Pick the one that fits the source.

### From the skills.sh registry

The Skills CLI is the package manager for the open agent skills ecosystem. It runs the `skills` npm package through `npx skills`, and you can browse the skills at [skills.sh](https://skills.sh/).

Three things work together here:

- **The CLI** (`npx skills`) is the tool that finds and installs skills from GitHub. Each install writes an entry to `.skill-lock.json`.
- **`find-skills`** is a skill in this repo that teaches an agent how to use the CLI. It came from `vercel-labs/skills`, installed by that same CLI. When you ask an agent "is there a skill for X", it loads `find-skills` and runs the commands below.
- **`.skill-lock.json`** is the record the CLI keeps of what it installed.

```bash
npx skills find <query>
npx skills add <owner>/<repo>
npx skills update
```

Every skill installed through the CLI gets an entry in the lock, keyed by skill name with its GitHub source - for example `adhd` from `UditAkhourii/adhd`, or the `openspec-*` family from `Fission-AI/OpenSpec`. Read `.skill-lock.json` for the current set.

### OpenSpec skills: updated by `openspec update`, not the skills CLI

The `openspec-*` skill folders are owned by the OpenSpec CLI. Choose the workflow set with `openspec config profile`, then apply it with `openspec update`. That command installs the selected workflows and prunes deselected ones, so do not install or remove OpenSpec skills with `npx skills add` / `npx skills update` - the two updaters would fight over the same folders. The lock entries stay as a record of where the skills came from; `npx skills update` finds them already current and moves on.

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
