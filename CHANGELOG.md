# Changelog

## [Unreleased]

## [1.1.1] - 2026-12-23

- Preserve unread crash-recovery edits when moving a note to Trash.
  Restore the note to its original path and reopen it to review those edits.

## [1.1.0] - 2026-12-23

- Drag tabs with a live preview as neighbors slide aside. JotPin restores
  the chosen order and row breaks on the next launch.
- Bring the close button closer to the tab title and separate it with a fine line.
- Right-click a tab to rename, close, or delete its note. Double-clicking
  selects the full name for immediate replacement.
- Move notes to Trash with confirmation from the tab menu or the File menu.

## [1.0.2] - 2026-12-11

- Wait for an explicit choice before loading remote images on first install and
  when upgrading a profile that may have enabled previews automatically.
- Skip selection and spelling geometry work when there is nothing to draw.
- Speed up typing and Backspace in notes with tables, and reduce the time
  for long Markdown previews to finish styling after an edit.
- Refresh the offline US English dictionary to the February 2026 ESDB release.
- Use the public Omarchy session-lock state when it is available.
- Update the bundled GDScript highlighter and Markdown HTML serializer.

## [1.0.1] - 2026-11-22

- Keep Side and Window presentations floating with bundled Hyprland rules.
- Wrap file tabs and improve horizontal wheel scrolling and scrollbar dragging.
- Keep the Live Preview caret on the intended row during typing, Enter,
  Backspace, and Markdown layout changes.
- Preserve literal Markdown markers while typing, align empty quote and table
  rows, and make empty checklist items clickable.
- Reduce editing latency and preserve complete emoji during Backspace.
- Refresh bundled Markdown dependencies and add editor and packaging regressions.
- Initialize private recovery storage at startup so recovery snapshots can be
  saved on fresh installations and after upgrades.
- Preserve saved tab contents and undo history when an older file read finishes
  after a save.

## [1.0.0] - 2026-09-05

- Initial release of JotPin, an on-demand Markdown scratchpad for Omarchy.
- Native Window and Side presentations with one shared editor, file tabs,
  autosave, recovery snapshots, and per-note undo and view state.
- Editable Markdown preview with syntax highlighting, checklists, tables,
  links, image resizing, spellcheck, and adjustable text size.
- Stable startup presentation with a loading fallback for slow content.
- Isolated regression tests, GitHub CI, contributor documentation, and
  security reporting guidance.
