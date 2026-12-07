---
name: python-testing
description: Test Python code with pytest, coverage, fixtures, and mocking. Use when the user mentions pytest, unit tests, coverage, fixtures, mocking, or writing Python tests. Don't use when working with complex data or async code.
metadata:
  creator: Lauri Gates
  author: Lauri Gates - modified by Stefan Grandl  
  version: 1.0.0
  repository: https://github.com/laurigates/claude-plugins/blob/main/python-plugin/skills/python-testing/
  created: "2025-12-16"
  modified: "2026-05-09"
  reviewed: "2026-04-25"
  user-invocable: "false"
allowed-tools: 
 - Bash
 - Read
 - Grep
 - Glob
 - TodoWrite
---

# Python Testing

Quick reference for Python testing with pytest, coverage, fixtures, and best practices.

## When to Use This Skill

| Use this skill when... | Use skill `pytest-advanced` instead when... |
|---|---|
| Writing first pytest tests, learning fixtures and parametrization basics | Designing reusable conftest.py fixture hierarchies or parallel-execution markers |
| Setting up coverage reporting and basic mocking with `unittest.mock` | Tuning pytest-xdist, custom markers, or hookimpl plugins |
| Following TDD red-green-refactor cycles on a single module | Building shared fixture libraries across a multi-package test suite |

## When This Skill Applies

- Writing unit tests and integration tests
- Test-driven development (TDD)
- Test fixtures and parametrization
- Coverage analysis
- Mocking and patching
- Async testing

Two properties separate good test suites from bad ones: speed and isolation. 

Use `pytest-randomly` so tests run in a different order each time, surfacing hidden dependencies.
Run `pytest -n auto` so any shared mutable state breaks loudly

Within each test, structure the body into three clear phases: Arrange (set up inputs and state), Act (call the thing under test), Assert (verify the outcome). This convention, sometimes called AAA, makes tests instantly readable because every reader knows where to look.

Never let one test depend on another having run first; each test must set up everything it needs through fixtures.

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

## Quick Reference

### Running Tests

```bash
# Basic test run
uv run pytest

# Verbose output
uv run pytest -v

# Show print statements
uv run pytest -s

# Stop at first failure
uv run pytest -x

# Run specific test
uv run pytest tests/test_module.py::test_function

# Run by keyword
uv run pytest -k "test_user"
```

### Test Coverage

```bash
# Run with coverage
uv run pytest --cov

# HTML report
uv run pytest --cov --cov-report=html

# Show missing lines
uv run pytest --cov --cov-report=term-missing

# Coverage for specific module
uv run pytest --cov=mymodule tests/
```

### Fixtures

Fixture scope controls how often a fixture's setup code runs. Choose the right scope!

```python
import pytest

@pytest.fixture
def sample_data():
    return {"key": "value"}

@pytest.fixture(scope="module")
def db_connection():
    conn = create_connection()
    yield conn
    conn.close()

def test_with_fixture(sample_data):
    assert sample_data["key"] == "value"
```

For more complex teardown logic, use `request.addfinalizer`:

```python
@pytest.fixture()
def create_user(request):
    user = User(name="TempUser")
    user.save()

    def remove_user():
        user.delete()

    request.addfinalizer(remove_user)
    return user
```

Prefer `yield` fixtures over the older `return` plus finalizer style.
`yield` fixtures are usually easier to read, but finalizers are useful when cleanup needs to be registered dynamically.

Gold-standard pattern: create the expensive engine once at session scope, but wrap each test in its own transaction at function scope and roll it back afterward. Tests stay isolated while avoiding the cost of rebuilding the engine.

```python
import pytest

@pytest.fixture(scope="session")
def db_engine():
    """Create the database engine once for the whole run."""
    engine = create_engine("postgresql://localhost/test")
    yield engine
    engine.dispose()

@pytest.fixture(scope="function")
def db_session(db_engine):
    """Each test gets its own transaction, rolled back after."""
    connection = db_engine.connect()
    transaction = connection.begin()
    session = Session(bind=connection)
    yield session
    session.close()
    transaction.rollback()   # undo all changes for isolation
    connection.close()
```

### Parametrize Tests

```python
import pytest

@pytest.mark.parametrize("input,expected", [
    ("hello", "HELLO"),
    ("world", "WORLD"),
    ("test", "TEST"),
])
def test_uppercase(input: str, expected: str):
    assert input.upper() == expected

@pytest.mark.parametrize("value,is_valid", [
    (1, True),
    (0, False),
    (-1, False),
])
def test_validation(value, is_valid):
    assert validate(value) == is_valid
```

Fixtures can be parametrized too:

```python
import pytest

@pytest.fixture(params=[
    {"name": "Rashid", "age": 27},
    {"name": "Elena", "age": 31},
])
def user(request):
    user_data = request.param
    user = UserModel(name=user_data["name"], age=user_data["age"])
    user.save()
    yield user
    user.delete()

def test_user_presentation(user):
    print(f"{user.name}, {user.age}")
```

### Markers

