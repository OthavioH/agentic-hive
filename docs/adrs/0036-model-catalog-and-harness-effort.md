---
status: accepted
---

# Model catalog read through ACP, and Effort in the harness's own terms

ADR 0033 kept Model free-form and Effort on one hive scale (`low|medium|high|max`). Users had to type Antigravity ids such as `gemini-4-neon-medium` by hand, and levels like Claude's `xhigh` or Codex's `ultra` could not be reached. A live probe (2026-12-02, `docs/research/acp-harness-findings.md`) showed that all three ACP agents report their models in `session/new` and the levels of each model in an option of category `thought_level`. Antigravity uses model families plus a separate level, so no id needs to be composed. We now read a **Model catalog** from each ACP harness and let Effort be the harness's own string. This supersedes the "Model and Effort" bullet of ADR 0033. The rest of ADR 0033 stands.

## Decision

- **One discovery mechanism.** `AcpHarnessNode` probes the catalog: spawn, `initialize`, `session/new`, then `session/set_config_option` on each offered model to read its levels, then tree-kill. No prompt is sent. The probe also records the harness's default model (the `currentValue` reported by `session/new`). Harness-specific list commands (`agy models`, `codex debug models`) are not used. Claude Code and Codex with no adapter installed (headless mode) have no catalog. Gemini CLI has no catalog and no Effort.
- **Caching.** The backend probes on demand, the first time an editor asks for a harness's catalog. It keeps the result in memory until the backend restarts. The editor has a refresh button that forces a new probe. The probe runs outside the Antigravity session gate, because it never sends a prompt and lives only a few seconds.
- **Contents.** The catalog holds every model the harness offers, in the harness's order and with its display names, with no filtering. Levels are not filtered either: Claude's `default` level is shown as offered.
- **Effort is a string.** Effort is stored as the harness's own level name. The hive scale and the `max` fallback are removed: every value goes to the harness unchanged. In ACP mode, an Effort that the chosen model does not offer (or any Effort on a model without levels) is ignored with a warning, and the harness uses its default. An unknown Model still fails the node. In headless mode the string goes through unchanged (`--effort`, `-c model_reasoning_effort`), and the Codex `max→xhigh` mapping is removed. Gemini CLI still rejects Effort.
- **Editor.** When a catalog exists, Model and Effort are **strict selects**. Each select starts with a "Harness default" item that stores no value. Effort lists the levels of the chosen model, or of the harness's default model when Model is left empty. A model without levels disables Effort and clears it, with a hint. Changing Model clears an Effort that the new model does not offer. A stored value that is not in the catalog is shown as an extra item marked "not offered by this harness", with a warning, and is kept until the user picks another value. When there is no catalog (adapter missing, not signed in, probe failed), both fields are free text, with an inline message that gives the reason. The same picker is used in the node form, in fallback entries and in Node overrides. The `hive` MCP `list_building_blocks` output does not include the catalog.
- **Migration of suffixed Antigravity ids.** Migration happens when a workflow is read: the backend normalizes it on load, through a hook owned by the Antigravity node type (no type switch), and the file is rewritten on its next save. Rule: for an Antigravity node or fallback entry whose Model ends in `-low`, `-medium`, `-high` or `-xhigh`, the suffix is removed from Model. It becomes Effort unless an Effort is already set, in which case the existing Effort is kept. Node overrides are not migrated, because they belong to a run.

## Consequences

- Workflows are less portable across harnesses: an Effort such as `xhigh` means something only to harnesses that offer it. Moved to another harness, it is ignored with a warning.
- Old workflows that store `max` on Antigravity, which offers no `max`, now run at the harness's default level with a warning, instead of the highest level.
- The `hive` MCP workflow tools accept any non-blank Effort string for harnesses that have Effort.
- Catalogs depend on the signed-in account and on vendor versions. Each probe of Antigravity costs one agent start (about 8 to 9 s).
