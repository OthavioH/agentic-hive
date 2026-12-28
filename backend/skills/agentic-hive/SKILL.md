---
name: agentic-hive
description: Use when the user wants to create, read, edit, duplicate or delete Agentic Hive workflows, or asks to delegate work or use subagents through the hive MCP tools.
---

# Agentic Hive

Manage workflows and delegate work to subagents only through the `hive` MCP tools. Never edit workspace workflow files by hand. Tool schemas and field details come from the tools themselves; this skill gives the flow.

## Workflows

1. **Find the scope.** Call `list_workspaces` for workspaces and Global scope. Pass `workspace` (id, root path or `global`) when the current directory is not the target.
2. **See what exists.** Call `list_workflows` for ids and revisions.
3. **Know the building blocks.** Call `list_building_blocks` once per task before creating or editing. Use only listed node types and agents.
4. **Read compact first.** Call `get_workflow` with compact detail; request full only when needed.
5. **Create in one call.** Call `create_workflow` with all nodes, edges, short unique ids and entry node. Graph issues save as a draft; fix them with an edit.
6. **Edit with patch operations.** Call `edit_workflow` with only changed operations (`add_node`, `update_node`, `remove_node`, `connect`, `disconnect`, `set_entry`, `set_meta`); they apply atomically.
   - **Switch harness in place:** `update_node` with a new headless harness `type` keeps id, edges and supported config.
   - **Rate-limit fallback:** set `fallback: [{harness, model?, effort?}]` in a headless harness node config.
7. **Copy instead of rebuilding.** Call `duplicate_workflow` to start from an existing workflow.
8. **Revisions & delete.** Send the last read `revision` to `edit_workflow` and `delete_workflow`. On stale revision, re-read with `get_workflow` first. `delete_workflow` deletes runs too and refuses while runs are active.

## Subagents and delegation

Always delegate through Agentic Hive's subagent tools. **Never** use the harness's own built-in subagent feature (such as Claude Code's Agent tool, Codex's native subagents, or Antigravity's built-in subagents), even when the user only says "use subagents".

1. **Check valid choices.** Call `list_subagent_options` first to see available harnesses, models, effort levels and agents. Invalid combinations are refused.
2. **Start subagents.** Call `start_subagent` with a unique `name`, `task`, `harness` and optional `model`, `effort`, `agent`, `folder` and `mode`:
   - **`mode: "wait"`** blocks until the subagent finishes or asks a question. To wait on several together, start them in `parallel` and call `wait_subagents`.
   - **`mode: "parallel"`** returns at once so you keep working; each answer arrives later when the subagent finishes.
   - **`folder: "same"`** (default) shares your folder; **`folder: "worktree"`** creates a new git worktree branched from your current commit so subagents can edit files concurrently without conflicts.
3. **Communicate and monitor.** Call `message_subagent` to reply when a subagent asks a question (which ends a wait early to avoid deadlock) or to send guidance. Call `list_subagents` to inspect status and `stop_subagent` to stop one.
4. **Join worktree changes.** Each worktree subagent commits on its branch and returns the branch and path. Merge its branch into your folder yourself and resolve conflicts (the hive never merges automatically). After merging, call `remove_subagent_worktree` to clean up; removal is refused while uncommitted changes or unmerged commits remain.
