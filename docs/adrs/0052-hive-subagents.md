---
status: accepted
---

# Delegation belongs to the hive, not to individual harnesses

An agent working in a chat or in a workflow node can delegate work to **subagents** launched and managed by Agentic Hive through the `hive` MCP server, rather than using a harness's own built-in subagent feature.

## Context

Individual harnesses (Claude Code, Codex, Antigravity) each have their own subagent mechanism, which is locked to that harness, uses its own model and permission rules, hides its live session from Agentic Hive, and cannot be coordinated across worktrees or inspected consistently in the app.

## Decision

- **Hive owns delegation.** The `hive` MCP server exposes subagent tools (`list_subagent_options`, `start_subagent`, `wait_subagents`, `message_subagent`, `list_subagents`, `stop_subagent`, `remove_subagent_worktree`) to main agents in chats and workflow nodes. Subagent processes themselves receive `message_parent` and `finish_subagent` and cannot start subagents of their own.
- **Cross-harness, validated choices.** A main agent can launch a subagent on any available ACP harness with any valid model, effort level and agent. Invalid combinations are refused with the valid choices rather than silently replaced.
- **Wait and Parallel modes.** Waiting never expires (ADR 0049) and ends early if a subagent asks a question, preventing deadlock. Parallel answers in a chat join the running turn through steering when supported, or start the next turn through the message queue so no answer is ever lost. Workflow nodes cannot call `report_result` while any subagent is still running.
- **Worktrees without auto-merge.** A subagent runs either in the main agent's folder (default) or in a new git worktree branched from the main agent's current commit, reusing `WorktreeService`. The subagent commits on its branch, the main agent merges it, and worktree removal is refused while uncommitted changes or unmerged commits remain.
- **Result contract and lifecycle.** A subagent finishes by calling `finish_subagent`; ending without one is a failure (in the spirit of ADR 0003). Subagents inherit the main agent's Full permissions setting while their agent's denied tools always win, and permission requests name the subagent. Stopping the main agent, cancelling a run, or deleting a chat stops all of its subagents and confirms process-tree exit (ADR 0009). After a backend restart, previously running subagents are marked cancelled and the main agent is informed.
- **Instruction, not technical block.** The `agentic-hive` skill and the `start_subagent` tool description instruct agents to always use hive subagents and never the harness's own subagent feature; the harness's own feature is not technically blocked.

## Considered options

- **Wrap each harness's native subagent tool:** cannot run a subagent on a different harness, lacks uniform worktree isolation and live transcript inspection, and breaks whenever a harness changes its internal format.
- **Block native subagent tools technically:** fragile across harnesses and unnecessary when clear skill and tool instructions guide the model.
- **Auto-merge subagent branches:** risks silently breaking the main agent's working tree or hiding merge conflicts that the main agent (or human) should resolve.

## Consequences

- Subagents are persisted in SQLite (`subagents` and `subagent_blocks`) so finished sessions can be reopened as read-only transcripts in both chats and workflow runs.
- `hive-mcp` accepts `--subagent-id` / `HIVE_SUBAGENT_ID` in addition to run and chat contexts.
- `Active agent` in `GLOSSARY.md` now covers workflow nodes, chat turns, and running subagents.
