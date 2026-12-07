# Docker & Infrastructure Reference

## Directory structure

All Docker-related files live under `docker/`. The project root stays clean, contains only `.dockerignore`. In nested workspace setups the `docker/` folder may be deeper, but the principle is the same: keep all container config co-located.

```
project-root/
├── docker/
│   ├── Dockerfile
│   ├── docker-compose.yaml      ← compose lives here too
│   └── docker-compose.dev.yaml  ← dev overrides
├── .dockerignore
└── ...
```

### Calling compose from the project root
Because `docker compose` uses the file's directory as the build context by default, always pass an explicit context when calling from root:

```bash
# From project root — explicit context = "."
docker compose -f docker/docker-compose.yaml up
docker compose -f docker/docker-compose.yaml -f docker/docker-compose.dev.yaml up

# Or set COMPOSE_FILE in .env so plain `docker compose up` just works
COMPOSE_FILE=docker/docker-compose.yaml:docker/docker-compose.dev.yaml
```

## Multi-stage Dockerfile with `uv`

```dockerfile
# docker/Dockerfile

# ── Stage 1: dependency builder ────────────────────────────────────────────
FROM python:3.12-slim AS builder

WORKDIR /build

# Install uv
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv
ENV UV_SYSTEM_PYTHON=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_NO_CACHE=1

# Copy dependency files first (layer cache)
COPY pyproject.toml uv.lock ./

# Install only production deps into /build/.venv
RUN uv sync --no-dev --frozen --no-install-project

# ── Stage 2: runtime ────────────────────────────────────────────────────────
FROM python:3.12-slim AS runtime

WORKDIR /app

# Non-root user — never run as root in production
RUN groupadd --gid 1001 appgroup && \
    useradd --uid 1001 --gid appgroup --no-create-home appuser

# Copy installed venv from builder
COPY --from=builder /build/.venv /app/.venv
ENV PATH="/app/.venv/bin:$PATH"

# Copy source
COPY src/ ./src/

# Set ownership
RUN chown -R appuser:appgroup /app
USER appuser

EXPOSE 8000
CMD ["python", "-m", "uvicorn", "my_project.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

## `.dockerignore`

```
.git/
.venv/
__pycache__/
*.pyc
.pytest_cache/
.mypy_cache/
.ruff_cache/
tests/
docs/
*.md
.env
```

## `docker/docker-compose.yaml`

```yaml
services:
  api:
    build:
      context: ..           # project root, one level up from docker/
      dockerfile: docker/Dockerfile
      target: runtime
    image: my-project:latest
    ports:
      - "8000:8000"
    environment:
      - LOG_LEVEL=INFO
      - DATABASE_URL=${DATABASE_URL}
    env_file:
      - .env
	healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:8000/health"]
      interval: 5s
      timeout: 3s
      retries: 3
      start_period: 5s
    depends_on:
      db:
        condition: service_healthy
    restart: unless-stopped

  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_DB: mydb
      POSTGRES_USER: myuser
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U myuser -d mydb"]
      interval: 5s
      timeout: 5s
      retries: 5

  redis:
    image: redis:7-alpine
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]

volumes:
  postgres_data:
```

## `docker/docker-compose.dev.yaml` (dev overrides)

```yaml
services:
  api:
    build:
      target: builder      # use builder stage with dev deps
    volumes:
      - ./src:/app/src:ro  # live reload
    environment:
      - LOG_LEVEL=DEBUG
    command: >
      uvicorn my_project.main:app
      --host 0.0.0.0 --port 8000 --reload
```

Run dev: `docker compose -f docker/docker-compose.yaml -f docker/docker-compose.dev.yaml up`

## GitLab CI build

```yaml
build:
  stage: build
  services:
    - docker:dind
  variables:
    DOCKER_TLS_CERTDIR: ""
  script:
    - docker build
        --build-arg BUILDKIT_INLINE_CACHE=1
        --cache-from $CI_REGISTRY_IMAGE:cache
        -f docker/Dockerfile
        -t $CI_REGISTRY_IMAGE:$CI_COMMIT_SHA
        -t $CI_REGISTRY_IMAGE:latest
        .
    - docker push $CI_REGISTRY_IMAGE:$CI_COMMIT_SHA
    - docker push $CI_REGISTRY_IMAGE:latest
```

## Security checklist

- [ ] Non-root user (`USER appuser`) in Dockerfile
- [ ] No secrets in image layers — use env vars / secret manager
- [ ] Minimal base image (`-slim` or `distroless`)
- [ ] `.dockerignore` excludes `.env`, keys, test data
- [ ] `uv sync --no-dev --frozen` — no dev tools in runtime image
- [ ] Read-only filesystem where possible (`--read-only` in compose)
- [ ] Health checks defined for all services
