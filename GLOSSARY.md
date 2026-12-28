# Agentic Hive

A visual orchestrator that chains terminal AI agents (harnesses) into a graph and runs the result locally.

## Definitions

**Agent**:
A `.md` file with frontmatter and a prompt that describes a role (for example, "reviewer"). It does not know which harness it will run on.
_Avoid_: bot, persona, assistant

**Skill**:
A folder with a `SKILL.md` that teaches a harness how to do something, kept globally or in one workspace. Agentic Hive ships one skill of its own, which teaches how to manage workflows. It is not an Agent: an agent describes a role, a skill teaches a capability.
_Avoid_: plugin, extension

**MCP server**:
A program or service that gives a harness extra tools. Each harness owns its own list of MCP servers; Agentic Hive shows and changes that list but keeps none of its own.
_Avoid_: MCP (alone, when naming one server), connector, integration

**Harness**:
An agent CLI installed by the user that does an agent's work, such as Claude Code or Antigravity CLI.
_Avoid_: provider, model, engine

**ACP**:
The Agent Client Protocol: the way an editor talks to a harness over a long-lived session, in which the harness can ask the client for permission.
_Avoid_: agent protocol, JSON-RPC mode

**Harness mode**:
How a harness node drives its harness for one attempt: through ACP, headless (a one-shot command with structured output) or in a terminal.
_Avoid_: transport, runner, print mode

**Harness adapter**:
A separate program the user installs that lets a harness without built-in ACP speak ACP, such as `claude-agent-acp` for Claude Code.
_Avoid_: bridge, plugin, wrapper

**Model**:
The AI model a harness node asks its harness to use, named in that harness's own terms. Without one, the harness uses its own default.
_Avoid_: harness, provider, LLM (when naming the setting)

**Effort**:
How hard a harness node asks its harness to reason, named in that harness's own terms (e.g. `low`, `xhigh`, `ultra`). Without one, the harness uses its own default.
_Avoid_: reasoning, thinking budget, reasoning level

**Model catalog**:
The Models a harness offers the signed-in user, each with the Effort levels it supports, as the hive last read them.
_Avoid_: model list, model registry

**Workflow**:
A graph of nodes and edges saved by the user. It is the recipe, not the execution.
_Avoid_: pipeline, flow, graph (when referring to the saved artifact)

**Node**:
One step of a workflow. It has a type (harness, command, validator, human approval) and one or more outputs.
_Avoid_: step, stage, task

**Edge**:
A link between nodes, labeled by the output that activates it (`onSuccess`, `onFailure` or a validator label).
_Avoid_: link, transition

**App**:
The desktop program the user opens, named Agentic Hive everywhere the user can see it (window, taskbar, process list, tray). It draws, edits and sends commands; it does not run work.
_Avoid_: frontend, client, UI (in anything user-facing)

**Backend**:
The local process that runs workflows and keeps state. It keeps running after the app closes.
_Avoid_: server, daemon (in anything user-facing)

**Revision**:
A token that identifies the exact content of a workflow at the moment it was read. A change based on an outdated revision is refused instead of overwriting newer content.
_Avoid_: version, etag

## Execution

**Run**:
One execution of a workflow, with its own state and history, belonging to one workspace and working in one of its worktrees or its primary checkout.
_Avoid_: job, instance, execution

**Pinned workflow**:
The copy of a workflow that a run takes when it starts and executes until it ends. Editing the workflow never changes the pinned workflow of a run that is active or already finished; only runs started after the edit use the new version. Unrelated to a pinned side-rail panel, which is only a display preference.
_Avoid_: snapshot (which is about files), version, run workflow

**Run input**:
Optional free-text task input provided when starting a run and passed to every node of the run. It may come with run attachments.

**Run attachment**:
An image provided with the run input when starting a run, available to the run's nodes until the run ends.
_Avoid_: upload, file input, asset

**Orphaned run**:
A run kept after its workflow was deleted because a forced delete could not confirm that its processes stopped. Its workflow id is cleared and its workflow name is kept; the user can retry its cancel and delete it.

**Workspace**:
A registered entity with an id, a name and exactly one root folder, unique per folder. Every run belongs to a workspace. The folder can be any folder, not necessarily a repository.
_Avoid_: project, repo, sandbox, working folder

**Primary checkout**:
The workspace's root folder itself, where the user's own files live. Runs there work directly, with snapshots.
_Avoid_: main worktree, root copy

**Run target**:
Where a run executes inside its workspace: the primary checkout, an existing worktree, or a new worktree created for the run. A run started without a target uses the primary checkout. The folder the target resolves to (the workspace root or one of its worktrees) is the run's _target folder_, and at most one run is active per target folder. The only exception is a parent run lending its folder to its own child runs, one at a time.
_Avoid_: run location, run mode

**Fan-out node**:
A node that takes a list from an earlier node's output and starts one child run for each item, then waits for all of them.
_Avoid_: map node, for-each node, batch node

**Parent run**:
The run that contains the fan-out node that started a child run.
_Avoid_: root run, outer run

**Child run**:
A run of a saved workflow started by a fan-out node for one item of its list. It is a full run with its own history and run target, linked to its parent run and deleted with it.
_Avoid_: subrun, spawned run, batch item

**Node override**:
A value for a node's agent, model or effort that replaces the node's own for one run only.
_Avoid_: parameter, binding, patch

