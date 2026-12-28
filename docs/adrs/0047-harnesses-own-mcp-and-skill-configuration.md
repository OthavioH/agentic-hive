---
status: accepted
---

# Each harness owns its MCP servers and skills; the hive only manages them

Users want to see, switch, add and remove MCP servers and skills from the app. Every harness already keeps its own configuration, and the user also runs those harnesses in a terminal. So the hive reads and writes each harness's own configuration and keeps no list of its own. What the user changes in the app also holds in the terminal, and there is no second list to drift.

## Decision

- **One manager per harness**, behind an abstract base (ADR 0006 style), uses the harness's CLI or its documented configuration file. An operation the harness does not offer is not shown.
- **A switch is stored where the harness stores it**, so its reach differs: Claude Code records a disabled server per project folder, Codex and Antigravity in their own configuration for every folder. The UI always states the reach. If a harness does not apply a change live, the hive reopens the session before the next message.
- **Secrets stay in the harness.** Environment and header values are masked in the UI and never written to the hive's database or logs.
- **Skills in the `/` menu** come from the commands the harness announces through ACP, plus `.agents/skills` in the chat's folder and in the user's home. A workspace skill wins over a global one of the same name. When the harness does not know the chosen skill, the prompt tells the agent to read that `SKILL.md`. No hive-specific skill folder is created.
- **Hive commands** are `/mcp`, `/skills`, `/model`, `/effort`, `/agent`, `/new` and `/changes`, and win over harness commands of the same name. Every other command goes to the harness unchanged.
- Quick switches live under **Tools** in the chat header. Adding, editing, removing and signing in live on the Harnesses page.

## Considered options

- **A hive list injected into every harness:** the same tools everywhere, but it copies secrets, duplicates servers the harness already loads, and diverges from the terminal.
- **Switches for one chat only:** less surprising reach, but no harness-independent way to do it.
