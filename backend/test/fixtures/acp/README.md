# ACP fixtures

**SYNTHETIC. Not captured from a real run.** These files were built on 2026-11-29
from the Agent Client Protocol specification and the generic message shapes
that `packages/acp_client` already parses. No harness was started to produce
them. Adapter-specific names (agent names, tool titles such as
`mcp__hive__report_result`, config option values) are guesses, and the
`agy acp` shapes are generic because that adapter has little public
documentation.

Sources:

- ACP spec, via Context7 `/agentclientprotocol/agent-client-protocol`:
  `session/prompt`, `session/request_permission` (`toolCall`, `options` with
  `allow_once` / `allow_always` / `reject_once` / `reject_always`, outcome
  `selected` / `cancelled`).
- `packages/acp_client/lib/src/acp_types.dart` for the field names the client reads.
- Config options mirror the 2026-12-02 probe in `docs/research/acp-harness-findings.md`.
- Adapter READMEs (`claude-agent-acp`, `codex-acp`) were not fetched for this
  synthetic version.

## Line format

One JSON object per line:

```json
{"direction":"incoming","message":{"jsonrpc":"2.0","id":1,"result":{}}}
```

- `direction` is `incoming` (written by the agent) or `outgoing` (written by
  the client). It mirrors `AcpRawLine.direction.name`.
- `message` is the JSON-RPC 2.0 object as it appears on the wire.
- Request and response ids correlate across the file.

## Sanitizing

Lines are written through `sanitizeAcpCaptureLine` (`test/unit/acp/acp_capture.dart`):
no `_meta` keys, no `available_commands_update` or `user_message_chunk`, prompt
text is `<prompt>`, MCP env values are `<redacted>`, and workspace and home
paths are `<workspace>` and `<home>`.

## Replacing with a real capture

The owner replaces these files by running the smoke test after spec #336 is
merged:

```
cd backend
HIVE_ACP_SMOKE=1 dart test --run-skipped -t acp_smoke test/integration/acp/acp_smoke_test.dart
```

Review `git diff` on these files before committing. Then update this README
and the findings note in `docs/research/acp-harness-findings.md`.