**Scope**:
The level a definition (workflow, agent, execution settings) belongs to: the global scope or the workspace scope of one workspace.
_Avoid_: level, visibility, location

**Global scope**:
The level of definitions (workflows, agents, execution settings) available in every workspace.
_Avoid_: user scope, shared

**Workspace scope**:
The level of definitions that belong to one workspace and live in its folder. A workspace agent overrides a global agent of the same name.
_Avoid_: project scope, local scope

**Snapshot**:
The saved state of the run's working folder before a node, used to roll back.
_Avoid_: backup, commit

**Shadow repository**:
The isolated git repository kept outside the user's workspace where snapshots for a run are stored.
_Avoid_: shadow git, hidden repo, backup repo

**Worktree**:
A named, persistent working copy of a git workspace on its own branch. Runs can use it one at a time. It is removed when the user asks or, if it is a temporary worktree, when the run that created it finishes.
_Avoid_: clone, sandbox, temp copy

**Temporary worktree**:
A worktree a run created for itself, which that run asked to have removed when it finishes. It stops being temporary as soon as another run targets it.
_Avoid_: run-owned worktree, throwaway worktree, temp copy

**Checkpoint**:
The saved state of the graph (position, attempts, node outputs) at the end of each node.
_Avoid_: save, snapshot (which is about files)

**Event log**:
The append-only sequence of structured lifecycle and execution events recorded for a run.
_Avoid_: trace, stdout log

**Circuit breaker**:
A safeguard that stops a run after consecutive infrastructure failures across nodes, preventing infinite crash loops.
_Avoid_: retry limit (which is per-edge `maxRetries`)

**Result contract**:
How an agent tells the backend it has finished and with which status: the `report_result` MCP tool or the `result.json` file.
_Avoid_: return value, exit status

**Pause**:
The state of a run waiting for a human answer, through an approval node, `ask_human` or a permission request.
_Avoid_: block, wait

**Permission request**:
A pause in which a harness asks whether it may use a tool, and the human picks one of the options the harness offered.
_Avoid_: approval (which is the approval node), permission prompt

**Full permissions**:
An execution setting that lets agents use any tool their agent does not deny, without asking the human. It is off unless the user turns it on.
_Avoid_: bypass mode, YOLO mode, auto-approve

**Proposal**:
A value produced by an earlier node that an approval node shows to the human, who approves it as is, edits and approves it, or rejects it. The approved value is what later nodes receive.
_Avoid_: plan, suggestion, draft

**Active run**:
A run that has started and has not finished, failed, been cancelled, been interrupted by a backend restart, or entered `cancellationUncertain`. A paused or cancelling run is still active.
_Avoid_: live run, open run

**Active node**:
A node of an active run that is executing or paused right now.
_Avoid_: current step, live node

**Active agent**:
An agent currently executing in an active node of a run, an active chat turn, or a running subagent. An agent is never active on its own outside one of those executions.
_Avoid_: online agent, running agent (an agent is a file, not a service)

**Subagent**:
A helper agent started by a main agent in a chat or a workflow node and run by Agentic Hive on any chosen harness, model, effort and agent. It works in the main agent's folder or its own worktree, cannot start subagents of its own, and is shown as a read-only session.
_Avoid_: worker agent, child agent, helper bot

**Desktop notification**:
An operating system notification the app shows while it is running, for a usage limit or for one of four kinds of run activity: run succeeded, run failed, human asked or permission requested.
_Avoid_: toast, alert, popup

**Human asked**:
The desktop notification kind for a pause that waits for a human answer through `ask_human` or an approval node.
_Avoid_: question notification, approval notification

**Notification sound**:
The sound the app itself plays alongside a desktop notification. Only run succeeded, run failed and `ask_human` pauses have one.
_Avoid_: alert sound, ping, toast sound

**Chat**:
A direct conversation with a harness outside runs.
_Avoid_: conversation, thread, session (in user-facing copy)

**Turn**:
One user message and the agent's reply within a chat.

**Steer**:
To send a message that joins the turn in progress and can change its course, on harnesses that support it.
_Avoid_: interrupt, inject

**Queued message**:
A message written during a turn that waits to start the next one.
_Avoid_: pending prompt, scheduled message

**Review panel**:
The panel beside a chat that shows changed files and their diffs, either every uncommitted git change in the chat's folder or only the changes made in that chat.
_Avoid_: diff viewer, changes tab

**Review comment**:
A note the user leaves on a line or file in the review panel, sent to the agent with the next message.
_Avoid_: annotation, code comment

**Chat attachment**:
A file attached to a chat message.
_Avoid_: run attachment (when referring to chats)

**Scratch folder**:
A no-workspace chat's private folder under app data.

## Distribution

**Release**:
A published version of the product: a GitHub pre-release for a `vX.Y.Z` tag on `master` with one Bundle archive per released OS and a `SHA256SUMS` file.
_Avoid_: build, drop, distribution (as a noun for one version)

**Bundle**:
The folder a user runs: the app executable with the backend's `dart build cli` output in a `backend/` folder next to it (`backend/bin/server`, `backend/bin/hive_mcp`, and `backend/lib/` with SQLite and, on Linux, the executables' compiled programs).
_Avoid_: package, install folder, distribution
