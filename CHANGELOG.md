# Changelog

## 0.4.0

Slider, calendar, markdown rendering, and terminal images.

### Added

- **Slider** (`slider` / `SliderState`) — ←/→/h/l step, PgUp/PgDn
  10 steps, Home/End, click/drag on the track, clamp + step-grid
  snapping (`snapValue` exported), int-friendly and float ranges,
  label + formatted value + unit, focused style.
- **Calendar** (`calendar` / `CalendarState` / `CalDate`) — month
  grid with dimmed adjacent-month days, ←/→ day, ↑/↓ week,
  PgUp/PgDn month, `[`/`]` year, `t` today, Enter confirms
  (`confirmed`/`chosen`), click select / click-again confirm,
  configurable first weekday, injectable `today`. Pure date math
  (`isLeapYear`, `daysInMonth`, `dayOfWeek`, `addDays`,
  `addMonths` with day clamping), exported and tested.
- **Markdown** (`markdown` / `MarkdownState`) — headings,
  bold/italic/bold-italic/strike, inline code, links (styled,
  URL in span; no OSC 8 yet), images as alt text, nested
  unordered/ordered lists, blockquotes, fenced code, horizontal
  rules, pipe tables with alignment; word wrap preserving span
  styles, scroll state (keys + wheel), per-source/width cache.
  `parseMarkdown`, `wrapMarkdown`, `parseInline` exported.
  Unclosed markers render literally.
- **Images** (`PixelBuffer`, `halfBlockImage`, `app.displayImage`)
  — RGBA pixel buffer supplied by the app (no PNG/JPEG decoding),
  box downscale, aspect-preserving half-block (▀) rendering with
  alpha blending; Kitty graphics encoder (chunked base64 RGBA,
  cell placement, delete), Sixel encoder (fixed 6×6×6 cube),
  iTerm2 OSC 1337 encoder from encoded bytes; env-based protocol
  detection with `NIMTUI_IMAGE_PROTOCOL` override; native images
  queued like OSC 52 and written once after the event batch.
- Gallery: 4 new pages (Slider, Calendar, Markdown, Image),
  24 pages total; palette gained goto commands for them.

### Compatibility

- All v0.1–v0.3 APIs keep working unchanged; the existing test
  suite passes as-is. `App` gained an `images` field (shared ref)
  — constructing `App` via `newApp` is unaffected.

### Known limits

- Kitty/Sixel/iTerm2 sequences are byte-level unit-tested, not
  visually verified on a supporting terminal; half-block is the
  verified visual path. No capability probing; detection is
  env-only. Markdown is a documented subset.

## 0.3.0

Charts, form controls, spinner, and clipboard copy.

### Added

- **Sparkline** (`sparkline`) — block-char mini chart with
  auto/explicit range, flat/NaN handling, most-recent-points
  windowing. Pure `sparklineLevels`/`sparklineString` helpers.
- **Bar chart** (`barChart` / `barItem`) — horizontal or vertical
  labeled bars with value labels and theme color cycling.
  `barLengths` scaling is exported for tests.
- **Line chart** (`lineChart` / `lineSeries`) — braille-dot
  rendering (2×4 dots per cell), multiple series, y-axis min/max
  labels, x labels, NaN breaks the line, flat/single-point safe.
  `lineChartDots`/`brailleChar` mapping is exported.
- **Checkbox** (`checkbox` / `CheckboxState`) — `[x]`/`[ ]`,
  Space/Enter toggle, click toggle, focused style.
- **Radio group** (`radioGroup` / `RadioState`) — `(•)`/`( )`,
  ↑/↓/j/k move the highlight, Space/Enter selects, click selects.
- **Select** (`select` / `SelectState`) — dropdown that opens
  below or flips above, clamps to the frame, scrolls long lists,
  type-ahead jump, Esc cancel, Tab closes and passes through to
  the focus ring, mouse open/choose/outside-close.
- **Spinner** (`spinner` / `SpinnerState`) — braille/line/dots/arc
  frame sets, advanced from elapsed monotonic time on the app
  tick (injectable clock for tests), optional label.
