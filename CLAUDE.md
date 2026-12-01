# Citadel

Tracks computational linguistics papers (arXiv cs.CL, the ACL Anthology, chosen venues), ranks
them with a transparent score, and keeps a per-user library and topics defined by seed papers.
Haskell server with PostgreSQL + pgvector; a Svelte client that is also the desktop and Android
apps (Tauri), which keep the library offline.

## Principles

- Lean: build only what the main path needs; no fallbacks, extra sources or heavier tech until a
  real need shows up.
- Comments only for a non-obvious why.
- Unit tests for real logic; one end-to-end test per feature on its main path
  (`server/test-e2e/`, through the JSON API, against fakes of the sources). No tests of trivial
  code or libraries.

## Layout

```
server/                 Haskell; dependencies only point downwards
  Citadel.Web.*           routes and handlers, the JSON API (Web.Json); no business logic
  Citadel.Pipeline.*      use cases orchestrating sources, domain and db
  Citadel.Sources.*       clients of arXiv, the Anthology, Semantic Scholar, OpenAlex, the embedder
  Citadel.Db.*            hasql-th statements, one module per table
  Citadel.Domain.*        pure types and rules; imports nothing from the project
server/db/migrations    dbmate
services/embedder       SPECTER2 (Python): title and abstract in, vector out
services/renderer       draws a reMarkable's annotations onto their PDF (Python, rmscene)
remarkable/             the sync on the reMarkable 2 (Rust): library PDFs on, annotations back
client/                 SvelteKit single-page app, TypeScript strict, Tailwind
client/src/lib/library  one interface: api.ts (web) and local/ (the apps' offline library)
client/src-tauri        the apps; gen/android is tracked and hand-edited, never regenerate it
```

## Conventions

- ormolu and Prettier; warning-free builds; explicit export lists; smart constructors for
  abstract types.
- Parse at the boundaries. Expected failures are `Maybe`/`Either`, infrastructure failures
  exceptions.
- Schema changes are new migrations; never edit an applied one.
- The API is defined by its Servant types alone. After changing it, `task api` regenerates the
  client's types and Zod checks, which are committed and never edited by hand. Every type the API
  sends gets an Arbitrary instance in `JsonSpec`.
- Business rules stay in Haskell. The one exception is `client/src/lib/library/local/model.ts`,
  which mirrors the library's rules offline; the server has the last word at the next sync.
- Svelte 5 runes; few client dependencies, each earning its place.
- Before finishing: `task check`, `task test`, then `task test:e2e` once at the end.

## Automated agent runs

When you run as the GitLab agent (in CI, not in a session with the user): you run in `ci/check`
(GHC, cabal, ormolu, Node, `task`), without Postgres, docker, Rust or the Android SDK.
- First `cabal update && cabal build all` in `server/` (compiles all dependencies, about 15 min) and
  `npm ci` in `client/`. Before that build, `task api` writes the dependencies' build output into
  `client/openapi.yaml`.
- Then `task check` (formatting, the client's types, the API description), and after an API change
  or an orval update `task api`.
- Tests: `cabal test citadel-test` in `server/` and `npm test` in `client/`, not `task test` (it
  includes the reMarkable sync, which needs Rust).
- Never `task test:e2e`, Playwright, or anything in `client/src-tauri` or `remarkable/`: the MR
  pipeline covers what can run in CI.

## Telemetry

In `Citadel.Telemetry`: handlers call `setHttpRoute` with their route pattern; pipeline steps and
source calls go through `traced`; logs through `logInfo`/`logError`; metrics through `count`,
`recordSeconds` and `gauge`, named `citadel.*`, with few label values. Dashboards in
`server/observability/grafana/dashboards/` use these names, so changing a metric means changing
its panels.
