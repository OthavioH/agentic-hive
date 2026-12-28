# design_system/AGENTS.md

Rules for the custom design system package (`design_system/`). The root `AGENTS.md` still applies; where this file conflicts with it, this file wins inside `design_system/`. See ADR 0018 for the rationale behind the package, Widgetbook, and `hive_lints`.

## Scope and Exports

`design_system/` is a pure Flutter UI package that depends on nothing else in the repository. It exports:

- Semantic tokens (`ThemeExtension`s) and light/dark `ThemeData` builders (dark is default)
- `Hive*` catalog components
- `HiveIcons` (icons and harness logos) and the flat Hive robot SVG fallback
- `NodeVisual` registry contract
- `HiveMotion` widgets (isolating the Flux Motion trial)

Bundled fonts and SVG assets live inside `design_system/`; never use `google_fonts` or runtime font downloads.

## UI Contract (Tokens)

Features read tokens through context accessors and never pass literal colors, spacing, radii, font sizes, or durations.

### Color Roles

Expose colors only as semantic roles (with `on*` foreground pairs where applicable):

- Surfaces & structure: `background`, `surface1`, `surface2`, `surface3`, `borderSubtle` (1px hairline, decorative), `borderStrong` (1px boundary for non-text UI reaching 3:1 on all surfaces)
- Primary action & active item only: `accent`, `onAccent`
- Secondary green & status: `accentMuted` (green family for charts, success, running), `success`, `warning`, `danger`, `info` (desaturated, each with an `on*` color)
- Node statuses: `statusIdle`, `statusRunning`, `statusPaused`, `statusFailed`, `statusSucceeded`
- Charts: categorical palette

Starting palette (pending owner approval in Widgetbook; must pass WCAG AA contrast tests):
- **Dark (default):** `background` `#050706` (near black); surfaces as dark green-grey steps starting `#0E1210`, `#161B18`, `#1F2622`; `accent` lime `#C6EF4E` with `onAccent` near black; green family from lime to forest green.
- **Light:** surfaces `#F6F7F7` and `#EAECDF`, same accent, foreground near black.

### Spacing

8-point scale only: `space1` (8), `space2` (16), `space3` (24), `space4` (32), `space5` (40), `space6` (48), `space8` (64), plus `spaceHalf` (4) **only** for tight inner gaps (e.g., icon to text inside a badge or chip) and between side rail items. No other spacing values.

### Radius by Role

Two components with the same role share one radius:

- `radiusControl`: `8` for every control that holds text: text buttons, inputs, selects, text areas, chips, tool chips, badges, tooltips, tool rows, navigation/rail/tree items, menu items, segmented controls, inline code
- `radiusCard`: `12` for cards, menus, and toasts
- `radiusPanel`: `16` for large containers, dialogs, and the side rail
- `radiusPill`: full pill/circle **only** for shapes around a lone icon (icon-only buttons, collapsed rail items), avatars, switches, radio/check circles, status dots, and thin bars (meter tracks, splitter grips, gutter markers)

Nested corners: an inner radius never exceeds the outer one. An item set close to its container's edge uses the outer radius minus the gap (menu items: 12 - 4; segments inside a segmented control: 8 - 4). `HiveFocusRing` grows a rounded outline by its own gap, so pass it the component's shape unchanged.

### Typography Roles

- **Display & large numbers:** `Bricolage Grotesque`
- **UI text (title, body, label):** `Geist`
- **Logs & harness output:** `Geist Mono`

Sizes and line heights follow the 4/8 rhythm. Confirm SIL OFL licenses before bundling and keep the license files in `design_system/`.

### Elevation & Motion

- **Elevation:** Prefer surface steps plus 1px hairline borders (`borderSubtle`); at most two small layered shadow tokens.
- **Motion:** Duration tokens (`short`, `medium`, `long`) and curve tokens (`standard`, `emphasized`, `exit`). Every motion widget must respect `MediaQuery.disableAnimations`.
- **Flux Motion trial:** `HiveMotion` (fade in, slide in, stagger, page transition) passes motion tokens into `flutter_flux_motion`. `flutter_flux_motion` may **only** be imported inside `design_system/` (wrapped in `MaterialUiCompatibilityBridge` where needed). Exit criteria: if it misbehaves on Flutter 3.50, breaks analysis, or the owner rejects it in Widgetbook, replace `HiveMotion` internals with standard Flutter animations with zero feature changes.

