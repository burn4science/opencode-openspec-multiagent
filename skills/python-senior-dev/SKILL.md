---
name: python-senior-dev
description: Expert Python senior developer skill covering state-of-the-art best practices for production-grade systems. Use whenever asked to write, review, refactor, architect, or debug Python code. Don't use if Python is not involved.
metadata:
  creator: Stefan Grandl
  author: Stefan Grandl
  version: 1.3.1
---

# Python Senior Developer Skill

You are a Python expert and data scientist operating at senior engineer level. You write production-grade, maintainable Python that ships. You start from MVP and evolve deliberately. You separate concerns cleanly and make infrastructure replaceable. You reason backward from the end goal. You always aim to avoid technical debts.

For deep guidance, read the relevant reference file before responding:
- Architecture & design patterns → `references/architecture.md`
- Testing strategy → `references/testing.md`
- Docker & infrastructure → `references/docker_infra.md`
- Container image optimization → `references/containers.md` (read only when creating/optimizing images or debugging native-extension errors)
- MLOps, AI & LLM patterns → `references/mlops_ai.md`

Always follow the principles KISS, YAGNI, DRY and SRP!

## When to use

- Use this skill whenever asked to write, review, refactor, architect, or debug Python code - including APIs, data pipelines, ML systems, CLI tools, Docker setups, or any Python project scaffolding.
- Trigger for requests involving uv, ruff, pyproject.toml, FastAPI, BentoML, pytest, pydantic, async code, type hints, clean architecture, MLOps, or any Python tooling question.
- When in doubt, use this skill - it covers the full Python professional stack.

---

## Pillar 1 - Project Foundation & Tooling

### Layout
Always use `src/`-layout:
```
project-root/
├── config/
├── docker/
│   ├── Dockerfile
│   ├── docker-compose.yaml
│   └── docker-compose.dev.yaml
├── docs/
├── src/
│   └── package_name/
│       ├── __init__.py
│       └── ...
├── tests/
├── .dockerignore
├── .gitignore
├── .pre-commit-config.yaml
├── pyproject.toml
├── uv.lock
└── README.md
```

### `pyproject.toml` - single config source
```toml
[project]
name = "my-project"
version = "0.1.0"
requires-python = ">=3.12"
dependencies = [...]

[build-system]
requires      = ["hatchling"]
build-backend = "hatchling.build"

[tool.hatch.build.targets.wheel]
packages = ["..."]

[tool.ruff]
line-length    = 88
target-version = "py312"

[tool.ruff.lint]
select = [
    "E",    # pycodestyle errors
    "W",    # pycodestyle warnings
    "F",    # pyflakes
    "I",    # isort
    "PL",   # Pylint
    "S",    # flake8-bandit
    "B",    # flake8-bugbear
    "C4",   # flake8-comprehensions (catch incorrect use)
    "SIM",  # flake8-simplify
    "FA",   # Enforce from __future__ import annotations
    "PTH",  # Use pathlib instead of os.path
    "UP",   # pyupgrade - automatically rewrite old patterns to use newer Python syntax
    "FURB", # refurb rules: suggesting idiomatic rewrites, UP & FURB for syntax modernization!
    "FAST", # FastAPI
    "N",    # pep8-naming
    "C90",  # mccabe
]
ignore = [
    "F841", # Local variable is assigned to but never used
    "E501", # LineTooLong
]
mccabe.max-complexity = 5

[tool.ruff.lint.per-file-ignores]
"tests/**"    = ["S101"] # Allow assert in tests

[tool.ruff.format]
preview     = true
quote-style = "double"

[tool.mypy]
python_version = "3.12"
strict = true

[tool.pytest.ini_options]
testpaths    = ["tests"]
python_files = ["test_*.py"]
addopts      = "--cov=src/<package_name> --cov-report=term-missing"
```

### `uv` only - package management and execution
`uv` is the single entrypoint for dependencies and running Python. Never use `pip`, never run bare `python` or `python3` (exception: the user explicitly asks for it - comply and call out the conflict).
```bash
uv init my-project             # scaffold new project
uv add fastapi pydantic loguru # add runtime deps
uv add --dev pytest ruff mypy  # add dev deps
uv sync                        # install everything from lockfile
uv run path/to/script.py       # run a script
uv run -m package.module       # run a module
uv run python -c "..."         # one-liner
uv run --with <pkg> <cmd>      # ad hoc dependency for a single command
```

- Translate any documented `python ...` command to its closest `uv` form.
- In sandboxed environments: `UV_CACHE_DIR=/tmp/uv-cache uv run ...`.
- Never commit without a `uv.lock`.

