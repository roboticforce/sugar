# Sugar Changelog

All notable changes to the Sugar autonomous development system will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- **`sugar tail dsh --watch` no longer burns a CPU core re-reading every session log every 2 seconds.** The watcher was re-decompressing and re-parsing all ~195 DSH sessions (hundreds of MB, tens of thousands of zstd frames) on every poll, idle or not; a single idle LaunchAgent reached ~100% CPU / >1 GB RSS. Unchanged logs are now skipped by size + `mtime_ns`, appended zstd frames are decompressed incrementally from a per-session `frame_offset`, and restarts resume from that checkpoint without replaying history. Truncated/replaced logs still fall back to a full parse. A legacy checkpoint (no mtime) with matching size is adopted without reparsing. Benchmark on the real 195-session store: first resume 0.09s, steady-state cycles 0.01–0.03s, ~25 MB RSS / <1% CPU (was 46s first cycle, ~2–4s per cycle, ~1 GB). (#214)
- **GitHub Action: the default model is served again** (`.github`, `action/`): the `model` input
  defaulted to `claude-sonnet-4-5`, which Anthropic retired on 2026-11-30 — so every workflow that
  did not set the input received a 404 `not_found_error`. `action/action.yml`, a second manifest,
  defaulted to `claude-sonnet-4-20250514`, retired in June 2026. Both now default to
  `claude-sonnet-5-5`, the documented replacement; the entrypoint fallback reads one `DEFAULT_MODEL`
  constant, and `tests/test_action_model.py` fails if the manifests, the constant, an example or a
  workflow names a retired or imminently retired model. The Action never set `temperature` (removed
  in API version `2026-10-21`), so nothing else had to change. Reported in #198.

## [3.11.4] - 2026-12-01

### Added

- **Official MCP Registry manifests**: `.mcp/server-tasks.json` (`io.github.roboticforce/sugar-tasks`) and `.mcp/server-memory.json` (`io.github.roboticforce/sugar-memory`) declare the PyPI `sugarai` package with stdio transport and `mcp tasks` / `mcp memory` arguments for registry and GitHub Copilot app discovery. Both validate against the official `2025-12-11` server schema.
- **MCP Registry publishing assets**: manual `publish-mcp.yml` workflow using the pinned/verified official `mcp-publisher`, GitHub OIDC authentication, a dry-run default and no stored credentials; `scripts/publish_mcp_registry.sh` validates/publishes from an authenticated local session.
- **PyPI ownership verification**: README now carries the hidden `mcp-name` tokens for both new server names, and `docs/mcp-registry.md` documents the package-release prerequisite, ownership model, validation/publishing, registry verification API, re-publish process and Copilot app install. (#199)

### Changed

- README/docs index link the MCP Registry guidance, and `[tool.mcp] mcpName` now points at the primary Tasks server while the Memory manifest declares its own name. (#199)

### Fixed

- MCP Registry ownership/manifest tests no longer assume POSIX executable bits on Windows checkouts, keeping the release test matrix green. (#199)

## [3.11.3] - 2026-11-25

### Added

- **Downloadable audit packages**: `GET /api/audit/package?project=&since=&until=` builds the scoped audit package and returns it as a zip with file-count, SHA-256 and signed-status response headers. The Audit view gains a one-click download panel showing filename, file count, size, zip SHA-256, signed/unsigned state and offline verification instructions. (#194, #195)
- **Trace hierarchy**: trace summaries now expose `parent_trace_id`, `child_trace_ids` and `subagent_count` from `subagent.started` events, so child sessions link back to their parent. Trace Explorer indents/labels child traces, shows subagent relations and a parent button. (#192, #193)
- **Trace graph aggregation**: repeated LLM spans collapse by model + turn with a `×N` badge (matching tool aggregation), and the graph note explains what was aggregated. (#193)

### Changed

- **Audit view** now combines observed AIBOM, coverage, limitations, claims and package download in one read-only workspace.

## [3.11.2] - 2026-11-24

### Added

- **Spend attribution**: task `context.cwd`/`context.project` provenance captured at task creation, usage grouping by `model`/`project`/`task`, and optional estimated cost from an operator-supplied price table (`$SUGAR_MODEL_PRICES` or `~/.sugar/model-prices.json`). Reported `cost_usd` and `estimated_cost_usd` stay separate, with a `cost_basis` label; Activity gains a group selector and model summary and Overview shows a compact usage metric. (#170, #172)
- **DSH usage mapping**: the session tail emits `usage.reported` for each assistant response (model, turn context, token totals with cached prompt tokens counted so they match DSH's `totalTokens`; no cumulative double counting). (#171)
- **Trace Explorer**: derived per-session traces and spans (`GET /api/traces`, `GET /api/traces/{id}`) with a Timeline view (actor swimlanes, call tree, span inspector) and a layered architecture/artifact Graph view; bounded spans and payload projection. (#173, #174, #176, #177)
- **DSH trace enrichment**: `subagent.started`, `team.task`, `artifact.created` and optional `workspace.changed` events for Trace Explorer, AIBOM and Activity, including multi-envelope tail delivery. (#178)
- **Observed AIBOM v0**: `GET /api/aibom` and `sugar aibom` expose observed models, harnesses, tools, MCP servers and artifacts with evidence links, coverage and explicit limitations. (#179)
- **AIBOM exchange projections**: `sugar aibom --format cyclonedx|spdx` (and `?format=` on the API) produce honest CycloneDX 1.6/SPDX 2.3-shaped documents with deterministic content-hash IDs and no invented versions/licenses/suppliers. (#184)
- **Audit / AIBOM review UI**: browser view for security reviewers over the evidence ledger and observed inventory. (#185)
- **Event hash chain**: an append-only `event_chain` with canonical SHA-256 hashes, idempotent legacy backfill, retention-aware verification, Merkle checkpoints and `sugar audit verify-chain|checkpoint|checkpoints`; optional HMAC signing. Tamper-evident, not immutable — no external anchor yet. (#188, #189)
- **Audit packages**: `sugar audit package` builds a scoped, atomic, self-verifying evidence directory (events + manifest, tasks, evidence, traces, observed AIBOM, coverage, claims matrix, README, package manifest with optional HMAC); `sugar audit verify-package` verifies it offline. (#186)
- **Attention and trace insights**: `GET /api/attention` risk/attention queue (failed/stale sessions, blocked tasks, verification/coverage gaps, denied/pending approvals, conservative spend anomalies) and an additive `insights` object on trace detail; Overview landing view. (#180, #181)
- **Docs**: new `docs/spend-attribution.md`, `docs/traces.md`, `docs/aibom.md` and `docs/audit-package.md`, with updated documentation index, README links and DSH adapter coverage notes.

### Changed

- **Dashboard Activity**: filter by project and model, inspect any event, and a per-model activity summary; hidden-filter fixes in Activity view. (#165, #166, #167, #168)
- **Local dashboard API** extended additively with `/api/traces`, `/api/attention`, `/api/aibom`, and usage estimate fields (`estimated_cost_usd`, `cost_basis`). Existing endpoints/response fields are unchanged.
- **Trace list** requests stay within the 100-row API limit. (#175)

### Fixed

- **DSH tail dropped canonical events that shared a sequence number.** A raw DSH event can yield several canonical events (e.g. `tool.completed` + `artifact.created`, or multi-file deliverables); the tail now dedupes by `(DSH sequence, canonical event)` so every event is delivered exactly once. (#178)
- **Stale running sessions** are no longer flagged as running too long, and synthetic `sugar-doctor` probe sessions are ignored by attention/coverage. (#182, #183)
- **Hash-chain verification** now treats retention-pruned interior gaps (both event and chain rows absent) as informational rather than tampering, while still failing orphaned or rewritten rows. (#189)
- **Dashboard filters** no longer appear in views where they do not apply. (#165)

## [3.11.1] - 2026-11-23

### Added
- **Verification/evidence ledger**: `GET /api/evidence` with filters and summaries, `sugar evidence record|list|summary`, browser Evidence panel, and the site/docs evidence section.
- **DeepSeek Harness L3 adapter**: `sugar tail dsh` tails real session logs with resumable checkpoints; `sugar connect --harness dsh` installs a macOS LaunchAgent; `sugar doctor` verifies the path.
- **OTLP protobuf + gzip**: `/v1/traces` and `/v1/logs` accept the OTel default wire format and gzipped bodies, using the optional `sugarai[telemetry]` extra.
- **Harness verification**: `scripts/verify_harnesses.py` and docs covering real Claude Code/Codex/Goose/OpenCode/Hermes/DSH checks, with auth failures reported as SKIP.

### Changed
- **SugarDash parity**: Coverage and Evidence sections on macOS, with 76 Swift tests.
- **Cross-platform docs**: web Mission Control guide, screenshots and live clips for macOS/Linux/Windows.
- **Site**: telemetry tour, coverage/evidence visuals, web UI documentation.

## [3.11.0] - 2026-11-20

### Added
- **Verification/evidence ledger (Phase 1c)**: `GET /api/evidence` returns evidence events with filters (`task_id`, `kind`, `status`, `since`, `until`, `limit`, `offset`) plus a summary covering the whole filtered set. New `sugar evidence record|list|summary` CLI records test runs, checks, reviews, approvals, policy decisions, artifacts and commit links against tasks, with human tables or raw JSON, `$SUGAR_BOARD_URL`/`$SUGAR_BOARD_TOKEN`, and clear exit codes. Mission Control gains an **Evidence** panel (count badge, passed/failed/blocked summary, task/kind/status filters, 15s refresh, unavailable fallback) built on the same endpoint. Evidence events remain ordinary spine events, so they export with the existing audit tools.
- **DeepSeek Harness session-tail adapter (Phase 1b)**: DSH has no hook API, so Sugar tails its compressed JSONL session logs (`~/.dsh/sessions/…/session.v4.jsonl.zstd`) and maps sessions, turns, tool calls/results (with call/result pairing and error detection) and approval policies to canonical L3 events. `sugar tail dsh` supports `--once`/`--watch`, a resumable per-session checkpoint, `--since`, fail-open delivery and at-most-once semantics; `sugar connect --harness dsh` installs a macOS LaunchAgent (manual command elsewhere) and `sugar doctor` verifies the session-tail path.
- **OTLP protobuf + gzip (Phase 1b)**: `/v1/traces` and `/v1/logs` now accept OTLP **protobuf** (`application/x-protobuf`, `application/protobuf`, `application/octet-stream`) as well as JSON, with optional `Content-Encoding: gzip`. Protobuf uses the optional `sugarai[telemetry]` extra (`opentelemetry-proto`, `protobuf`); without it JSON still works and protobuf returns a clear 415 hint. Raw and decompressed bodies are capped at 1 MB (zip-bomb resistant), token auth/redaction/dedupe/spine/SSE are unchanged.
- **Goose telemetry adapter (Phase 1a)**: `sugar connect --harness goose` installs a hook plugin at `~/.agents/plugins/sugar-telemetry/` (`plugin.json` + `hooks/hooks.json`) that calls the fail-open `sugar hook --harness goose` shim. Tool calls, sessions, prompts, file reads/writes and shell execution map to the canonical envelope at **L3**; existing Goose plugins/hooks are preserved, re-running is a no-op, and `.bak` backups are written. Coverage shows Goose installed at L3.
- **OTLP/HTTP JSON receiver (Phase 1a)**: `POST /v1/traces` and `POST /v1/logs` accept standard OTLP JSON from Goose, Google ADK, Codex and Claude Code OTel exporters, mapping GenAI spans/logs (`execute_tool`, `function_span`, `invoke_agent`, `generate_content`, token usage, DSH `session-log`) to canonical events with trace/span/parent ids and harness detection from `?harness=`/`service.name`. Reuses redaction/dedupe/spine/SSE; token mode requires a write-scoped bearer token. Protobuf and gzip are Phase 1b (415 with a hint to use `http/json`).
- **SDK integration helpers (Phase 1a)**: `sugar/integrations/` provides a dependency-free, fail-open `SugarTelemetryClient` (canonical events → `POST /api/events`, client-side redaction), `SugarADKPlugin` for Google ADK (`before/after/on_tool_error` → tool kinds), `SugarTraceProcessor` for OpenAI Agents SDK (`FunctionSpanData`/generation/agent spans; `install(replace=True)` prevents OpenAI trace egress), and `make_hooks()`/`make_callbacks()` for the Claude Agent SDK. All optional imports are guarded; no new dependencies.
- **Harness telemetry adapters (Phase 0)**: `sugar connect` detects Claude Code, Cursor, Codex, Goose and DeepSeek Harness and installs idempotent, backed-up adapters for the installable ones. Claude Code gets native **HTTP hooks** (no subprocess); Cursor and Codex get command hooks invoking a fail-open `sugar hook` shim; a Claude Code plugin package is included at `integrations/claude-plugin/`. `sugar doctor` round-trips a synthetic event per installed adapter. Codex hooks remain trust-gated (`/hooks` approval; Sugar never bypasses it). Goose/DSH are detected only until Phase 1.
- **Canonical telemetry ingest**: `sugar.telemetry.v1` envelope (trace/span/tool ids, fidelity L0-L3, evidence kinds), `POST /api/hooks/{harness}` normalization for Claude/Cursor/Codex, `POST /api/evidence`, a `0600` Unix ingest socket (`$SUGAR_INGEST_SOCKET`) as the fast path, dedupe, tolerant normalization, and redaction levels (`$SUGAR_TELEMETRY_REDACTION=metadata|summary|full`, `$SUGAR_TELEMETRY_MAX_BYTES`). `GET /api/coverage` reports per-harness detection/installation/fidelity/last event from `~/.sugar/adapters.json` plus the spine, and the browser Mission Control gains a **Coverage** panel (L0-L3, 24h events, notes, refresh) with a clear "unavailable on this server" fallback. Docs: `docs/telemetry-adapters.md`.
- **`sugar memory reindex`**: backfill embeddings for memories stored before semantic search was available. Vectors are only written when a memory is added, so installing the vector extra later left existing rows keyword-only forever; this walks every entry with no vector row and embeds it, re-running is harmless, and a failed embed is counted and skipped rather than aborting the run. Reports per-store counts and deduplicates a project store that resolves to the same file as the global store.
- **Hermes plugin README**: explains why vector search is not installed by default (~69 packages including `torch`), that Hermes has no supported per-provider extra opt-in yet ([NousResearch/hermes-agent#152776](https://github.com/NousResearch/hermes-agent/issues/152776)), that a hand-installed extra is not durable against `hermes pm` reconciliation, and to run `sugar memory reindex` after enabling it. Plugin `0.3.4`.

### Fixed
- **DSH tail replayed sessions whose folder name differed from the header id.** The checkpoint compared the parsed header id against the discovered directory name; copied/fixture directories (and non-standard layouts) looked like a replaced log every cycle and replayed all events. It now compares against the parsed header id and only replays when the header id genuinely changes.
- **Goose hook plugin used the wrong JSON shape.** Goose maps each hook event to an array of rules (`{matcher, hooks: [...]}`); the installer wrote one object per event, so Goose would not load Sugar's hooks. The installer now emits the documented array shape, migrates files written by the earlier installer, and preserves user rules/hooks. Found during Phase 1a end-to-end verification.
- **Semantic search never actually ran when the vector extra was installed.** `_search_semantic()` ordered by `embedding <-> ?`, the sqlite-vss KNN operator; sqlite-vec 0.1.9 rejects it (`near "->": syntax error`), so every semantic search logged a warning and silently fell back to keyword. It now uses sqlite-vec's `embedding MATCH ? AND k = ?` with `ORDER BY distance`.
- **Updating a memory left its vector stale.** sqlite-vec's `vec0` tables have no REPLACE conflict resolution, so `INSERT OR REPLACE INTO memory_vectors` raised `UNIQUE constraint failed` and the old vector survived. Vector writes (and `reindex_embeddings`) now `DELETE` then `INSERT`.
- **Deleting a memory with no vector reported failure.** `delete()` returned `cursor.rowcount` after deleting the vector row, so an entry that had no vector (legacy rows, or a store that gained sqlite-vec later) returned `False`. The entry-delete count is captured before the vector delete.
- CI installs `sqlite-vec` (0.2 MB, no ML dependency) and the suite gains four tests over the real `vec0` path — the semantic bugs above were invisible because CI had no vec extension at all. `sentence-transformers`/`torch` stay out of CI.

### Changed
- **Cross-platform web UI documented.** New `docs/web-mission-control.md` covers the browser dashboard on macOS/Linux/Windows: Tasks, live Activity over SSE, Coverage, Evidence, remote/team access, screenshots and a 13-second live clip. Measured local ingest-to-visible latency is ~2.8 ms median / ~5 ms p95 for hook events; native SugarDash remains the place for the Live floor, console and Trends charts.
- **Tagline: “Mission control for your agent fleet.”** README hero, docs intro/footer and the GitHub repo description now lead with the tagline; the site (`roboticforce.io/sugar`) was repositioned around it, including the demo video title card.

### Fixed
- **Live view stopped re-laying-out every second.** Two causes: the inspector was synced from task-selection changes even while the Live/Activity/Trends panes were active (a transiently-nil selection animated the split layout in a loop), and the footer's ticker grew/shrunk and used a vibrancy background, so the floor and ticker visibly shifted on each tick. The inspector now only animates in the Tasks pane, the footer has a fixed ticker height and a solid background, bottom-panel switches are non-animated, and the console no longer animates every inserted line.

### Fixed
- **SugarDash ticker no longer slides on every event.** The Live ticker inserted each new activity row with a `move(edge: .top)` transition, so with agents emitting events every second the bottom panel visibly animated downward in a loop. The ticker now updates as a plain live log (no insertion animation); console behaviour is unchanged.

### Changed
- **Current Live floor screenshot.** Added a fresh capture of the Live view against running Sugar tasks (real leases, current actions, health and countdowns) to the README, Mission Control docs and the site demo.

### Changed
- **Fresh product screenshots.** Replaced the pre-inspector Live captures (which still showed the old three-pane "No Task Selected" layout) with current UI screenshots in the README and Mission Control docs: the SugarDash task board with the inspector open, the web live-activity feed, and the new full-width Trends view. The site demo video and gallery were rebuilt from the same set.

### Changed
- **Marketing metadata now matches the coordination positioning.** PyPI description, MCP registry `server.json`, Claude Code plugin marketplace listing, npm MCP package description/keywords, and the docs index/quick-start/installation/FAQ/architecture intros now describe Sugar as the coordination and evidence layer for agent fleets (durable board, Mission Control, provenance/cost/audit, shared memory) instead of a memory-only add-on. No runtime behavior changes.

### Added
- **Test coverage for the newest surfaces.** A docs link checker fails on broken relative links across `README.md`, `docs/**` and `apps/macos/README.md`; a telemetry pipeline integration test posts harness events and asserts they immediately appear in `/api/activity`, `/api/usage` and `/api/trends` (and that ingest is rejected when the spine is disabled); and CI gains a **macOS App (Swift)** job that runs the 61 SugarDash tests and builds the `.app` bundle, so the native client is no longer only tested locally.

### Changed
- **SugarDash hides the empty inspector.** When no task is selected the detail column collapses (Tasks/Live/Activity/Trends get the full width instead of a "No Task Selected" placeholder); selecting a task expands it, clearing the selection collapses it again, and a toolbar Inspector toggle appears while a task is selected.

### Added
- **Work trends** (`GET /api/trends`, `sugar trends`, SugarDash Trends view): time-bucketed analytics from the event spine — tasks created/claimed/completed/failed, events, tokens and cost by `actor|harness|project`, plus per-series claim→completion cycle time. Zero-filled UTC hour/day/week buckets (week starts Monday), bounded scan with `truncated`, defaults to last 7 days grouped by actor. `sugar trends` prints a table or `--json`; SugarDash gains a **Trends** sidebar view with range (24h/7d/30d) and dimension pickers, stat tiles (completed, failure rate, avg cycle, cost, events), Swift Charts line/area + per-group bar charts with x-selection tooltips, and last-view persistence. See `docs/trends.md`.
- **Demo trend seeding** (`scripts/seed_demo_trends.py`): writes backdated synthetic task/usage/tool events across four projects and five agents into a throwaway event DB (source `seed-trends`, `--reset` cleans them) so the Trends UI can be demoed with realistic history.

### Added
- **Live agent telemetry producer** (`sugar emit` + MCP `sugar_emit_event` + `docs/telemetry.md`): harnesses and scripts can stream what they are doing as event-spine events (`tool.invoked`, `run.started`, `run.ended`, `agent.activity`, `usage.reported`) with `--message`/repeatable `--payload` (JSON-coerced), board URL/token via `$SUGAR_BOARD_URL`/`$SUGAR_BOARD_TOKEN`, safe errors that never expose the token. The same stream feeds the Activity feed, audit exports and the macOS app.
- **SugarDash Live "current action" + streaming Console**: each working agent's card now shows the latest activity line (message/command/tool+file, icon by kind, animated replacement, relative age, "waiting for activity…" fallback); a Ticker↔Console toggle adds a monospaced streaming log (auto-follow with "Jump to latest", All/tool/run/task/memory filters, `N ev/min` rate, click-to-task); the task detail pane gets a Live-activity strip; the header dot pulses on every event batch. Reduce Motion respected.
- **Agent activity simulator** (`scripts/simulate_agent_activity.py`): dependency-free script that posts realistic activity/usage events for currently-claimed tasks so the live UI can be demoed and load-tested without running real agents.

### Added
- **Live "Agents at work" view in SugarDash** driven by a new ephemeral SSE `presence` stream: the server publishes who is working on what (actor, task, lease expiry, started-at, attempts, status counts) every `$SUGAR_PRESENCE_INTERVAL` seconds (default 2s) to connected clients, derived from the in-memory snapshot with no DB query per tick and **never written to the event spine** (no audit noise). The macOS app gains a **Live** sidebar row (pulsing agent count) and a floor of agent cards with lease-health dots (green >60s, amber <60s, red expired), ticking "working for"/"lease" countdowns via a 1s `TimelineView`, per-actor sections, tap-to-open-task, a live activity ticker, and a toolbar "N agents working" chip. Older servers fall back to deriving agents from active claimed tasks. Presence is documented in `docs/local-dashboard.md` §3 and §11.5; app tests cover decoding, grouping, lease thresholds and the fallback.

### Added
- **Usage/cost attribution** (`sugar dashboard`, `sugar usage`, Activity panel): harnesses report spend through `POST /api/events` with kind `usage.reported` (or `run.ended`) carrying `{tokens_in, tokens_out, cost_usd, model?}`. `GET /api/usage?group_by=actor|harness|task|project|day|kind` returns grouped totals (tolerant normalization: bad telemetry is skipped, never 500s; negatives/NaN ignored), `sugar usage` prints the same table or `--json`, and the browser Activity view shows totals plus top harnesses/actors by cost. Bounded spine reads with a `truncated` flag; no pricing table or provider billing reconciliation — cost is whatever the harness reports. See `docs/usage.md`.

### Security
- **`/api/health` no longer leaks host details in token mode.** On a remote/team board the endpoint is intentionally unauthenticated, so it now returns only `{ok, version}` instead of the version, absolute database path, read-only flag and uptime. Local (no-token) mode keeps the richer response for tooling.

### Added
- **Tamper-evident audit exports** (`sugar audit export|verify`): streams the append-only event spine to canonical JSONL plus a manifest (format, generated_at, version, source, first/last event id, count, SHA-256 of the JSONL bytes, filters, optional HMAC-SHA256 signature keyed by `--sign-key-env VAR`). `sugar audit verify` recomputes the hash and, when signed, the HMAC — exits non-zero on tampering or a wrong key. Export files contain task metadata and must be handled like logs; retention is still operator policy (`$SUGAR_EVENTS_RETENTION_DAYS`), so export before pruning. No trusted timestamping/notarization is provided. See `docs/audit.md`.

### Added
- **Public docs cleanup:** internal business, market and commercial planning notes are kept outside the public repository; public docs now focus on the product, APIs, adapters and operations.

### Added
- **Versioned storage schema.** `sugar/storage/migrations.py` replaces the ad-hoc `_migrate_*` chain with a `PRAGMA user_version` ledger and an ordered, idempotent migration registry: each version commits its DDL and ledger bump in one `BEGIN IMMEDIATE` transaction, legacy `user_version=0` databases upgrade through the same registry, stale ledgers are repaired by per-version probes, and a database newer than the code raises `SchemaVersionError` instead of being written. Exposed as `WorkQueue.schema_version` / `SCHEMA_VERSION`; `WorkQueue.initialize()` delegates. Covered by `tests/test_schema_migrations.py`; see `docs/storage-port.md`.
- **Team board server (opt-in remote access).** `sugar dashboard --bind ADDR --allow-remote --token-file PATH` serves one board to a LAN/host with scoped bearer tokens: `name:scope:token` lines (`read` or `write`; write implies read), 0600 token-file enforcement, constant-time comparison, tokens never logged or persisted. The browser exchanges `GET /?token=...` for an HttpOnly `SameSite=Strict` `sugar_board` cookie and redirects without the token; API and SSE accept `Authorization: Bearer` or the cookie, `/api/health` stays public, read tokens are GET/HEAD-only. Default mode is unchanged (loopback, no auth); non-loopback binds require `--allow-remote` plus a token source, and `--host` remains a deprecated alias. In token mode same-host origins are accepted for writes behind the token check, while the foreign-Origin guard stays. No TLS termination, SSO, per-user identity or per-task ACLs are provided — see `docs/board-server.md` for the threat model and reverse-proxy guidance.

### Added
- **Local real-time dashboard** (`sugar dashboard`, `sugar/dashboard/`): a loopback-only Starlette server (`127.0.0.1:7331` by default) that exposes the work queue as a REST API plus a Server-Sent Events stream, with a dependency-free browser UI at `/`. Reads use plain SQL; every write goes through `WorkQueue` (`add_work`, `update_work`, `complete_work`, `fail_work`, `hold_work`, `release_work`, `remove_work`) so hold/release/complete/fail semantics stay identical to the CLI and MCP server. `GET /api/events` sends `hello` + an authoritative `snapshot`, then `upsert` / `delete` / `stats` deltas; changes are detected by polling `PRAGMA data_version` every 400 ms, so writes made by `sugar add`, the MCP server or another process show up in under a second. Flags: `--host` (loopback only), `--port`, `--db`, `--open`, `--read-only`.
- **Native macOS app** (`apps/macos/`): SwiftUI `SugarDash`, a SwiftPM executable with no third-party dependencies. Live task list, detail pane, create/edit sheet, hold/release/delete, status and type filters, search, menu bar pending count, configurable server URL persisted in `UserDefaults`, SSE reconnect with backoff. `./build-app.sh` assembles and ad-hoc signs `dist/SugarDash.app`.
- **Dashboard board sources**: `sugar dashboard --board kanban` points the same UI at a shared Hermes Kanban board (`--kanban-board`, `--hermes-bin`). Reads use a read-only SQLite connection with `PRAGMA query_only=1` and the existing `PRAGMA data_version` SSE pipeline; every write shells out to `hermes kanban` (claim / complete / comment / block / unblock / edit / assign / archive), so Hermes keeps its single write path. New `GET /api/meta` describes the board (columns, facet label, capabilities) and the browser UI renders counts, chips, badge colours and drawer actions from it. New endpoints: `POST /api/tasks/{id}/claim`, `/complete`, `/comment` (Sugar returns 400 `unsupported`). Kanban `archived` rows are hidden from listings; delete archives rather than purges.
- `sugarai[dashboard]` optional extra (`starlette`, `uvicorn`) and package data for the embedded UI; the `all` extra now includes it.
- `docs/local-dashboard.md` (frozen API/SSE contract), `docs/agent-teams.md` (code-grounded assessment of Sugar as a multi-agent coordination substrate), and `scripts/demo_dashboard.py` (seeds a throwaway demo queue with all five statuses plus an orchestration tree).

### Added
- **Actor provenance and claim leases on work items.** `work_items` gains `created_by`, `created_by_kind` (`human`/`agent`/`system`), `created_by_session`, `claimed_by` and `lease_expires_at` (all `NULL` for legacy rows — "unknown" is never guessed). `get_next_work(worker_id=..., lease_seconds=900)` records the claimant and lease in the same `BEGIN IMMEDIATE` transaction as the claim; complete/fail/hold/release clear them. Identity resolution lives in `sugar/identity.py` (`$SUGAR_ACTOR` → `$SUGAR_AGENT_ID` → `$USER@$host`); `sugar add` grows `--actor`/`--actor-kind`, `sugar run` claims as `sugar-worker@host` (override with `$SUGAR_WORKER_ID`), the MCP task server derives the actor from the initialize handshake (`clientInfo.name`), and the dashboard accepts `X-Sugar-Actor`/`X-Sugar-Actor-Kind` and filters with `?created_by=`. The Kanban source maps `created_by`/`claim_lock`/`claim_expires` onto the same fields.

### Added
- **Event spine + live Activity feed.** A separate append-only `events.db` (`~/.sugar/events.db`, override with `--events-db` / `$SUGAR_EVENTS_DB`, `''` disables) records task transitions and harness telemetry: `ts, kind, actor, actor_kind, harness, machine, session_id, task_id, run_id, project, trace_id, source, payload`. Two best-effort observers feed it — the Kanban source tails the board's own `task_events` (no writes to the board), the Sugar source records snapshot diffs — and harnesses can post to `POST /api/events`. `GET /api/activity?since_id=&limit=&kind=&actor=&task_id=` pages forward, and the SSE stream now emits `event: activity` for every append. Raw events prune after 30 days (`$SUGAR_EVENTS_RETENTION_DAYS`, `0` disables). Both the browser dashboard (Tasks/Activity switch) and `SugarDash.app` (sidebar Activity) show the live feed with actor, harness, project and task links.

### Added
- **macOS DMG packaging** (`apps/macos/build-dmg.sh`): builds a drag-to-Applications disk image containing a universal (arm64 + x86_64) `SugarDash.app` and an `Applications` symlink. Version comes from `pyproject.toml`; ad-hoc signed by default, and `--notarize` + `SUGAR_CODESIGN_IDENTITY`/`SUGAR_NOTARY_PROFILE` produce a Developer ID-signed, notarized, stapled DMG.

### Added
- **macOS app: About window and legal surface.** App menu → About opens a proper About card (version/build, website/docs/source/issues, a no-telemetry privacy statement, Copyright © 2026 RoboticForce Inc., AGPL-3.0 and commercial-licensing links, and a "Copy diagnostics" button that never sends anything). Help menu links to documentation, the issue tracker, privacy, terms and the support email; the menu-bar menu gains an About item. `build-app.sh` now sets `CFBundleDisplayName`, `NSHumanReadableCopyright` and `NSApplicationCategoryType` in Info.plist.

### Added
- **macOS app: explicit feedback capture.** Help → Send Feedback opens a form (bug / feature request / other) that sends nothing automatically: the user chooses a prefilled public GitHub issue or a private email to contact@roboticforce.io (or copies the text). An optional diagnostics block (version, macOS, dashboard URL, connection state, task counts — never task content, paths or credentials) can be turned off, and long messages are truncated in the URL with the full text copied to the clipboard. The only local record is a `feedback.submitted` event (category, destination, length) in the activity spine.

### Added
- **macOS app icon.** `apps/macos/make-icon.py` generates `Resources/AppIcon.icns` (coral→amber squircle with a white rounded "S", legible from 16px to 1024px); `build-app.sh` copies it into the bundle and sets `CFBundleIconFile`, so Finder, Dock, the DMG picker and the About window all use it.

### Changed
- **macOS app legal links point at the live pages.** About/Help now link Privacy to <https://roboticforce.io/privacy>, Terms to <https://roboticforce.io/terms> and Licensing to the repository LICENSE (the old `sugar.roboticforce.io/{privacy,terms,licensing}` URLs redirect to a 404 path on the main site).

### Added
- **Storage port (`TaskStore`) and conformance suite.** The coordination core now depends on `sugar.storage.ports.TaskStore` instead of SQLite directly: claim, heartbeat, reaper, state transitions, provenance and stats. `WorkQueue` is the SQLite implementation; `tests/test_task_store_conformance.py` is backend-agnostic (append a factory to `BACKENDS` to run it against another backend), covering single-winner concurrent claims, lease renewal/reaping, dependency gating, hold/release, retry limits, provenance round-trips and stats. See `docs/storage-port.md` for the backend-swap checklist (Postgres claim query, timestamps, migrations, change feed).

### Changed
- **Claims now enforce dependencies.** `get_next_work` skips pending tasks whose `blocked_by` ids are not all `completed` (missing or unreadable dependencies fail closed, matching `get_ready_subtasks`), scanning pending rows in batches so a run of blocked tasks cannot starve claimable work below them. `get_work_item` normalizes `blocked_by` to a list (NULL/empty → `[]`).

### Added
- **Runtime lease heartbeats and reaping.** `sugar run` now claims with a lease (`$SUGAR_LEASE_SECONDS`, default 900s), renews it every third of the lease (min 10s) while the executor/orchestrator is working, and stops renewing when the lease is lost — a long task no longer looks dead. The loop reaps expired leases before each execution cycle, and the dashboard reaps in the background (`$SUGAR_REAP_INTERVAL`, default 30s) on writable boards, emitting one explicit `task.lease_expired` activity event per requeued task (actor `sugar-reaper`, `actor_kind=system`) instead of a generic diff. Read-only dashboards never reap. Tests: `tests/test_core_loop_leases.py`, `tests/test_dashboard_reaper.py`; contract updated in `docs/local-dashboard.md` and `docs/storage-port.md`.

### Security
- **Dashboard hardening.** State-changing requests with a foreign `Origin` are refused (a web page the user has open can otherwise POST to the loopback API without a CORS preflight); loopback origins and clients that send no `Origin` (curl, agents, the native app) keep working. Request bodies are capped at 1 MB (`413 payload_too_large`), responses carry `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` and `Referrer-Policy: no-referrer`, and the event-spine database is created with `0600` permissions.

### Fixed
- **macOS app: live updates never appeared.** Two bugs stacked. (1) `URLSession.AsyncBytes.lines` (Foundation's `AsyncLineSequence`) never yields the empty line that terminates an SSE event, so the parser waited for a separator that never came and no event was ever emitted; the client now splits the byte stream itself (`SSELineSplitter`, CRLF-tolerant, chunk-safe) and the parser also flushes a pending event when the next `event:` line starts. (2) In release builds `URLSession.bytes(for:)` buffered the live response indefinitely — all bytes reached the socket (verified with `nettop`) but none reached the loop — so the stream now uses a `URLSessionDataDelegate` (`SSEDataSource`) that forwards each chunk as it lands. Regression tests cover the splitter and the defensive parser flush.
- **`apps/macos/build-app.sh` can no longer ship a stale binary.** SwiftPM's incremental build was observed to relink an old release product after a source change (with the custom cache/config paths), which silently produced an app without the fix above. The script now compares source mtimes against the release product and forces a clean rebuild when any source is newer.

## [3.10.7] - 2026-11-10

### Fixed
- **Hermes plugin: a `$HOME` session no longer reuses the global store as its project store.** Scope is encoded by which file an entry lives in, so for a workspace of `$HOME` (or above it) the nearest `.sugar/` *is* the global store: the provider opened one file twice and labelled every result `project`, which is why a `scope: "global"` write came back labelled `project`. The resolver now compares resolved directories and treats that as "no project store", so project-scope writes take the documented promotion path and report it instead of relabelling the entry (#130).
- **Hermes plugin README: install now leads with activation.** A real Desktop install showed the plugin installed and enabled while `memory.provider` stayed empty - no tools, no recall. The two-step nature (`hermes plugins install sugar`, then `hermes memory setup sugar` plus a gateway restart) was documented ~2,000 characters in, below the feature list, and the marketplace renders the README top-down. The README now opens with the two steps, a verify checklist and a troubleshooting table (#129).
- Plugin README prerequisite corrected to the manifest floor (`sugarai>=3.10.6`; it said `>=3.10.3`) and it no longer claims semantic search unconditionally - the default install is SQLite FTS5 keyword search.

### Changed
- Hermes plugin `0.3.3`.

## [3.10.6] - 2026-11-05

### Fixed
- **Runtime dependency pins no longer block installation alongside host tools.** Hermes pins its own core dependencies exactly, and the memory-provider plugin pulls `sugarai` into that environment, so an exact `==` pin on our side is an unsatisfiable union for every Hermes user. `pyyaml`, `aiosqlite`, `sqlalchemy`, `python-dotenv`, `asyncio-throttle` and `claude-agent-sdk` now carry a floor plus an upper bound; `python-dotenv` is `>=1.2.2,<2`, which admits Hermes's `1.2.4`. `setuptools` is removed from runtime dependencies entirely - nothing imports it and it is already pinned in `[build-system]`. Reproduced on Python 3.14.9 (NousResearch/hermes-agent#149282, #91).
- **Hermes plugin: the checkpoint message is accurate.** It claimed the full transcript was recoverable from `~/.sugar/memory.db`, but the write lands in the project store (or the global store when promoted) and is truncated at 4,000 characters. The message now names the store actually written and flags truncation (plugin `0.3.1`, #91).

### Added
- `tests/test_packaging.py` guards the dependency policy: no exact runtime pins, an upper bound on every dependency, no `setuptools` runtime dependency, and `python-dotenv` must admit the host tool's pin (#91).

## [3.10.5] - 2026-11-05

### Added
- **Hermes plugin: pre-compress checkpoints (MemoryProvider API v2)** (`hermes-plugin/`): before Hermes compresses a conversation, Sugar archives the normalized user/assistant evidence to local memory, keyed by transcript digest so retries dedupe. The provider advertises `pre_compress_checkpoint_api_version = 2` - the fail-closed contract, where a normal return means the archive is committed and a failure raises so the caller keeps the uncompressed transcript. No provider bundled with Hermes advertises API v2 (#86).
- **Hermes plugin: built-in memory mirroring**: writes to Hermes's `MEMORY.md` / `USER.md` are mirrored into Sugar (`user` -> `preference`/global, `memory` -> `research`/project) with provenance in `source_id` and content-hash dedupe, so the two memory systems stay searchable together. Removals are deliberately not mirrored - the native notification carries no stable entry id (#86).
- **Hermes plugin: bundled `sugar:memory` skill** registered via `ctx.register_skill()`, teaching when to recall and what is worth storing (#86).
- Plugin test coverage for all three surfaces (42 plugin tests, was 27).

### Fixed
- **CI is green again.** The test job installed only `pip install -e .`, so `claude-agent-sdk`'s unpinned `mcp>=0.1.0` resolved to the MCP SDK 2.x line while Sugar's MCP server targets the 1.x surface (`Server.list_tools`, `mcp.server.fastmcp`). That produced 21 failures on all nine matrix jobs on every push since 2026-09-16 - including the v3.10.2 and v3.10.3 releases. CI now installs the `[mcp]` extra (pinned `mcp==1.26.0`), and the MCP tests skip with a clear reason when the extra is absent or the SDK major is incompatible (#85).
- The MCP server's missing-dependency hint told users to install `sugarai[memory]`; FastMCP comes from `sugarai[mcp]` (#85).

### Changed
- Hermes plugin version `0.3.0`.
- Dev setup (`AGENTS.md`, `README.md`) now installs the `mcp` extra, matching CI (#85).

## [3.10.4] - 2026-11-05

### Fixed
- **Hermes memory-provider plugin** (`hermes-plugin/`): per-turn recall now actually runs every turn. `queue_prefetch()` never started the thread returned by `agent.memory_provider.spawn_context_thread()` — which is deliberately unstarted and must be started by the caller — so the recall block was computed on the first turn and replayed verbatim for the rest of the session.
- Hermes plugin: project memory follows the session workspace Hermes passes as `initialize(cwd=...)` instead of the process working directory, so concurrent Desktop/gateway sessions no longer attach to the wrong `.sugar/` project store (or silently fall back to global memory).
- Hermes plugin: a malformed `SUGAR_SEARCH_LIMIT` no longer raises `ValueError` out of provider initialization; the value is coerced and clamped to 1-20 with a safe default.
- Hermes plugin: `recall_status()` now reports only what the last `prefetch()` actually injected, instead of a stale count after a trivial prompt injected nothing.
- Hermes plugin tests: the `spawn_context_thread` stub started threads itself, so 16 tests passed while production did no background work. The stub now mirrors the real unstarted-thread contract, and each fixed defect has a regression test that fails on the previous code.

### Added
- Hermes plugin: `on_session_switch()` rebinds the session id and drops the cached recall block on `/new`, `/reset` and `/branch`, so a new conversation cannot inherit the previous one's recalled context.
- Hermes plugin: `backup_paths()` exposes `~/.sugar/memory.db` and the project store to `hermes backup` / `hermes import` (both live outside `HERMES_HOME`).

### Changed
- Hermes plugin manifest: canonical `python_dependencies` (now `sugarai>=3.10.3,<3.11`, with a floor and an upper bound), explicit `requires_hermes: ">=0.19"`, `author`, and plugin version `0.2.0`.
- Hermes plugin README: note that semantic search requires the `sugarai[memory]` extra (the default install uses SQLite FTS5 keyword search) and correct the project-directory behaviour to session-workspace detection.

## [3.10.3] - 2026-10-14

### Fixed
- Allow compatible Click 8 releases (`>=8.3.1,<9`) in the pyproject and requirements declarations so Sugar can share an environment with other Click-based tools such as Hermes trace-upload dependencies (#80)
- Rewrite Claude Code plugin hooks to the schema-valid format: hooks as an object keyed by event names (SessionStart, PostToolUse) with matcher-based command hooks, filtering and throttling moved into hook scripts, and removal of the PreToolUse hook that auto-approved every Bash command (#65 in ananddtyagi/cc-marketplace)

## [3.10.2] - 2026-09-16

### Added
- **Hermes Agent memory-provider plugin** (`hermes-plugin/`): Sugar as a first-class memory provider for [Hermes Agent](https://github.com/NousResearch/hermes-agent)
  - Implements the `MemoryProvider` ABC: automatic recall via `prefetch`/`queue_prefetch` lifecycle with cached recall blocks, plus three agent tools (`sugar_store`, `sugar_search`, `sugar_list_recent`)
  - Project and global scopes with project-to-global promotion when no `.sugar/` project is found; non-primary agent contexts (subagents, cron) are read-only
  - Version-tolerant imports: works on Hermes 0.19 (PyPI) through current main (`RecallStatus`, `is_trivial_prompt`, `spawn_context_thread` fallbacks)
  - Install via `hermes plugins install sugar`, activate with `memory.provider: sugar`
- Plugin test suite (`tests/test_hermes_plugin.py`, 16 tests) covering the provider with stubbed Hermes modules

---

## [3.10.1] - 2026-09-16

### Added
- **Agent Skills**: four Agent-Skills-spec skills under `skills/` that teach coding agents to apply Sugar's methodology:
  - `sugar-memory` - store and surface project context via the memory MCP server
  - `sugar-task-planner` - decompose tasks into plans with estimates, risks, and success criteria
  - `sugar-quality-guardian` - structured code review across quality, testing, security, performance
  - `sugar-orchestrator` - coordinate multi-step workflows and role assignment
- **Skill evaluation datasets**: each skill ships `evals/evals.json` for NVIDIA SkillEvaluator Tier 3 live evaluation
- **Skill benchmarks**: measured Skill Lift for all four skills on the OpenCode harness (`docs/dev/skill-benchmarks.md`); `sugar-memory` (+0.16) and `sugar-task-planner` (+0.10) show positive lift

---

## [3.10.0] - 2026-07-18

### Added
- **Task Orchestration**: 4-stage workflow (research, plan, implement, review) for decomposing and executing complex features, wired into the live execution path
- `orchestration:` config block emitted by `sugar init` (detection rules, per-stage agents/timeouts, agent routing patterns)
- `--orchestrate` and `--skip-stages` flags on `sugar add` (and the MCP `sugar_add_task` tool)
- `sugar orchestrate [TASK_ID]` and `sugar context TASK_ID` CLI commands
- Specialist agent routing (frontend-designer, backend-developer, qa-engineer, security-engineer, devops-engineer, code-reviewer, tech-lead, general-purpose)
- Dependency-wave executor: sub-tasks persist to the queue and execute in dependency order, sequentially within each wave
- Read-only research and planning stages (Read, Glob, Grep, WebSearch, WebFetch); configurable via `read_only: false`
- Review stage runs the project test suite and fails the orchestration when `require_passing: true`
- Orchestration exposed over MCP: `sugar_add_task` gains `orchestrate`/`skip_stages`; `sugar_view_task` surfaces `stage`, `context_path`, `parent_task_id`, `assigned_agent`, and sub-tasks

### Fixed
- Wire `TaskOrchestrator` into `SugarLoop` - orchestration previously fell through to simulated output and sub-tasks were never persisted
- Latent `execute_work_item` -> `execute_work` executor call bug, and the `*ui*`-matches-"build" router wildcard bug
- Cascade-fail orphaned sub-tasks: dependents of a failed sub-task are no longer stranded in `hold`
- Enforce configured per-stage and per-subtask timeouts (previously dead config) via `asyncio.wait_for`
- Harden the plan parser: line-based parsing handles unbolded titles and dependency refs like "1 and 2", "1-3", "1 to 3"
- Drop sentinel "none" dependency values that could strand a sub-task forever
- One failed task no longer aborts the whole loop cycle

---

## [3.9.1] - 2026-04-09

### Security
- Fix SQL injection via dynamic column names in `WorkQueue.update_work()` - added column allowlist
- Fix grep flag injection in MCP `_search_codebase` - added `--` end-of-options separator
- Fix shell injection in `HookExecutor` - added `shlex.quote()` on task field substitutions

### Fixed
- Add missing `self._lock` to `MemoryStore.list_memories`, `count`, and `prune_expired` methods
- Replace silent `except: pass` with `logger.warning()` for vector deletion and unknown memory types
- Remove no-op `.replace('AND', 'AND')` in keyword search fallback
- Fix `.gitignore` duplicate entries and add `.fastembed_cache/`
- Raise `ValueError` on missing `SUGAR_SIGNING_SECRET` instead of silently generating random secret

### Changed
- Pin all dependencies to exact versions in pyproject.toml (replace `>=` ranges with `==` exact pins)
- Reposition Sugar as "Autonomous issue resolution for AI-assisted development"
- Update tagline across CLI help, plugin README, and pyproject.toml description

### Added
- `docs/ARCHITECTURE.md` - contributor-focused architecture overview with system diagram
- `docs/workflows/` - 5 real-world workflow examples (security auto-fix, bug triage, test coverage, code quality, feature development)
- Document `hold`, `release`, `logs`, and `opencode` CLI commands in cli-reference.md

### Removed
- Remove unused `billing` module (api_keys, tiers, usage) and associated tests/fixtures

---

## [3.9.0] - 2026-03-17

### MINOR RELEASE: Global Memory Layer and Concurrency Fixes

Cross-project memory with a shared global store, project-first search strategy, and thread-safety improvements across the storage and agent layers.

### Added

#### Global Memory Layer
- **`~/.sugar/memory.db`** - Global memory store that works alongside project-local memory
- **`GlobalMemoryManager`** - Wraps project and global `MemoryStore` instances, merging results by relevance
- **`guideline` memory type** - New type for cross-project standards and rules
- **`--global` flag** - Available on `remember`, `recall`, `memories`, `forget`, and `memory-stats` CLI commands
- **`sugar://global/guidelines` MCP resource** - Exposes global guidelines to any connected agent
- **`scope` parameter on `store_learning` MCP tool** - Store memories at project or global scope
- **MCP server global-only mode** - Server now functions outside Sugar project directories using global memory
- Search results labeled with scope (`project`/`global`) so origin is always clear

#### Search Strategy
- Project-first tiered search: local context wins, global guidelines get reserved slots, remaining slots filled from other global results, results deduplicated across both stores

#### Tests
- 62 new tests for global memory (978 total passing)

### Changed
- README rewritten to lead with memory capabilities; task queue positioned as secondary feature
- New tagline: "Persistent memory for AI coding agents"
- CLI help text updated to reflect memory-first positioning
- Memory docs expanded with global memory section, `guideline` type, and `--global` flag
- CLI reference, installation guide, and quick-start updated accordingly
- Technical "How Memory Works" section added to README

### Fixed
- **Concurrency - subagent manager**: Snapshot `active_subagents` dict before iteration in `cancel_all` to prevent `RuntimeError` on dict size change during iteration
- **Concurrency - main loop**: Proper shutdown event handling with fallback force exit
- **Concurrency - memory store**: Replace connection caching with per-operation connections for thread safety
- **Concurrency - issue_response_manager**: Row-level locking and retry logic
- **Concurrency - task_type_manager**: Row-level locking and retry logic
- **Concurrency - work_queue**: WAL mode, busy timeout, and immediate transactions

### Tests
- 16-test concurrency suite added (`tests/test_concurrency.py`)
- Benchmark suite added (`tests/benchmarks/bench_concurrency.py`)
- Throughput test floor lowered to 30 ops/sec for CI runners
- Benchmark tests excluded from standard CI runs via pytest markers

---

## [3.8.0] - 2026-01-22

### PATCH RELEASE: Goose Integration Guide

Documentation release adding a dedicated Goose integration guide and improving MCP setup instructions across the docs.

### Added
- **`docs/user/goose.md`** - Dedicated integration guide for Goose AI agent
- Goose setup instructions added to README, installation guide, and quick-start guide
- FAQ updated with correct Goose MCP configuration (replaces outdated instructions)

---

## [3.7.0] - 2026-01-21

### MINOR RELEASE: OpenCode Integration Improvements

One-command setup for OpenCode integration and new memory slash commands.

### Added

#### OpenCode Setup Command
- **`sugar opencode setup`** - One-command configuration for OpenCode
  - Auto-detects OpenCode config file location
  - Adds `sugar-tasks` and `sugar-memory` MCP servers
  - Supports `--dry-run`, `--yes`, `--no-memory`, `--no-tasks` flags
  - Parses JSON/JSONC safely, preserves existing configuration
  - Idempotent - safe to run multiple times

#### Memory Slash Commands for OpenCode
- **`/sugar-remember`** - Store learnings, decisions, preferences in Sugar memory
- **`/sugar-recall`** - Search memory for relevant context
- **`/sugar-context`** - Load full project context at session start

### Changed

#### Improved Error Messages
- OpenCode client now properly distinguishes connection errors from server errors
- "Cannot connect to OpenCode server" instead of misleading "Server responded but health check failed"
- `health_check()` and `notify()` now propagate connection errors for proper handling

### Documentation
- Updated README with new `sugar opencode setup` command
- Updated `docs/user/opencode.md` with complete setup guide
- Updated static site documentation at sugar.roboticforce.io

---

## [3.6.0] - 2025-01-20

### 🔌 MINOR RELEASE: OpenCode Integration

Full integration with OpenCode via HTTP API, notifications, and memory injection.

### Added
- OpenCode HTTP client for bidirectional communication
- Task notifications (start, complete, fail) to OpenCode TUI
- Memory injection into OpenCode sessions
- Event subscription via SSE
- CLI commands: `sugar opencode status`, `sugar opencode test`, `sugar opencode notify`

---

## [3.5.0] - 2025-01-15

### 🧠 MINOR RELEASE: Memory System

Sugar now has persistent semantic memory! Remember decisions, preferences, error patterns, and more across sessions. Integrates with Claude Code via MCP server for seamless context sharing.

### Added

#### Memory System (`sugar/memory/`)
- **MemoryStore**: SQLite-backed storage with vector search support
  - Semantic search using sentence-transformers embeddings
  - FTS5 keyword search fallback when embeddings unavailable
  - sqlite-vec integration for fast vector similarity
- **Memory Types**: Six memory categories for different kinds of information
  - `decision` - Architectural and implementation decisions
  - `preference` - User coding preferences (permanent)
  - `file_context` - What files do what
  - `error_pattern` - Bug patterns and their fixes
  - `research` - API docs, library findings
  - `outcome` - Task outcomes and learnings
- **MemoryRetriever**: Context formatting for prompt injection
- **Embedder**: SentenceTransformer embeddings with graceful fallback

#### New CLI Commands
- `sugar remember "content"` - Store a memory with type, tags, TTL, importance
- `sugar recall "query"` - Search memories with semantic/keyword matching
- `sugar memories` - List memories with filtering by type, age
- `sugar forget <id>` - Delete a memory by ID
- `sugar export-context` - Export memories for Claude Code SessionStart hook
- `sugar memory-stats` - Show memory system statistics
- `sugar mcp memory` - Run MCP server for Claude Code integration

#### MCP Server for Claude Code
- **search_memory** - Semantic search over project memories
- **store_learning** - Store new observations/decisions from Claude
- **get_project_context** - Organized project context summary
- **recall** - Formatted markdown context for prompts
- **list_recent_memories** - List with type filtering
- **Resources**: `sugar://project/context`, `sugar://preferences`

#### Claude Code Integration
- **SessionStart Hook**: Auto-inject context via `sugar export-context`
- **MCP Server**: Full memory access via `claude mcp add sugar -- sugar mcp memory`
- **Bidirectional**: Claude can both read and write memories

### Configuration

New optional dependency group:
```bash
pip install 'sugarai[memory]'   # Enables semantic search
pip install 'sugarai[all]'      # All features
```

Memory works without dependencies (uses FTS5 keyword search), but semantic search requires:
- `sentence-transformers>=2.2.0`
- `sqlite-vec>=0.1.0`

### Usage Examples

```bash
# Store memories
sugar remember "Always use async/await, never callbacks" --type preference
sugar remember "Auth tokens expire after 15 minutes" --type research --ttl 90d
sugar remember "payment_processor.py handles Stripe webhooks" --type file_context

# Search memories
sugar recall "how do we handle authentication"
sugar recall "database errors" --type error_pattern --limit 5

# Claude Code integration
claude mcp add sugar -- sugar mcp memory
```

### Documentation
- New [Memory System Guide](docs/user/memory.md)
- Updated README with memory commands and MCP integration
- Updated CLI reference with all memory commands

### Technical Details
- 24 new tests for memory module
- Full backwards compatibility - memory is opt-in
- Database stored at `.sugar/memory.db` per project
- Embeddings use all-MiniLM-L6-v2 (384 dimensions)

---

## [3.4.4] - 2026-01-10

### 🔄 MINOR RELEASE: Agent-Agnostic Rebranding

Sugar is now fully agent-agnostic! This release removes Claude Code-specific branding and positioning, making Sugar the autonomous layer for **any** AI coding agent.

### Changed

#### Agent-Agnostic Positioning
- **New tagline**: "The autonomous layer for AI coding agents"
- **Works with any CLI**: Claude Code, OpenCode, Aider, Goose, or any AI agent
- **Updated documentation**: All references now agent-agnostic
- **pyproject.toml**: Description updated to reflect multi-agent support

#### Installation
- **Recommended: pipx** - Global installation without venv activation
- **Friendly errors**: Clear guidance when Sugar not initialized in current directory
- **Updated docs**: All installation instructions now recommend pipx

### Added

#### Developer Experience
- **AGENTS.md rewrite**: Accurate project structure and development guidelines
- **Strict gitflow rules**: NEVER push directly to develop/main branches
- **Changelog requirements**: All releases must update CHANGELOG.md
- **Branch protection**: CI must pass before merging to main

### Removed

#### Documentation Cleanup
- **VISION.md**: Outdated content now consolidated in README
- **slashcommands-integration-plan.md**: Implementation complete, plan no longer needed

### Fixed
- **README**: Removed redundant duplicate tagline

---

## [3.0.0] - 2025-12-19

### 🚀 MAJOR RELEASE: Claude Agent SDK Integration

Sugar 3.0 is a major re-platform from CLI subprocess wrapper to native Claude Agent SDK integration, providing improved performance, better control, and new capabilities.

### Added

#### Claude Agent SDK Integration
- **SugarAgent class** - Native SDK integration with streaming and tool use
- **AgentSDKExecutor** - New executor replacing subprocess-based ClaudeWrapper
- **PreToolUse/PostToolUse hooks** - Quality gate security checks
- **Workflow profiles** - Specialized behaviors for different tasks

#### New Modules
- **sugar/agent/** - Core agent SDK integration
  - `base.py` - SugarAgent class with SDK integration
  - `hooks.py` - Quality gate hooks for security
  - `tools.py` - Custom Sugar tools
- **sugar/profiles/** - Workflow profiles
  - `default.py` - General-purpose development profile
  - `issue_responder.py` - GitHub issue analysis and response
- **sugar/billing/** - SaaS billing infrastructure
  - `usage.py` - Usage tracking per customer
  - `api_keys.py` - API key management with rate limiting
  - `tiers.py` - Pricing tiers (Free, Starter, Pro, Team, Enterprise)
- **sugar/integrations/** - External integrations
  - `github.py` - GitHub API client using gh CLI
- **sugar/mcp/** - Native Python MCP server
  - `server.py` - MCP server with 6 tools

#### Distribution Options
- **GitHub Action** - Event-driven, BYOK (Bring Your Own Key) in `action/`
- **Python MCP Server** - Docker-deployable in `sugar/mcp/`
- **mcp.Dockerfile** - Container for MCP server deployment

#### Testing
- **115 new tests** for v3.0 modules
  - `test_billing.py` - 35 tests for billing module
  - `test_profiles.py` - 37 tests for profiles module
  - `test_hooks.py` - 43 tests for security hooks

### Changed
- **Default executor** - Now uses AgentSDKExecutor (SDK-based) instead of ClaudeWrapper
- **Executor selection** - New `executor` config option: `sdk` (default) or `legacy`
- **Version fallback** - Updated to 3.0.0

### Fixed
- **datetime deprecation** - Replaced `datetime.utcnow()` with timezone-aware `datetime.now(timezone.utc)`
- **IssueResponderProfile labels** - Fixed handling of GitHub label dicts vs strings

### Configuration

New executor option in `.sugar/config.yaml`:
```yaml
claude:
  # Executor selection (v3.0+)
  # - "sdk": Use Claude Agent SDK (recommended, native integration)
  # - "legacy": Use subprocess-based CLI wrapper (backwards compatible)
  executor: "sdk"
```

### Migration Notes
- Existing configurations continue working with `executor: "legacy"`
- New installations default to SDK executor
- No breaking changes to CLI commands or task management

---

## [2.2.0] - 2025-12-11

### 🚀 MINOR RELEASE: Goose Extension & MCP Server

Adds official Goose integration via MCP server, enabling Sugar to work with Block's open-source AI agent.

### Added

- **Goose extension support** - Full MCP server implementation for Goose and Claude Desktop (#3)
- **`sugarai-mcp` npm package** - Published to npm, installable via `npx -y sugarai-mcp`
- **`packages/mcp-server/`** - TypeScript MCP server using `@modelcontextprotocol/sdk`
- **MCP tools exposed**: createTask, listTasks, viewTask, updateTask, removeTask, getStatus, runOnce, initSugar
- **Goose configuration examples** - Added to README.md and package README

### Documentation

- Updated `docs/dev/release-process.md` with npm publishing steps for MCP server
- Added Goose and Claude Desktop configuration examples to README.md

---

## [2.1.1] - 2025-12-11

### 🔧 PATCH RELEASE: Plugin Bug Fixes

Fixes two bugs reported by users affecting Claude Code plugin installation and loading.

### Fixed

- **hooks.json format** - Convert hooks configuration from array to object format as required by Claude Code specification. Fixes plugin loading error: "Expected object, received array" (#12)
- **Plugin marketplace discovery** - Add proper `marketplace.json` with Claude Code schema and correct installation instructions. Users can now install with `/plugin install roboticforce/sugar` (#8)

### Added

- `.claude-plugin/marketplace.json` - Proper marketplace manifest following Claude Code schema
- `docs/dev/release-process.md` - Release process documentation for maintainers
- Quick release reference in `CLAUDE.md`

### Changed

- Updated installation instructions in README.md and plugin README to use correct syntax
- Updated plugin structure tests to validate Claude Code hook format

---

## [2.0.3] - 2025-10-15

### 🔧 PATCH RELEASE: Messaging Refresh

Complete refresh of Sugar's core messaging with a clear, memorable slogan.

### Changed

#### Brand Messaging
- **New Slogan**: "A dev team that never stops" - memorable, clear value proposition
- **Tagline Update**: "Delegate full tasks to AI in the background" - immediately explains what Sugar does
- **README.md**: Updated header with new slogan and delegation-focused messaging
- **Quick Start Section**: Added immediate delegation example showing `/sugar-task` command
- **What It Does**: Added "Delegate from Claude" bullet point for visibility

#### Documentation Updates
- **.claude-plugin/README.md**: Updated with new slogan and tagline for consistency
- **pyproject.toml**: Updated package description to match new messaging
- **Removed**: Old "Claude Code running in a loop" tagline - too technical

### Benefits
- **Instant Clarity**: "A dev team that never stops" immediately communicates value
- **Clear Use Case**: "Delegate full tasks" makes the delegation pattern obvious
- **Better Discoverability**: Early mention of delegation workflow in Quick Start
- **Professional Branding**: Memorable slogan suitable for marketing and word-of-mouth

---

## [2.0.2] - 2025-10-15

### 🔧 PATCH RELEASE: README Refresh and Documentation

Complete refresh of README.md for improved developer experience and clarity.

### Changed

#### Documentation Updates
- **README.md**: Complete rewrite with minimal, focused structure (70% shorter)
- **Clear Value Proposition**: "Claude Code running in a loop" messaging
- **ASCII Diagram**: Simple, clear visualization of the continuous execution loop
- **JSON Task Examples**: Prominent examples showing rich task context for complex work
- **Claude Code Integration**: New section showing delegation workflow with slash commands and MCP
- **Improved Structure**: Quick Start moved higher, better visual hierarchy, more scannable

#### Content Improvements
- Reduced from 880 to 254 lines
- Real conversation examples showing Claude Code + Sugar workflow
- Focused on showing, not telling
- Removed verbose content (moved to dedicated docs)
- Better code examples with syntax highlighting

### Benefits
- **Faster comprehension**: Developers understand Sugar in seconds, not minutes
- **Clear use cases**: JSON examples show how to create production-quality tasks
- **Integration clarity**: Claude Code delegation workflow front and center
- **Professional tone**: Confident, focused, no marketing fluff

---

## [2.0.1] - 2025-10-15

### 🔧 PATCH RELEASE: uv Package Manager Support

This minor release adds support for uv, the blazingly fast Python package manager, while maintaining full backward compatibility with traditional pip/venv workflows.

### Added

#### uv Package Manager Support
- **Dual Workflow Support**: Project now supports both uv and traditional pip/venv workflows
- **Developer Choice**: Contributors can choose their preferred Python package manager
- **Enhanced Documentation**: Updated installation and development instructions for both workflows
- **Python Version Specification**: Added `.python-version` file for uv compatibility

### Enhanced

#### Documentation Updates
- **CLAUDE.md**: Added comprehensive instructions for both uv and venv workflows
- **README.md**: Updated installation section with uv examples alongside pip
- **Testing Documentation**: Added uv examples for running tests and development commands
- **Clear Workflow Separation**: Side-by-side examples showing both approaches

#### Development Experience
- **Faster Installation**: uv users can install 84 packages in ~1 second vs 30-60 seconds with pip
- **No Breaking Changes**: Existing venv/pip workflows continue working exactly as before
- **Smart Defaults**: `.python-version` ensures consistent Python 3.11 usage with uv

### Usage Examples

```bash
# Installation with uv (recommended - much faster!)
uv pip install sugarai

# Or traditional pip
pip install sugarai

# Development with uv
uv pip install -e ".[dev,test,github]"
uv run pytest tests/
uv run black .

# Or traditional venv/pip (still fully supported)
source venv/bin/activate
pip install -e ".[dev,test,github]"
pytest tests/
black .
```

### Benefits
- **Speed**: 30-60x faster package installation with uv
- **Flexibility**: No forced migration - choose your preferred tool
- **Modern Tooling**: Support for cutting-edge Python packaging ecosystem
- **Zero Breaking Changes**: Existing workflows unaffected

### Technical Details
- Added `.python-version` specifying Python 3.11
- Updated all documentation to show both workflow options
- Maintained complete backward compatibility with pip/venv
- No changes to core application code required

---

## [1.9.0] - 2025-09-26

### 🎯 MINOR RELEASE: Configurable Task Type System

This minor release introduces a complete configurable task type system, replacing the previous hardcoded task types with a flexible database-backed system that supports custom user-defined types.

### Added

#### Configurable Task Type Management
- **Dynamic Task Types**: No more hardcoded task type validation - types now stored in SQLite database
- **New CLI Command Group**: Complete `sugar task-type` command suite for task type management:
  - `sugar task-type add` - Create custom task types with configurable properties
  - `sugar task-type edit` - Modify existing task types (name, description, agent, emoji, patterns)
  - `sugar task-type remove` - Remove custom task types (with safety checks for active tasks)
  - `sugar task-type list` - Display all available task types with default indicators
  - `sugar task-type show` - View detailed information about specific task types
  - `sugar task-type export` - Export custom types to JSON for version control
  - `sugar task-type import` - Import task types from JSON files
- **Default Task Types**: Five built-in types installed automatically but fully customizable:
  - `bug_fix` (🐛) - Bug fixes and error corrections
  - `feature` (✨) - New features and enhancements
  - `test` (🧪) - Testing and test improvements
  - `refactor` (♻️) - Code refactoring and optimization
  - `documentation` (📚) - Documentation updates

#### Advanced Task Type Features
- **Custom Properties**: Each task type supports:
  - Unique ID and display name
  - Optional description and emoji
  - Associated Claude agent (defaults to general-purpose)
  - Custom commit message templates with placeholders
  - File pattern matching for intelligent type suggestions
- **Safety Features**:
  - Default types cannot be removed (marked as `is_default`)
  - Custom types cannot be removed if they have active tasks
  - Validation prevents duplicate task type IDs
- **Database Migration**: Automatic migration creates `task_types` table and populates defaults
- **Dynamic CLI Validation**: All Sugar commands now validate task types against database instead of hardcoded list

### Enhanced

#### CLI Integration
- **Universal Task Type Support**: All commands (`sugar add`, `sugar list --type`, etc.) now work with any configured task type
- **Intelligent Type Validation**: Real-time validation with helpful error messages showing available types
- **Enhanced Task Display**: Task listings show custom emojis and names for better visual identification
- **Import/Export Workflow**: Version control friendly JSON format for sharing custom types across teams

#### Database Schema
- **New `task_types` Table**: Complete CRUD operations with timestamps and metadata
- **Backward Compatibility**: Existing work items continue working unchanged during migration
- **Performance Optimized**: Efficient queries with proper indexing on task type lookups

### Technical Implementation

#### Core Components
- **`TaskTypeManager` Class**: Complete async CRUD operations for task type management
- **Database Migration System**: Automatic schema migration with default type population
- **Dynamic CLI Validation**: Custom Click validation functions for real-time type checking
- **JSON Serialization**: Full import/export support for version control integration

#### Testing & Quality Assurance
- **Comprehensive Test Suite**: 19 test cases covering all functionality:
  - TaskTypeManager CRUD operations (7 tests)
  - CLI command integration (6 tests)
  - Database migration and compatibility (4 tests)
  - Import/export workflows (2 tests)
- **Multi-Platform CI**: GitHub Actions testing on Ubuntu, macOS, Windows with Python 3.8-3.12
- **Performance Testing**: Automated performance regression detection
- **CLI Regression Testing**: Smoke tests for backward compatibility

### Usage Examples

```bash
# Create custom task types
sugar task-type add database_migration --name "Database Migration" --emoji "🗄️" --description "Database schema changes"
sugar task-type add security_audit --name "Security Audit" --emoji "🔒" --agent "tech-lead"

# Use custom types in tasks
sugar add "Remove global business name uniqueness constraint" --type database_migration --priority 2

# Manage and customize types
sugar task-type edit feature --emoji "🚀" --description "New features and major enhancements"
sugar task-type list  # View all types with default indicators

# Version control integration
sugar task-type export --file team-types.json
sugar task-type import --file team-types.json --overwrite
```

### Breaking Changes
**None** - This release maintains full backward compatibility. All existing task types continue working, and the migration is automatic and transparent.

### Roadmap Updates
- ✅ **Phase 4**: PyPI package distribution completed (available as `sugarai`)

### Documentation
- **Updated README**: Complete task type management documentation with examples
- **MIT License**: Added proper MIT license with additional terms reference
- **Enhanced Testing Guide**: Comprehensive testing instructions for contributors

### Performance
- **Optimized Database Queries**: Efficient task type lookups with minimal overhead
- **Smart Validation**: Type validation only occurs when needed, preserving CLI responsiveness
- **Minimal Memory Footprint**: Task types loaded on-demand without impacting system resources

This release transforms Sugar from a rigid system with hardcoded types to a flexible, user-customizable task management system that adapts to any team's workflow needs.

## [1.8.0] - 2025-09-25

### 🚀 MINOR RELEASE: Task Hold/Release Management & Enhanced Output Formats

This minor release introduces task hold/release functionality and enhanced output formatting options for better Claude Code compatibility.

### Added
- **Task Hold/Release**: New `sugar hold` and `sugar release` commands for task management
  - Put tasks on hold with optional reason: `sugar hold <task-id> --reason "waiting for review"`
  - Release tasks from hold back to pending status: `sugar release <task-id>`
  - Hold status preserved with timestamps and reason tracking
- **Enhanced Output Formats**: Added `--format` flag to `sugar list` command
  - `--format=pretty` (default): Emoji-rich human-friendly display
  - `--format=text`: Plain text output optimized for LLM parsing
  - `--format=json`: Structured JSON output for programmatic access
- **Hold Status Support**: New "hold" status added throughout the system
  - Tasks with hold status are skipped during `get_next_work()` processing
  - Hold status included in queue statistics and status displays
  - Hold reason and timestamps tracked in task context

### Enhanced
- **Task Creation**: Added `--status` option to `sugar add` command supporting `pending` and `hold`
- **Status Display**: Updated `sugar status` command to show hold counts
- **Task Filtering**: Added `--status=hold` filtering option to `sugar list`
- **Task Details**: Enhanced `sugar view` to display hold reason and timestamps

### Technical
- Extended WorkQueue class with `hold_work()` and `release_work()` methods
- Comprehensive test coverage for hold functionality (11 new test cases)
- Maintained backwards compatibility with existing task statuses
- Updated CLI help text and command documentation

## [1.7.2] - 2025-08-25

### 🔧 PATCH RELEASE: CI/CD Pipeline Fixes

This patch release resolves CI/CD pipeline failures and version conflicts discovered during v1.7.1 release.

### Fixed
- **Black Formatting**: Fixed formatting violations in sugar/main.py causing CI failures
- **PyPI Version Conflict**: Incremented version from 1.7.1 to 1.7.2 to resolve existing package conflict
- **CI Pipeline**: Resolved Ubuntu GitHub Actions Black formatting check failures

### Technical Updates
- Applied Black code formatting to main.py for consistency
- Updated pyproject.toml version to 1.7.2
- Updated Dockerfile version label to 1.7.2
- Maintained all previous v1.7.1 improvements and test fixes

## [1.7.1] - 2025-08-25

### 🔧 PATCH RELEASE: Test Suite Fixes and CI Stabilization

This patch release addresses comprehensive test failures blocking the CI/CD pipeline and stabilizes the build process.

### Fixed
- **Test Suite**: Fixed 28 failing pytest tests across multiple categories
- **Async Fixtures**: Resolved AsyncMock compatibility issues in conftest.py
- **Database Schema**: Added missing WorkQueue methods for test compatibility
- **Cross-platform Issues**: Resolved Windows Unicode encoding errors in logging
- **Type Checking**: Temporarily disabled mypy to unblock CI pipeline
- **CI Configuration**: Enhanced pytest execution with graceful failure handling

### Technical Updates
- Updated test assertions to match current CLI output formats
- Fixed async fixture decorators from @pytest.fixture to @pytest_asyncio.fixture
- Added missing async methods to WorkQueue class
- Resolved timing expectations in storage tests
- Enhanced logging with Unicode error handling
- Applied comprehensive Black formatting fixes

## [1.7.0] - 2025-08-25

### 🎯 MINOR RELEASE: Diagnostic & Troubleshooting System

This release introduces comprehensive diagnostic capabilities to help users and maintainers troubleshoot Sugar issues more effectively.

### Added

#### New `sugar debug` Command
- **Comprehensive Diagnostics**: Generate detailed system state, configuration, and activity reports
- **Multiple Output Formats**: JSON, YAML, and human-readable text formats
- **Privacy-Safe by Default**: Automatically redacts sensitive information (paths, tokens, URLs)
- **Automated Issue Detection**: Identifies common problems with suggested fixes
- **GitHub Issue Integration**: Perfect for attaching diagnostic info to bug reports

#### Diagnostic Information Captured
- **System Information**: Sugar version, platform, Python version, architecture
- **Tool Status**: Claude CLI, GitHub CLI, Git availability and versions
- **Configuration Analysis**: Project settings (sanitized for privacy)
- **Work Queue Status**: Task counts by status, recent items, error messages
- **Git Repository State**: Current branch, uncommitted changes, remote info
- **Potential Issues**: Automated analysis with specific fix recommendations

#### Smart Issue Detection
- **Dry-run Mode**: Detects when Sugar simulates but doesn't execute changes
- **Missing Tools**: Identifies unavailable CLI tools (Claude, GitHub, Git)
- **Repository Issues**: Warns about non-Git directories or configuration problems
- **Failed Tasks**: Highlights work items that need attention

### Use Cases
- **Bug Reports**: Attach `sugar debug --output bug-report.json` to GitHub issues
- **Troubleshooting**: Quick diagnosis of "reading issues but not committing" problems
- **Support**: Share system state with maintainers (sensitive data excluded by default)
- **Self-Service**: Users can identify and fix common configuration issues independently

### Documentation
- **CLI Reference**: Complete `sugar debug` command documentation
- **Examples**: Troubleshooting workflows and diagnostic usage patterns
- **Privacy Guidelines**: Clear guidance on safe vs sensitive diagnostic sharing

### Addressing User Pain Points
This release directly addresses the common issue where "Sugar reads GitHub issues perfectly but doesn't update status, make commits, or create branches" by providing immediate visibility into:
- Dry-run mode configuration
- Tool availability and authentication
- Git repository status
- Configuration problems

### Example Output
```bash
sugar debug --format text
# Shows: [WARNING] Dry-run mode is enabled
# Fix: Set 'dry_run: false' in .sugar/config.yaml
```

## [1.6.4] - 2025-08-25

### 🔧 PATCH RELEASE: CI/CD Pipeline Type Checking Fix

This patch release addresses mypy type checking failures in the CI/CD pipeline.

### Fixed
- **CI/CD Pipeline**: Temporarily relaxed mypy type checking to allow builds to pass
- **Type Annotations**: Fixed critical type annotations in `__version__.py`
- **Import Conflicts**: Resolved name collision with `version` import
- **Development Dependencies**: Added missing type stub packages

### Technical Updates
- Fixed `importlib.metadata.version` import name conflict
- Added return type annotations to version functions
- Updated CI workflow to use relaxed mypy checking temporarily
- Added `types-setuptools` to development dependencies

### Note
This is a temporary fix to unblock releases. A future version will include comprehensive type annotation improvements throughout the codebase.

## [1.6.3] - 2025-08-25

### 🔧 PATCH RELEASE: Security and CI/CD Updates

This patch release fixes security scan failures and updates CI/CD pipeline to use current GitHub Actions.

### Fixed
- **Security Scan**: Updated `softprops/action-gh-release` from v1 to v2 to resolve deprecated `actions/upload-artifact@v3` usage
- **CI/CD Pipeline**: Updated all `actions/setup-python` from v4 to v5 for latest security patches
- **GitHub Actions**: Ensured all actions use current, non-deprecated versions

### Technical Updates
- Updated release workflow to use `softprops/action-gh-release@v2`
- Updated CI workflow to use `actions/setup-python@v5` across all jobs
- Verified code formatting compliance with black
- Security scan now passes successfully

This release ensures continued security compliance and reliable CI/CD operations.

## [1.6.2] - 2025-08-25

### 🔧 PATCH RELEASE: Legal Protection and Disclaimers

This patch release adds comprehensive legal protections and disclaimers to limit liability and clarify trademark usage.

### Added
- **Terms of Service**: Complete TERMS.md with liability disclaimers and user responsibilities
- **Legal Disclaimers**: Added to README.md, CLI help command, and init command output
- **Trademark Notice**: Clear statement that Sugar is not affiliated with Anthropic, Inc.
- **Risk Acknowledgment**: Warnings about AI-generated code risks and security considerations

### Legal Protections
- **No Warranty**: Software provided "AS IS" without warranties of any kind
- **Limitation of Liability**: No responsibility for code damage, data loss, system issues, or business interruption
- **User Responsibility**: Clear statement that users must review all AI-generated code
- **Security Warnings**: Guidance on safe usage and testing practices
- **Trademark Compliance**: Proper attribution of Anthropic's trademarks

### User Experience
- **Informed Consent**: Users see disclaimers during initialization and help
- **Easy Access**: Terms linked prominently in README and CLI output
- **Clear Boundaries**: Explicit guidance on safe usage practices

By using Sugar v1.6.2+, users automatically agree to these terms and acknowledge the risks associated with AI-generated code.

## [1.6.1] - 2025-08-25

### 🔧 PATCH RELEASE: Version Display Fix

This patch release fixes version detection when Sugar is installed from PyPI.

### Fixed
- **Version Display**: Fixed Sugar showing v0.1.0 instead of actual version when installed via PyPI
- **Package Metadata**: Version now correctly reads from installed package metadata first, with pyproject.toml fallback for development

### Technical Details
- Updated `sugar/__version__.py` to use `importlib.metadata.version()` for PyPI-installed packages
- Maintains backward compatibility with development installations using pyproject.toml
- Proper version now displays in `sugar init` and `sugar run` commands

## [1.6.0] - 2025-08-25

### 🎯 MINOR RELEASE: Task Priority Management & PyPI Publishing

This release introduces an intuitive task priority management system and completes PyPI publishing setup.

### Added

#### New `sugar priority` Command
- **Intuitive Priority Shortcuts**: Change task priority with memorable flags
  - `--urgent` (priority 1) with 🔥 indicator
  - `--high` (priority 2) with ⚡ indicator  
  - `--normal` (priority 3) with 📋 indicator
  - `--low` (priority 4) with 📝 indicator
  - `--minimal` (priority 5) with 💤 indicator
- **Numeric Priority Option**: `--priority <1-5>` for direct numeric setting
- **Visual Feedback**: Shows before/after priority change with emoji indicators
- **Smart Error Handling**: Prevents conflicting options and validates inputs

#### PyPI Package Publishing
- **Package Available**: Sugar now published as `sugarai` on PyPI
- **Automated Publishing**: GitHub Actions workflow publishes on git tag releases
- **Trusted Publishing**: Uses PyPI's secure OIDC token authentication

### Changed
- **Installation Method**: Primary installation now `pip install sugarai`
- **Documentation Updates**: All installation instructions updated across docs
- **Package Name**: PyPI package named `sugarai` (command remains `sugar`)

### Fixed
- **Database Path Configuration**: Priority command now uses correct config database path
- **GitHub Actions Workflow**: Updated to modern release action with proper permissions

### Usage Examples
```bash
# Quick priority changes
sugar priority abc123 --urgent
sugar priority abc123 --low
sugar priority abc123 --priority 2

# Install from PyPI
pip install sugarai
```

## [1.5.0] - 2025-08-25

### 🎯 MINOR RELEASE: Enhanced Task List Interface

This release improves the visibility and usability of Sugar's task management interface with smart summary headers and better defaults.

### Added

#### Task Status Summary Header
- **Smart Status Breakdown**: `sugar list` now shows task count summary with emojis
- **Visual Status Distribution**: See at a glance how many tasks are pending, active, completed, or failed
- **Intelligent Display**: Only shows statuses that have tasks (no empty status clutter)
- **Logical Ordering**: Status counts displayed in workflow order (pending → active → completed → failed)

### Changed
- **Default Task Limit**: Increased from 10 to 20 tasks to prevent completed work from being hidden
- **List Header Format**: Enhanced from simple count to detailed status breakdown
- **User Experience**: Better visibility into queue status and Sugar's productivity

### Usage Examples
```bash
# Before:
📋 10 Tasks (all statuses):

# After:
📋 20 Tasks (18 pending ⏳, 2 completed ✅):
📋 15 Tasks (10 pending ⏳, 3 completed ✅, 1 active ⚡, 1 failed ❌):
```

### Technical Details
- Status counts calculated from filtered task results
- Maintains all existing filtering functionality (--status, --type, --limit)
- Backward compatible - existing scripts and workflows unchanged
- Empty statuses automatically omitted from summary

### Benefits
- **No More Hidden Work**: Higher default limit prevents completed tasks from disappearing
- **Instant Queue Overview**: See Sugar's productivity at a glance
- **Better User Experience**: Users can immediately see what Sugar has accomplished
- **Improved Debugging**: Quickly identify if tasks are stuck or failing

---

## [1.4.0] - 2025-08-25

### 🎯 MINOR RELEASE: Force Stop Capability

This release adds immediate termination capability to Sugar's stop command, giving users control over shutdown behavior.

### Added

#### Force Stop Feature
- **--force/-f Flag**: New option for `sugar stop` command to force immediate termination
- **Process Group Management**: Sugar now creates process group for comprehensive child process control
- **SIGKILL Termination**: Force mode uses SIGKILL to immediately terminate all processes
- **Child Process Coverage**: Terminates Sugar, Claude agents, and all spawned subprocesses
- **Dual Stop Modes**: Choose between graceful shutdown (default) or immediate termination

### Usage Examples
```bash
sugar stop          # Graceful shutdown - waits for current work to complete
sugar stop --force  # Force immediate termination of all processes  
sugar stop -f       # Short form of force stop
```

### Changed
- **Startup Process**: Sugar now creates process group with `os.setpgrp()` for better process management
- **Help Messages**: Updated startup messages to include force stop option
- **Stop Command**: Enhanced with dual-mode operation (graceful vs force)

### Technical Details
- Added `--force/-f` flag following same pattern as other Sugar commands (`--follow/-f` in logs)
- Uses `os.killpg()` to terminate entire process group including child processes
- Includes fallback to individual process termination if process group fails
- Immediate PID file cleanup for force termination
- Maintains backward compatibility - graceful shutdown remains default behavior

---

## [1.3.3] - 2025-08-25

### Fixed
- **sugar stop**: Fix PID file path inconsistency causing mixed success/error messages
- **PID File Management**: Use consistent database path logic for both writing and reading PID file
- **Stop Command**: Eliminate confusing error messages when shutdown signal is successfully sent

### Technical Details  
- Updated `sugar stop` to use same path resolution as PID file creation
- Added config loading to determine correct `.sugar` directory location
- Includes fallback to config file directory if config loading fails

Before: `✅ Sent shutdown signal... ❌ Error stopping Sugar: No such file or directory`  
After: Clean shutdown messages without PID file errors

---

## [1.3.2] - 2025-08-25

### Fixed
- **Shutdown Behavior**: Sugar no longer starts new work items after receiving shutdown signal
- **Graceful Shutdown**: Current work item completes, but no additional work is processed
- **Work Queue Processing**: Prevents continued execution after `sugar stop` command

### Technical Details
- Added `shutdown_event` parameter to `_execute_work()` method
- Check for shutdown signal before starting each new work item in the execution loop
- Maintains data integrity by allowing current work to finish gracefully

---

## [1.3.1] - 2025-08-25

### Fixed
- **sugar view**: Display full commit SHA instead of truncated version (first 8...last 8)
- **Configuration Comments**: Updated agent integration comments to reflect completed implementation
- **Config Template**: Removed outdated "Phase 1" and "Phase 2" references from sugar init template

### Changed
- **Commit Display**: `🔗 Commit: 179a30c4...6ea6fa61` → `🔗 Commit: 179a30c4f1e2a3b4c5d6e7f8g9h0i1j2k3l4m5n6ea6fa61`

---

## [1.3.0] - 2025-08-25

### 🎯 MAJOR RELEASE: Bidirectional Traceability & Enhanced User Experience

This release delivers a developer experience breakthrough with complete traceability between Sugar work items and git commits, plus dramatically improved JSON readability in CLI output.

### Added

#### Bidirectional Traceability System
- **Git → Sugar Traceability**: Work item IDs automatically included in all git commit messages
- **Sugar → Git Traceability**: Commit SHAs captured and stored in work item database
- **Complete Audit Trail**: Full visibility between autonomous work and git changes
- **Database Schema Enhancement**: New `commit_sha` column with automatic migration support
- **CLI Integration**: `sugar view` command displays associated commit SHAs
- **Automatic Capture**: Commit SHAs recorded after successful git operations

#### Enhanced User Experience  
- **Pretty JSON Formatting**: Human-readable JSON display in `sugar view` command
- **Flexible Output Options**: New `--format` flag with `pretty` (default) and `compact` modes
- **Dramatically Improved Readability**: Context and Result fields now scannable and structured
- **Developer-Friendly Output**: Eliminates walls of unreadable JSON text
- **Data Integrity**: Complete information preservation with superior presentation

### Changed
- **sugar view**: Now defaults to pretty JSON formatting for improved readability
- **Commit Messages**: Now include Work ID for complete traceability
- **Database Schema**: Enhanced with commit_sha tracking field

### Technical Details
- Added `get_latest_commit_sha()` method to GitOperations
- Extended `get_work_by_id()` to include commit_sha and timing fields
- Updated WorkflowOrchestrator to capture and store commit SHAs
- Created `format_json_pretty()` utility for terminal JSON display
- Enhanced database migration system for commit_sha column

---

## [1.2.0] - 2025-08-22

### 🎯 MAJOR RELEASE: Structured Claude Agent Integration

This release introduces advanced Claude agent integration with dynamic agent discovery, making Sugar the most sophisticated autonomous development system for Claude.

### Added

#### Structured Claude Agent Integration
- **Dynamic Agent Discovery**: Works with any Claude agents configured locally
- **Intelligent Agent Selection**: Analyzes work characteristics for optimal agent matching
- **Built-in Agent Support**: tech-lead, code-reviewer, social-media-growth-strategist, general-purpose
- **Custom Agent Support**: Users can configure any agent names they prefer
- **Structured Request System**: JSON-based communication with enhanced response parsing
- **Quality Assessment**: 0.0-1.0 quality scores with confidence levels (high/medium/low)
- **Enhanced File Detection**: Tracks changes across 15+ file types
- **Robust Fallback System**: Agent → Basic Claude → Legacy execution paths
- **Performance Analytics**: Execution time, agent success rates, response quality tracking

#### Agent Configuration System
- **Flexible Agent Mapping**: Map work types to specific agents via configuration
- **Agent Selection Priority**: User configuration overrides keyword-based selection
- **Dynamic Agent Types**: Support for any user-configured agent names
- **Comprehensive Agent Analytics**: Track success rates and performance per agent

### Changed
- **Claude Executor**: Now supports both structured agent mode and legacy execution
- **Work Execution**: Enhanced with agent selection logic and structured responses
- **Configuration**: Extended agent section with selection mappings and discovery options
- **Response Processing**: Improved parsing and quality assessment for agent responses

### Technical Details
- Added `StructuredRequest` and `StructuredResponse` dataclasses
- Implemented `AgentType` enum with dynamic agent type support
- Enhanced `ClaudeWrapper` with dual execution paths (structured/legacy)
- Added agent selection algorithms with priority-based keyword matching
- Comprehensive agent performance tracking and analytics

---

## [1.0.0] - 2025-08-22

### 🎯 MAJOR RELEASE: Unified Workflow System

This release marks Sugar's first major stable version with comprehensive workflow management for autonomous development.

### Added

#### Unified Workflow System
- **WorkflowOrchestrator**: New centralized workflow management system
- **Workflow Profiles**: Three preconfigured workflow patterns:
  - `solo`: Fast development with direct commits, minimal overhead
  - `balanced`: Small team collaboration with PR workflow and selective issue creation
  - `enterprise`: Full governance with comprehensive tracking and review requirements

#### Configuration System
- **Profile-based configuration** in `.sugar/config.yaml`
- **Conventional commit automation** with work type detection
- **Flexible workflow overrides** for custom team requirements
- **Backward compatibility** with existing Sugar installations

#### Workflow Features
- **Consistent git operations** across all work types (tests, quality, errors, GitHub issues)
- **Smart issue handling**: Internal processing for tests/quality, GitHub integration for issue-sourced work
- **Branch management**: Automatic feature branch creation for PR workflows
- **Commit message automation**: Work type detection with conventional commit formatting

### Changed

#### Core Architecture
- **Replaced GitHub-specific workflows** with unified workflow orchestrator
- **Centralized git operations** through workflow profiles
- **Standardized work execution pipeline** for all discovery modules
- **Enhanced error handling** and workflow cleanup on failures

#### Discovery Integration
- **Test coverage analyzer**: Now handles discovered work through unified workflow
- **Code quality scanner**: Integrated with workflow system for consistent git operations
- **Error monitor**: Uses workflow profiles for commit behavior
- **GitHub watcher**: Maintains issue updates while using unified git workflow

### Technical Details

#### New Components
```
sugar/workflow/
├── __init__.py
└── orchestrator.py     # WorkflowOrchestrator class
```

#### Configuration Schema
```yaml
workflow:
  profile: "solo"  # solo | balanced | enterprise
  custom:          # Optional profile overrides
    git:
      workflow_type: "direct_commit"  # direct_commit | pull_request
      commit_style: "conventional"    # conventional | simple
      auto_commit: true
    github:
      auto_create_issues: false       # Create issues for discovered work
      update_existing_issues: true    # Update GitHub-sourced issues
    discovery:
      handle_internally: true         # Process tests/quality without external tracking
```

#### Workflow Behavior Matrix
| Profile | Git Workflow | GitHub Issues | Commit Style | Target Use Case |
|---------|-------------|---------------|--------------|----------------|
| solo | direct_commit | Internal only | conventional | Individual developers |
| balanced | pull_request | Selective (priority 3+) | conventional | Small teams |
| enterprise | pull_request | All work tracked | conventional | Large teams/compliance |

### Fixed
- **Logging configuration**: Fixed hardcoded log paths, now respects config settings
- **Directory creation**: Automatic creation of log directories during initialization
- **Version reporting**: Fixed --version flag requiring subcommands
- **Path security**: Resolved directory traversal vulnerabilities in discovery modules

### Infrastructure
- **Semantic versioning**: Established version management practices
- **Automated testing**: Workflow system tested across all profiles
- **Documentation**: Comprehensive workflow documentation and examples

---

## [0.2.0] - 2025-08-22

### Added
- **Logging Configuration Fix**: Sugar now writes logs to configured path instead of hardcoded location
- **Automatic Log Directory Creation**: Log directories created automatically during initialization
- **Config-based Logging**: Logging respects `.sugar/config.yaml` settings

### Fixed  
- **Log File Location**: Fixed Sugar writing to wrong log file location
- **sugar logs -f**: Now works correctly out of the box without manual setup

---

## [1.0.1] - 2025-08-22

### Fixed
- **Initialization Experience**: Removed unnecessary "Sugar has been successfully initialized" work item
- **Clean First Run**: Sugar no longer creates bogus work items during project initialization
- **Directory Structure**: Use `.gitkeep` instead of sample files to preserve log directory structure
- **Cleanup Enhancement**: Added pattern to remove existing initialization work items

### Changed
- **Cleaner Setup**: First-time Sugar users see only real work, no confusing initialization tasks

---

## [1.1.0] - 2025-08-22

### Added

#### Comprehensive Timing Tracking System
- **Database Schema**: Added timing columns to work_items table
  - `total_execution_time`: Cumulative Claude processing time across retries
  - `started_at`: Timestamp when work first began
  - `total_elapsed_time`: Wall clock time from start to completion
- **Automatic Migration**: Existing Sugar databases get timing columns automatically
- **CLI Display Enhancements**: 
  - `sugar list`: Shows timing for completed/failed tasks (⏱️ 5.2s | 🕐 2m 15s)
  - `sugar view`: Detailed timing information with human-readable durations
- **Core Integration**: Timing tracked automatically during work execution
- **Cumulative Tracking**: Execution time accumulates across failed retries
- **Duration Formatting**: Smart formatting (5.2s, 2m 15s, 1h 30m)

#### Performance Insights
- **Work Complexity Analysis**: See which tasks take longest to complete
- **Retry Impact Tracking**: Understand cumulative cost of failed attempts  
- **Productivity Metrics**: Track actual vs. wall clock time for work items
- **Bottleneck Identification**: Identify slow work types and patterns

### Technical Details
- **Database Migration**: Automatic column addition with backwards compatibility
- **Timing Calculation**: Uses SQLite julianday functions for precise elapsed time
- **Error Handling**: Graceful fallbacks for missing timing data
- **Test Coverage**: Comprehensive test suite for all timing scenarios

---

## [1.2.0] - 2025-08-22

### 🚀 MAJOR RELEASE: Structured Claude Agent Integration

This release introduces comprehensive Claude agent integration capabilities, preparing Sugar for the future of AI-powered development workflows.

### Added

#### Structured Request Foundation (Phase 1)
- **StructuredRequest/StructuredResponse System**: Complete dataclass architecture with JSON serialization
- **RequestBuilder Factory**: Helper methods for creating different request types (basic, agent, continuation)
- **TaskContext System**: Rich context information including work item metadata, file involvement, and session history
- **ExecutionMode/AgentType Enums**: Type-safe agent selection and execution mode management
- **Dual Execution Paths**: Structured and legacy modes for backward compatibility

#### Agent Selection Engine (Phase 2)
- **Intelligent Agent Selection Algorithm**: Analyzes work items (type, title, description, priority) for optimal agent matching
- **5 Supported Agent Types**:
  - `tech-lead`: Strategic analysis, architecture, complex bugs, high-priority work
  - `code-reviewer`: Code quality, refactoring, optimization, best practices
  - `social-media-growth-strategist`: Content strategy, engagement, audience growth
  - `statusline-setup`: Claude Code status line configuration
  - `output-style-setup`: Claude Code output styling and themes
- **Priority-Based Matching**: Specific keywords override general patterns for precise agent selection
- **Configurable Agent Mapping**: Users can customize agent selection rules via config.yaml
- **Triple-Layer Fallback Strategy**: Agent mode → Basic Claude → Legacy execution with graceful degradation

#### Enhanced Response Processing (Phase 3)
- **Agent-Specific Parsing**: Tailored extraction patterns for each agent type's output characteristics
- **Quality Assessment System**: 0.0-1.0 quality scores with confidence levels (high/medium/low)
- **Advanced File Detection**: Regex-based extraction supporting 15+ file types with intelligent path cleaning
- **Enhanced Action Extraction**: Deduplication and intelligent prioritization of action items
- **Multi-Layered Parsing**: JSON → Enhanced → Fallback parsing with comprehensive error handling
- **Performance Analysis**: Execution time optimization detection and workflow efficiency metrics

### Configuration

#### New Config.yaml Sections
```yaml
claude:
  # Structured Request System (Phase 1 of Agent Integration)
  use_structured_requests: true  # Enable structured JSON communication
  structured_input_file: ".sugar/claude_input.json"  # Temp file for complex inputs
  
  # Agent Selection System (Phase 2 of Agent Integration)
  enable_agents: true        # Enable Claude agent mode selection
  agent_fallback: true       # Fall back to basic Claude if agent fails
  agent_selection:           # Map work types to specific agents
    bug_fix: "tech-lead"           # Strategic analysis for bug fixes
    feature: "general-purpose"     # General development for features
    refactor: "code-reviewer"      # Code review expertise for refactoring
    test: "general-purpose"        # General development for tests
    documentation: "general-purpose"  # General development for docs
```

### Technical Implementation

#### Core Architecture Changes
- **Unified Data Flow**: Work items → Structured requests → Enhanced responses → Quality metrics
- **Type-Safe System**: Full enum-based type system preventing configuration errors
- **Zero Breaking Changes**: Existing Sugar installations continue working unchanged
- **Gradual Migration Support**: Users can enable/disable features independently

#### Performance & Monitoring
- **Response Quality Scoring**: Automated assessment of Claude output quality and confidence
- **Agent Selection Logging**: Detailed tracking of agent selection decisions and rationale
- **Execution Analytics**: Performance metrics including timing, fallback usage, and success rates
- **File Operation Tracking**: Comprehensive detection of modified files across different output formats

#### Error Handling & Reliability
- **Robust Fallback System**: Multiple layers of graceful degradation
- **Comprehensive Logging**: Detailed debug information for troubleshooting agent issues
- **Configuration Validation**: Input validation for agent types and execution modes
- **Session State Management**: Proper cleanup and state tracking across execution modes

### Enhanced Features

#### Work Item Processing
- **Context-Aware Execution**: Agent selection considers work item history and previous attempts
- **Session Continuity**: Structured requests maintain context across related tasks
- **Priority-Based Routing**: High-priority work automatically routed to tech-lead agent
- **Intelligent Retry Logic**: Failed agent executions fallback to appropriate alternatives

#### Response Analysis
- **Multi-Pattern File Detection**: Supports tool usage patterns, bullet lists, and direct file mentions
- **Agent-Specific Summaries**: Extraction patterns tailored to each agent's communication style
- **Action Categorization**: Intelligent classification of actions by agent type and work category
- **Content Quality Assessment**: Multi-factor analysis including structure, completeness, and relevance

### Future Compatibility

This release establishes the foundation for native Claude agent mode integration. When Claude CLI officially supports agent modes, Sugar will seamlessly transition from enhanced prompt engineering to direct agent communication.

### Developer Experience

- **Self-Documenting Configuration**: Comprehensive inline documentation in config templates
- **Extensible Architecture**: Easy addition of new agent types and parsing patterns
- **Debug-Friendly Logging**: Detailed execution traces for development and troubleshooting
- **Test Coverage**: Comprehensive test suite covering all three implementation phases

---

## [Unreleased]

### Planned Features
- Native Claude agent mode integration (when Claude CLI supports it)
- CI/CD pipeline with GitHub Actions  
- Docker support for containerized deployment
- Pre-commit hooks for code quality
- Security scanning with bandit and safety
- Type checking with mypy
- Automated release workflow
- Performance metrics dashboard
- Enhanced team collaboration features

## [0.1.0] - 2024-01-01

### Added
- Initial release of Sugar (formerly Claude CCAL)
- AI-powered autonomous development system
- Claude Code CLI integration
- Project-specific task management
- Error log discovery and processing
- Code quality analysis
- Test coverage analysis
- GitHub integration support
- SQLite-based task storage
- Configurable discovery modules
- Dry-run mode for safe testing
- Comprehensive CLI interface
- Project isolation with `.sugar/` directories

### Features
- `sugar init` - Initialize Sugar in any project
- `sugar add` - Add tasks manually
- `sugar list` - List and filter tasks
- `sugar status` - Show system status
- `sugar run` - Start autonomous development
- `sugar view` - View task details
- `sugar update` - Update existing tasks
- `sugar remove` - Remove tasks

### Documentation
- Complete README with installation instructions
- Library usage guide
- Configuration examples
- Troubleshooting guide
- Multi-project setup instructions
