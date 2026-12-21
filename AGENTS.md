# Stefan's global defaults

# Precedence
- These are defaults, not mandates. The project's own AGENTS.md, lockfile, and existing tooling always win. Never replace a project convention with these.

# Environment
- Timezone is `Europe/Berlin`; use it for all timestamps.

# Boundaries
- Never commit, push, or open an MR without the user's explicit go-ahead for that exact action. Leave finished work uncommitted; the user decides when and what gets committed, pushed, or turned into an MR.
- Secrets live only in `.env`, loaded by the central config loader at startup. Never print, log, echo, diff, or copy `.env` values into code, output, commit messages, or MRs.

# Tooling defaults
- Package management: `uv` with `pyproject.toml`. Never pip, poetry, or pipenv.
- Logging: `loguru`, one central logger with a console sink and a file sink.
- Lint and format: `ruff` only. It is the single style authority; its config lives in `pyproject.toml`.
- No emojis or em-dashes in code.
- Never assert APIs, versions, flags, commit SHAs, or package names without verifying in the code or docs first (context7 is available for docs).

# Project setup preferences
- Ship and run apps in Docker containers via `docker compose`, backed by dedicated Docker files (`Dockerfile`, `docker-compose.yml`).
- Never run an app as a local process (e.g. `uv run` in a venv).
- Bind-mount files or folders the user needs to reach from outside the containers.
- Expose a health check on every service so it can be queried.
- No hard-coded numbers or constants; keep setups configurable so the user can adjust without rebuilding.
- Config lives in `config/*.toml`, one file per concern, grouped by what the configurer thinks about, not by code module.
- Load config once at startup through one central loader that exposes a typed config object. Code reads from that object and never opens config files directly.

# Python style
- Python 3.12+ syntax.
- f-strings with double quotes: `f"Indexed: {file_path.name}"`
- Google-style docstrings.
- Built-in generics (`list`, `dict`, `tuple`), never `typing.List` and friends.
- Keep McCabe complexity low enough for the standard `ruff` pre-commit hook; extract helpers instead of nesting.
- No trailing "." on comment lines or list bullets, only in full sentences.
- Use `Protocol`, not ABC, for structural typing:
```python
class MessageSource(Protocol):
    def next(self) -> Message: ...
```

# Definition of done
- Default stack: run `uv run ruff check .`, `uv run ruff format --check .`, and the tests covering your changed files (e.g. `uv run pytest path/to/test_file.py`).
- Other stacks: run the project's canonical check command.
- Report which commands you ran and their results. If you could not verify, say so explicitly.
- New behavior and bug fixes are implemented test-first (red -> green, one slice at a time) - see the `tdd` skill.