# ACP harness findings (spec #336)

**Status: not verified. No real run yet.** The owner fills this note after spec #336 is merged, using the smoke test. Nothing below has been observed.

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
| Config option categories (model, reasoning level) | Not verified | Not verified | Not verified |
| Bypass mode ids | Not verified | Not verified | Not verified |
| Token usage in `session/prompt` result | Not verified | Not verified | Not verified |
| Cancel behavior (`session/cancel`) | Not verified | Not verified | Not verified |
| Unauthenticated error code | Not verified | Not verified | Not verified |
| Rate-limit error code | Not verified | Not verified | Not verified |
| Additional-directory support | Not verified | Not verified | Not verified |
| Adapter version reporting (`agentInfo`) | Not verified | Not verified | Not verified |
| Process exit behavior | Not verified | Not verified | Not verified |

Which `hive` MCP entry wins (global install vs `session/new`): Not verified. The smoke test passes a `runId` of `acp-smoke-session-new` to the `session/new` entry, so the owner can see which entry answered.

## Not verified

- Linux and macOS startup of the harnesses and of `hive-mcp`.
- Every row above.

## Contradictions with spec #336

None recorded. Any contradiction found during the real run goes to the human, not into this note as a guess.
