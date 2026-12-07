# Testing Strategy Reference

## Test pyramid

```
          /  \
         /e2e \         ← few, slow, expensive (full system)
        /------\
       /integr. \       ← medium count (one real infra piece)
      /----------\
     /    unit    \     ← many, fast, zero I/O
    /--------------\
```

## Directory layout

```
tests/
├── unit/               # pure logic, no I/O
│   ├── domain/
│   └── use_cases/
├── integration/        # one real infra component
│   ├── test_repository.py
│   └── test_api.py
├── fixtures/
│   ├── factories.py    # factory_boy factories
│   └── conftest.py     # shared pytest fixtures
└── conftest.py         # root-level fixtures
```

## Pytest fixtures

```python
# tests/fixtures/conftest.py
import pytest
from httpx import AsyncClient, ASGITransport
from my_project.main import create_app

@pytest.fixture(scope="session")
def app():
    return create_app()

@pytest.fixture
async def client(app):
    async with AsyncClient(
        transport=ASGITransport(app=app), base_url="http://test"
    ) as ac:
        yield ac

@pytest.fixture
def mock_user_repo(mocker):
    return mocker.MagicMock()
```

## Factory pattern for test data

```python
# tests/fixtures/factories.py
import factory
from my_project.domain.entities import User

class UserFactory(factory.Factory):
    class Meta:
        model = User

    id = factory.Sequence(lambda n: f"user-{n}")
    name = factory.Faker("name")
    email = factory.Faker("email")
    age = factory.Faker("random_int", min=18, max=80)
```

## Unit test — no infrastructure

```python
# tests/unit/use_cases/test_create_user.py
import pytest
from unittest.mock import AsyncMock
from my_project.use_cases.user_use_cases import CreateUserUseCase
from tests.fixtures.factories import UserFactory

@pytest.mark.asyncio
async def test_create_user_saves_and_returns_user():
    user = UserFactory()
    mock_repo = AsyncMock()
    mock_repo.save.return_value = user

    use_case = CreateUserUseCase(repository=mock_repo)
    result = await use_case.execute(name=user.name, email=user.email)

    mock_repo.save.assert_called_once()
    assert result.email == user.email
```

## Integration test — real DB

```python
# tests/integration/test_repository.py
import pytest
from my_project.infrastructure.db import PostgresUserRepository
from tests.fixtures.factories import UserFactory

@pytest.mark.integration
@pytest.mark.asyncio
async def test_save_and_retrieve_user(db_session):
    repo = PostgresUserRepository(session=db_session)
    user = UserFactory()

    saved = await repo.save(user)
    retrieved = await repo.find_by_id(saved.id)

    assert retrieved is not None
    assert retrieved.email == user.email
```

## Parametrize for edge cases

```python
@pytest.mark.parametrize("age,expected_valid", [
    (0, False),
    (-1, False),
    (18, True),
    (150, False),
])
def test_age_validation(age: int, expected_valid: bool):
    if expected_valid:
        user = UserRequest(name="Test", age=age)
        assert user.age == age
    else:
        with pytest.raises(ValueError):
            UserRequest(name="Test", age=age)
```

## Coverage configuration

```toml
# pyproject.toml
[tool.coverage.run]
source = ["src"]
omit = ["*/migrations/*", "*/conftest.py"]

[tool.coverage.report]
fail_under = 80
show_missing = true
exclude_lines = ["if TYPE_CHECKING:", "raise NotImplementedError"]
```

## Plugin stack

```toml
[project.optional-dependencies]
test = [
    "pytest>=8.0",
    "pytest-asyncio>=0.23",
    "pytest-cov>=5.0",
    "pytest-mock>=3.14",
    "factory-boy>=3.3",
    "httpx>=0.27",         # async test client for FastAPI
]
```

## Key rules

- Never test implementation details — test behavior and contracts.
- Mock at the boundary (repositories, HTTP clients) not inside domain logic.
- Integration tests run against a real DB spun up by `docker-compose` in CI.
- Mark slow tests with `@pytest.mark.integration` and skip in fast CI runs.
- Every new bug gets a regression test before the fix is written.
