# NimTUI

An immediate-mode terminal UI library for [Nim](https://nim-lang.org),
inspired by [ratatui](https://ratatui.rs). Describe your UI as a
function of your application state, redraw it every frame, and
NimTUI diffs the result against the previous frame so only changed
cells reach the terminal. Pure Nim, no dependencies, no macro DSL.

> **Status: v0.4.0 — early but usable.** Core renderer, layout,
> events, widgets, text input/textarea, focus, modal, command
> palette, tree, menu, toasts, theming, charts, form controls,
> spinner, OSC 52 clipboard copy, slider, calendar, markdown
> rendering and terminal images — all tested headlessly and in a
> real PTY. Linux/POSIX first; Windows is not supported yet.
> See [CHANGELOG.md](CHANGELOG.md).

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
- **Charts** — `sparkline` (block chars), `barChart` (horizontal
  or vertical, labeled, value labels) and `lineChart` (braille
  dots, 2×4 per cell, multiple series, axis labels).
- **Form controls** — `checkbox`, `radioGroup` and `select`
  (dropdown with flip-up, scrolling, type-ahead, mouse), all
  focus-ring friendly, plus a tick-driven `spinner`
  (braille/line/dots/arc).
- **Clipboard** — `app.copyToClipboard(text)` via OSC 52; the
  copy lands on the clipboard of the machine your terminal runs
  on, even over SSH. Copy only (see Limitations).
- **Slider & calendar** — `slider` (keys + click/drag, step
  snapping, int or float) and `calendar` (month grid, keyboard +
  click navigation, injectable today for deterministic tests).
- **Markdown** — `markdown(source, theme)` renders a practical
  subset: headings, bold/italic/code/links, nested lists,
  blockquotes, fenced code, rules and pipe tables, wrapped and
  scrollable. `parseMarkdown`/`wrapMarkdown` are exported.
- **Images** — `halfBlockImage` renders RGBA pixels as ▀ cells in
  any truecolor terminal; Kitty graphics, Sixel and iTerm2
  encoders plus env-based protocol detection for native images.
  No PNG/JPEG decoding (see Limitations).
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

## Charts, controls, spinner, clipboard

Charts are stateless values rebuilt from your data each frame;
controls keep a small state object like the other widgets. Radio
groups move a highlight with ↑/↓ and select with Space/Enter.
Render a `select` after the content below it — its open dropdown
draws over that content:

```nim
var agree = newCheckboxState()
var density = newRadioState(1)
var editor = newSelectState(0)
let densityGroup = radioGroup(
  @["Compact", "Comfortable", "Spacious"], darkTheme)
let editorSelect = select(@["micro", "vim", "helix"], darkTheme)
var spin = newSpinnerState(spinBraille, intervalMs = 80)

# draw:
f.render(sparkline(cpuHistory, darkTheme), sparkArea)
f.render(barChart(@[barItem("Mon", 12.0), barItem("Tue", 7.0)],
                  darkTheme), barArea)
f.render(lineChart(@[lineSeries("cpu", cpuHistory),
                     lineSeries("mem", memHistory)], darkTheme,
                   xLabels = @["00:00", "12:00", "24:00"]),
         lineArea)
f.render(checkbox("Email updates", darkTheme), checkArea, agree,
         focused = focus.isFocused("updates"))
f.render(densityGroup, radioArea, density,
         focused = focus.isFocused("density"))
f.render(editorSelect, selectArea, editor,
         focused = focus.isFocused("editor")) # render last
f.render(spinner("Loading", darkTheme), spinArea, spin)

# events:
if ev.kind == evTick:
  discard spin.advance() # frame from elapsed time, no drift
if editor.open:
  if editor.handleEvent(editorSelect, ev): return true
if focus.handleEvent(ev): return true # Tab cycles
case focus.current
of "updates": discard agree.handleEvent(checkbox("", darkTheme), ev)
of "density": discard density.handleEvent(densityGroup, ev)
of "editor": discard editor.handleEvent(editorSelect, ev)
else: discard
if ev.isChar('c'):
  app.copyToClipboard("hello, clipboard") # OSC 52, once
```

`copyToClipboard` queues the sequence; the app loop writes it
after the event batch. Call it from event handlers, not from
draw. Inside tmux/Zellij it may need passthrough/clipboard
permission; most modern terminals accept OSC 52 writes directly.

## Slider, calendar, markdown, images

```nim
var volume = newSliderState(65)                 # 0..100 step 1
var zoom = newSliderState(1.0, 0.5, 4.0, step = 0.25)
var cal = newCalendarState()                    # selected = today
var mdState = newMarkdownState()
var img = newPixelBuffer(64, 64)                # your RGBA pixels
img.setPixel(10, 10, rgba(255, 0, 0))

# draw:
f.render(slider("Volume", darkTheme, unit = "%"), volArea, volume,
         focused = focus.isFocused("volume"))
f.render(calendar(darkTheme), calArea, cal, focused = true)
f.render(markdown(docSource, darkTheme), mdArea, mdState)
f.render(halfBlockImage(img), imgArea) # any truecolor terminal

# events:
discard volume.handleEvent(slider("Volume", darkTheme), ev)
discard volume.handleMouse(slider("Volume", darkTheme), volArea, ev)
if cal.handleEvent(calendar(darkTheme), ev) and cal.confirmed:
  echo "picked ", cal.chosen        # CalDate, $ gives 2026-12-28
discard mdState.handleEvent(ev, pageHeight = mdArea.height)
if ev.kind == evKey and ev.key.kind == keyEnter:
  discard app.displayImage(img, imgArea) # detected protocol,
                                         # queued like OSC 52
```

Markdown subset: headings, `**bold**`, `*italic*`, `` `code` ``,
`[links](url)` (styled + URL kept in the span; no OSC 8 yet),
nested lists, blockquotes, fenced code, rules, pipe tables with
alignment. Unclosed markers render literally. No HTML, reference
links, footnotes or syntax highlighting.

Images: the app supplies RGBA pixels (`PixelBuffer`) or, for
iTerm2, encoded file bytes — NimTUI does not decode or encode
PNG/JPEG. Half-block is the visually verified path; Kitty/Sixel/
iTerm2 sequences are byte-level tested but were not visually
verified on a supporting terminal during development.
`detectImageProtocol()` reads env vars only (no capability
probing); `NIMTUI_IMAGE_PROTOCOL=kitty|sixel|iterm2|halfblock`
overrides. Reserve blank cells under native images — the diff
renderer does not know they are there.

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

## Limitations (v0.4)

- POSIX only (Linux tested; macOS should work via the same ANSI +
  termios path but is unverified). No Windows backend yet.
- Textarea scrolls horizontally instead of soft-wrapping; cursor
  movement is per-rune (combining sequences move in steps).
- Unicode width is a compact range table, not full UAX #11/#29;
  exotic scripts may differ by a cell from some terminals.
- Images: no PNG/JPEG decoding or encoding; Kitty/Sixel/iTerm2
  encoders are byte-tested, not visually verified on supporting
  hardware; detection is env-based with no capability probing;
  multiplexers may need passthrough. Half-block rendering is the
  verified visual path. Sixel uses a fixed 6×6×6 color cube, so
  gradients band.
- Markdown is a subset (see above); links are styled spans with
  URLs, not OSC 8 hyperlinks; code/table lines clip instead of
  wrapping.
- Ctrl-Z suspend is not handled specially.
- Clipboard is OSC 52 **copy only** — reading the clipboard back
  is not implemented (terminals block it for security), and
  multiplexers (tmux/Zellij) may need passthrough settings.
- Bar chart values are clamped to >= 0; line chart series that
  share a cell merge their dots and the later series' color wins.

## License

MIT © Ferik Bagas Wardana
