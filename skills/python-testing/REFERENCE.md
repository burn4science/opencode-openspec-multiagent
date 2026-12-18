# Python Testing Reference

Deep pytest patterns: fixtures and scopes, conftest.py organization and hooks, parametrization, async testing, mocking details, plugins, coverage, and CI. All commands go through `uv`.

## Test discovery

pytest finds tests by convention: files `test_*.py` or `*_test.py`, functions `test_*`, classes `Test*`, methods `test_*`.

## Fixtures

### Scopes

| Scope | Lifetime |
|---|---|
| `function` | Each test (default) |
| `class` | Each test class |
| `module` | Each test file |
| `package` | Each package |
| `session` | Entire test run |

### Yield teardown

```python
import pytest
from typing import Generator

@pytest.fixture
def db() -> Generator[Database, None, None]:
    database = Database(":memory:")
    database.create_tables()
    yield database
    database.close()

@pytest.fixture(scope="session")
def app():
    return create_app("testing")

@pytest.fixture(autouse=True)
def reset_state():
    clear_cache()
    yield
```

Prefer `yield` fixtures. Use `request.addfinalizer` only when cleanup must be registered dynamically:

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

### Gold standard: DB isolation

Create the expensive engine once at session scope; wrap each test in its own transaction at function scope and roll it back. Tests stay isolated without rebuilding the engine.

```python
@pytest.fixture(scope="session")
def db_engine():
    engine = create_engine("postgresql://localhost/test")
    yield engine
    engine.dispose()

@pytest.fixture(scope="function")
def db_session(db_engine):
    connection = db_engine.connect()
    transaction = connection.begin()
    session = Session(bind=connection)
    yield session
    session.close()
    transaction.rollback()   # undo all changes for isolation
    connection.close()
```

### Factory fixture

```python
@pytest.fixture
def user_factory() -> Callable[[str], User]:
    created: list[User] = []

    def _create(name: str, **kwargs) -> User:
        user = User(name=name, **kwargs)
        created.append(user)
        return user

    yield _create
    for u in created:
        u.delete()
```

### Parametrized fixtures

```python
@pytest.fixture(params=["sqlite", "postgres", "mysql"])
def database_backend(request) -> str:
    return request.param   # each test using it runs 3 times
```

### Indirect parametrization

```python
@pytest.fixture
def user(request) -> User:
    return User(**request.param)

@pytest.mark.parametrize("user", [
    {"name": "Alice", "age": 30},
    {"name": "Bob", "age": 25},
], indirect=True)
def test_user_validation(user: User):
    assert user.name
```

## Parametrize tests

```python
@pytest.mark.parametrize("input,expected", [
    ("hello", "HELLO"),
    ("world", "WORLD"),
])
def test_uppercase(input: str, expected: str):
    assert input.upper() == expected

# Named cases for readable test IDs
@pytest.mark.parametrize("input,expected", [
    pytest.param(2, 4, id="two"),
    pytest.param(3, 9, id="three"),
    pytest.param(-2, 4, id="negative"),
])
def test_square(input: int, expected: int):
    assert input ** 2 == expected
```

### Raise-or-assert pattern

```python
@pytest.mark.parametrize("user_data,should_succeed", [
    ({"name": "Alice", "email": "alice@example.com"}, True),
    ({"name": "", "email": "alice@example.com"}, False),
    ({"name": "Bob", "email": "invalid"}, False),
])
def test_user_validation(user_data: dict, should_succeed: bool):
    if should_succeed:
        assert create_user(user_data) is not None
    else:
        with pytest.raises(ValidationError):
            create_user(user_data)
```

## Markers

```python
@pytest.mark.slow
@pytest.mark.integration
def test_complex_operation(): ...

@pytest.mark.skip(reason="Not implemented yet")
def test_future_feature(): ...

@pytest.mark.skipif(sys.version_info < (3, 12), reason="Requires 3.12+")
def test_modern_syntax(): ...

@pytest.mark.xfail(reason="Known bug #123")
def test_known_issue(): ...

@pytest.mark.timeout(10)   # requires pytest-timeout
def test_fast(): ...
```

