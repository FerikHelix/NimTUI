# NimTUI

An immediate-mode terminal UI library for [Nim](https://nim-lang.org),
inspired by [ratatui](https://ratatui.rs). Describe your UI as a
function of your application state, redraw it every frame, and
NimTUI diffs the result against the previous frame so only changed
cells reach the terminal. Pure Nim, no dependencies, no macro DSL.

> **Status: v0.1.0 — early.** The core (renderer, layout, events)
> and the first widget set work and are tested. Text input,
> textarea, modal dialogs, command palette, tree, menu, toast and
> theming are planned for v0.2. Linux/POSIX first; Windows is not
> supported yet.

## Install

Requires Nim ≥ 2.0 and a C compiler.

```sh
nimble install https://github.com/FerikHelix/NimTUI
```

Or vendor it: clone the repo and add `src` to your `--path`.

## A taste of the API

```nim
import nimtui

var app = newApp()
var selected = 0
var listState = newListState(0)
let items = @["Apples", "Bananas", "Cherries"]

app.run(
  draw = proc(f: var Frame) =
    let rows = f.area.split(vertical, [length(3), fill(), length(1)])
    f.render(blk(title = " NimTUI "), rows[0])
    listState.selected = selected
    f.render(list(items), rows[1], listState)
    f.render(paragraph("↑↓ select · q quit"), rows[2]),
  onEvent = proc(ev: Event): bool =
    if ev.isChar('q') or ev.isCtrl('c'):
      return false
    if ev.kind == evKey:
      case ev.key.kind
      of keyDown: selected = min(selected + 1, items.len - 1)
      of keyUp: selected = max(selected - 1, 0)
      else: discard
    true)
```

Returning `false` from `onEvent` quits. The terminal is restored on
quit, on exception, and on SIGINT/SIGTERM.

## What's inside

- **Renderer** — cell buffer with diff rendering: only changed
  cells are emitted, with cursor-move and style-change
  minimization. Truecolor, 256-color and ANSI colors; bold, dim,
  italic, underline, reverse, strikethrough.
- **Unicode** — display-width handling for wide CJK, emoji
  (including ZWJ sequences, flags, skin tones) and combining marks,
  in pure Nim.
- **Layout** — split any `Rect` vertically or horizontally with
  `length`, `percent`, `fill(weight)`, `minSize` and `maxSize`
  constraints, plus spacing and margins.
- **Events** — keyboard (chars, arrows, Home/End/PgUp/PgDn,
  F-keys, Ctrl/Alt combos, shift-tab, basic Kitty `CSI u`), SGR
  mouse (press/release/drag/wheel with modifiers), resize,
  bracketed paste, and idle ticks.
- **Widgets** — `block` (single/double/rounded/thick borders,
  titles), `paragraph` (word wrap, alignment), `list` and `table`
  (stateful selection + scrolling), `tabs`, `gauge` (fractional
  blocks), `scrollbar`.
- **Headless rendering** — `renderHeadless(w, h, draw)` renders a
  frame into an in-memory buffer; `buffer.snapshot()` turns it into
  text. This is how the test suite verifies rendering without a
  terminal.

## Examples

```sh
nimble hello    # minimal app
nimble gallery  # widget gallery: every widget, keyboard + mouse
```

## Tests

```sh
nimble test
```

## Design notes

- Immediate mode, like ratatui: state lives in your app, widgets
  are values rebuilt each frame, stateful widgets keep a small
  state object (`ListState`, `TableState`) that you own.
- No dependencies beyond the Nim standard library. The POSIX
  backend uses termios raw mode, the alternate screen, SGR mouse
  reporting and bracketed paste.
- `block` is a Nim keyword, so the constructor is `blockWidget`
  (alias `blk`).

## Limitations (v0.1)

- POSIX only (Linux tested; macOS should work via the same ANSI +
  termios path but is unverified). No Windows backend yet.
- No text input/textarea, focus system, modal, command palette,
  tree, menu, toast, or theming yet — planned for v0.2.
- Unicode width is a compact range table, not full UAX #11/#29;
  exotic scripts may differ by a cell from some terminals.
- No Kitty graphics / sixel images, no OSC 52 clipboard yet.

## License

MIT © Ferik Bagas Wardana
