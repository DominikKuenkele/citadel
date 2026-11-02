# Citadel

Keeps up with computational linguistics research: papers from arXiv, the ACL Anthology and selected
venues in one ranked list, scored against your own topics, with a library of papers to read and to
keep.

## Requirements

- GHC 9.14.1 and cabal (via [ghcup](https://www.haskell.org/ghcup/)), ormolu
- libpq (`postgresql-libs` on Arch)
- Docker, [Task](https://taskfile.dev)

## Development

```sh
task up          # dev containers + migrations + CSS + server on http://localhost:8080
task test        # unit tests
task test:e2e    # end-to-end tests: fresh citadel_test database, fakes of arXiv, Anthology and S2
task fmt
task css -- --watch   # rebuild the stylesheet while editing templates
task --list      # deps:up, deps:down, db:new, backfill, css
```

Styling is Tailwind v4: `task css` fetches the standalone CLI into `.bin/` on first use and builds
`static/app.css` from the classes used in `src/`.

Traces, logs and metrics: Grafana at http://localhost:3000.

## Papers

Every hour the server:

1. harvests the cs.CL set from arXiv's OAI-PMH interface (records changed in the last three days,
   so new versions and comments like "Accepted at ACL" update stored papers),
2. checks the ACL Anthology's full dump once a day and imports it when its ETag changed,
3. harvests the venues included in Settings from Semantic Scholar's venue search, all years once
   and then from last year on,
4. enriches new papers via Semantic Scholar (embedding, TL;DR, citations, author h-indexes) and
   merges an Anthology or venue paper into its arXiv version once both share a corpus id; papers
   Semantic Scholar doesn't know yet are asked about again a day later,
5. refreshes citation counts and venues of all papers once a day.

The steps run independently, so one that fails doesn't hold up the others. The Status page shows
when each step last completed or failed, and how far enrichment has got.

The backfill runs alongside the server and only imports from arXiv; the server enriches the new
papers in its next hourly run, so it stays the only client of the Semantic Scholar key:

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

`task` reads variables from `.env` (not in git), which needs at least the Semantic Scholar key.

| Variable                      | Default                                             |
|-------------------------------|-----------------------------------------------------|
| `S2_API_KEY`                  | required                                            |
| `DATABASE_URL`                | `postgres://citadel:citadel@localhost:5432/citadel` |
| `PORT`                        | `8080`                                              |
| `DEV_USER`                    | unset (`task up` sets `dev`)                        |
| `IMPORT_LIMIT`                | unset, i.e. no limit (`task up` sets `1000`)        |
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
