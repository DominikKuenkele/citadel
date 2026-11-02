# Citadel

A daily digest of new computational linguistics papers, ranked against your own interest topics.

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

The server harvests the cs.CL set from arXiv's OAI-PMH interface every hour (records changed in the
last three days), enriches new papers via Semantic Scholar, and refreshes citation counts and
venues of all papers once a day. The backfill runs alongside the server and only imports from
arXiv; the server enriches the new papers in its next hourly run, so it stays the only client of
the Semantic Scholar key:

```sh
task backfill                 # all of cs.CL (prod)
task backfill -- 2026-10-01   # only records changed since then (local test set)
```

Re-running it is safe and also closes gaps after downtime longer than three days.

## Configuration

`task` reads variables from `.env` (not in git), which needs at least the Semantic Scholar key.

| Variable                      | Default                                             |
|-------------------------------|-----------------------------------------------------|
| `S2_API_KEY`                  | required                                            |
| `DATABASE_URL`                | `postgres://citadel:citadel@localhost:5432/citadel` |
| `PORT`                        | `8080`                                              |
| `DEV_USER`                    | unset (`task up` sets `dev`)                        |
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
