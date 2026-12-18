---
name: python-testing
description: Test Python code with pytest. Covers fixtures, conftest.py hierarchies, parametrization, markers, coverage, mocking, async tests, parallel execution (xdist), and TDD. Use whenever writing, running, reviewing, or debugging Python tests, or configuring pytest, coverage, or test plugins. Don't use if Python is not involved.
metadata:
  creator: Lauri Gates
  author: Lauri Gates - modified by Stefan Grandl
  version: 2.0.0
  created: "2025-12-16"
  modified: "2026-12-18"
  user-invocable: "false"
allowed-tools:
 - Bash
 - Read
 - Grep
 - Glob
 - TodoWrite
---

# Python Testing

pytest is the single test runner for everything: unit, integration, and TDD workflows. Every command goes through `uv` - never bare `pytest`.

## When to use

- Writing unit and integration tests, TDD red-green-refactor cycles
- Fixtures, conftest.py hierarchies, parametrization, markers
- Coverage, mocking, async testing, parallel execution, plugin setup

## Core principles

1. **Speed & isolation** separate good suites from bad ones. Install `pytest-randomly` from day one - zero config, surfaces hidden order dependencies. Once `pytest-xdist` is installed, run with `-n auto` regularly so shared mutable state breaks loudly.
2. **Every test is independent** - never let one test depend on another having run first. Each test sets up everything it needs through fixtures.
3. **AAA structure** - Arrange, Act, Assert. Every reader must find each phase instantly.
4. **One behavior per test** - descriptive names matter more than assertion counts.

```python
def test_apply_discount():
    # Arrange
    cart = Cart(items=[Item(price=100), Item(price=50)])
    coupon = Coupon(percent=10)

    # Act
    total = cart.apply_coupon(coupon).total()

    # Assert
    assert total == 135
```

## Quick reference

```bash
uv run pytest                                  # all tests
uv run pytest -v                               # verbose
uv run pytest -s                               # show print output
uv run pytest -x                               # stop at first failure
uv run pytest tests/test_mod.py::test_func     # specific test
uv run pytest -k "user and not slow"           # by keyword
uv run pytest -m "not slow"                    # by marker
uv run pytest --lf                             # last failed only
uv run pytest --ff                             # failed first
uv run pytest --collect-only                   # dry run
uv run pytest -x --pdb                         # debug on failure

uv run pytest --cov=src/<mypackage> --cov-report=term-missing   # coverage
uv run pytest -n auto                          # parallel (needs pytest-xdist)
```

## Configuration

Minimal professional baseline - only what must apply to every run:

```toml
[tool.pytest.ini_options]
testpaths = ["tests"]
addopts = ["-ra", "--tb=short", "--strict-markers", "--strict-config"]
markers = [
    "slow: marks tests as slow",
    "integration: marks tests as integration tests",
]
asyncio_mode = "auto"

[tool.coverage.report]
fail_under = 80
show_missing = true
```

Do not re-declare `python_files`, `python_classes`, `python_functions` - the pytest defaults are already correct.

### Staged plugin plan

```bash
uv add --dev pytest pytest-cov pytest-mock pytest-asyncio pytest-randomly
# later, only when justified:
uv add --dev pytest-xdist        # suite runtime starts to annoy
uv add --dev pytest-timeout      # flaky external waits appear
```

## Mocking doctrine

- **Mock only boundaries you cannot control cheaply**: external HTTP APIs, clocks, brokers, third-party SDKs. Never your own internal modules.
- **Fakes for your own ports**: implement Protocol-based ports with tiny in-memory classes (`InMemoryUserRepository`) instead of MagicMock. Fakes test behavior and survive refactors; MagicMock couples tests to call signatures.
- **Mocks when the interaction is the contract**: "email sent exactly once" → `mocker.patch(...)` + `assert_called_once`.
- **Assert outcomes, not call counts** - return values and observable state first.
- **Default tool: the `mocker` fixture** (pytest-mock) - auto-undoes patches after each test. `unittest.mock` is only the fallback when pytest-mock is unavailable.

```python
def test_sends_email(mocker):
    mock_send = mocker.patch("my_package.notifier.send_email")
    notify_user(user_id=42)
    mock_send.assert_called_once_with(42)
```

Smell test: a test needing 3+ mocks means the design is too coupled - refactor the code instead of patching harder.

## TDD workflow

```bash
# 1. RED: write the failing test
uv run pytest tests/test_new_feature.py        # FAILED
# 2. GREEN: implement minimal code
uv run pytest tests/test_new_feature.py        # PASSED
# 3. REFACTOR: improve, keep green
uv run pytest                                  # all pass
```

For the deep patterns - fixtures and scopes, conftest hierarchies and hooks, parametrization, async recipes, plugins, coverage config, CI, and the agentic command table - read [REFERENCE.md](REFERENCE.md).