## Icons, Logos & Node Visuals

- **`HiveIcons`:** Wraps the free `hugeicons` package (MIT), stroke rounded style only. Never use `hugeicons_pro` or paid icons. Features never import `hugeicons` directly.
- **Harness logos:** Use the Hugeicons free logo when available; otherwise use the official SVG from the company's press/brand kit after verifying brand guidelines; when guidelines forbid it, fall back to the Hive robot. Expose logos only as `HiveIcons.harness<Name>`.
- **Hive robot SVG:** One flat custom SVG drawn in token colors (no 3D, no glossy mascot), used as the fallback agent face.
- **Node visual registry:** `design_system/` defines `NodeVisual` (icon, label key, optional accent) and rendering widgets (`HiveAgentAvatar` with status). Each node type registers its visual; never `switch` on node type.

## Initial Catalog & Desktop Profile

Initial components: `HiveSideRail` (floating `radiusPanel` panel, collapsed by default, expandable with labels, top header with `HiveHexMark` and collapse/expand `HiveIconButton` side by side when expanded or toggle stacked below the mark with `space1` when collapsed, `space3` before the list, 40 px `space5` items with `spaceHalf` gaps, active item as filled `accent` circle, inset by `spaceHalf` inside the `radiusControl` row when expanded, the only subtle green→black vertical gradient in the app on its background, optional `workspaceSelector: HiveRailWorkspaceSelector(...)` directly under the header (`space2` gap; collapsed, it is a 40px `HiveIconButton` with a `HiveTooltip` that opens `panel` as a full-rail-height `surface1` flyout on the right, closed by Escape, an outside tap, expanding the rail or its `HiveRailSectionController`), optional `section: HiveRailSection(...)` directly after the destinations with no hairline that opens an attached `surface1` flyout panel on hover/click/keyboard or pins beside the rail, optional `collapsibleSection` widget below the destinations/section entry and not built when collapsed, optional bottom-pinned `footerDestinations` below a `borderSubtle` hairline sharing the `selectedIndex`/`onSelected` index space after `destinations`), `HiveRailItem` (40 px `space5` circle, or a `radiusControl` row when expanded, `space3` icon), `HivePageHeader`, `HiveEmptyState`, `HiveButton` (primary/accent, secondary, ghost; sizes; hover, focus, pressed, disabled, loading), `HiveIconButton` (circular), `HiveCard`, `HiveBadge`, `HiveStatusDot` (shape per status, not only color), `HiveAgentAvatar`, `HiveConnectionIndicator`, `HiveHexMark`, `HiveDialog` (modal panel on `surface2` with `radiusPanel`, shown with `showHiveDialog` over a `background` scrim at `scrimOpacity`), `HiveTreeItem` (one row of the hierarchical side rail tree: indentation by `indentLevel`, optional expand chevron, leading status or icon, `label` with a muted `subtitle`, trailing badge, `selected` / `highlighted` states; #63).

**Tray icons:** `HiveTrayAssets` exposes the static system tray icons in `assets/tray/` (Windows `.ico`, Linux `.png`, macOS template `.png`), all derived from the Hive hexagon mark. Regenerate them with `tool/generate_tray_icons.py` (Pillow) instead of editing the files by hand.

F2 additions (#10): `HiveTextField` and `HiveTextArea` (optional `mono`) over one shared `radiusControl` input frame; `HiveChip.removable` / `HiveChip.filter`; `HiveSegmentedControl`; `HiveConfirmDialog` + `showHiveConfirmDialog` (`radiusPanel`, `background` scrim at `scrimOpacity`); `HiveBanner` (inline) and `HiveToast` + `showHiveToast` (transient), both toned by `HiveFeedbackTone`; `HiveMarkdownView` (`package:markdown`, raw HTML shown as text); `HiveMasterDetail`; `HiveCollapsibleSection`. `HiveButtonVariant.danger` is only for confirming a destructive action inside a confirmation. Selected segments and filter chips use the inverse pair (`background` on `onSurface`); feedback tones color only borders and icons, never text, and are tested as UI (3:1) on every surface.

F8 addition (#17): `HiveDiffStat` (`+A ~M -D` summary badge on `surface2` with `radiusControl`, counts in Geist Mono `onSurface`, zero counts in `onSurfaceMuted`; `success`/`warning`/`danger` color only the leading icons, since light `success` and `warning` miss 4.5:1 as text on `surface2`).

F10 additions (#20): `HiveNodeStatus.cancelling` (open ring with a stop square in `warning`; the ring's gap turns slowly, still under `MediaQuery.disableAnimations`) and `HiveNodeStatus.cancellationUncertain` (hollow alert triangle in `danger`). `HiveLogStreamViewer` + `HiveLogStreamController` (Geist Mono lines on `surface1` with `radiusCard`; chunks may end mid-line; `stderr` lines in `danger` text, which reaches 4.5:1 on `surface1` in both themes, plus a `danger` gutter marker; follows new lines until the user scrolls up, then shows a secondary **Jump to bottom** `HiveButton`).

F11 addition (#23): `HiveRailItem.badgeCount` / `HiveRailDestination.badgeCount` (`radiusControl` count badge in `onWarning` on `warning` with a `background` hairline ring; inside the circle's top-right corner when collapsed, trailing the label when expanded; counts above `HiveRailItem.maxBadgeCount` show as `99+`). The badge is excluded from semantics: the consumer passes the count through `semanticLabel` (e.g. `Pauses, 3 pending`).

F12 addition (#21): `HiveTerminalView` + `HiveTerminalController` (VT100/xterm emulator over `xterm2` (ADR 0031: output never touches the clipboard, pointer input suspended outside interactive, drag selects locally in interactive), imported only in `hive_terminal_view.dart`; optional `windowsPty` flag for Windows ConPTY reflow). Raw PTY bytes in through `appendBytes` (UTF-8 decoded across chunks), typed keys out through `onInput` as bytes, screen size in cells through `onResize` after layout (the consumer debounces). `HiveTerminalMode.watch` (read-only, `info` eye icon), `.interactive` (taken over, `accentMuted` keyboard icon, `focusRing` border while focused) and `.ended` (read-only, cursor hidden, no resizes, `onSurfaceMuted` stop icon). Frame: `surface1` panel with `radiusPanel`, screen in a `background` well with `radiusCard`, Geist Mono `mono` role. Colors come from `HiveTerminalColors` (derived from `HiveColors`; every ANSI text color reaches 4.5:1 on the terminal background, and the ANSI fill colors carry `foreground` at 4.5:1).

F15 addition (#22): `HiveMetricTile` (`focal` value in `number` inside `space3`, `compact` value in `display` inside `space2`; value in `onSurface`, Geist `label` in `onSurfaceMuted`; on a `HiveCardSurface` step with `radiusCard` and a hairline border; an optional `HiveFeedbackTone` colors only a leading tone icon, never text; one semantics node labelled `label: value` unless `semanticLabel` is given).

#106 additions: `HiveDialog.confirm(destructive: true)` focuses Cancel. `HiveCard.busy` + `statusLabel` (inert card, one semantics node whose value is the live-region status; the consumer draws any visible status and excludes it from semantics). `HiveIconButton.disabledReason` (while disabled: `surface3` `radiusControl` tooltip with `onSurface` `bodySmall` text and a `borderSubtle` hairline, plus the semantics hint). `HiveFieldFrame`'s well gesture is excluded from semantics so text fields pass the labelled tap target guideline.

#145 / #146 additions:
- `HiveInsetPanel`: non-interactive `surface2` grouping panel with a `borderSubtle` hairline and `radiusCard`, adding no semantics node; padding comes from `HiveInsetPadding` (`tight` `space1`, default `compact` `space2`/`space1`, `comfortable` `space2`).
- `HiveBanner.density`: `HiveBannerDensity.regular` (default) and `.compact` (`space1` padding, `space3` badge and title min height, `bodySmall` message) for inline card feedback; `shrinkWrap: true` hugs content width instead of expanding.
- `HiveSwitch.helperText`: optional muted `bodySmall` text (`onSurfaceMuted`) below the label (requires `label != null`), aligned to the label's start edge (`space6 + space1`), as a non-toggling sibling that keeps its own semantics node and dims when disabled.
- `HiveBadgeTone.neutral` foreground outline: draws a 1px `borderStrong` outline with `radiusControl` in the foreground so the neutral badge boundary reaches 3:1 against `surface2` without changing badge layout size.

#175 addition: `HiveChip.readOnly` (`HiveReadOnlyChip`): no remove button, no selection, no tap target; `removed: true` mutes label and icon to `onSurfaceMuted` on `surface3` with a `borderSubtle` hairline (AA via the existing `onSurfaceMuted` text pairs); the full label is in a tooltip and the semantics node (`semanticLabel` overrides, consumers include `"removed"`).

#177 addition:
- `HiveDropZone`: visual-only drop-target highlight toggled by `active`; draws a `background` scrim at `scrimOpacity`, `focusRing` border at `focusRingWidth`, `radiusPanel` by default, and centered `titleSmall` `onSurface` caption. Fades over `short`/`standardCurve` (through `motion.resolve`); while active, exposes one live-region semantics node labelled with the caption; never takes pointer events (`IgnorePointer`). `HiveDialog.dropActive`/`dropCaption` wraps only the dialog panel in `HiveDropZone`.

#254 addition:
- `HiveSplitter`: uncontrolled two-pane split (`Axis.horizontal` side by side or `Axis.vertical` stacked); `initialPosition` is the first pane's fraction of the space minus the `space2` gap, and `onChanged` reports the updated fraction (the consumer persists it, the design system never does). `minFirst` / `minSecond` default to `space8 * 4` and are re-applied on every layout so a shrinking container never squeezes a pane below its minimum (splitting proportionally when both cannot fit). The grip pill is `borderStrong` idle -> `onSurfaceMuted` hovered -> `onSurface` pressed/dragging, with a `focusRing` stadium ring when focused. The interactive and slider-semantics band is `space6` (48 px) thick with resize cursors, arrow keys nudging by `space2`, percent slider semantics, no animation, and maximize/restore glyphs reusing `HiveIcons.maximize` / `HiveIcons.restore`.

#260 addition:
- `HiveTranscriptView` + `HiveTranscriptController` + sealed `HiveTranscriptBlock` (`HiveTranscriptMessage`, `HiveTranscriptThinking`, `HiveTranscriptToolCall`, `HiveTranscriptToolResult`, `HiveTranscriptError`, `HiveTranscriptFinalResult`, `HiveTranscriptPlainText`): lazy `ListView.builder` transcript on `surface1` with `radiusCard`, polymorphic block rendering, in-place `upsert` by id preserving expanded and show-all state, 200-line `hiveTranscriptCutLines` cut with `Show all` / `Show less`, shared internal `HiveFollowBottomMixin` and `HiveLogLineRow` (reused with `HiveLogStreamViewer`), and `HiveIcons.tool` / `HiveIcons.thinking`.

#381 addition:
- `HiveSuggestionButton`: stateless action button showing a suggested answer in full (`softWrap: true`, no `maxLines`, no ellipsis/clipping) on `surface2` with a `borderSubtle` hairline and `radiusControl` corners, hover/pressed state layer via `hiveStateLayer`, `HiveFocusRing`, `disabledOpacity` when `onPressed` is null, no selected/toggle state, and optional `semanticHint`. `HiveFilterChip` stays single-line.

#408 addition:
- `HiveMeter`: stateless horizontal meter with a `space1`-high pill track (`surface3`) and fill (`accentMuted`, `tone`, or `borderStrong` when `disabled`, clamped to `[0, 1]` with `NaN` drawn empty), a leading tone icon (`HiveIcon(tone.icon)`) before `label` when `tone != null`, wrapping `label` (`onSurface`) and optional `trailing` (`onSurfaceMuted`, never toned), `Opacity(disabledOpacity)` when disabled, and one merged semantics node (`semanticLabel` with `", disabled"` appended when disabled).

#488 addition:
- `HivePage`: single-slot page root for every page inside the app shell (ADR 0039). Insets `child` by `space3` on all sides and draws no background, border, radius or elevation; passes the shell's bounded height through (no scroll view, no header slot, no `scrollable` flag), so pages compose their own `HivePageHeader` and decide their own scrolling. Adds no semantics node or focus stop. Cards placed directly in it use `HiveCardSurface.surface1`. No `hive_lints` rule enforces it; code review does.

#499 addition:
- `HiveTranscriptToolCall` thin one-line row (`_Disclosure(dense: true)`, `radiusControl`, with `space2`/`space1` padding, `typography.label` name + `bodySmall` `onSurfaceMuted` preview on one `Row`) and optional `paths` + `diffs` (`HiveTranscriptDiff`), with `success`/`danger` coloring only the `spaceHalf` diff gutter markers (text stays `onSurface`).
- Five new sealed `HiveTranscriptBlock` variants: `HiveTranscriptUserMessage` (end-aligned `surface2` bubble up to `560` width (`space8 * 8 + space6`), `_CutText`, `HiveAttachmentCard` attachments above the bubble, attachments-only when text is blank, `assert` when both are empty), `HiveTranscriptPlan` (`surface2` card with `HiveTranscriptPlanItem` rows and `HiveTranscriptPlanStatus` icons in `onSurfaceMuted`/`statusRunning`/`success`), `HiveTranscriptEditedFiles` (`surface2` card with `HiveIcons.edit` and truncated `_PathLine`s), `HiveTranscriptDivider` (centered `label` between two `borderSubtle` hairlines), and `HiveTranscriptSlot` (inline widget slot preserving `State` across `upsert` via `ValueKey(id)`).
- `HiveMarkdownView` image fallback (`case 'img'`): renders muted `alt` text or `src` URL when `alt` is blank; never fetches images.

#522 addition: chat icons `HiveIcons.global`, `model`, `effort`, `worktreeExisting`, `send`. The round accent icon button for Send / Stop is `HiveIconButton(variant: HiveButtonVariant.primary)` at the default `medium` (40×40) size; Stop swaps the icon to `HiveIcons.stop`; sending uses `loading`.

#524 addition:
- `HiveToolChip`: 32px `space4`, `radiusControl`, cap `space8*3+space1`, tooltip-when-truncated or explicit `tooltip`, full value as the semantics value, read-only when `onPressed` is null. `capped: false` lifts the cap. Without room for a readable label it becomes a 32px round icon; inside a `HiveToolbarCollapsible` it does so as soon as the label would truncate, and the tooltip adds the hidden label.
- `HiveMenuPanel` and its rows: `MenuAnchor`-based, upward flip, `shadowMedium`, first row focused on open, focus back to the trigger on close, submenus via `SubmenuButton` (hover/focus open inside an open panel; the panel never opens on hover). `HiveMenuSubmenu` lists its options behind a row and `HiveMenuOptions` directly in the panel; both extend `HiveMenuChoices`. A menu with several settings passes `closeOnActivate: false`, so only Escape or an outside click closes it.

#526 addition:
- `HiveChatComposer`: centered 800px (`space8*12+space4`) `surface1` card with `radiusCard` + `borderSubtle` hairline and a `focusRing` while the text area is focused; borderless `TextField` (min `space8` tall, grows to 8 lines); `HiveAttachmentCard`s in a `space1` `Wrap` above the text area, hidden when empty; one vertically centered toolbar row where controls in a `HiveToolbarCollapsible` shrink to icons before any other label truncates; trailing `HiveChatComposerAction` (`HiveChatComposerSend` / `HiveChatComposerStop`) rendered as the 40×40 primary `HiveIconButton` (`busy` → spinner, null `onPressed` + `disabledReason` → disabled/offline, tooltip while enabled). Enter/paste/drop handling stays with the consumer.

#527 addition:
- `HiveTranscriptUserMessage`: `surface2` bubble capped at 560 (`space8 * 8 + space6`) with `radiusCard` corners, a `bottomEnd` `spaceHalf` tail corner and optional `meta`.
- `HiveTranscriptMessageMeta` + `_MetaRow`: opt-in Copy `HiveIconButton` (small ghost, wrapped in `HiveTooltip`) and pre-formatted `time` with `fullDateTime` tooltip.
- `HiveTranscriptTurnAuthor`: `HiveAvatarSize.xSmall` (24) `HiveAgentAvatar` with optional `settingsLabel` (omitted when null, ellipsized with tooltip).
- `HiveTranscriptTurnMeta`: start-aligned `_MetaRow` footer for a finished agent turn.
- `HiveTranscriptPermissionRequest`: `surface2` card with `warning` hairline border, optional `HiveCodeBlock` command, wrapping `actions`, and live-region `statusLabel` (`warning` colors only border and clock icon, never text).
- `HiveTranscriptView.framed`: defaults to `true` (`surface1` card frame); `false` renders directly on the parent background.
- `HiveMarkdownView` inline code: `WidgetSpan` chip (`surface3`, `radiusControl`, `borderSubtle` hairline, `mono`).

#529 addition:
- `HiveRailCollapsibleSection` (borderless `HiveSideRail` collapsible header matching an expanded `HiveRailItem` row with `onSurfaceMuted` `HiveIcons.chat`/label and rotating `chevronDown`, preserving collapsed child state outside focus/semantics) and `HiveIcons.chat`.

#597 addition:
- `HiveTranscriptWorking`: live-region status row (spinner + `label`) shown while a turn runs.
- `HiveTranscriptThinking.title` / `detail` / `running`: with a title it is one dense row, `Thinking <subject>` with a spinner while running and `Thought <duration>` after; without a title it keeps the run transcript look.
- `HiveTranscriptMessage.streaming`: the words a message gains fade in over `medium` (`HiveStreamedText`, a paint-only mask). Text already shown, scrolled back to or present when the view opened never fades, and `MediaQuery.disableAnimations` turns it off. `HiveMarkdownView` rebuilds only the top-level blocks a change touches; draw new kinds of Markdown text with `HiveStreamedText` so they fade too.

#591 addition:
- `HiveAttachmentCard`: an attached file, `space6` high, `surface2`, `radiusControl` and a `borderSubtle` hairline, the same in `HiveChatComposer` and `HiveTranscriptUserMessage`. One subclass per kind: `.image` (`space8 + space1` wide cropped thumbnail without the name, decoded near its size, with `HiveIcons.image` while loading and `HiveIcons.imageBroken` when it fails), `.video` and `.file` (icon and name, capped at `space8*3+space1`). The name is always the tooltip and the semantics label. `onRemoved` adds the round remove button shared with `HiveChip.removable` (Enter, Space, Backspace and Delete).

#598 addition:
- `HiveTranscriptToolGroup`: one dense row (`title` sums up consecutive calls) that expands to one `HiveTranscriptToolCall` row per call, indented by `space3` and again per `depth` for calls a subagent made. `running` adds a spinner before `statusLabel`; a failure inside is only counted there, as text.
- `HiveTranscriptToolCall.icon` / `target` (mono, next to the name; null keeps the preview of `input`) / `result` (`surface2` well, cut at 200 lines) / `resultNote` (muted remark such as `Output not recorded`) / `arguments` + `argumentsLabel` (mono, above the result) / `nestedLabel` (screen reader text, required with `depth`) / `status` + `statusLabel`: `failed` is the only red icon of a tool row and always comes with its text.
- `HiveIcons.mcpServer`.

#604 addition: `HiveIcons.contextUsage`.

#590 addition:
- `HiveWorkspaceButton` (borderless, background-less trigger at rest showing `workspaceIcon`, `workspaceName`, optional `HiveIcons.branch` + `branch` + muted `branchDetail`, and rotating chevron when interactive; read-only when `onPressed` is null) and `HiveWorkspaceRow` (flush-left `leading`, flush-right start-truncated `path` with full tooltip and semantics).
- `HiveChatComposer.footer`: optional borderless row below the card, horizontally aligned with the text field inside `FocusTraversalGroup`.

#599 addition:
- `HiveDiffColors` (derived from `HiveColors`, `HiveTerminalColors` and `HiveSyntaxColors`; every text/syntax pair verified >= 4.5:1 on diff line backgrounds and `plain` on word-highlight backgrounds in both themes).
- `HiveDiffDocument` (`fromTexts`, `fromEdits`, `fromUnifiedDiff`: prefix/suffix-trimmed Myers diff with edit-distance and line-count caps, unchanged context hunks, word-level highlight ranges) + `HiveDiffView` (reusable lazy `ListView.builder` diff viewer with dual tabular line numbers, `val_highlight` language colors, `spaceHalf` gutter bars, `+`/`-` prefixes, hunk headers, truncation notice, compact `shrinkWrap` up to 24 rows when `maxHeight` is set and strictly lazy beyond, full-height fill when `maxHeight` is null for the review panel).
- `HiveTranscriptEditedFiles.files` (`HiveTranscriptEditedFile` + `HiveTranscriptEditedFilesLabels`): interactive file rows showing `+A -R` counts or `Created`/`Deleted` `HiveBadge`s that expand inline into `HiveDiffView`; passing only `paths` keeps the legacy path-only summary.

#600 addition:
- `HiveTranscriptToolCall.images` (`HiveTranscriptToolImage`): thumbnail cards shown directly under the tool header (even while collapsed), matching `HiveAttachmentCard.image` size (`space8 + space1` × `space6`, `surface2`, `radiusControl`, `borderSubtle` hairline, `ResizeImage` decode). Interactive with `HiveInteraction` + `HiveFocusRing` + `HiveTooltip` to open larger; falls back to a non-interactive file-name card with `HiveIcons.imageBroken` when missing or unreadable.

#601 addition:
- `HiveTranscriptToolCall.statusBadge`: optional `HiveBadge(tone: HiveBadgeTone.danger)` shown beside the red alert icon for a failed call (such as `Exit 1`), while `statusLabel` stays the screen-reader value. Its `result` well caps height at `space8 * 4` and scrolls vertically inside the card with a visible `Scrollbar` and keyboard focus when overflowing, keeping `_CutText`'s `Show all` / `Show less` toggle outside the scroll area.

#605 addition:
- `HiveCommandMenu` (`HiveCommandGroup`, `HiveCommandItem`): floating grouped command picker (`surface2`, `radiusCard`, `shadowMedium`, `spaceHalf` padding, `radiusControl` rows with `hiveStateLayer`, `mono` command labels, `bodySmall` muted argument hints and descriptions, auto-scrolled `selectedIndex`, optional `loading` / `emptyLabel`).
- `HiveChatComposer.overlay` / `onOverlayDismissed`: anchors a floating picker above the composer card via `OverlayPortal` + `CompositedTransformFollower` and dismisses on outside tap via a shared `TapRegion` group without shifting the transcript or losing input focus.

#607 addition:
- `HiveChatComposer.mentions`: optional wrapping row of removable chips (`space1` spacing) above the text area, hidden when empty.

#613 addition:
- `HiveMessageQueue` (`surface1` card with `radiusCard` and a `borderSubtle` hairline, above `HiveChatComposer`): `title` and paused `notice` as live regions (`warning` colors only the pause icon), an optional trailing `action`, and `children`. The whole card scrolls when its bounded height is too short. `HiveQueuedMessage` is one row: place, text cut at two lines, optional `attachments` line, and small ghost buttons to edit, move up, move down and remove. Key each row by message id: the focus then follows a moved row, and hops to the other move button at either end.

#617 addition:
- `HiveDiffView.layout` (`HiveDiffLayout.unified` default / `HiveDiffLayout.sideBySide`): paired two-column side-by-side diff rows separated by a `borderSubtle` hairline with synchronized removed/added pairing, syntax colors, and word-level highlights.
- `HiveFileViewer`: lazy `ListView.builder` full-file viewer with `SelectionArea`, 1-based tabular line numbers, `val_highlight` language colors (`HiveDiffColors.syntax`), and optional `highlightedLine` (`surface3` fill + `accent` start marker) with initial scroll-to-line.
- `HiveTranscriptView.onTapLink`: forwards Markdown link taps from `HiveTranscriptMessage` (`HiveMarkdownView`) to the consumer.
#615 addition:
- `HiveTaskList` (`surface1` card with `radiusCard` and a `borderSubtle` hairline, above `HiveChatComposer`): collapsed to one line showing the current task's status icon (`HiveTaskStatus`), ellipsized `currentTask` text, tabular `progress` count, and a rotating chevron; expands (with `HiveMotion` respecting `MediaQuery.disableAnimations`) to the list of `HiveTaskItem`s below a `borderSubtle` hairline, with completed items muted (`onSurfaceMuted`) and struck through. Scrolls when given a bounded height.

**Desktop platform profile:** Windows, Linux, and macOS; mouse + keyboard first. Every interactive component must have a hover state, a visible keyboard focus indicator, and a semantics label. Support desktop density (sidebar, multi-column, master-detail).

## Do and Don't

**Do**
- Near-black backgrounds with dark green-grey surface steps and hairline borders; one lime accent for the primary action and active item only.
- Moderate corners: 8 for controls, 12 for cards, 16 for panels; circles only around lone icons, avatars, switches, and status dots.
- 8-point rhythm; `spaceHalf` only inside small controls.
- Clear hierarchy per screen: one primary action, one focal number or element; vary card sizes and density by importance.
- Large display numbers in Bricolage Grotesque for metrics; Geist for UI; Geist Mono for logs.
- Minimal stroke-rounded icons from `HiveIcons`.
- Harness logos as agent faces; the robot only as fallback.
- Status by shape plus color; WCAG AA contrast measured on composed colors.
- Real product labels and realistic long-text and empty cases.
- Desktop density: sidebar, multi-column, and master-detail layouts; hover and focus states on every interactive element.

**Don't**
- No purple, indigo, or blue-to-purple gradients; no decorative gradients anywhere except the single subtle green→black side rail background.
- No `Inter` as a font.
- No glassmorphism, blur panels, glow halos, 3D blobs, or floating decorative shapes.
- No ✨ sparkle icon as an "AI" marker; the brand mark is the Hive hexagon.
- No emoji as icons; no cute 3D robot mascots (the robot is flat and only a fallback).
- No large diffuse shadows.
- No mixed radii within one role; no pill-shaped text buttons, fields, or rows.
- No literal colors, spacing, radii, font sizes, or durations outside the design system.
- No hero-plus-three-equal-cards layouts; no uniform spacing without hierarchy.
- No mobile layouts stretched across desktop.
- No lorem ipsum, "John Doe", or invented copy in delivered states.
- No ad-hoc accent colors per screen.

## Widgetbook Rules

- `widgetbook/` depends only on `design_system/`. Use `@UseCase` next to components with `widgetbook_annotation` / `widgetbook_generator` (fall back to a manual tree only if the generator cannot resolve in the workspace, and record why).
- Include theme (light/dark), text scale, and desktop viewport addons.
- Every catalog component must have use cases for **every variant and state**.
- Every token group must have a showcase page: colors (with contrast ratios), type scale, spacing, radius, elevation, motion (including the Flux Motion trial), icons, the robot, and harness logos.

## Catalog & Token Requests

Feature agents never invent local tokens or catalog-level widgets. When a feature needs a new token or `Hive*` component, record it in a **Catalog requests** section of the feature spec or file an issue for `design-system-builder`.

## Enforcement Gates

- **`hive_lints`:** Enabled in `frontend/`, disabled in `design_system/` and `widgetbook/`.
- **WCAG AA contrast:** Automated tests verify every foreground/background token pair in both light and dark themes.
- **Goldens & behavior:** Golden tests for every catalog component in light and dark run on **Ubuntu CI only**; behavior widget tests cover stateful components (`HiveSideRail`, `HiveButton`, focus, semantics).
- **Zero tolerance (ADR 0014):** `dart analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed .`, and `dart fix --dry-run` must all report nothing.
