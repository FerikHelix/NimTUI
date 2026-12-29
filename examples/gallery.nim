## NimTUI widget gallery — the showcase app.
##
## Every built-in widget gets a page. Navigate with ↑/↓ (or click
## the sidebar), interact with the current demo using ←/→, quit
## with q.
##
## Run with: nimble gallery
##       or: nim c -d:release --path:src -o:bin/gallery examples/gallery.nim
##           ./bin/gallery

import std/strutils
import nimtui

const
  accent = rgb(0, 200, 255)
  accentDim = rgb(0, 110, 150)
  panelBg = rgb(24, 28, 38)
  textCol = rgb(220, 228, 240)
  muted = rgb(130, 140, 160)

let pages = @["Block", "Paragraph", "List", "Table", "Tabs", "Gauge",
              "Scrollbar", "Colors"]

var
  page = 0
  sidebarState = newListState(0)
  demoListState = newListState(2)
  demoTableState = newTableState(1)
  tabSelected = 1
  gaugeRatio = 0.62
  scrollPos = 12
  tickCount = 0
  sidebarRect: Rect
  mainRect: Rect

let fruits = @["Apples", "Bananas", "Cherries", "Dates", "Elderberries",
               "Figs", "Grapes", "Honeydew", "Imbe", "Jackfruit",
               "Kiwis", "Lemons", "Mangoes", "Nectarines", "Oranges"]

let tableRows = @[
  @["nimtui", "0.1.0", "immediate-mode TUI"],
  @["illwill", "0.4.1", "low-level terminal"],
  @["tatui", "1.0.0", "ratatui-style widgets"],
  @["illview", "0.1.0", "retained, Turbo Vision"],
  @["loom", "0.2.1", "reactive signals"],
  @["ngum", "0.1.0", "gum-style toolkit"],
]

proc headerBlock(): Block =
  blockWidget(borderType = borderRounded,
              style = style(fg = textCol, bg = panelBg),
              borderStyle = style(fg = accentDim, bg = panelBg))

proc drawBlockPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [fill(), fill()], spacing = 1)
  let top = rows[0].split(horizontal, [fill(), fill()], spacing = 2)
  let bottom = rows[1].split(horizontal, [fill(), fill()], spacing = 2)
  let demos = [
    ("single", borderSingle), ("double", borderDouble),
    ("rounded", borderRounded), ("thick", borderThick)]
  let cells = [top[0], top[1], bottom[0], bottom[1]]
  for i, (name, bt) in demos:
    let b = blockWidget(title = " " & name & " ", borderType = bt,
                        borderStyle = style(fg = accent),
                        titleStyle = style(fg = brightWhite,
                                           attrs = {attrBold}))
    f.render(b, cells[i])
    f.render(paragraph("Border type: " & name & "\nTitles sit on the " &
                       "top border.", style = style(fg = muted)),
             b.innerArea(cells[i]).inner(1, 0))

proc drawParagraphPage(f: var Frame, area: Rect) =
  let cols = area.split(horizontal, [fill(), fill()], spacing = 2)
  let b1 = blockWidget(title = " wrapped ", borderType = borderRounded,
                       borderStyle = style(fg = accent))
  f.render(b1, cols[0])
  f.render(paragraph(
    "NimTUI paragraphs wrap text to the width of their area, " &
    "respecting Unicode display width — CJK characters and emoji " &
    "take two cells: 你好世界 🎉🚀✨ and combining marks like e\u0301 " &
    "take none.\n\nLong words are hard-broken so nothing ever " &
    "overflows the frame.",
    style = style(fg = textCol)), b1.innerArea(cols[0]).inner(1, 0))
  let b2 = blockWidget(title = " aligned ", borderType = borderRounded,
                       borderStyle = style(fg = accent))
  f.render(b2, cols[1])
  let inner = b2.innerArea(cols[1]).inner(1, 0)
  let rows = inner.split(vertical, [length(1), length(1), length(1),
                                    length(2)])
  f.render(paragraph("left aligned", style = style(fg = textCol)),
           rows[0])
  f.render(paragraph("centered", style = style(fg = accent),
                     alignment = alignCenter), rows[1])
  f.render(paragraph("right aligned", style = style(fg = textCol),
                     alignment = alignRight), rows[2])
  f.render(paragraph("bold, italic, underline, dim, reverse, " &
                     "strikethrough — all in the Style type.",
                     style = style(fg = muted, attrs = {attrItalic})),
           rows[3])

