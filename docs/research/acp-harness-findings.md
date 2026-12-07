# ACP harness findings (spec #336)

**Status: partly verified.** Only the config option row was observed, through a manual `initialize` + `session/new` + `session/set_config_option` probe on Windows on 2026-12-02 (no prompt turn). The owner fills in the other rows with the smoke test.

Run command (owner only, after #336 is merged):

```
cd backend
HIVE_ACP_SMOKE=1 dart test --run-skipped -t acp_smoke test/integration/acp/acp_smoke_test.dart
```

The run rewrites `backend/test/fixtures/acp/<harness>.jsonl`. Review `git diff` before committing, then fill the table.

## Findings

| Finding | Antigravity (`agy acp`) | Claude Code (`claude-agent-acp`) | Codex (`codex-acp`) |
|---|---|---|---|
| Permission payloads and tool identification | Not verified | Not verified | Not verified |
| Whether Hive MCP calls ask for permission | Not verified | Not verified | Not verified |
| Native question requests (`elicitation/create`) | Not verified | Not verified | Not verified |
| Update shapes (`plan`, `tool_call`, `tool_call_update`, chunks) | Not verified | Not verified | Not verified |
| Config option categories (model, reasoning level) | agy 1.5.22: `model` (category `model`) lists families (`gemini-4-neon`, `gemini-4-carbon`, `gemini-4-hydrogen`, orchestrators, `claude-opus-5-5`, `claude-sonnet-5-5`); `thought_level` (category `thought_level`) lists per-model levels (Neon/Hydrogen `low..xhigh`, Carbon/Claude `low..high`, Orchestrator none: the option disappears). Setting a legacy suffixed id (`gemini-4-neon-medium`) is accepted and sets family + level. agy 1.5.25 (2026-12-07): 8 models including `gemini-pro-orchestrator-neon`, `gemini-pro-orchestrator`, `gemini-pro-orchestrator-argon` (no levels); Neon/Hydrogen `low..xhigh` (`xhigh` label `"Extra"`), Carbon/Claude `low..high`. | `claude-agent-acp` 0.113.0 (2026-12-07): `model` lists 14 models (`default, opus, sonnet, fable, haiku, claude-fable-5-1, claude-haiku-4-5-20251001, claude-sonnet-5, claude-opus-5, claude-fable-5, claude-opus-4-8, claude-opus-4-7, claude-opus-4-6, claude-sonnet-4-6`). `effort` (category `thought_level`): `claude-haiku-4-5-20251001` has none; `claude-opus-4-6` and `claude-sonnet-4-6` offer `default, low, medium, high, max` (no `xhigh`); the rest offer `default, low, medium, high, xhigh, max`. Also exposes category `speed` (`fast`: off/on), ignored by the probe. Setting `claude-fable-5-1` or `claude-fable-5` returns `-32603` (`"Internal error"`, `data.details`: `"API error: 429 Usage credits are required for this model · model not changed"`). | `codex` `model` lists `gpt-6.1-sol, gpt-6-luna, gpt-5.6-terra, gpt-5.6-luna`; no level option until a model is set, then `reasoning_effort` (category `thought_level`) appears (terra: `low..max, ultra`). Bracketed ids like `gpt-6-luna[high]` are rejected (`-32602`). `codex-acp` 2.12.1 (2026-12-07): lists `gpt-6.1-sol` (the model in `~/.codex/config.toml`, no levels), `gpt-6-luna`, `gpt-5.6-luna` (`low..max`), and drops `gpt-5.6-terra`. `gpt-6.1-sol` is listed only while it is the current model and disappears from `model` once another model is set. Unstable `models.availableModels` still uses bracketed ids (`gpt-6-luna[low]`). |
| Bypass mode ids | Not verified | Not verified | Not verified |
| Token usage in `session/prompt` result | Not verified | Not verified | Not verified |
| Cancel behavior (`session/cancel`) | Not verified | Not verified | Not verified |
| Unauthenticated error code | Not verified | Not verified | Not verified |
| Rate-limit error code | Not verified | Not verified | Not verified |
| Additional-directory support | Not verified | Not verified | Not verified |
| Adapter version reporting (`agentInfo`) | Not verified | Not verified | Not verified |
| Process exit behavior | Not verified | Not verified | Not verified |

Which `hive` MCP entry wins (global install vs `session/new`): Not verified. The smoke test passes a `runId` of `acp-smoke-session-new` to the `session/new` entry, so the owner can see which entry answered.

The probe keeps a model whose `set_config_option` fails (non-auth) with no levels.

## Not verified

- Linux and macOS startup of the harnesses and of `hive-mcp`.
- Every row above.

## Contradictions with spec #336

None recorded. Any contradiction found during the real run goes to the human, not into this note as a guess.
