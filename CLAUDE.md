# Citadel — Project Coding Rules

This file is read by AI assistants (Claude, Cursor, Copilot) as project-level guidance.
Follow every rule here unless the user explicitly overrides it in the request.

---

## Backend (Go)

### Architecture — strict layer ordering

```
interface (RPC handler)
  └── converts proto ↔ domain entities, calls domain handler, nothing else
      └── domain/handler
            └── contains all domain logic
                └── may call domain/services for shared or complex logic
                    └── calls infrastructure (db repos, external services) only
```

- **interface handlers** must not contain business logic.
  They translate proto messages to/from entities and delegate 1-1 to domain handlers.
- **domain handlers** own the use-case logic.
  They may call multiple repos or services, but never touch proto types.
- **infrastructure** has no knowledge of domain logic; it only receives and returns entities.

### Functional style

Prefer `iter.Seq` over slices wherever possible.
Use the `lib/functional` package (`Map`, `Filter`, `Reduce`, `MapErr`, `Zip`, `Map2`, `Collect`, `Values`).
Only materialise to a slice (`f.Collect`) at the point where it is unavoidable (e.g. a variadic arg, proto repeated field).

```go
// good
return f.Map(papers, toProtoPaper), nil

// avoid
result := make([]*frontendv1.Paper, 0, len(papers))
for _, p := range papers {
    result = append(result, toProtoPaper(p))
}
return result, nil
```

### Optional values

Use `lib/optional.Optional[T]` for every field that may be absent.
Never use pointers for optional scalars; never use zero-value sentinels.

```go
// good
ArxivID optional.Optional[string]

// avoid
ArxivID *string
ArxivID string // with "" meaning absent
```

Constructors: `optional.Some(v)`, `optional.Empty[T]()`, `optional.FromPointer(p)`, `optional.FromNullable(valid, v)`.
Access: `.OrElse(default)`, `.Get() (T, bool)`.

### Errors

- Always wrap with context using `fmt.Errorf("what failed: %w", err)`.
- Return errors up through the domain layer; the interface layer passes them straight to Connect (`return nil, err`).
- Never swallow errors silently.

### Logging

Use `*slog.Logger` injected via constructor.
Always call `h.logger.ErrorContext(ctx, "msg", "error", err)` (not `log.Println`).
Tag the component at construction time: `logger.With("component", "paper_domain")`.
The logger automatically appends `trace_id` and `span_id` from the context via `contextHandler`.

### Tracing

Each domain handler method should start a span and record errors:

```go
func (h *impl) MyMethod(ctx context.Context, ...) (result T, err error) {
    ctx, span := otel.Tracer("citadel/<package>/<domain>").Start(ctx, "MyMethod")
    defer func() {
        if err != nil {
            span.RecordError(err)
            span.SetStatus(codes.Error, err.Error())
            h.logger.ErrorContext(ctx, "my method failed", "error", err)
        }
        span.End()
    }()
    // ...
}
```

Use named return values only when needed for the deferred error capture pattern above.

### Constructors

Every `impl` struct is created through a `New…` constructor that validates required dependencies:

```go
func NewHandler(logger *slog.Logger, repo repo.Repository) (Handler, error) {
    if logger == nil {
        return nil, errors.New("logger cannot be nil")
    }
    return &impl{logger: logger.With("component", "..."), repo: repo}, nil
}
```

### Interface / mapper layer

Mappers (`mapper.go` beside the handler) own all `fromProto…` / `toProto…` functions.
Handlers import mappers; mappers never import handlers.

---

## Database (Go + PostgreSQL)

- Queries live in the repository implementation, never in domain handlers.
- Use named result columns for computed or joined fields.
- Prefer single queries with subqueries / aggregates over multiple round-trips.
- Scan nullable columns into `sql.NullXxx` then convert to `optional.Optional`.
- Scanner functions (`scanXxx`) document the exact SELECT column order in a comment.

---

## Frontend (React + TypeScript)

### Component structure

```
routes/
  MyRoute/
    MyRoute.tsx           ← top-level page, delegates to sub-components
    index.ts              ← re-exports MyRoute
    hooks/
      useMyRouteData.ts   ← page-level data / state
      index.ts
    components/
      SubComponent/
        SubComponent.tsx
        index.ts
        hooks/            ← hook used only by SubComponent
        utils/            ← utils used only by SubComponent
        components/       ← children of SubComponent
```

- Sub-components with their own state or logic go in `components/` **inside** the component that owns them.
- Shared components used in ≥ 2 routes live in `src/components/`.
- Hooks and utils are **co-located** with the component that uses them, not hoisted unless shared.
- **Module boundaries**: avoid `../../` imports. Only import same level, one level down, or use `@/` to workspace root. Within routes, use `@/routes/RootName/` to access first-level route resources.

### Barrel imports

Every folder exposes an `index.ts` that re-exports its public surface:

```ts
// components/VenuesTable/index.ts
export { VenuesTable } from './VenuesTable'
```

Import from the folder, never from the file directly:

```ts
// good
import { VenuesTable } from './components'

// avoid
import { VenuesTable } from './components/VenuesTable/VenuesTable'
```

### API / data fetching

- All API calls go through a hook (`useXxx`) that wraps `@tanstack/react-query`.
- Use `createClient(FrontendService, transport)` from `@connectrpc/connect` to talk to the backend.
- Always pass `tracedFetch` as the `fetch` option on the transport so requests carry a `traceparent` header.
- Query keys follow the `[scope, resource, ...params]` tuple convention.

### Proto-generated types

The frontend is intentionally dumb — all logic lives in the backend. Keep proto types as the primary types throughout the FE.

- Import types from `@/gen/citadel/frontend/v1/service_pb`.
- **Never define local types that mirror proto fields.** Use the generated message types and enums directly in components, hooks, and query keys.
- Enum comparisons use the generated enum constants (`Tier.TIER_1`, not `3`).
- Never wrap proto enums in local string unions and then map back. Pass enum values directly.
- Only adapt at two boundaries:
  1. **URL / form strings → proto enum** (route layer, keep it in one place close to the param)
  2. **Proto value → display string** (pure formatting utils, e.g. `tierLabel(tier: Tier): string`)

---

## Proto

- All frontend-facing RPCs live in `FrontendService` (`proto/citadel/frontend/v1/service.proto`).
- Crawl/admin RPCs live in `CrawlService`.
- After editing `.proto` files, regenerate with `buf generate` before touching generated code.

---

## General

- Do not add docstrings, comments, or type annotations to code that was not changed.
- Do not add error handling for impossible cases inside a function; validate only at system entry points.
- Do not create helper abstractions for one-off operations.
- Prefer small, focused commits / changes: one concern per change.
- Avoid type casts (`as`) — validate at boundaries instead. When converting from user input (DOM, URLs, API responses), parse with validators that return the correct type; never silently cast without validation.