proc drawListPage(f: var Frame, area: Rect) =
  let cols = area.split(horizontal, [percent(55), fill()], spacing = 2)
  let b = blockWidget(title = " fruits (←/→ to select) ",
                      borderType = borderRounded,
                      borderStyle = style(fg = accent))
  f.render(b, cols[0])
  let inner = b.innerArea(cols[0])
  let listArea = rect(inner.x, inner.y, max(inner.width - 1, 0),
                      inner.height)
  f.render(list(fruits,
                style = style(fg = textCol),
                highlightStyle = style(fg = black, bg = accent,
                                       attrs = {attrBold})),
           listArea, demoListState)
  f.render(scrollbar(vertical, fruits.len, demoListState.offset,
                     inner.height,
                     style = style(fg = accentDim),
                     thumbStyle = style(fg = accent)),
           rect(inner.right - 1, inner.y, 1, inner.height))
  let sel = fruits[demoListState.selected]
  f.render(paragraph("Selected: " & sel & "\n\nLists are stateful " &
                     "widgets: the app owns a ListState, the widget " &
                     "keeps the selection visible and scrolls as " &
                     "needed.\n\nThis list has " & $fruits.len &
                     " items in a " & $inner.height & "-row viewport.",
                     style = style(fg = textCol)), cols[1])

proc drawTablePage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [fill(), length(3)], spacing = 1)
  let b = blockWidget(title = " Nim TUI ecosystem (←/→ to select) ",
                      borderType = borderRounded,
                      borderStyle = style(fg = accent))
  f.render(b, rows[0])
  f.render(table(@["package", "version", "style"], tableRows,
                 widths = @[length(14), length(10), fill()],
                 style = style(fg = textCol),
                 headerStyle = style(fg = accent, attrs = {attrBold}),
                 highlightStyle = style(fg = black, bg = accent,
                                        attrs = {attrBold})),
           b.innerArea(rows[0]).inner(1, 0), demoTableState)
  let sel = tableRows[demoTableState.selected]
  f.render(paragraph("Selected: " & sel[0] & " " & sel[1] & " — " &
                     sel[2] & ". Column widths are layout " &
                     "constraints: length, percent, fill, min, max.",
                     style = style(fg = muted)), rows[1])

proc drawTabsPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [length(3), fill()], spacing = 1)
  let b = blockWidget(title = " tabs (←/→ to switch) ",
                      borderType = borderRounded,
                      borderStyle = style(fg = accent))
  f.render(b, rows[0])
  f.render(tabs(["Overview", "Widgets", "Layout", "Events"],
                selected = tabSelected,
                style = style(fg = muted),
                highlightStyle = style(fg = accent,
                                       attrs = {attrBold, attrUnderline})),
           b.innerArea(rows[0]).inner(1, 0))
  let bodies = [
    "Overview: an immediate-mode TUI library for Nim, inspired by ratatui.",
    "Widgets: block, paragraph, list, table, tabs, gauge, scrollbar.",
    "Layout: split any rect with length / percent / fill / min / max constraints.",
    "Events: keyboard, mouse, resize, bracketed paste, and idle ticks."]
  f.render(paragraph(bodies[tabSelected], style = style(fg = textCol)),
           rows[1].inner(1, 0))

proc drawGaugePage(f: var Frame, area: Rect) =
  let rows = area.split(vertical,
                        [length(3), length(3), length(3), fill()],
                        spacing = 1)
  let animated = 0.5 + 0.45 * float((tickCount mod 40) - 20) / 20.0
  f.render(gauge(gaugeRatio, label = "manual " &
                 $(int(gaugeRatio * 100)) & "%  (←/→)",
                 style = style(fg = muted),
                 filledStyle = style(fg = accent)), rows[0])
  f.render(gauge(animated, label = "animated",
                 style = style(fg = muted),
                 filledStyle = style(fg = rgb(120, 230, 140))),
           rows[1])
  f.render(gaugePercent(88, label = "88% of quota",
                        style = style(fg = muted),
                        filledStyle = style(fg = rgb(255, 180, 80))),
           rows[2])
  f.render(paragraph("Gauges render fractional blocks (▏▎▍▌▋▊▉█) " &
                     "for sub-cell precision, with the label centered " &
                     "over the bar.", style = style(fg = muted)),
           rows[3])

proc drawScrollbarPage(f: var Frame, area: Rect) =
  let cols = area.split(horizontal, [fill(), length(2)], spacing = 1)
  var lines: seq[string]
  for i in 0 ..< 60:
    lines.add "line " & align($(i + 1), 2) & " — scroll with ←/→"
  let visible = cols[0].height
  scrollPos = clamp(scrollPos, 0, max(lines.len - visible, 0))
  var text = ""
  for i in scrollPos ..< min(scrollPos + visible, lines.len):
    if text.len > 0: text.add '\n'
    text.add lines[i]
  f.render(paragraph(text, style = style(fg = textCol), wrap = false),
           cols[0])
  f.render(scrollbar(vertical, lines.len, scrollPos, visible,
                     style = style(fg = accentDim),
                     thumbStyle = style(fg = accent)),
           rect(cols[1].x, cols[1].y, 1, cols[1].height))

