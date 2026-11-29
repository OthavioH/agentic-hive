---
status: accepted
---

# Full permissions setting and permission requests

ADR 0021 tied permissions to the isolation mode: worktree runs bypassed every check, and direct runs allowed edits only. ACP (ADR 0033) lets an agent ask before using a tool, so the human can decide while the run is going on. We replace the isolation-based rule with one execution setting, **Full permissions** (`fullPermissions`, default off, global and overridable per workspace as in ADR 0025, copied by a run when it starts). This supersedes ADR 0021.

## Decision

- The isolation mode no longer affects permissions. Only Full permissions and the agent's `allowed_tools` / `denied_tools` do. `denied_tools` always win.
- **ACP, off (default):** `denied_tools` are rejected automatically, and the Hive MCP tools and `allowed_tools` are allowed automatically. Everything else, including file edits and unknown tools, becomes a **permission request** pause: the run pauses as with `ask_human` (ADR 0019, process kept alive), and the app shows the tool, its details when ACP gives them, and exactly the options the agent offered, with the agent's labels. The human's choice is sent back unchanged. If the backend restarts while a request is pending, the node attempt fails, because a permission belongs to one live process; normal retries apply. Pause time does not count toward the node timeout. A paused Antigravity session keeps its slot.
- **ACP, on:** the session starts in the harness's own bypass mode when ACP offers one. Any request that still arrives is answered automatically with the agent's allow option, preferring allow-once, and nothing is shown in the UI. `denied_tools` are still rejected when a request arrives. A bypass mode may skip asking entirely, and this gap is documented.
- **Headless harnesses** (Gemini CLI, and Claude Code / Codex without an adapter) cannot ask mid-run. When on, they get their bypass flags. When off, they get the former direct-mode flags (edits plus `allowed_tools`), so blocked actions fail. File edits are allowed automatically when off only in headless mode, because otherwise a headless node could not change files. The per-CLI flag table and the policy-gap warnings of ADR 0021 still apply, and `extraArgs` are still appended last.
- The results directory and the Hive MCP tools are always allowed.

## Consequences

- With the default (off), existing headless runs in worktrees become stricter after the update. The release notes and the setting's help text say so.
- ACP runs with the default (off) can pause often. The user chooses Full permissions per workspace.
- Deny lists are finally enforced for Antigravity and Codex in ACP mode.
