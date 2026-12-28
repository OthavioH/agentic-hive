---
status: accepted
---

# The review panel reads the user's git repository and may discard one file

Reviewing an agent's work needs the real state of the folder, not only what the harness reported. The review panel therefore reads the user's git repository through the backend. It remains optional: a chat whose folder is not a repository still gets the changes the harness reported, so the product stays generic.

## Decision

- **Three sources:** Uncommitted (default), Whole branch (against the point where it left its base branch, commits included) and This chat (diffs reported through ACP). Without git, only This chat is offered.
- **The only write is discarding one file**, from Uncommitted, after a confirmation that names the file, and never while a turn is running in that folder. The backend first saves the current content under app data so the discard can be undone.
- Staging, committing and opening pull requests stay requests to the agent.
- Review comments are stored with the chat until sent, then travel with the next message as path, line, quoted code and text.
