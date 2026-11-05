# Citadel

Keeps up with computational linguistics research: papers from arXiv, the ACL Anthology and selected
venues in one ranked list, scored against your own topics, with a library of papers to read and to
keep.

## Requirements

- GHC 9.14.1 and cabal (via [ghcup](https://www.haskell.org/ghcup/)), ormolu
- libpq (`postgresql-libs` on Arch)
- Docker, [Task](https://taskfile.dev)
- Node 26 (`web/.nvmrc`) for the client

## Development

```sh
task up          # dev containers + migrations + CSS + server on http://localhost:8080
task test        # unit tests
task test:e2e    # end-to-end tests: fresh citadel_test database, fakes of arXiv, Anthology and S2
task fmt
task css -- --watch   # rebuild the stylesheet while editing templates
task --list      # deps:up, deps:down, db:new, backfill, css
```

The client app in `web/` (Svelte 5, TypeScript strict, Tailwind v4) is replacing the server's
own pages; while it does, it is served under `/app`:

```sh
task web:install # once, and after dependency changes
task web:dev     # client with live reload on http://localhost:5173/app, API from `task up`
task web:build   # into web/build, served by the server under /app
task web:check   # types and formatting
task api         # after changing the JSON API: web/openapi.yaml and the client generated from it
```

The JSON API is defined once, by its Servant types in `Citadel.Web.Json`; `citadel openapi`
prints its OpenAPI description, from which Orval generates the client's typed calls and Zod
schemas, so every response is checked against what the server declared. Generated files are
committed; `task api:check` fails when they are out of date.

Styling is Tailwind v4: `task css` fetches the standalone CLI into `.bin/` on first use and builds
`static/app.css` from the classes used in `src/`.

Traces, logs and metrics: Grafana at http://localhost:3000.

## Papers

The server keeps its papers current with independent background workers. Each one finds its own
work in the database, so none waits for another and one that fails holds up nothing. Workers that
ask a source what changed run hourly, since the sources change at most daily; the others process
whatever is due and run continuously:

| Worker | Rhythm | Does |
|---|---|---|
| arXiv harvest | hourly | harvests cs.CL from arXiv's OAI-PMH interface (records changed in the last three days, so new versions and comments like "Accepted at ACL" update stored papers) |
| Anthology | hourly check, at most daily import | imports the ACL Anthology's full dump when its ETag changed |
| Venue harvest | hourly, each venue daily | harvests the venues included in Settings from Semantic Scholar's venue search, all years once and then from last year on |
| Embedding | continuously | embeds papers from title and abstract with SPECTER2 (`services/embedder`, at a pinned model revision), newest first, so new papers rank by topic as soon as they arrive |
| Semantic Scholar lookup | continuously | fetches citations, venue and author h-indexes (asking by DOI for papers it doesn't know by their arXiv or Anthology id), and merges an Anthology or venue paper into its arXiv version once both share a corpus id; papers it doesn't know yet are asked about again a day later |
| OpenAlex lookup | continuously | fetches citations, venue and author h-indexes by DOI (arXiv papers by their arXiv DOI), and merges papers OpenAlex files as one work; found papers are asked about again after a week, unknown ones after a day |
| Citation refresh | continuously, each paper daily | refreshes Semantic Scholar's citation counts and venues |

Semantic Scholar and OpenAlex each keep their own values; ranking uses the higher citation count,
per author position the higher h-index (both sources sometimes split one person into several
profiles), and as venue the Anthology's, then Semantic Scholar's, then OpenAlex's
(`Citadel.Domain.Paper.derive`).

The Status page shows when each worker last completed or failed, and how far embedding and
enrichment have got.

The backfill runs alongside the server and only imports from arXiv; the server's workers embed and
enrich the new papers, so it stays the only client of the Semantic Scholar key:

```sh
citadel backfill              # all of cs.CL (prod)
task backfill -- 2026-10-01   # locally: records changed since then, at most IMPORT_LIMIT
```

Re-running it is safe and also closes gaps after downtime longer than three days.

Locally, `task up` and `task backfill` set `IMPORT_LIMIT=1000`: each source imports at most that
many papers per run, the newest ones (the Anthology dump lists its newest volumes first, and venue
searches are sorted newest first). That keeps the local database at a few thousand papers. `task
db:reset` drops and recreates it, after which `task up` imports a small set again.

## Configuration

`task` reads variables from `.env` (not in git), which needs at least the Semantic Scholar and
OpenAlex keys.

| Variable                      | Default                                             |
|-------------------------------|-----------------------------------------------------|
| `S2_API_KEY`                  | required                                            |
| `OA_API_KEY`                  | required (free OpenAlex key; lists of 100 papers stay within its free daily credit) |
| `DATABASE_URL`                | `postgres://citadel:citadel@localhost:5432/citadel` |
| `PORT`                        | `8080`                                              |
| `DEV_USER`                    | unset (`task up` sets `dev`)                        |
| `IMPORT_LIMIT`                | unset, i.e. no limit (`task up` sets `1000`)        |
| `EMBEDDER_URL`                | `http://localhost:8000` (prod: `http://embedder:8000`) |
| `PDF_DIR`                     | `data/pdfs`                                         |
| `WEB_DIR`                     | `web/build`                                         |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | `http://localhost:4318` (prod: `http://alloy:4318`) |
| `OTEL_SERVICE_NAME`           | `citadel`                                           |

Telemetry follows the standard `OTEL_*` variables, e.g. `OTEL_TRACES_SAMPLER` or
`OTEL_SDK_DISABLED=true`.

Sign-in is left to Authentik forward auth in front of the app, which passes the user in
`X-authentik-uid` and `X-authentik-username`; requests without them get a 401. So the app
must only be reachable through the proxy, and `DEV_USER`, which stands in for the header
locally, must never be set there. Papers and venues are shared; topics, the library (to read,
starred) and score weights belong to each user. The first user to sign in takes over the data from
before there were users.