```python
import pytest

@pytest.mark.slow
def test_slow_operation():
    # Long-running test
    pass

@pytest.mark.skip(reason="Not implemented yet")
def test_future_feature():
    pass

@pytest.mark.skipif(sys.platform == "win32", reason="Unix only")
def test_unix_specific():
    pass

@pytest.mark.xfail
def test_known_issue():
    # Expected to fail
    pass
```

```bash
# Run only marked tests
uv run pytest -m slow
uv run pytest -m "not slow"
```

### Async Testing

```python
import pytest

@pytest.mark.asyncio
async def test_async_function():
    result = await async_operation()
    assert result == expected_value

@pytest.fixture
async def async_client():
    client = AsyncClient()
    await client.connect()
    yield client
    await client.disconnect()
```

### Mocking with pytest-mock

Mock external dependencies when real services would make tests slow, flaky, or expensive.
Use patching carefully. It is powerful, but tests become harder to understand when too many internals are replaced.

Instead of nesting with mock.patch(...) context managers, request the mocker fixture, which auto-undoes patches after each test:

```python
def test_sends_email(mocker):
    mock_send = mocker.patch("my_package.notifier.send_email")
    notify_user(user_id=42)
    mock_send.assert_called_once_with(42)
```

If (and only if) pytest-mock is NOT available, try this:

```python
from unittest.mock import Mock, patch, MagicMock

def test_with_mock():
    mock_obj = Mock()
    mock_obj.method.return_value = "mocked"
    assert mock_obj.method() == "mocked"

@patch('module.external_api')
def test_with_patch(mock_api):
    mock_api.return_value = {"status": "success"}
    result = call_external_api()
    assert result["status"] == "success"

# pytest-mock (cleaner)
def test_with_mocker(mocker):
    mock = mocker.patch('module.function')
    mock.return_value = 42
    assert function() == 42
```

The rule of thumb: use real things (files, folders, etc) when you can control them cheaply and in isolation; mock only the boundary you can't control (external services, middleware, time).

## Test Organization

```
project/
├── src/
│   └── myproject/
│       ├── __init__.py
│       └── module.py
└── tests/
    ├── __init__.py
    ├── conftest.py          # Shared fixtures
    ├── test_module.py
    └── integration/
        └── test_api.py
```

## conftest.py

The conftest.py file is pytest's mechanism for sharing fixtures across multiple test files without importing them. Any fixture defined in a conftest.py is automatically available to every test in that directory and its subdirectories. This is the right home for setup that more than one test file needs: database connections, HTTP clients, temporary directories, authentication tokens, etc.
Do not put test functions in it; it is for fixtures, hooks, and plugins only.
Use nested conftest.py files: a fixture only needed by integration tests belongs in tests/integration/conftest.py, not the top-level one.
Never import fixtures manually from conftest.py; pytest wires them up by name automatically, and importing them directly breaks that mechanism.

```python
# tests/conftest.py
import pytest
from my_package.calculator import Calculator

@pytest.fixture
def calculator():
    """A fresh Calculator instance for each test."""
    return Calculator()

@pytest.fixture(scope="session")
def app_config():
	"""Expensive config loaded once per test session."""
    return {"debug": True, "testing": True}

@pytest.fixture(autouse=True)
def reset_db():
    setup_database()
    yield
    teardown_database()
```

## pyproject.toml Configuration

```toml
[tool.pytest.ini_options]
testpaths = ["tests"]
python_files = ["test_*.py"]
python_classes = ["Test*"]
python_functions = ["test_*"]
addopts = [
    "-v",
	"-ra",                  # show summary of all non-passing tests
    "--strict-markers",     # error on unregistered markers
	"--strict-config",      # error on unknown config keys
	"-n auto",
    "--cov=src/<mypackage>",
    "--cov-report=term-missing",
]
markers = [
    "slow: marks tests as slow",
    "integration: marks tests as integration tests",
]
asyncio_mode = "auto"

[tool.coverage.run]
source = ["src"]
omit = ["*/tests/*", "*/test_*.py"]

[tool.coverage.report]
exclude_lines = [
    "pragma: no cover",
    "def __repr__",
    "raise NotImplementedError",
    "if TYPE_CHECKING:",
]
fail_under = 60
```

## Common Testing Patterns

### Test Exceptions

Use pytest.raises when the behavior you want is an exception:

```python
import pytest

def test_raises_exception():
    with pytest.raises(ValueError):
        function_that_raises()

def test_raises_with_message():
    with pytest.raises(ValueError, match="Invalid input"):
        function_that_raises()
```

This makes failure behavior explicit and testable.

### Test Warnings

```python
import pytest

def test_deprecation_warning():
    with pytest.warns(DeprecationWarning):
        deprecated_function()
```

### Temporary Files

```python
def test_with_tmp_path(tmp_path):
    file_path = tmp_path / "test.txt"
    file_path.write_text("content")
    assert file_path.read_text() == "content"
```

## TDD Workflow

```bash
# 1. RED: Write failing test
uv run pytest tests/test_new_feature.py
# FAILED

# 2. GREEN: Implement minimal code
uv run pytest tests/test_new_feature.py
# PASSED

# 3. REFACTOR: Improve code
uv run pytest  # All tests pass
```

## References

- Official docs: https://docs.pytest.org/
- Detailed guide: See REFERENCE.md in this skill directory