proc drawColorsPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [length(2), length(2), fill()],
                        spacing = 1)
  f.render(paragraph("16 ANSI colors:", style = style(fg = muted)),
           rows[0])
  let ansiColors = [black, red, green, yellow, blue, magenta, cyan,
                    white, brightBlack, brightRed, brightGreen,
                    brightYellow, brightBlue, brightMagenta,
                    brightCyan, brightWhite]
  var x = rows[0].x
  for c in ansiColors:
    discard f.buf.setString(x, rows[0].y + 1, "██", style(fg = c))
    x += 3
  f.render(paragraph("24-bit truecolor gradient:",
                     style = style(fg = muted)), rows[1])
  let w = max(rows[1].width, 1)
  for i in 0 ..< w:
    let t = i.float / w.float
    let c = rgb(int(255.0 * t), int(200.0 * (1.0 - t)),
                int(255.0 * (1.0 - t)))
    f.buf.setCell(rows[1].x + i, rows[1].y + 1, "█", style(fg = c))
  f.render(paragraph(
    "Styles combine foreground, background and attributes:\n" &
    "bold · dim · italic · underline · reverse · strikethrough\n\n" &
    "256-color palette indexes are supported too, via indexed(n).",
    style = style(fg = textCol)), rows[2])

proc draw(f: var Frame) =
  let rows = f.area.split(vertical, [length(3), fill(), length(1)])
  # Header
  let hb = headerBlock()
  f.render(hb, rows[0])
  let hInner = hb.innerArea(rows[0]).inner(1, 0)
  discard f.buf.setString(hInner.x, hInner.y, "NimTUI",
                          style(fg = accent, bg = panelBg,
                                attrs = {attrBold}))
  discard f.buf.setString(hInner.x + 8, hInner.y,
                          "widget gallery · v0.1.0",
                          style(fg = muted, bg = panelBg))
  # Body: sidebar + main
  let cols = rows[1].split(horizontal, [length(22), fill()], spacing = 1)
  sidebarRect = cols[0]
  mainRect = cols[1]
  let sb = blockWidget(title = " widgets ", borderType = borderRounded,
                       borderStyle = style(fg = accentDim),
                       titleStyle = style(fg = muted))
  f.render(sb, cols[0])
  sidebarState.selected = page
  f.render(list(pages,
                style = style(fg = textCol),
                highlightStyle = style(fg = black, bg = accent,
                                       attrs = {attrBold})),
           sb.innerArea(cols[0]), sidebarState)
  let main = cols[1].inner(1, 1)
  case page
  of 0: drawBlockPage(f, main)
  of 1: drawParagraphPage(f, main)
  of 2: drawListPage(f, main)
  of 3: drawTablePage(f, main)
  of 4: drawTabsPage(f, main)
  of 5: drawGaugePage(f, main)
  of 6: drawScrollbarPage(f, main)
  else: drawColorsPage(f, main)
  # Footer
  f.render(paragraph(" ↑↓ page · ←→ interact · click sidebar · q quit",
                     style = style(fg = muted, bg = panelBg)),
           rows[2])

proc interact(dir: int) =
  case page
  of 2:
    if dir > 0: demoListState.selectNext(fruits.len)
    else: demoListState.selectPrev(fruits.len)
  of 3:
    if dir > 0: demoTableState.selectNext(tableRows.len)
    else: demoTableState.selectPrev(tableRows.len)
  of 4:
    tabSelected = clamp(tabSelected + dir, 0, 3)
  of 5:
    gaugeRatio = clamp(gaugeRatio + dir.float * 0.05, 0.0, 1.0)
  of 6:
    scrollPos = max(scrollPos + dir * 3, 0)
  else:
    discard

proc onEvent(ev: Event): bool =
  if ev.isChar('q') or ev.isCtrl('c'):
    return false
  case ev.kind
  of evTick:
    tickCount += 1
  of evKey:
    case ev.key.kind
    of keyDown:
      page = min(page + 1, pages.len - 1)
    of keyUp:
      page = max(page - 1, 0)
    of keyRight:
      interact(1)
    of keyLeft:
      interact(-1)
    of keyChar:
      if ev.isChar('j'): page = min(page + 1, pages.len - 1)
      elif ev.isChar('k'): page = max(page - 1, 0)
    else:
      discard
  of evMouse:
    if ev.mouse.kind == mousePress and ev.mouse.button == btnLeft:
      let inner = sidebarRect.inner(1, 1)
      if inner.contains(ev.mouse.x, ev.mouse.y):
        let idx = ev.mouse.y - inner.y
        if idx >= 0 and idx < pages.len:
          page = idx
    elif ev.mouse.kind == mouseWheelDown:
      page = min(page + 1, pages.len - 1)
    elif ev.mouse.kind == mouseWheelUp:
      page = max(page - 1, 0)
  else:
    discard
  true

var app = newApp(tickRateMs = 100)
app.run(draw = draw, onEvent = onEvent)
