# Everything the checks need: GHC and ormolu for the server, Node and a browser for the client,
# dbmate for the end-to-end tests' database.
FROM node:26.13.0-trixie-slim@sha256:5adad64f9a1fca2d51972caa65983634c8a774eb300d72b20f7f2a0f60368072 AS node

FROM debian:trixie-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2

RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential ca-certificates curl git libffi-dev \
       libgmp-dev libncurses-dev libpq-dev pkg-config poppler-utils unzip xz-utils zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

ARG GHC_VERSION=9.14.1
ARG CABAL_VERSION=3.18.2.0
ARG ORMOLU_VERSION=0.9.0.0
ENV PATH=/root/.ghcup/bin:$PATH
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

COPY --from=ghcr.io/amacneil/dbmate:2.38.1@sha256:b0c8a87bfef4f2819fdb0a68ca357a44d12fb90d23eca695fcfc3b7e159cb1c5 /usr/local/bin/dbmate /usr/local/bin/dbmate

# The browser of the client's Playwright version, with the system libraries it needs.
ARG PLAYWRIGHT_VERSION=1.65.0
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright
RUN npx --yes "playwright@$PLAYWRIGHT_VERSION" install --with-deps chromium \
    && rm -rf /var/lib/apt/lists/* /root/.npm