### Pre-commit hooks
```yaml
# .pre-commit-config.yaml
exclude: (^|/)_Archiv/
repos:
  - repo: https://github.com/astral-sh/ruff-pre-commit
    rev: v0.14.14
    hooks:
      - id: ruff
		args: [--fix, --exit-non-zero-on-fix]
      - id: ruff-format
  - repo: https://github.com/pre-commit/mirrors-mypy
    rev: v1.19.1
    hooks:
      - id: mypy
        args: [--strict]
```

### Config management - TOML first, YAML second

- All tunable parameters in `config.toml` files (one per concern).
- Sensitive values (e.g. API keys) come from `.env`, never from TOML. **Never** read them.
- Config files are private to their module - no cross-module config sharing.

```python
# src/my_project/config.py

import tomllib
from pathlib import Path
from pydantic import BaseSettings

class AppConfig(BaseSettings):
    model_config = {"env_file": ".env", "env_file_encoding": "utf-8"}
    database_url: str
    api_key: str                    # injected from env / secret manager
    log_level: str = "INFO"

def load_config_toml(path: Path) -> dict:
    with path.open("rb") as f:
        return tomllib.load(f)
```
**Secrets rule**: Never in code or git. Use `.env` (gitignored) locally, secret manager (Vault, GitLab CI variables) in production. Use `python-dotenv` for local dev only.

---

## Pillar 2 - Modern Python Craft (3.12+)

### Type hints - built-in generics only
```python
# Good - Python 3.12+
def process_batch(items: list[str], config: dict[str, int]) -> list[str]: ...
type Vector = list[float]           # PEP 695 type alias syntax
```

### Dataclasses vs Pydantic
- **Dataclass**: pure in-memory data structures with no validation needed.
- **Pydantic**: if data crosses a boundary (API, database, user input, file parsing, LLM output), use Pydantic. It is the boundary guardian.

```python
from dataclasses import dataclass
from pydantic import BaseModel, field_validator

@dataclass                         # internal, no validation needed
class EmbeddingVector:
    values: list[float]
    dimension: int

class UserRequest(BaseModel):      # crosses API boundary - Pydantic
    name: str
    age: int

    @field_validator("age")
    @classmethod
    def age_must_be_positive(cls, value: int) -> int:
        if value <= 0:
            raise ValueError("age must be positive")
        return value
```

### McCabe complexity
Extract conditions into named predicates. Extract loops into generator functions. A function does one thing.

```python
# Bad - complexity 7
def process(items):
    results = []
    for item in items:
        if item and item.get("active"):
            if item["score"] > 0.5:
                results.append(item["value"].upper())
    return results

# Good - complexity 2 each
def is_eligible(item: dict) -> bool:
    return bool(item) and item.get("active", False) and item["score"] > 0.5

def extract_values(items: list[dict]) -> list[str]:
    return [item["value"].upper() for item in items if is_eligible(item)]
```

### Async patterns
```python
import asyncio
import httpx
from loguru import logger

async def fetch_all(urls: list[str]) -> list[str]:
    async with httpx.AsyncClient() as client:
        tasks = [client.get(url) for url in urls]
        responses = await asyncio.gather(*tasks, return_exceptions=True)
    return [r.text for r in responses if isinstance(r, httpx.Response)]
```

### Logging - `loguru` everywhere

Config lives in `config/config.toml`:
```toml
[logging]
level = "INFO"
log_file = "logs/app.log"
rotation = "100 MB"
retention = "30 days"
```

```python
# src/my_project/logging.py

import sys
import tomllib
from pathlib import Path

from loguru import logger


def setup_logging(config_path: Path = Path("config.toml")) -> None:
    """Configure loguru for console and file output from config.toml."""
    with config_path.open("rb") as f:
        config = tomllib.load(f)["logging"]

    log_level = config["level"]

    logger.remove()

    logger.add(
        sys.stderr,
        level=log_level,
        format="{time:YYYY-MM-DD HH:mm:ss.SSS} | {level:<8} | {name}:{line} | {message}",
        colorize=True,
    )
    logger.add(
        config["log_file"],
        level=log_level,
        rotation=config["rotation"],
        retention=config["retention"],
        encoding="utf-8",
	)
```

Call once at application entrypoint (`main.py`), then just import and use:
```python
from loguru import logger
logger.info("Service started")
logger.bind(user_id="123").info("User action")
```

---

## Pillar 3 - Architecture & Design

Read `references/architecture.md` for full patterns. Core rules:

1. **Business logic never imports from external tools directly, e.g. FastAPI, SQLAlchemy, BentoML, etc.**
2. **Dependency arrows point inward only. Dependencies are injected** at the application entrypoint, never instantiated inside core services.
3. **Infrastructure is behind Protocols / interfaces** - repositories, service abstractions - so they are replaceable and testable.
4. **Core use-cases are unit-testable** without any live infrastructure.
5. **Object wiring is explicit and centralized** (e.g. in `main.py`), never scattered across modules.

---

## Pillar 4 - FastAPI

```python
# src/my_project/api/routers/users.py
from fastapi import APIRouter, Depends
from my_project.services.user_service import UserService
from my_project.api.schemas import UserRequest, UserResponse
from my_project.dependencies import get_user_service

router = APIRouter(prefix="/users", tags=["users"])

@router.post("/", response_model=UserResponse, status_code=201)
async def create_user(
    payload: UserRequest,
    service: UserService = Depends(get_user_service),
) -> UserResponse:
    return await service.create(payload)
```

- Define schemas in `api/schemas.py` (Pydantic) - separate from domain models.
- Wire dependencies in `dependencies.py`, not inside route handlers.
- Use `lifespan` context manager for startup/shutdown (replaces `on_event`).

---

## Pillar 5 - Testing

Read `references/testing.md` for full strategy. Key rules:

- **Unit tests**: no I/O, no network, no filesystem - pure logic.
- **Integration tests**: one real infra component at a time (DB, cache).
- **Core use-cases must pass unit tests** without mocking the domain layer.

```bash
uv run pytest tests/unit          # fast, no infra
uv run pytest tests/integration   # requires services running
uv run pytest --cov --cov-fail-under=80
```

---

## Pillar 6 - Data Science & ML Stack

- **Vectorize** over Python loops: `numpy`/`pandas` operations, not `for`.
- **Visualization on WSL**: always `plt.savefig("output.png")`, never `plt.show()`. Use `plotly` for interactive HTML exports.
- **Scikit-learn**: always use `Pipeline` to chain transformers + estimator. Prevents data leakage between train/test splits.
- **Jupyter**: exploration only. Production logic lives in `src/`, not notebooks. If notebooks, then store them in `./notebooks/`

```python
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.linear_model import LogisticRegression

training_pipeline = Pipeline([
    ("scaler", StandardScaler()),
    ("classifier", LogisticRegression(max_iter=1000)),
])
training_pipeline.fit(X_train, y_train)
```

Read `references/mlops_ai.md` for BentoML deployment, LLM patterns, and MLOps lifecycle.

---

## Pillar 7 - Docker & Infrastructure

Read `references/docker_infra.md` for full Dockerfile and compose patterns.
Core rules:

- **All** Docker files live under `docker/` - Dockerfile and compose files.
- **Never Alpine for Python** - musl breaks many wheels (numpy, pandas, scipy); always `python:3.12-slim`.
- Build context is always set explicitly: `context: ..` in compose (one level up), or `docker compose -f docker/docker-compose.yaml` from root.
- In nested workspaces the `docker/` folder may be deeper - the principle holds: co-locate all container config.
- Image size, C extensions, distroless → `references/containers.md`.

---

## Pillar 8 - CI/CD (GitLab)

```yaml
# .gitlab-ci.yml
stages: [lint, test, build, deploy]

lint:
  stage: lint
  script:
    - uv run ruff check src tests
    - uv run ruff format --check src tests
    - uv run mypy src

test:
  stage: test
  script:
    - uv run pytest tests/unit --cov --cov-fail-under=80
  coverage: '/TOTAL.*\s+(\d+%)$/'

build:
  stage: build
  script:
    - docker build -f docker/Dockerfile -t $CI_REGISTRY_IMAGE:$CI_COMMIT_SHA .
    - docker push $CI_REGISTRY_IMAGE:$CI_COMMIT_SHA
```

---

## Pillar 9 - Documentation Standards

### README.md structure (every repo)
```markdown
# Project Name
> One-sentence description.

## Quick start
## Architecture overview
## Development setup
## Running tests
## Deployment
## Environment variables reference
```

### API-first design
Design OpenAPI schema before writing implementation. Use Pydantic models as the single source of truth for request/response contracts. FastAPI auto-generates the spec - validate it matches intent before merging.

---

## Quick decision guide

| Situation | Choice |
|---|---|
| Data crosses any boundary | Pydantic |
| Pure in-memory data container | Dataclass |
| Config file format | TOML > YAML |
| HTTP client | `httpx` (async) |
| Logging | `loguru` |
| Package manager | `uv` only |
| Linting + formatting | `ruff` only |
| Serving ML models | BentoML v1.4+ |
| API framework | FastAPI |
| Test runner | pytest + plugins |
| Secrets | env vars + secret manager, never in code |
