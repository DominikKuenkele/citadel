FROM node:26.14.0-trixie-slim@sha256:0266f6c9d930c7e62881a56f737231ea23fc02b0e96703da0784a09032f71389 AS node

FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential ca-certificates curl git libffi-dev \
       libgmp-dev libncurses-dev libpq-dev pkg-config poppler-utils unzip xz-utils zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

ARG GHC_VERSION=9.14.1
ARG CABAL_VERSION=3.18.2.0
ARG ORMOLU_VERSION=0.9.0.0
# Not under /root: the GitLab agent runs its tools as another user
ENV GHCUP_INSTALL_BASE_PREFIX=/opt PATH=/opt/.ghcup/bin:$PATH
RUN curl -fsSL https://downloads.haskell.org/~ghcup/x86_64-linux-ghcup -o /usr/local/bin/ghcup \
    && chmod +x /usr/local/bin/ghcup \
    && ghcup install ghc "$GHC_VERSION" --set \
    && ghcup install cabal "$CABAL_VERSION" --set \
    && ghcup gc --cache \
    && curl -fsSL -o /tmp/ormolu.zip "https://github.com/tweag/ormolu/releases/download/$ORMOLU_VERSION/ormolu-x86_64-linux.zip" \
    && unzip -q /tmp/ormolu.zip -d /usr/local/bin \
    && rm /tmp/ormolu.zip

COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx

COPY --from=ghcr.io/amacneil/dbmate:2.38.2@sha256:fb4fe7cabfe98cf864d63ce083867f3c303a8c1a022fcd69081439425706e909 /usr/local/bin/dbmate /usr/local/bin/dbmate

ARG PLAYWRIGHT_VERSION=1.65.1
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright
RUN npx --yes "playwright@$PLAYWRIGHT_VERSION" install --with-deps chromium \
    && rm -rf /var/lib/apt/lists/* /root/.npm

ARG TASK_VERSION=3.54.0
RUN curl -fsSL -o /tmp/task.deb "https://github.com/go-task/task/releases/download/v$TASK_VERSION/task_${TASK_VERSION}_linux_amd64.deb" \
    && dpkg -i /tmp/task.deb \
    && rm /tmp/task.deb
