---
status: accepted
---

# Repository layout: `tool/` for scripts, `packages/` for internal packages

The root had both `tool/` (Dart dev scripts) and `tools/` (only the `hive_lints` analyzer plugin), and the two names were easy to confuse. We keep `tool/` and move the plugin to `packages/hive_lints/`, so the root `tools/` folder no longer exists. This supersedes ADR 0018 only for where `hive_lints` lives; the rest of ADR 0018 stands.

## Decision

- **Root `tool/` holds only dev scripts** (codegen, version bump, bundle build and smoke, spec/ticket helpers). This is the Dart convention: dart.dev "Package layout conventions" says internal helper scripts that are not for the package's users go in a directory called `tool` (checked through Context7 on 2026-12-01).
- **Every internal Dart package that is not one of the top-level app or contract folders (`frontend/`, `backend/`, `shared/`, `design_system/`, `widgetbook/`) lives under `packages/`**, next to `packages/acp_client/` (ADR 0033). `hive_lints` keeps its package name.
- **There is no root `tools/` folder.** A new script goes in `tool/` and a new package goes in `packages/`.
- **Package-level `tool/` folders stay** (`backend/tool/`, `design_system/tool/`), because they follow the same convention inside their packages.
- The move ships as one change that updates every reference to the old path (pub workspace, `frontend/analysis_options.yaml`, CI, the quality gate plan and its test, `AGENTS.md`, `README.md`, agent definitions). Splitting it would leave the build broken in between.

## Considered Options

- **Move `tool/` into `tools/`.** Rejected: it goes against the Dart convention, leaves the root inconsistent with `backend/tool/` and `design_system/tool/`, and touches far more references, including the self-hosting files (`orca.yaml`, the `.agentic-hive` workflows) that run the agent pipeline itself.
- **Keep both and document them.** Rejected: it leaves the ambiguity this decision removes.
