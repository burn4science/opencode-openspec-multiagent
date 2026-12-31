# adapters/hermes

A documented placeholder. Nothing here is implemented.

## What this is for

Hermes is a second agent runtime (a coding agent, reachable over WireGuard from
the private network). The harness supports it today in exactly one way: the
OpenCode config defines a `coder` provider (`opencode/opencode.json`) that talks
to the Hermes endpoint through an OpenAI-compatible API.

A full adapter would mean letting Hermes consume this repo's canonical content
directly - `agents/` (Markdown with frontmatter) and `skills/` (`SKILL.md`
folders) - without a second copy of the harness. Whether that is a converter
(Markdown to Hermes' own format, similar to `agents-vibe/` for Mistral Vibe) or a
runtime integration is an open question in the change that created this folder.

## Status

- Implemented: `coder` / `hermes-agent` provider in `opencode/opencode.json`
- Not implemented: agent/skill consumption by Hermes, any files in this folder
- Tracked as: deferred follow-up of `centralize-opencode-on-vps` (design.md,
  Open Questions)
