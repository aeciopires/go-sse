# 8. Development workflow

## Supported machines

| OS | Versions | Architectures |
|----|----------|---------------|
| Ubuntu | 22.04, 24.04, 26.04 | amd64 |
| macOS | current releases | amd64 (Intel), arm64 (Apple Silicon) |

## Installing the tools

Tool versions are pinned in [`mise.toml`](../mise.toml) and installed with [mise](https://mise.jdx.dev) — think of mise as a **toolbox with labeled slots**: every project says which exact screwdriver it needs, and mise hands you that one when you are inside the project folder.

```bash
make install-deps   # apt (Ubuntu) / Xcode CLT (macOS) + mise + every tool in mise.toml
make check-deps     # verifies everything (exit code 1 if something is missing)
```

Docker and Docker Compose are **installed separately** — see [REQUIREMENTS.md](../REQUIREMENTS.md).

```mermaid
flowchart LR
    A[make install-deps] --> B{OS?}
    B -- Ubuntu --> C[apt: build-essential, curl, git, make...]
    B -- macOS --> D[Xcode Command Line Tools]
    C & D --> E[install mise if missing]
    E --> F[mise install<br/>go, helm 4, helm-docs, kubectl, trivy, golangci-lint]
    F --> G[make check-deps ✅]
```

## Everyday commands (`cd app`)

| Command | What it does |
|---------|--------------|
| `make run` | build and run locally (`LOG_LEVEL=debug make run`) |
| `make test` | unit tests with `-race` (needs a C compiler such as gcc; without one they run without `-race` and show a warning), coverage report, **fails below 90%** |
| `make coverage-html` | open the coverage report in the browser |
| `make lint` | `golangci-lint` (config in `app/.golangci.yml`) |
| `make fmt` / `make vet` | format / static checks |
| `make image-build` | build the Docker image |
| `make scan` | Trivy vulnerability scan of the image (fails on fixable HIGH/CRITICAL) |
| `make compose-up` / `compose-down` | full observability stack |
| `make update-deps` | update Go dependencies |
| `make dashboard` | regenerate the Grafana dashboard JSON (and copy it to the chart) |

## Tests

Tests sit next to the code (`*_test.go`) and use only the standard library plus small helpers from Prometheus and OpenTelemetry. Some techniques used — useful patterns to learn:

| Technique | Where | Why |
|-----------|-------|-----|
| **Table-driven tests** | `config_test.go` | many inputs, one loop |
| **`httptest.NewServer`** | `server_test.go` | real HTTP + real SSE stream, no network setup |
| **Fake `ResponseWriter`s** | `server_test.go` | simulate "streaming not supported" and "broken pipe" |
| **In-memory span recorder** (`tracetest`) | `server_test.go` | assert spans and links without Tempo |
| **Fake OTLP collector** | `telemetry_test.go` | check that traces and logs are really exported |
| **Injected env / writers** | `app_test.go` | run the whole app in-process |
| **Re-executing the test binary** | `main_test.go` | test `main()` and its exit code |
| **`t.Context()`, `t.Setenv`** | everywhere | automatic cleanup |

Coverage goal: **≥ 90%** (currently ~97%). `make test` enforces it.

## Modern Go guidelines

When creating, reviewing or testing Go code in this repo, use the [Modern Go Guidelines](https://github.com/JetBrains/go-modern-guidelines) (also registered in [`CLAUDE.md`](../CLAUDE.md) for AI assistants). Examples applied here for Go 1.27:

| Guideline | In go-sse |
|-----------|-----------|
| `encoding/json/v2` for new JSON code | SSE payloads, health responses |
| standard `uuid` package | SSE `client_id` (`uuid.NewV7()`) |
| `slog` structured logging, `slog.NewMultiHandler` | `internal/logging` |
| typed atomics (`atomic.Int64`, `atomic.Bool`) | connection count, readiness |
| `context.AfterFunc` | stop streams on shutdown |
| method-aware `ServeMux` patterns (`GET /{$}`) | routes |
| `cmp.Or`, `errors.Join`, `fmt.Appendf`, `time.Tick`, `for range n` | config, SSE writer, tests |
| `t.Context()` | tests |

## Security scanning with Trivy

```bash
cd app
make image-build scan
```

The image is based on Alpine 3.25 with `apk upgrade`, runs as a non-root user and contains a single static binary. You can also scan the chart and Dockerfile for misconfigurations:

```bash
trivy config helm-chart/
trivy config app/Dockerfile
```

## Releasing

> **Analogy – the price tag of a shop.** The price is written once, in the system of the shop. The shelf label, the receipt and the website read it from there. Nobody writes the price by hand in each place, so they never disagree.

The app version lives in a single file: [VERSION](../VERSION), in the repository root (plain `X.Y.Z`, without the `v` prefix). Everything else reads it:

```mermaid
flowchart TD
    V["VERSION<br/>(X.Y.Z)"] --> M["app/Makefile<br/>binary -ldflags, image tag"]
    M --> D["app/Dockerfile<br/>label org.opencontainers.image.version"]
    M --> C["app/docker-compose.yaml<br/>GO_SSE_VERSION (make compose-up)"]
    V -- "make set-version" --> H["helm-chart/Chart.yaml → appVersion<br/>(values.yaml image.tag stays empty)"]
    V -- "make set-version" --> DOC["README.md and docs<br/>version in the examples"]
    V -. "make check-version" .-> CK{"everything<br/>matches?"}
```

- **App**:

  ```bash
  make set-version NEW_VERSION=X.Y.Z   # VERSION, Chart.yaml appVersion and the docs
  # add the "## [X.Y.Z] - YYYY-MM-DD" section to app/CHANGELOG.md
  make lint chart-lint chart-test      # all of them run make check-version
  ```

  After the merge, run `make -C app image` to build, push and scan the multi-arch image.
- **Chart**: the chart has its own `version` in `helm-chart/Chart.yaml`, bumped by hand when the chart changes (it is not the app version). Then run `make -C helm-chart gen-docs`.

`make check-version` fails when `Chart.yaml` `appVersion`, the empty `image.tag`, the CHANGELOG section or the version shown in the docs (`README.md`, `docs/04`, `docs/05`, `docs/06`) disagree with `VERSION`.

Running `docker compose up` directly in `app/` (without `make compose-up`) builds the image tagged `dev`, because Docker Compose cannot read the `VERSION` file.

See [CONTRIBUTING.md](../CONTRIBUTING.md) for the fork/branch/PR workflow.
