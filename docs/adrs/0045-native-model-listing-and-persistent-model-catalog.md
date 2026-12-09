---
status: accepted
---

# Native Model listing first, and a persistent Model catalog

ADR 0036 reads every **Model catalog** through one ACP probe (`session/new`, then `session/set_config_option` on each model) and keeps the result in memory until the backend restarts. Measured on 2026-12-08, that probe takes about 17 s for Claude Code (8 s in `session/new`, 7 s setting 14 models one by one, each of which calls the vendor API) and about 10 s for Antigravity (almost all in `session/new`). The cost is paid again after every backend restart, the first time each harness is opened, and after a transient failure, which the in-memory cache keeps until the user refreshes. Each harness also has a cheaper way to list its models:

| Harness | Native listing | Measured | Effort levels |
|---|---|---|---|
| Claude Code | `claude -p --input-format stream-json --output-format stream-json --verbose --strict-mcp-config --settings '{"disableAllHooks":true}'`, with one `control_request` of subtype `list_models` on stdin. No prompt, no API turn. | 1.6 s | Per model (`supportedEffortLevels`) |
| Antigravity | `agy models`: one `<id>\t<name>` line per model and level | 2.4 s | As id suffixes (`gemini-4-neon-high`) |
| Codex | `codex app-server`, then JSON-RPC `initialize`, `initialized` and `model/list` | 0.6 s | Per model (`supportedReasoningEfforts`) |

The model ids and level ids match the ones the ACP adapters accept. The ACP probe adds a `default` level for Claude Code, which the UI already shows as "Default". The Codex `model/list` leaves out hidden models that ACP reports. That is acceptable, because hidden models are not meant to be picked.

This ADR supersedes the "One discovery mechanism" and "Caching" bullets of ADR 0036, and the sentence in its Consequences about the cost of each probe. The rest of ADR 0036 stands.

## Decision

- **Native listing first, ACP probe as fallback.** Each harness node type lists its Model catalog with its native listing (table above). The ACP probe runs only when the native listing fails: the executable is missing, the CLI is too old to answer, the output does not parse, or the listing times out (15 s). For Claude Code the native listing uses the same `claude` executable that headless mode uses. Gemini CLI still has no Model catalog.
- **A catalog without the ACP adapter.** The native listings do not need `claude-agent-acp` or `codex-acp`. When the adapter is missing but the native listing works, the harness has a Model catalog, and headless mode passes the chosen ids to the CLI unchanged. When both the native listing and the ACP probe are unavailable, the behavior of ADR 0036 applies (free text with a reason).
- **Antigravity level parsing.** A line of `agy models` is an Effort variant only when its id ends in `-<level>`, `<level>` is one of `minimal`, `low`, `medium`, `high`, `xhigh`, `max`, and its name ends in the same level in parentheses (`(High)`). Variants are grouped under the id without the suffix, and the model name is the name without the parentheses. Other well-formed lines are models without levels (for example `gemini-pro-orchestrator-neon\tOrchestrator (Neon)`). Malformed lines are ignored. The native listing does not report a default model. With no valid line, the ACP probe runs.
- **Effort on demand in the ACP fallback.** The ACP probe no longer sets every model. It returns the models from `session/new` with the levels of the default model only. The levels of another model are probed when that model is selected, through a separate endpoint, and the result is added to the saved catalog.
- **Persistent catalog.** The backend saves each harness's Model catalog in SQLite (one row per harness node type), with the time it was read, its source (`native`, `acp` or `session`) and a fingerprint of the harness executable (resolved path, modification time and size). A saved catalog is fresh for 6 hours. A stale catalog is still served at once, and a background listing replaces it.
- **Invalidation.** A saved catalog is listed again when it is older than 6 hours, when the user presses refresh, or when the executable fingerprint changes. A change of signed-in account is not tracked: the 6-hour limit and the refresh button cover it.
- **Failures.** A failed listing never replaces a saved catalog: the saved one keeps being served, and the failure is logged. When nothing is saved, the failure is kept in memory only, for 30 seconds, and the next read after that lists again.
- **Reads never wait on a saved catalog.** `GET /api/v1/model-catalog` answers at once when a catalog is saved, and says whether it is stale and whether a listing is running. When nothing is saved, it waits up to 15 s for the listing, then answers that a listing is in progress. Every listing that changes a saved catalog is broadcast as a `modelCatalog.changed` WebSocket event.
- **Prewarm.** After the backend starts, it lists the catalog of each installed harness whose saved catalog is missing or stale, one harness at a time.
- **Live sessions feed the catalog.** The `session/new` of a chat or workflow run in ACP mode reports the models and the levels of the current model. That report is saved only when no catalog is saved or the saved one came from the ACP fallback. Over a catalog from a native listing, it only fills in levels that were not known yet.
- **Adapter detection is cached for the fallback.** The ACP fallback reuses the last adapter detection (`<adapter> --version`) while the adapter's executable fingerprint is unchanged, and allows that check 10 s instead of 4 s.

## Consequences

- After the first listing, the Model and Effort menus open with no wait, including after a restart. The first listing takes about 2 s instead of 10 to 17 s.
- The catalog can be up to 6 hours out of date (for example, a model the vendor just released) until the user presses refresh.
- The native listings depend on CLI behavior that the vendors do not document (`list_models`, the `agy models` text format). The ACP probe stays as the fallback for when they change.
- Claude Code no longer calls the vendor API once per model to build its catalog.
- The Codex catalog leaves out hidden models that the ACP probe used to show. They can still be typed in a workflow file or by the `hive` MCP tools.
