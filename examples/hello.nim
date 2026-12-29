## Minimal NimTUI app: a titled block, a paragraph, a footer.
## Run with: nimble hello   (or: nim c -r --path:src examples/hello.nim)

import nimtui

var app = newApp()
var selected = 0
var listState = newListState(0)
let items = @["Apples", "Bananas", "Cherries", "Dates"]

app.run(
  draw = proc(f: var Frame) =
    let rows = f.area.split(vertical, [length(3), fill(), length(1)])
    f.render(blockWidget(title = " NimTUI ",
                         borderType = borderRounded,
                         borderStyle = style(fg = cyan),
                         titleStyle = style(fg = brightWhite,
                                            attrs = {attrBold})),
             rows[0])
    let inner = rows[1].inner(2, 1)
    let cols = inner.split(horizontal, [percent(50), fill()], spacing = 2)
    f.render(paragraph("Hello, terminal!\n\nThis UI is redrawn from " &
                       "state every frame; only changed cells are " &
                       "written to the terminal."),
             cols[0])
    listState.selected = selected
    f.render(list(items,
                  highlightStyle = style(fg = black, bg = cyan,
                                         attrs = {attrBold})),
             cols[1], listState)
    f.render(paragraph("↑↓ select · q quit",
                       style = style(fg = brightBlack)),
             rows[2]),
  onEvent = proc(ev: Event): bool =
    if ev.isChar('q') or ev.isCtrl('c'):
      return false
    if ev.kind == evKey:
      case ev.key.kind
      of keyDown: selected = min(selected + 1, items.len - 1)
      of keyUp: selected = max(selected - 1, 0)
      else: discard
    true)
