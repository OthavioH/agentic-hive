# ACP harness findings (spec #336)

**Status: partly verified.** The config option row comes from probes on 2026-12-02 and 2026-12-07. The other verified facts come from short real turns on Windows on 2026-12-26 (ticket #586) with `claude-agent-acp` 0.117.1 (Claude Code 2.1.341, model `haiku`), `codex-acp` 2.16.0 (Codex 0.177.4, `gpt-6-luna`, low) and `agy acp` 1.6.4 (`gemini-4-hydrogen`, low). Rows that say "Not verified" are still open.

Run command (owner only, after #336 is merged):

```
cd backend
HIVE_ACP_SMOKE=1 dart test --run-skipped -t acp_smoke test/integration/acp/acp_smoke_test.dart
```

The run rewrites `backend/test/fixtures/acp/<harness>.jsonl`. Review `git diff` before committing, then fill the table.

## Findings

| Finding | Antigravity (`agy acp`) | Claude Code (`claude-agent-acp`) | Codex (`codex-acp`) |
|---|---|---|---|
| Permission payloads and tool identification | `toolCall` has `name` (`run_command`, `call_mcp_tool`) and `rawInput`; options `allow` (`allow_once`), `deny` (`reject_once`) | `toolCall` has `name` (`Bash`, `mcp__<server>__<tool>`), `rawInput`, `title`, `kind`; options `allow-once`, `allow-with-updates` (`allow_always`), `reject`. With the `air` capability `name` and `kind` are missing | No permission request was seen: the owner's config reviews actions automatically and shows each review as a tool call `guardian_assessment:<id>` |
| Whether Hive MCP calls ask for permission | Yes for a session MCP server (stub, mode `default`) | Yes for a session MCP server (stub, mode `default`) | Reviewed by the automatic reviewer, not the client |
| Native question requests (`elicitation/create`) | Yes, see [Form requests](#form-requests) | Yes, see [Form requests](#form-requests) | Yes, but asynchronous, see [Form requests](#form-requests) |
| Update shapes (`plan`, `tool_call`, `tool_call_update`, chunks) | See [Tool calls](#tool-calls); `plan` not seen | See [Tool calls](#tool-calls); `plan` not seen | See [Tool calls](#tool-calls); `plan` not seen |
| Config option categories (model, reasoning level) | agy 1.5.22: `model` (category `model`) lists families (`gemini-4-neon`, `gemini-4-carbon`, `gemini-4-hydrogen`, orchestrators, `claude-opus-5-5`, `claude-sonnet-5-5`); `thought_level` (category `thought_level`) lists per-model levels (Neon/Hydrogen `low..xhigh`, Carbon/Claude `low..high`, Orchestrator none: the option disappears). Setting a legacy suffixed id (`gemini-4-neon-medium`) is accepted and sets family + level. agy 1.5.25 (2026-12-07): 8 models including `gemini-pro-orchestrator-neon`, `gemini-pro-orchestrator`, `gemini-pro-orchestrator-argon` (no levels); Neon/Hydrogen `low..xhigh` (`xhigh` label `"Extra"`), Carbon/Claude `low..high`. | `claude-agent-acp` 0.113.0 (2026-12-07): `model` lists 14 models (`default, opus, sonnet, fable, haiku, claude-fable-5-1, claude-haiku-4-5-20251001, claude-sonnet-5, claude-opus-5, claude-fable-5, claude-opus-4-8, claude-opus-4-7, claude-opus-4-6, claude-sonnet-4-6`). `effort` (category `thought_level`): `claude-haiku-4-5-20251001` has none; `claude-opus-4-6` and `claude-sonnet-4-6` offer `default, low, medium, high, max` (no `xhigh`); the rest offer `default, low, medium, high, xhigh, max`. Also exposes category `speed` (`fast`: off/on), ignored by the probe. Setting `claude-fable-5-1` or `claude-fable-5` returns `-32603` (`"Internal error"`, `data.details`: `"API error: 429 Usage credits are required for this model · model not changed"`). | `codex` `model` lists `gpt-6.1-sol, gpt-6-luna, gpt-5.6-terra, gpt-5.6-luna`; no level option until a model is set, then `reasoning_effort` (category `thought_level`) appears (terra: `low..max, ultra`). Bracketed ids like `gpt-6-luna[high]` are rejected (`-32602`). `codex-acp` 2.12.1 (2026-12-07): lists `gpt-6.1-sol` (the model in `~/.codex/config.toml`, no levels), `gpt-6-luna`, `gpt-5.6-luna` (`low..max`), and drops `gpt-5.6-terra`. `gpt-6.1-sol` is listed only while it is the current model and disappears from `model` once another model is set. Unstable `models.availableModels` still uses bracketed ids (`gpt-6-luna[low]`). |
| Bypass mode ids | None in `mode` (`default`, `accept-edits`, `auto`, `plan`) | `bypassPermissions` | `agent-full-access` |
| Token usage in `session/prompt` result | `usage` present, see [Compaction and context use](#compaction-and-context-use) | `usage` present; all zeros after an adapter command | `usage` present; `null` after an adapter command |
| Cancel behavior (`session/cancel`) | Not verified | Not verified | Not verified |
| Unauthenticated error code | Not verified | Not verified | Not verified |
| Rate-limit error code | Not verified | Not verified | Not verified |
| Additional-directory support | `additionalDirectories` and `--add-dir`, both used in a real session | Advertised, not used | Advertised, not used |
| Adapter version reporting (`agentInfo`) | `{"name":"Antigravity ACP Server","version":"1.6.4"}` | `{"name":"@agentclientprotocol/claude-agent-acp","title":"Claude Agent","version":"0.117.1"}` | `{"name":"@agentclientprotocol/codex-acp","title":"Codex","version":"2.16.0"}` |
| Process exit behavior | Not verified | Not verified | Not verified |

Which `hive` MCP entry wins (global install or `session/new`): see [MCP servers](#mcp-servers).

The probe keeps a model whose `set_config_option` fails (non-auth) with no levels.

## Measured turns (2026-12-26, ticket #586)

Each fact below was seen in a real session unless it says "from the adapter code" or "documented". The sanitized captures are in `backend/test/fixtures/acp/captures/`. MCP facts use a small stub stdio server named `probe`.

### Limits on a blocked MCP call

This is what happens to an unanswered `ask_human`.

| | Default limit seen | What the agent does then | What lifts it | Verified up to |
|---|---|---|---|---|
| Claude Code | None within 170 s | Waited for the answer | Idle limit (documented: 30 min on stdio): `CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT=0` on the process, or a per-server `timeout` | 690 s with the variable, 200 s with `timeout` |
| Codex | 300 s | Call fails (`timed out awaiting tools/call after 300s`), the turn goes on | `tool_timeout_sec` **and** `direct_only_tool_namespaces`, both through `CODEX_CONFIG` | 400 s with both |
| Antigravity | 180 s | Call fails (`timed out after 3m0s: context deadline exceeded`), the turn goes on | `timeoutSeconds: -1` in an `mcp_config.json` entry | 690 s |

Codex and Antigravity send `notifications/cancelled` to the MCP server when they give up.

#### Claude Code

- The 2 minute move to the background did **not** happen in an ACP session. The [documentation](https://code.claude.com/docs/en/mcp) says calls in non-interactive mode stay in the foreground unless `CLAUDE_AUTO_BACKGROUND_TASKS=1`. Setting `CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS=0` is only a guard for a user who sets that variable.
- With `CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT=60000` the call failed after 60 s. A progress notification every 20 s kept the same call alive for the full 150 s.
- A per-server `timeout` beat that 60 s idle limit. `claude-agent-acp` drops unknown fields of a `session/new` server, so the timeout must go through `_meta`, and the same name must **not** also be in `mcpServers`, because that entry wins:

```json
{"cwd": "<workspace>", "mcpServers": [], "_meta": {"claudeCode": {"options": {"mcpServers": {
  "hive": {"type": "stdio", "command": "hive-mcp", "args": [], "env": {}, "timeout": 86400000}}}}}}
```

- `timeout` is a hard limit that progress does not extend (documented). `MCP_TOOL_TIMEOUT` defaults to about 28 hours (documented).
- While it waits, the adapter sends a `tool_call_update` every 30 s with `_meta.claudeCode.toolResponse.elapsedTimeSeconds`.

#### Codex

- `codex-acp` reads a JSON object from the `CODEX_CONFIG` environment variable and merges it into the session config. It copies only command, args and env from a `session/new` server, so a timeout cannot travel there.
- `tool_timeout_sec` alone is not enough. By default Codex calls MCP tools from its "code mode" and hands control back to the model about every 33 s. The model polled about 20 times in 650 s (one model request each) and then **ended the turn** with "The wait tool call has not returned", while the call was still open.
- With the server listed in `direct_only_tool_namespaces`, the same call blocked for 400 s with no model request in between, and the answer arrived:

```json
{"mcp_servers": {"hive": {"command": "hive-mcp", "args": [], "env": {}, "tool_timeout_sec": 86400}},
 "features": {"code_mode": {"direct_only_tool_namespaces": ["mcp__hive"]}}}
```

- Both settings apply to one server and live only in the process environment.

#### Antigravity

- Progress notifications do **not** extend the limit: with one every 20 s the call still failed at 180 s.
- `timeoutSeconds` is [documented](https://antigravity.google/docs/mcp): a positive number of seconds, or a negative number for no limit. It covers connecting too.
- It is ignored on a `session/new` server entry, both as a field and in `_meta`.
- It works from `.agents/mcp_config.json` in the session folder, in a folder passed with `agy acp --add-dir <dir>`, and in a folder passed in `additionalDirectories`. The last two need no file in the user's workspace.
- **Name collision:** if the user's global config already has a server with that name, the global entry wins over the one in the `--add-dir` folder. The hive installs a global `hive` entry (ADR 0020), so the folder does not help for that name while the entry has no `timeoutSeconds`. Writing `timeoutSeconds` into the hive's own global entry was not tested, because the measurement could not touch global files.
- Antigravity's native question has no such limit: see below.

### Tool calls

Fields are merged over the updates of one `toolCallId`. An update carries only what changed, except on Antigravity, which repeats every field.

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Tool name | `name` and `_meta.claudeCode.toolName` | `name` (`exec_command`, `view_image`); none on edits and MCP calls | `name` (`write_file`, `edit_file`, `read_file`, `run_command`, `call_mcp_tool`) |
| Input | `rawInput`. Empty first, then filled while it streams | `rawInput` (`{command, cwd}`); none on edits or on a command shown as a file read | `rawInput`, repeated as `args` |
| Text output | `rawOutput` string and `content` text in a Markdown fence | Shell: only `_meta.terminal_output_delta`. MCP: `rawOutput.result.content` | Shell: `rawOutput.output`. Others: `rawOutput` string. Also `content` text |
| Exit code | `Exit code 3` at the start of the text; a number only in `_meta.terminal_exit` | `_meta.terminal_exit.exit_code`, or `rawOutput.exit_code` for a file read | `rawOutput.exit_code` |
| Failed command | `status: failed` | `status: failed` | `status: completed` with a non-zero `exit_code` |
| Edit | `content` diff, `oldText` `null` on create. The first diff has only the changed text; a later one adds context | `content` diff with whole-file texts and `_meta.kind` (`add`, `update`) | `content` diff with whole-file texts; no `oldText` on create. Path looks like `/C:/...` |
| Delete | Shell command | Shell command | Shell command |
| Image read | `content` image (base64) | `content` `resource_link` with the file path, no data | Text only (`Showing binary file of type image/png`) |
| MCP call | Title `probe: echo`, kind `other` | `_meta.is_mcp_tool_call: true`, `rawInput {server, tool, arguments}`, kind `execute` | `rawInput {ServerName, ToolName, Arguments}`, kind `execute` |
| MCP image | `content` image (base64) | Inside `rawOutput.result.content` (base64) | Saved to a file; only its `file:///` path is in the text |
| MCP error | `status: failed` and the text | `status: failed`, `rawOutput.result` or `rawOutput.error.message` | `status: failed` and the text |
| Parent call | `_meta.claudeCode.parentToolUseId` | Not measured | None. Subagent call ids are `<subagent>:<call>` and only its message back was seen |

On Windows, Codex and Antigravity run commands through PowerShell, and `process.exit(3)` was reported as exit code 1. Claude Code uses Git Bash and reported 3.

Codex edited files with shell commands when not told otherwise, so an edit is not always a diff.

#### Terminal capabilities

The client declares `clientCapabilities._meta.terminal_output` or `terminal_output_delta` as `true`.

| Declared | Claude Code | Codex |
|---|---|---|
| Neither | No live output; text at the end | Live `terminal_output_delta` anyway, plus `terminal_info` and `terminal_exit` |
| `terminal_output` | Terminal content; whole output once, at the end | From the adapter code: chunks under `terminal_output` |
| `terminal_output_delta` | Live chunks, then one `terminal_output` that **replaces** them | From the adapter code: same as neither |

With either capability Claude Code sends no `rawOutput` and no text content for shell calls. Antigravity ignores both and has no live output.

```json
{"sessionUpdate":"tool_call","toolCallId":"call-1","name":"Bash","kind":"execute","status":"pending","content":[{"type":"terminal","terminalId":"call-1"}],"_meta":{"terminal_info":{"terminal_id":"call-1"}}}
{"sessionUpdate":"tool_call_update","toolCallId":"call-1","_meta":{"terminal_output_delta":{"terminal_id":"call-1","data":"tick 1\n"}}}
{"sessionUpdate":"tool_call_update","toolCallId":"call-1","_meta":{"terminal_output":{"terminal_id":"call-1","data":"Exit code 3\ntick 1"}}}
{"sessionUpdate":"tool_call_update","toolCallId":"call-1","status":"failed","_meta":{"terminal_exit":{"terminal_id":"call-1","exit_code":3,"signal":null}}}
```

Codex output can hold terminal escape sequences (`\u001b[2J`, window titles).

### Steering

Claude Code and Codex advertise `_meta.steering.supported: true` in `initialize`. Antigravity does not and answers `-32601`.

```json
{"method":"_session/steering","params":{"sessionId":"sess-1","prompt":[{"type":"text","text":"..."}],"_meta":{"steering":{"idleBehavior":"promptRequired"}}}}
```

| Moment | Claude Code | Codex |
|---|---|---|
| Turn running | `{"outcome":"injected"}` in about 0.1 s | `{"outcome":"injected"}` in about 0.02 s |
| Idle, `idleBehavior: "promptRequired"` | `{"outcome":"promptRequired","reason":"noRunningTurn"}`, nothing sent | Same |
| Idle, no `idleBehavior` | `{"outcome":"startedNewTurn"}`; the turn has no prompt response, so its end is not reported | From the adapter code: same outcome |

A steer during a 12 s command did not interrupt it. The model saw the message after the command, and the original `session/prompt` answered once, after both. No update echoes the steered message. Always send `promptRequired`.

**Antigravity, second `session/prompt` during a turn:** it is accepted. The first prompt answered `end_turn` 0.7 s later although its command was still running. The command went on, the second prompt was answered, and the command's result and the first answer came inside the second turn.

### Background commands

The client declares the capability; the adapter then repeats it under `initialize` `_meta.jetbrains.air.capabilities`:

```json
{"_meta":{"terminal_output_delta":true,"jetbrains":{"air":{"version":1,"capabilities":["asyncTasks"]}}}}
```

```json
{"sessionUpdate":"async_task_spawned","asyncTaskId":"task-1","name":"Run timer","taskType":"shell","description":"Run timer","showInTranscript":false,"canStop":true,"toolCallId":"call-1"}
{"sessionUpdate":"async_task_progress","asyncTaskId":"task-1","outputFilePath":"<tmp>/tasks/task-1.output"}
{"sessionUpdate":"async_task_state_update","asyncTaskId":"task-1","state":"completed"}
```

States seen: `completed`, `stopped`. The tool call also gets `_meta.jetbrains.air.asyncTasks.backgrounded: true`.

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Live output after detaching | None over ACP; only `outputFilePath` | `terminal_output_delta` goes on, also after the turn ended | None |
| Tool call status | `completed`, exit code 0, as soon as it detaches | Stays open until the command ends | Stays open until the command ends |
| Turn | Ends while the command runs | Ends while the command runs | Stays open until the command ends (the agent said "started"; the prompt answered 60 s later) |
| When it ends by itself | Claude starts a turn without a prompt, shown as a task with `taskType: "turn"`, name `Claude is working` | State update; no new turn seen after a stop | Agent adds a message in the same turn |
| Stop | `_session/async_task/stop` `{sessionId, asyncTaskId}` answers `{"stopped":true}`; a second call answers `{"stopped":false}` | Same method; the tool call then fails with exit code -1 | `-32601` |

Declaring the `air` object also turns on other JetBrains behavior: Claude Code stops sending `rawInput: {}`, `_meta.claudeCode.toolName` on most updates, and `rawOutput`; permission requests lose `name` and `kind`. A client must handle both forms.

#### Can the client move a running command to the background?

**No, on none of the three.**

- Claude Code: the SDK has `backgroundTasks()`, but the adapter never calls it and has no method for it. Guessed methods answer `-32601`. `_session/goal`, which the adapter code says can detach a command, made the running command fail with `interrupt` instead.
- Codex: the adapter has only list and stop. Codex itself detached a foreground command after 5 to 11 s; the client did not ask for it.
- Antigravity: no method. A second `session/prompt` leaves the command running, as described above, but it is a new message, not a background control.

### Compaction and context use

`/compact` is an ordinary prompt on all three.

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Start and end | `tool_call` "Compact conversation", kind `think`, then `completed` | Same title and kind | No update; only the prompt response |
| Marker | `_meta.claudeCode.toolName: "compact"` | `_meta.jetbrains.air.contextCompaction`, only with `air` | None |
| Result | `rawOutput {trigger, preTokens, postTokens, durationMs}` | None | None |

If the client declares `clientCapabilities.session.compaction: {}`, Claude Code sends this instead. Codex supports it too, from the adapter code:

```json
{"sessionUpdate":"compaction_update","compactionId":"c-1","status":"in_progress"}
{"sessionUpdate":"compaction_update","compactionId":"c-1","status":"completed","summary":[{"type":"text","text":"..."}]}
```

Automatic compaction was not triggered.

`usage_update` is `{used, size}` during and after a turn on all three (`size`: Claude 1000000, Codex 258400, Antigravity 1048576). After `/compact`, Claude and Codex report the new size at once. Antigravity reports the size of the compaction request itself, and the real one only on the next turn. Claude's last update of a turn adds `cost {amount, currency}`. Antigravity adds `_meta.antigravity.turnUsage`.

```json
{"stopReason":"end_turn","usage":{"inputTokens":4,"outputTokens":240,"cachedReadTokens":57438,"cachedWriteTokens":23677,"totalTokens":81359}}
```

Codex and Antigravity add `thoughtTokens`. Prompt usage sums every model request of the turn, so it is not the context size.

Claude Code and Codex also send `auth/status_update`, `_auth/status_update` and `quota/status_update` notifications. They carry account data and must not be logged.

### Form requests

The client declares `clientCapabilities.elicitation.form: {}`. The request is `elicitation/create` with `mode: "form"`, `message` and `requestedSchema`. The accepted answer is `{"action":"accept","content":{...}}`; `decline` and `cancel` have no content.

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Native tool | `AskUserQuestion` | `request_user_input` (tested in plan mode) | `ask_question` |
| Field ids | `question_0`, free text `question_0_custom` | `question_0`, free text `question_0_note` | `q1`, free text `q1_other` |
| Option `const` | The label | The label, plus `None of the above` | The position as text (`"1"`) |
| Multiple choice | `array` with `items.anyOf` | Not offered | `array` with `items.anyOf` |
| Blocks the turn | Yes, 400 s without a limit | **No** | Yes, 400 s without a limit |
| Asks permission first | No | No | Yes, a `session/request_permission` for `ask_question` |
| MCP server's own form | Forwarded unchanged, no `toolCallId` | Forwarded unchanged, no `toolCallId` | **Not forwarded**: the server got `{"action":"cancel"}` |

```json
{"method":"elicitation/create","params":{"sessionId":"sess-1","toolCallId":"call-1","mode":"form","message":"Which color?","requestedSchema":{"type":"object","properties":{
  "question_0":{"type":"string","title":"Color","oneOf":[{"const":"red","title":"red","description":"Red"},{"const":"blue","title":"blue"}]},
  "question_0_custom":{"type":"string","title":"Other","description":"Type your own answer (optional)."}}}}}
```

An MCP form uses plain JSON Schema (`enum`, `integer`, `boolean`, `required`).

**Codex questions are asynchronous.** The request has `_meta.codex.delivery: "async"` and the text "Codex keeps working while you answer". The question also appears as an agent message. The turn ended while the form was open; the answer, sent 45 s later, started a turn that no `session/prompt` asked for. A blocking form with a time limit chosen by Codex (`autoResolutionMs`) exists in the adapter code but was not seen.

### MCP servers

- **The user's own servers load in ACP sessions on all three**, including Antigravity.
- `/mcp` answers as Markdown text, without a model request, on Claude Code and Codex. Antigravity does not list an `mcp` command.

```text
**MCP servers:** 3 (1 failed, 1 connected, 1 disabled)

**Failed**
- `docs`: Connection closed

**Connected**
- `probe`: 4 tools

**Disabled:** `other`
```

Claude Code also has a **Needs authentication** group.

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Turn on or off in a live session | `/mcp disable <name>` and `/mcp enable <name>`, at once | Only `/mcp reconnect` | None |
| Scope | Saved for that folder in the user's Claude config (`disabledMcpServers`), not only the session | – | `agy mcp enable\|disable <name>` has no scope flag; it edits the user-level file (documented, not run) |
| Sign in to a server | `claude mcp login <name>`, `logout` | `codex mcp login <name>`, `logout` (also `codex-acp cli mcp login`) | No subcommand in `agy mcp --help` |
| Sign in to the harness | `claude auth login` | `codex login` | `agy login` |
| Same name in the user's config and `session/new` | The session entry wins | **The session entry is skipped** | Both load; the session one is renamed, for example `hive_63cab21d` |

On Codex the user's entry wins even when it is broken: the owner's `hive` entry pointed to a missing file and the session had no hive tools. A full `mcp_servers.hive` definition in `CODEX_CONFIG`, or `DISABLE_MCP_CONFIG_FILTERING=true`, made the hive's own server load.

### Available commands

`available_commands_update` holds the full list each time and can come several times. Claude Code and Codex send `input` as `null` or `{"hint": "..."}`; Antigravity sends no `input`. Codex names skills with a `$` prefix.

Skill paths come only when the client declares the `air` object. Claude Code adds them in a later update, and some built-in skills have a kind but no path. Codex sends the path without `kind`. Antigravity never sends one.

```json
{"name":"my-skill","description":"...","input":null,"_meta":{"jetbrains":{"air":{"version":1,"kind":"skill","skillPath":"<home>/.claude/skills/my-skill/SKILL.md"}}}}
```

## Unknown

- Any wait longer than 690 s, including Claude Code's documented 30 minute idle limit with default settings.
- `timeoutSeconds` in Antigravity's global config file, and which entry wins between that file and `.agents/mcp_config.json` in the session folder.
- Whether the Codex model polls or gives up with other models or prompts, and Codex wait time over 400 s as a direct tool.
- Codex: blocking questions, subagent calls, `terminal_output`, idle steering without `idleBehavior`, permission requests under a config without automatic review, `compaction_update`.
- Automatic compaction, URL elicitation, and declined or cancelled forms.
- Images inside other tools, large or truncated output, and native delete tools.
- Linux and macOS, including exit codes and shells there.
- Every table row above that still says "Not verified".

## Contradictions with the decisions

Reported to the owner. ADRs 0033 and 0049 were updated with these facts in ticket #593.

- **ADR 0049** says Claude Code moves an MCP call to the background after 2 minutes. That did not happen in an ACP session.
- **ADR 0049** falls back to progress notifications. Antigravity ignores them, but a documented setting exists.
- **ADR 0049** treats the Codex limit as one timeout. The model can also give up while the call is open, unless the server is a direct tool.
- **ADR 0048 and 0049** expect a question to stop the work. Codex's native question does not.
- **ADR 0033** passes a `hive` entry in `session/new` next to the global one. Codex ignores it, and Antigravity loads both, which duplicates the tools.
