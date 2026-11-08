# Citadel

Keeps up with computational linguistics research: papers from arXiv cs.CL, the whole ACL
Anthology and selected venues, enriched via Semantic Scholar, in one ranked, filterable list with
a transparent score, plus a per-user library and topics defined by seed papers. Haskell,
PostgreSQL + pgvector; the UI is a Svelte client (`client/`) that is to work offline and become
desktop and Android apps (Tauri). Commands: `README.md`.

## Principles

- Lean: build only what the main path needs. No fallbacks, extra sources or heavier tech until a
  real need shows up.
- Comments only where necessary, explaining a non-obvious why.
- Unit tests for real logic (parsing, ranking, rules); one end-to-end test per feature on its
  main path (`server/test-e2e/`, through the JSON API, against fakes of the upstream sources). Don't
  test trivial code or libraries.

## Architecture

```
server/             the Haskell server, in these layers:
  Citadel.Web.*       routes, handlers, the JSON API (Web.Json) — no business logic
  Citadel.Pipeline.*  use cases orchestrating sources, domain and db
  Citadel.Sources.*   external API clients (arXiv, ACL Anthology, Semantic Scholar, OpenAlex)
  Citadel.Db.*        hasql-th statements, one module per table/aggregate
  Citadel.Domain.*    pure types and rules, no IO
  Citadel.App         Env (db pool, source clients) and App = ReaderT Env IO
services/embedder   SPECTER2 sidecar (Python): title and abstract in, vector out
client/             the client: SvelteKit single-page app, TypeScript strict, Tailwind
client/src/lib/library  one interface, two implementations: api.ts (web) and local/ (the apps'
                    offline library: last pull + queue of changes, as files on the device)
client/src-tauri    the desktop and Android apps: Tauri 2 around that same client
dev/                the local sign-in setup: Authentik blueprint and proxy routes
```

Dependencies only point downwards; `Domain` imports nothing from the project.

## Conventions

- Format with ormolu. Builds must be warning-free.
- Explicit export lists; abstract types hide their constructor behind a smart constructor.
- Parse at the boundaries into domain types. Expected failures are `Maybe`/`Either`,
  infrastructure failures are exceptions.
- `client/src-tauri/gen/android` is tracked despite its name and has hand edits (`MainActivity`,
  the manifest); don't regenerate it.
- Schema changes are new dbmate migrations; never edit an applied one.
- The JSON API is defined only by its Servant types; the client's types and Zod checks are
  generated from it (`task api`), never written by hand. Every type the API sends is checked
  against its schema in the unit tests.
- Client: Svelte 5 runes, TypeScript strict, Prettier; few dependencies, each one earning its
  place. Business rules stay in Haskell, the client only shows and edits. The one exception is
  `client/src/lib/library/local/model.ts`, which mirrors the library's rules to work offline; the server has
  the last word at the next sync. Vitest covers it.

## Telemetry

OpenTelemetry over OTLP (prod: the server repo's Alloy stack). HTTP request spans come from the WAI
middleware and SQL spans from the hasql adapter. In `Citadel.Telemetry`:

- every handler calls `setHttpRoute` with its route pattern, which also labels the request metric,
- every pipeline/domain operation and external API call is wrapped in `traced`,
- log through `logInfo`/`logError` so records carry the trace context,
- metrics through `count`, `recordSeconds` and `gauge`, named `citadel.*`, with few label values.

Dashboards are JSON in `server/observability/grafana/dashboards/`, provisioned into the local
Grafana; a change to a metric changes the panels that use it.