```bash
uv run pytest -m slow                          # only slow
uv run pytest -m "not slow"                    # skip slow
uv run pytest -m "integration and not slow"    # combine markers
```

Register markers in `pyproject.toml` (`--strict-markers` fails on unregistered names), or auto-mark by path via conftest hooks (see below).

## conftest.py

Rules:
- Fixtures, hooks, and plugins only - never test functions
- A fixture needed by more than one file in a subtree belongs in the nearest conftest.py
- Never import fixtures from conftest.py manually - pytest wires them by name, and importing breaks that mechanism

Hierarchy:

```
tests/
├── conftest.py              # root: session-level fixtures
├── unit/
│   ├── conftest.py          # unit test fixtures
│   └── test_models.py
├── integration/
│   ├── conftest.py          # integration test fixtures
│   └── test_api.py
└── e2e/
    ├── conftest.py          # E2E fixtures
    └── test_workflows.py
```

Hooks - register markers and auto-mark by path:

```python
# tests/conftest.py
def pytest_configure(config):
    config.addinivalue_line("markers", "slow: slow tests")
    config.addinivalue_line("markers", "integration: integration tests")

def pytest_collection_modifyitems(config, items):
    """Automatically mark tests based on path."""
    for item in items:
        if "integration" in item.nodeid:
            item.add_marker(pytest.mark.integration)
```

Domain-specific fixtures belong in their subdirectory conftest:

```python
# tests/integration/conftest.py
@pytest.fixture
def authenticated_client(app) -> Client:
    client = app.test_client()
    client.login("test@example.com", "password")
    return client
```

## Test organization

Naming pattern: `test_<function>_<scenario>_<expected_result>`

```python
def test_divide_by_zero_raises_error(): ...
def test_user_login_with_valid_credentials_succeeds(): ...
def test_api_call_with_invalid_token_returns_401(): ...
```

Group tests in classes only when they share fixtures or state:

```python
class TestUserAuthentication:
    def test_login_success(self, user): ...
    def test_login_wrong_password(self, user): ...
    def test_logout(self, authenticated_user): ...
```

### Test data from files

```python
@pytest.fixture
def users_data():
    with open("tests/fixtures/users.json") as f:
        return json.load(f)["users"]
```

## Common patterns

### Exceptions

```python
def test_divide_by_zero():
    with pytest.raises(ZeroDivisionError):
        divide(10, 0)

def test_invalid_input():
    with pytest.raises(ValueError, match="must be positive"):
        process(-1)

def test_custom_exception():
    with pytest.raises(CustomError) as exc_info:
        trigger_error()
    assert exc_info.value.code == 42
```

### Warnings

```python
def test_deprecated_function():
    with pytest.warns(DeprecationWarning, match="deprecated"):
        deprecated_function()
```

### Temporary files

```python
def test_file_processing(tmp_path: Path):
    test_file = tmp_path / "test.txt"
    test_file.write_text("test content")
    result = process_file(test_file)
    assert result.success
```

## Async testing

`asyncio_mode = "auto"` in config handles marker and fixture management - no `@pytest.mark.asyncio` needed. Never redefine the `event_loop` fixture: deprecated since pytest-asyncio 0.23, removed in 1.0.

```python
async def test_async_function():
    result = await fetch_data()
    assert result is not None

async def test_concurrent_operations():
    results = await asyncio.gather(fetch_user(1), fetch_user(2))
    assert len(results) == 2
```

Async fixtures:

```python
from typing import AsyncGenerator

@pytest.fixture
async def async_client() -> AsyncGenerator[AsyncClient, None]:
    async with AsyncClient() as client:
        yield client

@pytest.fixture(scope="module")
async def async_db() -> AsyncGenerator[AsyncDatabase, None]:
    db = AsyncDatabase("test.db")
    await db.connect()
    yield db
    await db.close()
```

