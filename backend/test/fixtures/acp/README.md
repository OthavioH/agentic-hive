# ACP fixtures

## Real captures

`captures/*.jsonl` are sanitized captures of real turns on Windows, 2026-12-26
(ticket #586), with `claude-agent-acp` 0.117.1, `codex-acp` 2.16.0 and
`agy acp` 1.6.4. The file name says the harness and the scenario;
`docs/research/acp-harness-findings.md` explains the shapes.

They are new files, not replacements: the three synthetic files below must also
cover a `plan` update and the Hive `report_result`, which these turns did not
produce.

They follow [Sanitizing](#sanitizing), with these differences:

- `_meta` is kept, because the extensions live there, but only for a fixed list
  of keys. Account, quota and rate limit data is dropped.
- Each file starts at the first `session/prompt`. Setup, configuration and
  status messages are left out, so response ids may start above 1.
- Session, message, tool call and task ids are replaced (`sess-1`, `call-1`),
  and the temporary folder is `<tmp>`.
- The MCP server is a stub named `probe`.

## Synthetic files

**SYNTHETIC. Not captured from a real run.** `antigravity.jsonl`,
`claude_code.jsonl` and `codex.jsonl` were built on 2026-11-29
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
