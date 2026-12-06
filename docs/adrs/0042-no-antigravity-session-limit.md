---
status: accepted
---

# Remove the global Antigravity single-session limit

ADR 0033 limited the backend to one active Antigravity ACP session with a FIFO queue and a "Waiting for Antigravity" log message. Long-lived chat sessions (ADR 0041) would hold that slot indefinitely and block workflow runs and other chats. We remove the limit for runs and chats, so any number of Antigravity sessions can run concurrently and there is no "Waiting for Antigravity" message. Process-tree cancellation (ADR 0009) is unchanged. This supersedes the "Antigravity concurrency" bullet of ADR 0033.