Async context managers and async generators:

```python
async def test_async_context_manager():
    async with AsyncResource() as resource:
        result = await resource.process()
        assert result is not None
    assert resource.is_closed()

async def test_async_generator():
    results = [item async for item in async_generator()]
    assert len(results) == expected_count
```

## Mocking details

### mocker (default tool)

```python
def test_external_api_call(mocker):
    mock_response = Mock()
    mock_response.json.return_value = {"data": "test"}
    mocker.patch("requests.get", return_value=mock_response)
    result = fetch_data_from_api()
    assert result["data"] == "test"
```

### Fakes for ports (preferred over MagicMock for repositories)

```python
class InMemoryUserRepository(UserRepository):   # implements the Protocol
    def __init__(self) -> None:
        self._users: dict[str, User] = {}

    def save(self, user: User) -> None:
        self._users[user.id] = user

    def find_by_id(self, user_id: str) -> User | None:
        return self._users.get(user_id)

def test_saved_user_can_be_retrieved():
    repo = InMemoryUserRepository()
    repo.save(User(id="1", name="Alice"))
    assert repo.find_by_id("1").name == "Alice"
```

### unittest.mock fallback (only when pytest-mock is unavailable)

```python
from unittest.mock import Mock, patch

@patch("module.external_api")
def test_with_patch(mock_api):
    mock_api.return_value = {"status": "success"}
    assert call_external_api()["status"] == "success"
```

## Plugins

| Plugin | Purpose |
|---|---|
| pytest-cov | Coverage: `uv run pytest --cov=src --cov-report=term-missing` |
| pytest-xdist | Parallel: `uv run pytest -n auto`, `--dist loadfile`, `--dist loadscope` |
| pytest-asyncio | Async tests: `asyncio_mode = "auto"` in config |
| pytest-mock | `mocker` fixture |
| pytest-randomly | Random test order - surfaces hidden dependencies |
| pytest-timeout | `@pytest.mark.timeout(n)` + global config |
| pytest-benchmark | `benchmark` fixture for performance tests |

```toml
# pytest-timeout global config
[tool.pytest.ini_options]
timeout = 300
timeout_method = "thread"
```

```python
# pytest-benchmark
def test_performance(benchmark):
    result = benchmark(function_to_test, arg1, arg2)
    assert result == expected
```

## Coverage configuration

```toml
[tool.coverage.run]
branch = true
source = ["src"]
omit = ["*/tests/*", "*/__pycache__/*"]

[tool.coverage.report]
fail_under = 80
show_missing = true
exclude_lines = [
    "pragma: no cover",
    "def __repr__",
    "raise NotImplementedError",
    "if TYPE_CHECKING:",
    "@abstractmethod",
]
```

## CI integration (GitLab)

```yaml
test:
  stage: test
  script:
    - uv run pytest --cov=src --cov-report=term-missing --cov-report=xml --junitxml=pytest-report.xml
  coverage: '/TOTAL.*\s+(\d+%)$/'
  artifacts:
    reports:
      junit: pytest-report.xml
```

## Agentic optimizations

| Context | Command |
|---|---|
| Quick check | `uv run pytest -x --tb=short -q` |
| Fail fast | `uv run pytest -x --maxfail=1 --tb=short` |
| Parallel fast | `uv run pytest -n auto -x --tb=short -q` |
| Specific test | `uv run pytest tests/test_foo.py::test_bar -v` |
| By marker | `uv run pytest -m "not slow" -x --tb=short` |
| Coverage check | `uv run pytest --cov=src --cov-fail-under=80 -q` |
| CI mode | `uv run pytest --junitxml=results.xml --cov-report=xml -q` |
| Last failed | `uv run pytest --lf --tb=short` |
| Debug | `uv run pytest -x --pdb -s` |

## References

- pytest docs: https://docs.pytest.org/
- pytest-asyncio: https://pytest-asyncio.readthedocs.io/
