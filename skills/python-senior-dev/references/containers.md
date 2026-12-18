# Container Image Optimization Reference

Read this only when a container image must be created beyond the standard pattern, an image is unexpectedly large, or native extensions fail at runtime. For the default Dockerfile, compose and .dockerignore patterns, read `references/docker_infra.md` first.

## Golden rule: slim, never Alpine

Alpine uses musl libc instead of glibc. For Python this means:
- Many wheels (numpy, pandas, scipy) do not work or crash at runtime.
- Packages fall back to source builds: slow builds, larger images.
- Subtle runtime errors with native extensions.

Always start from `python:3.12-slim`.

## C extensions (numpy, pandas, psycopg2, ...)

Compiled packages need build tools in the **builder stage** and only runtime shared libraries in the **final stage**.

```dockerfile
# Builder stage: compilers and headers
RUN apt-get update && \
    apt-get install -y --no-install-recommends gcc g++ python3-dev \
    && rm -rf /var/lib/apt/lists/*
```

Common runtime libraries for the final stage:

| Package | Runtime library |
|---|---|
| numpy / pandas / scipy | `libgomp1` |

```dockerfile
# Final stage: runtime libs only, never compilers
RUN apt-get update && \
    apt-get install -y --no-install-recommends libgomp1 \
    && rm -rf /var/lib/apt/lists/*
```

An ImportError in the running container almost always means a missing runtime library in the final stage.

## Debug and verification commands

| Purpose | Command |
|---|---|
| Image size | `docker images <app> --format "table {{.Repository}}\t{{.Size}}"` |
| Find large layers | `docker history <app> --human \| head -20` |
| Verify imports work | `docker run --rm <app> python -c "import app"` |
| List installed packages | `docker run --rm <app> uv pip list` |
| Security audit | `docker run --rm <app> pip-audit` |

## Distroless

`gcr.io/distroless/python3-debian12` is possible but painful with virtualenvs (PYTHONPATH juggling, no shell for debugging). Prefer `-slim` unless the hardening requirement is explicit.

## Framework notes

All web frameworks follow the same builder/runtime pattern:
- Django: run `collectstatic` in the builder stage, serve with gunicorn.
- FastAPI / Flask: serve with uvicorn / gunicorn, set `PYTHONUNBUFFERED=1`.
- Pin dependencies with `uv.lock` and install via `uv sync --frozen --no-dev`.
