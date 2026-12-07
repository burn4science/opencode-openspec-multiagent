# Architecture & Design Patterns Reference

## Clean Architecture layers

```
src/my_project/
├── domain/          # entities, value objects, domain exceptions — zero deps
├── use_cases/       # application logic — depends only on domain + interfaces
├── services/        # orchestration, composition of use-cases
├── repositories/    # data access interfaces (abstract) + implementations
├── api/             # FastAPI routers, schemas — depends on use_cases
├── infrastructure/  # DB, cache, external APIs, BentoML — implements interfaces
└── main.py          # wiring: instantiate everything, inject dependencies
```

The golden rule: **dependency arrows point inward only**. `domain` imports
nothing from the project. `use_cases` imports from `domain` only. `api` and
`infrastructure` are the outermost ring.

## Dependency injection at entrypoint

```python
# src/my_project/main.py
from fastapi import FastAPI
from my_project.infrastructure.db import PostgresUserRepository
from my_project.use_cases.user_use_cases import CreateUserUseCase
from my_project.api.routers import users

def create_app() -> FastAPI:
    app = FastAPI(lifespan=lifespan)

    # Wiring — explicit, centralized, one place
    user_repo = PostgresUserRepository()
    create_user = CreateUserUseCase(repository=user_repo)
    app.state.create_user = create_user

    app.include_router(users.router)
    return app
```

## Repository pattern

```python
# domain/interfaces.py
from abc import ABC, abstractmethod
from my_project.domain.entities import User

class UserRepositoryInterface(ABC):
    @abstractmethod
    async def save(self, user: User) -> User: ...

    @abstractmethod
    async def find_by_id(self, user_id: str) -> User | None: ...

# infrastructure/db.py
class PostgresUserRepository(UserRepositoryInterface):
    async def save(self, user: User) -> User:
        # SQLAlchemy / asyncpg implementation here
        ...
```

## Design patterns cheatsheet

### Factory
Use when object creation logic is complex or type-dependent.
```python
class DataSourceFactory:
    _registry: dict[str, type] = {}

    @classmethod
    def register(cls, name: str, source_class: type) -> None:
        cls._registry[name] = source_class

    @classmethod
    def create(cls, name: str, **kwargs) -> "DataSource":
        if name not in cls._registry:
            raise ValueError(f"Unknown data source: {name}")
        return cls._registry[name](**kwargs)
```

### Observer / Event-driven
```python
from collections import defaultdict
from typing import Callable

class EventBus:
    def __init__(self) -> None:
        self._handlers: dict[str, list[Callable]] = defaultdict(list)

    def subscribe(self, event: str, handler: Callable) -> None:
        self._handlers[event].append(handler)

    async def publish(self, event: str, payload: dict) -> None:
        for handler in self._handlers[event]:
            await handler(payload)
```

### Strategy
Use to swap algorithms at runtime without conditionals.
```python
from typing import Protocol

class ScoringStrategy(Protocol):
    def score(self, candidates: list[dict]) -> list[float]: ...

class RankingService:
    def __init__(self, strategy: ScoringStrategy) -> None:
        self._strategy = strategy

    def rank(self, candidates: list[dict]) -> list[dict]:
        scores = self._strategy.score(candidates)
        return sorted(zip(candidates, scores), key=lambda x: x[1], reverse=True)
```

## Functional programming tools

```python
import itertools
import functools
from collections.abc import Iterator, Generator

# Memory-efficient pipelines with generators
def read_records(path: str) -> Generator[dict, None, None]:
    with open(path) as f:
        for line in f:
            yield parse_line(line)

def filter_valid(records: Iterator[dict]) -> Iterator[dict]:
    return (r for r in records if r.get("valid"))

# Compose pipeline without loading everything into memory
pipeline = filter_valid(read_records("data.jsonl"))

# functools.cache for pure expensive computations
@functools.cache
def compute_embedding(text: str) -> tuple[float, ...]: ...

# itertools for combinatorial / grouping operations
grouped = itertools.groupby(sorted_records, key=lambda r: r["category"])
```

## Event-driven architecture

For async messaging, prefer:
1. In-process: `EventBus` above (simple, testable)
2. Cross-service: Redis Streams or Kafka via `aiokafka`
3. Message schema: always Pydantic models, never raw dicts

```python
class OrderCreatedEvent(BaseModel):
    order_id: str
    user_id: str
    amount: float
    created_at: datetime
```

Define events as Pydantic models in `domain/events.py` — they are domain
concepts and must not reference infrastructure.
