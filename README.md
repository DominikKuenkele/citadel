# Citadel

Keeps up with computational linguistics research: papers from arXiv, the ACL Anthology and selected
venues in one ranked list, scored against your own topics, with a library of papers to read and to
keep: reading list, starred papers, nested groups, PDFs and BibTeX in and out.

## Requirements

- GHC 9.14.1 and cabal (via [ghcup](https://www.haskell.org/ghcup/)), ormolu
- libpq (`postgresql-libs` on Arch), and poppler's `pdftotext` (`poppler` on Arch) for the text of PDFs
- Docker, [Task](https://taskfile.dev)
- Node 26 (`client/.nvmrc`) for the client
- Rust and `webkit2gtk-4.1` for the desktop app
- Android Studio (SDK, NDK, its JBR) and the Rust target `aarch64-linux-android` for the Android app,
  with `ANDROID_HOME`, `NDK_HOME` and `JAVA_HOME` set

## Development

```sh
task up          # dev containers + migrations + client + server on http://localhost:8080
task test        # unit tests of the server and the client
task test:e2e    # end-to-end: server against fakes of its sources, client in a browser
task check       # formatting, the client's types, API description up to date
task fmt
task --list      # the rest: up:deps, up:auth, down, db:new, db:reset, backfill
```

The UI is the client app in `client/` (SvelteKit single-page app, Svelte 5, TypeScript strict,
Tailwind v4), which the server serves from `WEB_DIR` for every path outside `/api`.

```sh
task install     # once, and after dependency changes
task up:web      # client with live reload on http://localhost:5173, API from `task up`
task api         # after changing the JSON API: client/openapi.yaml and the client generated from it
task icons       # all icons, the launch screen and logos from client/brand (needs ImageMagick)
```

The desktop app (`client/src-tauri`, Tauri 2) is the same client, bundled:

```sh
task app:desktop     # the development app with live reload
task app:android     # the development app on the phone connected through adb
task release:desktop # AppImage and deb in client/src-tauri/target/release/bundle
task release:android # the Android app's APK
task install:desktop # the desktop app for the production server, installed for you
```

`task app:desktop` and `task app:android` give the development app, Citadel Dev, which installs beside
the released one with its own id, sign-in and `citadel-dev://` link. An app is built for one
server, named by `VITE_SERVER_URL` (`task app:desktop` uses your local one, and
`task release:desktop` needs it set, e.g. in `.env`). On first start it opens your browser, where you
sign in as usual and confirm. The server then gives the device a token of its own: the browser returns a
one-time code to the app, which trades it for the token with a secret only the app holds. Settings
lists the signed-in devices under Apps, where you can revoke them.

Assistants such as Claude Code can use Citadel through its MCP server at `/api/mcp`: search and
rank papers, find similar ones, read the PDFs in the library, get BibTeX, and change the library,
topics, weights, tiers and venues as the user (`Citadel.Web.Mcp`). Settings → Apps creates a token for it and shows the
`claude mcp add` command. Tokens are only created in the browser, so a token can't make others.

The JSON API is defined once, by its Servant types in `Citadel.Web.Json`; `citadel openapi`
prints its OpenAPI description, from which Orval generates the client's typed calls and Zod
schemas, so every response is checked against what the server declared. Generated files are
committed; `task check` fails when they are out of date.

Traces, logs and metrics: Grafana at http://localhost:3000, with the dashboards from
`server/observability/grafana/dashboards/` in its Citadel folder: the server, the workers, and sync
and the apps. `/api/health` answers without signing in, for whatever checks that the server is up.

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
| Citation refresh | continuously, each paper every 20 to 28 hours | refreshes Semantic Scholar's citation counts and venues |
| Text extraction | continuously | takes the text of PDFs added to libraries (`pdftotext`), so the library can be searched by it and assistants can read the papers |

Semantic Scholar and OpenAlex each keep their own values; ranking uses the higher citation count,
per author position the higher h-index (both sources sometimes split one person into several
profiles), and as venue the Anthology's, then Semantic Scholar's, then OpenAlex's
(`Citadel.Domain.Paper.derive`).

The Status page shows when each worker last completed or failed, and how far embedding and
enrichment have got.

Lists rank from memory: the server holds every paper's ranking values, title and authors, and
every vector (about 1 GB for a quarter of a million papers), loads them when it starts and reads
only what changed since as lists use them. The database finds the papers with a search's words;
memory scores how well each matches, searches by meaning and finds similar papers.

The backfill runs alongside the server and only imports from arXiv; the server's workers embed and
enrich the new papers, so it stays the only client of the Semantic Scholar key:

```sh
citadel backfill              # all of cs.CL (prod)
task backfill -- 2026-10-01   # locally: records changed since then, at most IMPORT_LIMIT
```

Re-running it is safe and also closes gaps after downtime longer than three days.
After a change to the rules deriving the ranking values (like how venues are named),
`citadel rederive` applies them to every paper.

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
| `CITATION_REFRESH`            | on; `off` skips the daily citation refresh (`task up` sets `off`) |
| `EMBEDDER_URL`                | `http://localhost:8000` (prod: `http://embedder:8000`) |
| `PDF_DIR`                     | `data/pdfs`                                         |
| `WEB_DIR`                     | `../client/build`                                   |
| `CITADEL_VERSION`             | the package's version, sent as `service.version`    |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | `http://localhost:4318` (prod: `http://alloy:4318`) |
| `OTEL_SERVICE_NAME`           | `citadel`                                           |

Telemetry follows the standard `OTEL_*` variables, e.g. `OTEL_TRACES_SAMPLER` or
`OTEL_SDK_DISABLED=true`.

`task up:auth` runs the same locally: Authentik on http://localhost:9001 (`akadmin`/`akadmin`),
set up by `dev/authentik/blueprints/citadel.yaml`, and Traefik on http://localhost:8081 in front of
`task up`, with the routes production needs in `dev/proxy/routes.yaml`.

Sign-in is left to Authentik forward auth in front of the app, which passes the user in
`X-authentik-uid` and `X-authentik-username`; API calls without them get a 401
(the client's own files are served to anyone). So the app must only be reachable through the
proxy, except for `/api` requests with an `Authorization` header, which the desktop and Android
apps send and which go by their token alone, and `DEV_USER`, which stands in for the header locally, must never be set there. The proxy must drop `X-Forwarded-*` headers that clients send, as Authentik goes by them
(`trustForwardHeader`). Papers and
venues are shared; topics, the library and score weights belong to each user. The first user to sign in takes over the data from
before there were users.

## Deployment

Every merge to `main` is checked, built and released (`.gitlab-ci.yml`): the images `server` (with
the client; it applies the migrations when it starts) and `embedder` as `:<version>` and `:latest`,
the Android app for `https://citadel.dominik-kuenkele.de`, and a release `deploy-<version>` with
what changed and the APK. Merge requests are checked only. The desktop app is installed from a
clone: `task install:desktop`.

The version is `<date>-<pipeline>`, the app's `<year>.<month>.<pipeline>`, so every build installs
over the last.

CI variables:

| Variable                       | Environment       | What                                         |
|--------------------------------|-------------------|----------------------------------------------|
| `ANDROID_KEYSTORE`             | `android-release` | the release keystore, base64 (File)          |
| `ANDROID_KEY_PROPERTIES`       | `android-release` | `storeFile=release.jks`, `storePassword`, `keyAlias`, `keyPassword` (File) |
| `GRAFANA_URL`, `GRAFANA_TOKEN` | `grafana`         | where the dashboards are published           |
| `FDROID_SSH_KEY`               | (all, protected)  | publishes the APK to our F-Droid repo (File); without it no `publish_fdroid` job |

Keep the keystore for good: Android only installs updates signed with the installed app's key.

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))
- MIT license ([LICENSE-MIT](LICENSE-MIT))

at your option.
