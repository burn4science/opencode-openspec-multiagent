---
name: python-containers
description: Optimize Python-related Docker containers — slim images (not Alpine), virtualenv, multi-stage, pip/poetry/uv. Use when working with Python containers or optimizing image sizes. Don't use when working with Python-agnostic containers.
metadata:
  creator: Lauri Gates
  author: Lauri Gates - modified by Stefan Grandl  
  version: 1.0.0
  repository: https://github.com/laurigates/claude-plugins/blob/main/container-plugin/skills/python-containers
  created: "2026-01-15"
  modified: "2026-05-09"
  reviewed: "2026-01-15"
  user-invocable: "false"
allowed-tools: 
 - Bash
 - Read
 - Grep
 - Glob
 - Edit
 - Write
 - TodoWrite
 - WebSearch
 - WebFetch
---

# Python Container Optimization

Expert knowledge for building optimized Python container images using slim base images, virtual environments, modern package managers (uv, poetry), and multi-stage build patterns.

## When to Use This Skill

- Building Python-specific Dockerfiles
- Optimizing Python image sizes
- Handling pip/poetry/uv in containers. Always prefer `uv`!
- Dealing with musl/glibc issues

## Core Expertise

**Python Container Challenges**:
- Large base images with unnecessary packages (~1GB)
- **Critical**: Alpine causes issues with Python (musl vs glibc)
- Complex dependency management (pip, poetry, pipenv, uv)
- Compiled C extensions requiring build tools
- Virtual environment handling in containers

**Key Capabilities**:
- Slim-based images (NOT Alpine for Python)
- Multi-stage builds with modern tools (uv recommended)
- Virtual environment optimization
- Compiled extension handling
- Non-root user configuration

## Why NOT Alpine for Python

Use `slim` instead of Alpine for Python containers. Alpine uses musl libc which causes:
- Many wheels don't work (numpy, pandas, scipy)
- Forces compilation from source (slow builds)
- Larger final images due to build tools
- Runtime errors with native extensions

## Optimized Dockerfile Pattern (uv)

The recommended pattern achieves ~80-120MB images:

```dockerfile
# Build stage
FROM python:3.12-slim AS builder

# Install system dependencies
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*

# Install uv from official container
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /app

# Copy dependency files
COPY pyproject.toml uv.lock ./

# Install dependencies with uv (much faster than pip)
RUN uv sync --frozen --no-dev

COPY . .

# Runtime stage
FROM python:3.12-slim

# Install only runtime dependencies (if needed)
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    libpq5 \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user for security (with home directory, UID 1000 to match host)
RUN groupadd -r appuser && useradd -r -m -u 1000 -g appuser appuser

# Ensure /app is writable by appuser and create cache and logs dirs
RUN mkdir -p /app/.uv-cache && chown -R appuser:appuser /app

# Copy installed packages from Stage 1
COPY --from=builder --chown=appuser:appuser /app/.venv /app/.venv
COPY --from=builder --chown=appuser:appuser /usr/local/bin/uv /usr/local/bin/uv

# Copy application code
COPY --chown=appuser:appuser src/ /app/src
(... add further relevant things ...)
COPY --chown=appuser:appuser pyproject.toml /app/

ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
	UV_CACHE_DIR=/app/.uv-cache

USER appuser
WORKDIR /app
EXPOSE 8000

HEALTHCHECK --interval=30s CMD python -c "import requests; requests.get('http://localhost:8000/health')" || exit 1

CMD ["python", "-m", "app"]
```

## Agentic Optimizations

| Context | Command | Purpose |
|---------|---------|---------|
| **Quick build** | `DOCKER_BUILDKIT=1 docker build -t app .` | Fast build with cache |
| **Size check** | `docker images app --format "table {{.Repository}}\t{{.Size}}"` | Check image size |
| **Layer analysis** | `docker history app:latest --human \| head -20` | Find large layers |
| **Test imports** | `docker run --rm app python -c "import app"` | Verify imports work |
| **Dependency list** | `docker run --rm app pip list --format=freeze` | See installed packages |
| **Security scan** | `docker run --rm app pip-audit` | Check for vulnerabilities |

## Best Practices

- Use `slim` NOT `alpine` for Python
- Use uv for fastest builds (10-100x faster than pip)
- Use multi-stage builds
- Set `PYTHONUNBUFFERED=1` and `PYTHONDONTWRITEBYTECODE=1`
- Run as non-root user
- Use virtual environments and pin dependencies with lock files

For detailed examples, advanced patterns, and best practices, see [REFERENCE.md](REFERENCE.md).
