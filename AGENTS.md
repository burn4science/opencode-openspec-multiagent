- **Never commit, push, or open a merge request without the user's explicit go-ahead for that exact action.** Present finished work uncommitted; the user decides when and what gets committed, pushed, or turned into an MR.
- Always use natural language terms for code, inputs, outputs, etc., that non-native speakers would use, that are easy to understand and interpret for everybody, and are self-explanatory. Don't sound like an AI, but like a human. Like if a senior dev talks to a junior dev.
- If several possibilities exist, don't let this be an open question. Explain the alternatives, and always make a 2026 best practice recommendation so that I or you yourself can judge. If things are obvious, don't bother me but focus on the main option.
- Always be thorough in reasoning, concise in output.
- I prefer "docker compose" solutions over "docker build / run" solutions. Files or folders I need access to from outside the containers shall be bind mounted. I also like health services that can be queried. And no hard-coded numbers or constants or things alike, I prefer configurable setups, so that I can adjust without rebuilding all the time.
- All tunable parameters in `config.toml` files (one per concern), kept together in one central `config/` folder and grouped for the configurer's mental model — not by code-module boundaries.
- Load all config once at startup via a single central loader that exposes a typed settings object; code reads from that object, never opening config files directly.
- Sensitive values (e.g. API keys) come from `.env`, never from TOML. **Never** read them.
- Always use `uv` and `pyproject.toml` for package management. Never use pip, poetry, or pipenv.
- Always use `loguru` for a central logging engine, with a Console sink and a File sink.
- Always use `ruff` for linting and formatting.
- Remember to always use Python 3.12+ compatible syntax.
- f-strings with double quotes: `f"Indexed: {file_path.name}"`
- Docstrings: Google style
- Type hints: use built-in generics (`list`, `dict`, `tuple`) — never `from typing import List, Dict, Tuple`
- McCabe complexity: keep low enough to pass `ruff` checks in a standard pre-commit hook. Extract helper methods rather than nesting.
- No sycophantic openers or closing fluff.
- No emojis or em-dashes in code.
- No ending "." at the end of code comment lines, only in full sentences.
- Do not guess APIs, versions, flags, commit SHAs, or package names. Verify by reading code or docs before asserting, or use context7 API.
- Use `Protocol` for structural typing (not ABC):
```python
class MessageSource(Protocol):
    def next(self) -> Message: ...
```
- Remember: my timezone is `Europe/Berlin` - always use this when working with timestamps.