- **Clipboard copy** (`app.copyToClipboard`) — OSC 52, queued
  from event handlers and written once after the event batch.
  Copy only; `osc52CopySequence` is exported for custom loops.
- Gallery: 4 new pages (Charts, Controls, Spinner, Clipboard),
  20 pages total; Controls page is a focus-ring form, Ctrl-P
  palette gained goto/copy commands.

### Compatibility

- All v0.1/v0.2 APIs keep working unchanged; the existing test
  suite passes as-is. `App` gained a `clipboard` field (shared
  ref) — constructing `App` via `newApp` is unaffected.

## 0.2.0

The widget set grows up: text editing, overlays, and theming.

### Added

- **Text input** (`input` / `InputState`) — cursor editing
  (←/→, Home/End, Backspace/Delete, Ctrl-A/E/K/U/W, word jumps),
  horizontal scrolling, placeholder, password masking, prompt,
  bracketed paste (newlines stripped). The real terminal cursor
  is positioned at the caret when focused.
- **Textarea** (`textarea` / `TextareaState`) — multi-line editing,
  Enter splits lines, Backspace/Delete join them, ↑/↓/PgUp/PgDn,
  line numbers, horizontal scrolling (no soft-wrap), paste.
- **Focus system** (`FocusRing`) — ordered ids, Tab/Shift-Tab
  cycling, `isFocused(id)` for styling. Lightweight and optional,
  no retained tree.
- **Modal** (`modal` / `ModalState`) — centered dialog (fixed or
  percent size) over a dimmed background; returns the inner rect
  to draw content into; Esc closes.
- **Command palette** (`commandPalette` / `PaletteState`) — fuzzy
  subsequence filtering with scoring, ↑/↓ select, Enter chooses,
  Esc/Ctrl-P cancels.
- **Tree** (`tree` / `TreeNode` / `TreeState`) — nested nodes,
  expand/collapse with →/←/Enter/Space, guide lines, scrolling.
- **Menu** (`menuBar` / `MenuBarState`) — menubar with dropdowns,
  keyboard and mouse, separators, disabled items, shortcuts.
- **Toasts** (`Toasts`) — info/success/warning/error notifications
  stacked in the corner, expiry on the app tick (injectable clock
  for tests), manual dismiss.
- **Theming** (`Theme`) — semantic colors with four built-ins
  (`darkTheme`/`defaultTheme`, `lightTheme`, `highContrastTheme`,
  `draculaTheme`), style helpers, and theme-aware variants of the
  v0.1 widget constructors. Plain v0.1 constructors are unchanged.
- **Frame cursor** — `Frame.setCursor`, `renderHeadlessFrame`;
  focused text widgets set the cursor automatically, other frames
  hide it.
- Gallery: 8 new pages (Input, Textarea, Modal, Palette, Tree,
  Menu, Toast, Theme), keyboard capture on editing pages (q types
  instead of quitting; Esc returns to navigation), Ctrl-P palette
  from anywhere, live theme switching.

### Compatibility

- All v0.1 APIs keep working unchanged; the v0.1 test suite passes
  as-is. New tests cover editing, focus, palette, tree, menu,
  toast expiry, themes, and headless snapshots.

## 0.1.0

First release.

- Core: POSIX ANSI backend (raw mode, alternate screen, SGR mouse,
  bracketed paste, resize/interrupt signals), cell buffer with
  diff rendering, truecolor/256/ANSI colors and attributes.
- Unicode display width for CJK, emoji (ZWJ, flags, skin tones)
  and combining marks, in pure Nim.
- Constraint layout: `length`, `percent`, `fill`, `minSize`,
  `maxSize`, spacing, margins.
- Events: keyboard (incl. Ctrl/Alt, F-keys, shift-tab, basic Kitty
  `CSI u`), mouse, resize, bracketed paste, idle ticks.
- Widgets: block, paragraph, list, table, tabs, gauge, scrollbar.
- Headless rendering (`renderHeadless` + `snapshot`) for tests.
- Examples: hello app and the widget gallery.
