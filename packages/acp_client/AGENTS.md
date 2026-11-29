# AGENTS.md

Rules for `packages/acp_client/`. The root `AGENTS.md` rules also apply.

## Purpose

A hand-written client for the Agent Client Protocol (ACP, protocol v1): JSON-RPC 2.0 over newline-delimited JSON, the ACP message types the hive uses, and `AcpClient` for one agent session. See ADR 0033.

## Rules

- Depends on nothing in the project and has no `dart:io` and no process code. The backend spawns the agent and hands over its stdout (input) and stdin (output).
- ACP types never go into `shared/`.
- Unknown `session/update` kinds and malformed lines never break a session. Parsing never throws on bad input.
- Every agent request gets exactly one answer. A throw becomes an error reply.
- Do not close the output sink. The backend owns stdin and the process tree.
- Check the protocol against the official docs before changing a message shape: Context7 `/agentclientprotocol/agent-client-protocol`.

## Commands

- Test: `dart test` from this folder.
- Lint: the root `dart analyze --fatal-infos` and `dart format` cover this package.
