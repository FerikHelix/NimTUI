# NimTUI

An immediate-mode terminal UI library for [Nim](https://nim-lang.org),
inspired by [ratatui](https://ratatui.rs). Describe your UI as a
function of your application state, redraw it every frame, and
NimTUI diffs the result against the previous frame so only changed
cells reach the terminal. Pure Nim, no dependencies, no macro DSL.

> **Status: v0.2.0 — early but usable.** Core renderer, layout,
> events, the v0.1 widget set, plus text input/textarea, focus,
> modal, command palette, tree, menu, toasts and theming — all
> tested headlessly and in a real PTY. Linux/POSIX first; Windows
> is not supported yet. See [CHANGELOG.md](CHANGELOG.md).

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
- **Text editing** — `input` (placeholder, password masking,
  prompt, horizontal scroll) and `textarea` (multi-line, line
  numbers), both with full cursor editing, paste support, and the
  real terminal cursor placed at the caret when focused.
  `FocusRing` cycles focus with Tab/Shift-Tab.
- **Overlays** — `modal` dialogs over a dimmed background,
  `commandPalette` with fuzzy filtering, `menuBar` dropdowns, and
  expiring `toasts` in the corner. Plus a `tree` widget with
  expand/collapse and guide lines.
- **Theming** — semantic `Theme` colors (`darkTheme`,
  `lightTheme`, `highContrastTheme`, `draculaTheme`, or your own)
  with theme-aware variants of every widget constructor.
- **Headless rendering** — `renderHeadless(w, h, draw)` renders a
  frame into an in-memory buffer; `buffer.snapshot()` turns it into
  text. This is how the test suite verifies rendering without a
  terminal.

## Editing, focus, overlays, themes

State objects own the mutable bits; forward events and check the
return value. Enter/Tab/Esc are not consumed by text widgets, so
your app decides what they mean:

```nim
var focus = newFocusRing(["name", "email"])
var name = newInputState()
var email = newInputState()
var paletteState = newPaletteState()
let palette = commandPalette(@[
  command("save", "Save profile", "Ctrl-S"),
  command("quit", "Quit", "q")], theme = darkTheme)

# draw:
f.render(input(placeholder = "Name", prompt = "> ",
               theme = darkTheme),
         nameArea, name, focused = focus.isFocused("name"))
f.render(input(placeholder = "Email", prompt = "> ",
               theme = darkTheme),
         emailArea, email, focused = focus.isFocused("email"))
if paletteState.open:
  f.render(palette, f.area, paletteState)

# events:
if paletteState.open:
  if paletteState.handleEvent(palette, ev):
    if paletteState.chosen >= 0: # run palette.commands[chosen]
      discard
    return true
if ev.isCtrl('p'):
  paletteState.openPalette()
  return true
if focus.handleEvent(ev): return true # Tab cycles
case focus.current
of "name": discard name.handleEvent(ev)
of "email": discard email.handleEvent(ev)
else: discard
```

Modals, menus, trees and toasts follow the same pattern — see the
gallery source (`examples/gallery.nim`) for a working page per
widget, including keyboard capture so `q` types into an input
instead of quitting.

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

## Limitations (v0.2)

- POSIX only (Linux tested; macOS should work via the same ANSI +
  termios path but is unverified). No Windows backend yet.
- Textarea scrolls horizontally instead of soft-wrapping; cursor
  movement is per-rune (combining sequences move in steps).
- Unicode width is a compact range table, not full UAX #11/#29;
  exotic scripts may differ by a cell from some terminals.
- No Kitty graphics / sixel images, no OSC 52 clipboard yet.
  Ctrl-Z suspend is not handled specially.

## License

MIT © Ferik Bagas Wardana
