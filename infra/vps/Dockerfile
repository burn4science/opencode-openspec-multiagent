# Thin capability layer over the official OpenCode image (design D2).
#
# Why not just `FROM ghcr.io/anomalyco/opencode:<tag>`? The official image is
# Alpine without a C toolchain, and the harness needs two things Alpine cannot
# give it:
#
#   * a Node runtime older than 26 for the `codegraph` MCP server (Alpine 3.25
#     ships nodejs 26 only, which that server refuses; its own bundled runtime
#     is glibc and cannot load under musl compat shims either)
#   * a linker environment where that glibc bundle works
#
# Design D4 says make the container capable instead of forking the config, so
# this image takes the upstream `opencode` binary and its musl runtime from the
# official image and layers both on a Debian base:
#
#   /usr/local/bin/opencode       upstream binary (interpreter /lib/ld-musl-x86_64.so.1)
#   /lib/ld-musl-x86_64.so.1      upstream musl loader, at its hard-coded path
#   /lib/*.so*                    upstream musl system libs (libstdc++, libgcc, ...)
#
# The upstream binary is a self-contained Bun build, so nothing else of the
# Alpine userland is needed.
#
# Added for the harness:
#
#   git, openssh-client, ca-certificates   workspace clones, commit and push (D5)
#   curl                                   container health check, runbook smoke test
#   ripgrep, jq, less                      search and JSON tooling agents expect
#   uv, uvx                                the local `agents-md` MCP server
#   nodejs 24, codegraph                   the local `codegraph` MCP server
#
# Build from infra/vps with:
#
#   docker build -t opencode-server:<tag> --build-arg OPENCODE_TAG=<tag> .
ARG OPENCODE_TAG=2.7.0
FROM ghcr.io/anomalyco/opencode:${OPENCODE_TAG} AS upstream

FROM node:24-bookworm-slim

ARG OPENCODE_TAG

# Upstream OpenCode binary plus its musl runtime. The loader path is compiled
# into the binary, so it must land exactly at /lib/ld-musl-x86_64.so.1.
COPY --from=upstream /lib/ld-musl-x86_64.so.1 /lib/ld-musl-x86_64.so.1
COPY --from=upstream /usr/lib/ /lib/
COPY --from=upstream /usr/local/bin/opencode /usr/local/bin/opencode

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      git \
      jq \
      less \
      openssh-client \
      ripgrep \
      tini \
    && rm -rf /var/lib/apt/lists/*

# uv: the `agents-md` MCP server runs as `uvx --with mcp<2 agents-md-generator`.
COPY --from=ghcr.io/astral-sh/uv:0.13.17 /uv /uvx /usr/local/bin/

# codegraph: pinned like the image, bundled runtime, nothing to compile.
RUN npm install -g --no-fund --no-audit @colbymchenry/codegraph@1.6.7 \
    && npm cache clean --force

# Git authenticates to GitHub through the PAT in the environment. The helper
# answers `get` from GITHUB_PAT and never writes it to disk (design D5).
COPY git-credential-github /usr/local/lib/opencode/git-credential-github
# Workspace clones are owned by the host deploy user while the container runs
# as root; without safe.directory git refuses them ("dubious ownership").
RUN chmod 0755 /usr/local/lib/opencode/git-credential-github \
    && git config --system credential."https://github.com".helper \
       '!/usr/local/lib/opencode/git-credential-github' \
    && git config --system --add safe.directory '*'

# Runtime assertions: a broken image fails the build, not the deployment.
RUN git --version \
    && curl --version | head -n 1 \
    && uv --version \
    && codegraph --version \
    && opencode --version

# Match the upstream image's contract: entrypoint `opencode`, root user, and
# the canonical OpenCode paths under /root.
WORKDIR /root
ENTRYPOINT ["tini", "--", "opencode"]
