# Built from the repository's root: the image serves the client too.
FROM node:26.13.0-trixie-slim AS client

WORKDIR /client
COPY client/package.json client/package-lock.json client/.npmrc ./
RUN npm ci
COPY client/ ./
RUN npm run build

FROM debian:trixie AS server

RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential ca-certificates curl git libffi-dev \
       libgmp-dev libncurses-dev libpq-dev pkg-config xz-utils zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

ARG GHC_VERSION=9.14.1
ARG CABAL_VERSION=3.18.2.0
ENV PATH=/root/.ghcup/bin:$PATH
RUN curl -fsSL https://downloads.haskell.org/~ghcup/x86_64-linux-ghcup -o /usr/local/bin/ghcup \
    && chmod +x /usr/local/bin/ghcup \
    && ghcup install ghc "$GHC_VERSION" --set \
    && ghcup install cabal "$CABAL_VERSION" --set \
    && ghcup gc --cache

WORKDIR /server
# The dependencies first, by far the longest step, which changes only with the freeze file.
COPY server/citadel.cabal server/cabal.project server/cabal.project.freeze ./
RUN cabal update && cabal build --only-dependencies lib:citadel
COPY server/app ./app
COPY server/src ./src
RUN cabal build exe:citadel && cp "$(cabal list-bin exe:citadel)" /citadel

FROM debian:trixie-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libgmp10 libpq5 libstdc++6 poppler-utils zlib1g \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ghcr.io/amacneil/dbmate:2.37.0 /usr/local/bin/dbmate /usr/local/bin/dbmate

WORKDIR /app
COPY server/db/migrations ./db/migrations
COPY --from=server /citadel ./citadel
COPY --from=client /client/build ./client

ARG VERSION=""
ENV PORT=8080 \
    WEB_DIR=/app/client \
    PDF_DIR=/data/pdfs \
    CITADEL_VERSION=$VERSION \
    DBMATE_MIGRATIONS_DIR=/app/db/migrations \
    DBMATE_NO_DUMP_SCHEMA=true

# Root in the container, as the rootless daemon maps it to its own unprivileged user, which also
# owns the PDFs on the host for the backup to read.
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 CMD ["./citadel", "healthcheck"]

# The migrations of this version, then the server; DATABASE_URL is the same for both.
CMD ["sh", "-c", "dbmate --wait up && exec ./citadel"]
