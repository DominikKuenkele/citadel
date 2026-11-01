# Citadel

A daily digest of new computational linguistics papers, ranked against your own interest topics.

## Requirements

- GHC 9.14.1 and cabal (via [ghcup](https://www.haskell.org/ghcup/)), ormolu
- libpq (`postgresql-libs` on Arch)
- Docker, [Task](https://taskfile.dev)

## Development

```sh
task up          # dev containers + migrations + server on http://localhost:8080
cabal test
task fmt
task --list      # deps:up, deps:down, db:new
```

Traces, logs and metrics: Grafana at http://localhost:3000.

## Configuration

`task` reads variables from `.env` (not in git), which needs at least the Semantic Scholar key.

| Variable                      | Default                                             |
|-------------------------------|-----------------------------------------------------|
| `S2_API_KEY`                  | required                                            |
| `DATABASE_URL`                | `postgres://citadel:citadel@localhost:5432/citadel` |
| `PORT`                        | `8080`                                              |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | `http://localhost:4318` (prod: `http://alloy:4318`) |
| `OTEL_SERVICE_NAME`           | `citadel`                                           |

Telemetry follows the standard `OTEL_*` variables, e.g. `OTEL_TRACES_SAMPLER` or
`OTEL_SDK_DISABLED=true`.
