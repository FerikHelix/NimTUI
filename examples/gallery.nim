## NimTUI widget gallery — the showcase app.
##
## Every built-in widget gets a page. Navigate with ↑/↓ (or click
## the sidebar), interact with ←/→, quit with q. Input, Textarea,
## Tree, Controls, Slider, Calendar and Markdown pages capture
## the keyboard while active (so q types instead of quitting) —
## Esc returns to navigation. Ctrl-P opens the command palette
## from anywhere.
##
## Run with: nimble gallery
##       or: nim c -d:release --path:src -o:bin/gallery examples/gallery.nim
##           ./bin/gallery

import std/math
import std/unicode
import nimtui

let pages = @["Block", "Paragraph", "List", "Table", "Tabs", "Gauge",
              "Scrollbar", "Colors", "Input", "Textarea", "Modal",
              "Palette", "Tree", "Menu", "Toast", "Theme",
              "Charts", "Controls", "Spinner", "Clipboard",
              "Slider", "Calendar", "Markdown", "Image"]

const
  pageInput = 8
  pageTextarea = 9
  pageModal = 10
  pagePalette = 11
  pageTree = 12
  pageMenu = 13
  pageToast = 14
  pageTheme = 15
  pageCharts = 16
  pageControls = 17
  pageSpinner = 18
  pageClipboard = 19
  pageSlider = 20
  pageCalendar = 21
  pageMarkdown = 22
  pageImage = 23

var app = newApp(tickRateMs = 100)

var
  page = 0
  capture = false ## keyboard captured by editing/controls pages
  themeIdx = 0
  sidebarState = newListState(0)
  demoListState = newListState(2)
  demoTableState = newTableState(1)
  tabSelected = 1
  gaugeRatio = 0.62
  scrollPos = 12
  tickCount = 0
  sidebarRect: Rect
  mainRect: Rect
  menuRect: Rect
  treeRect: Rect
  inputRects: seq[Rect]

  # v0.2 demo state
  focusRing = newFocusRing(["name", "email", "password"])
  nameState = newInputState("Ferik")
  emailState = newInputState("")
  passwordState = newInputState("")
  notesState = newTextareaState(
    "NimTUI v0.4 notes\n" &
    "- input + textarea with real cursor\n" &
    "- modal, command palette, tree, menu\n" &
    "- toasts and themes\n" &
    "- charts, controls, spinner, OSC 52\n" &
    "- slider, calendar, markdown, images\n" &
    "Type here — Esc returns to navigation.")
  modalState = ModalState(open: false)
  paletteState = newPaletteState()
  lastCommand = "(none yet)"
  treeState = newTreeState(0)
  menuState = newMenuBarState()
  menuStatus = "(nothing chosen yet)"
  toasts = newToasts()

  # v0.3 demo state
  controlsFocus = newFocusRing(
    ["updates", "notifications", "density", "editor"])
  updatesState = newCheckboxState(false)
  notificationsState = newCheckboxState(true)
  densityState = newRadioState(1)
  editorState = newSelectState(0)
  checkboxRects: seq[Rect]
  radioRect: Rect
  selectRect: Rect
  spinnerStates = [newSpinnerState(spinBraille, 80),
                   newSpinnerState(spinLine, 120),
                   newSpinnerState(spinDots, 300),
                   newSpinnerState(spinArc, 150)]
  clipboardStatus = "(nothing copied yet)"

  # v0.4 demo state
  sliderFocus = newFocusRing(["volume", "brightness", "zoom"])
  volumeState = newSliderState(65)
  brightnessState = newSliderState(80)
  zoomState = newSliderState(1.0, 0.5, 4.0, step = 0.25)
  sliderRects: seq[Rect]
  calState = newCalendarState()
  calStatus = "(nothing chosen yet)"
  calRect: Rect
  mdState = newMarkdownState()
  mdAreaHeight = 10
  imageStatus = "(no native image emitted yet)"
  imageRect: Rect

const clipboardSample = "Hello from NimTUI v0.4 — copied via OSC 52!"

const markdownSample = """
# NimTUI Markdown

A **bold** claim, an *italic* aside, `inline code`, and a
[link to Nim](https://nim-lang.org) — all styled and wrapped
to the width of this pane. Resize the terminal and watch the
text reflow; scroll with the arrow keys or the wheel.

## Features

- Headings, lists, quotes, code, tables, rules
- Nested items
  - like this one
  - and this one
- **Bold with *nested italic* inside**

1. First ordered item
2. Second ordered item
3. Third, with `code`

> Blockquotes are dimmed and italic, with an accent bar.
> They wrap too, keeping the bar on every line.

```nim
var app = newApp()
app.run(draw = draw, onEvent = onEvent)
```

| Widget   | Since | Notes            |
|:---------|------:|:-----------------|
| Slider   |   0.4 | keys + mouse     |
| Calendar |   0.4 | injectable today |
| Markdown |   0.4 | this page        |
| Image    |   0.4 | half-block/Kitty |

---

Unclosed markers like **this render literally, and escapes
like \*this\* stay plain. That is the whole subset — no
HTML, no footnotes, no syntax highlighting (yet).
"""

proc demoImage(): PixelBuffer =
  ## Procedural sunset: gradient sky, sun disc, dark hills.
  result = newPixelBuffer(96, 96)
  for y in 0 ..< 96:
    for x in 0 ..< 96:
      let t = y.float / 95.0
      var r = int(30.0 + 225.0 * t)
      var g = int(20.0 + 110.0 * t * t)
      var b = int(90.0 - 60.0 * t)
      let dx = x - 62
      let dy = y - 38
      if dx * dx + dy * dy < 18 * 18:
        r = 255; g = 220; b = 120
      let hill = 72 + int(8.0 * sin(x.float / 11.0))
      if y > hill:
        r = 24; g = 34; b = 30
      result.setPixel(x, y, rgba(r, g, b))


proc theme(): Theme = builtinThemes[themeIdx]
proc accent(): Color = theme().accent
proc muted(): Color = theme().muted
proc textCol(): Color = theme().fg

proc editorSelect(): Select =
  select(@["micro", "vim", "helix", "emacs", "zed"], theme())

proc densityGroup(): RadioGroup =
  radioGroup(@["Compact", "Comfortable", "Spacious"], theme())

let fruits = @["Apples", "Bananas", "Cherries", "Dates", "Elderberries",
               "Figs", "Grapes", "Honeydew", "Imbe", "Jackfruit",
               "Kiwis", "Lemons", "Mangoes", "Nectarines", "Oranges"]

let tableRows = @[
  @["nimtui", "0.4.0", "immediate-mode TUI"],
  @["illwill", "0.4.1", "low-level terminal"],
  @["tatui", "1.0.0", "ratatui-style widgets"],
  @["illview", "0.1.0", "retained, Turbo Vision"],
  @["loom", "0.2.1", "reactive signals"],
  @["ngum", "0.1.0", "gum-style toolkit"],
]

let treeRoots = @[
  treeNode("nimtui", @[
    treeNode("src", @[
      treeNode("nimtui", @[
        treeNode("app.nim"), treeNode("backend.nim"),
        treeNode("buffer.nim"), treeNode("event.nim"),
        treeNode("focus.nim"), treeNode("input.nim"),
        treeNode("layout.nim"), treeNode("menu.nim"),
        treeNode("overlay.nim"), treeNode("style.nim"),
        treeNode("theme.nim"), treeNode("tree.nim"),
        treeNode("chart.nim"), treeNode("controls.nim"),
        treeNode("clipboard.nim"), treeNode("slider.nim"),
        treeNode("calendar.nim"), treeNode("markdown.nim"),
        treeNode("image.nim"),
        treeNode("unicode_width.nim"), treeNode("widgets.nim"),
      ], expanded = true),
      treeNode("nimtui.nim"),
    ], expanded = true),
    treeNode("examples", @[
      treeNode("gallery.nim"), treeNode("hello.nim")]),
    treeNode("tests", @[
      treeNode("tbuffer.nim"), treeNode("tevent.nim"),
      treeNode("tlayout.nim"), treeNode("twidgets.nim"),
      treeNode("twidgets2.nim"), treeNode("twidgets3.nim"),
      treeNode("twidgets4.nim")]),
    treeNode("README.md"),
    treeNode("CHANGELOG.md"),
    treeNode("nimtui.nimble"),
  ], expanded = true),
]

proc currentMenuBar(): MenuBar =
  menuBar(@[
    menu("File", @[
      menuItem("New", "Ctrl-N"),
      menuItem("Open…", "Ctrl-O"),
      menuSeparator(),
      menuItem("Save", "Ctrl-S"),
      menuItem("Save As…", "", enabled = false),
      menuSeparator(),
      menuItem("Quit", "q")]),
    menu("Edit", @[
      menuItem("Undo", "Ctrl-Z"),
      menuItem("Redo", "Ctrl-Y"),
      menuSeparator(),
      menuItem("Cut", "Ctrl-X"),
      menuItem("Copy", "Ctrl-C"),
      menuItem("Paste", "Ctrl-V")]),
    menu("View", @[
      menuItem("Cycle theme", "t"),
      menuItem("Command palette", "Ctrl-P"),
      menuItem("Push toast", "1")]),
    menu("Help", @[
      menuItem("About NimTUI"),
      menuItem("Keyboard shortcuts")]),
  ], theme = theme())

proc currentPalette(): CommandPalette =
  commandPalette(@[
    command("goto-input", "Go to Input page", "page"),
    command("goto-textarea", "Go to Textarea page", "page"),
    command("goto-tree", "Go to Tree page", "page"),
    command("goto-menu", "Go to Menu page", "page"),
    command("goto-theme", "Go to Theme page", "page"),
    command("goto-charts", "Go to Charts page", "page"),
    command("goto-controls", "Go to Controls page", "page"),
    command("goto-spinner", "Go to Spinner page", "page"),
    command("goto-clipboard", "Go to Clipboard page", "page"),
    command("goto-slider", "Go to Slider page", "page"),
    command("goto-calendar", "Go to Calendar page", "page"),
    command("goto-markdown", "Go to Markdown page", "page"),
    command("goto-image", "Go to Image page", "page"),
    command("copy-sample", "Copy sample text (OSC 52)", "c"),
    command("open-modal", "Open modal dialog", "Enter"),
    command("push-toast", "Push a toast", "1"),
    command("cycle-theme", "Cycle theme", "t"),
    command("quit", "Quit gallery", "q"),
  ], theme = theme())

proc setPage(n: int) =
  page = clamp(n, 0, pages.len - 1)
  capture = page in {pageInput, pageTextarea, pageTree, pageControls,
                     pageSlider, pageCalendar, pageMarkdown}
  editorState.open = false

proc cycleTheme() =
  themeIdx = (themeIdx + 1) mod builtinThemes.len
  discard toasts.push("Theme: " & theme().name, toastInfo)

# ------------------------------------------------------------- v0.1 pages

proc drawBlockPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [fill(), fill()], spacing = 1)
  let top = rows[0].split(horizontal, [fill(), fill()], spacing = 2)
  let bottom = rows[1].split(horizontal, [fill(), fill()], spacing = 2)
  let demos = [
    ("single", borderSingle), ("double", borderDouble),
    ("rounded", borderRounded), ("thick", borderThick)]
  let cells = [top[0], top[1], bottom[0], bottom[1]]
  for i, (name, bt) in demos:
    let b = blockWidget(theme(), title = " " & name & " ",
                        borderType = bt, focused = true)
    f.render(b, cells[i])
    f.render(paragraph("Border type: " & name & "\nTitles sit on the " &
                       "top border.", theme()),
             b.innerArea(cells[i]).inner(1, 0))

proc drawParagraphPage(f: var Frame, area: Rect) =
  let cols = area.split(horizontal, [fill(), fill()], spacing = 2)
  let b1 = blk(theme(), title = " wrapped ",
               borderType = borderRounded, focused = true)
  f.render(b1, cols[0])
  f.render(paragraph(
    "NimTUI paragraphs wrap text to the width of their area, " &
    "respecting Unicode display width — CJK characters and emoji " &
    "take two cells: 你好世界 🎉🚀✨ and combining marks like e\u0301 " &
    "take none.\n\nLong words are hard-broken so nothing ever " &
    "overflows the frame.", theme()),
    b1.innerArea(cols[0]).inner(1, 0))
  let b2 = blk(theme(), title = " aligned ",
               borderType = borderRounded, focused = true)
  f.render(b2, cols[1])
  let inner = b2.innerArea(cols[1]).inner(1, 0)
  let rows = inner.split(vertical, [length(1), length(1), length(1),
                                    length(2)])
  f.render(paragraph("left aligned", theme()), rows[0])
  f.render(paragraph("centered", style = theme().accentStyle,
                     alignment = alignCenter), rows[1])
  f.render(paragraph("right aligned", theme(),
                     alignment = alignRight), rows[2])
  f.render(paragraph("bold, italic, underline, dim, reverse, " &
                     "strikethrough — all in the Style type.",
                     style = style(fg = muted(), bg = theme().bg,
                                   attrs = {attrItalic})),
           rows[3])

proc drawListPage(f: var Frame, area: Rect) =
  let cols = area.split(horizontal, [percent(55), fill()], spacing = 2)
  let b = blk(theme(), title = " fruits (←/→ to select) ",
              borderType = borderRounded, focused = true)
  f.render(b, cols[0])
  let inner = b.innerArea(cols[0])
  let listArea = rect(inner.x, inner.y, max(inner.width - 1, 0),
                      inner.height)
  f.render(list(fruits, theme()), listArea, demoListState)
  f.render(scrollbar(vertical, fruits.len, demoListState.offset,
                     inner.height, theme()),
           rect(inner.right - 1, inner.y, 1, inner.height))
  let sel = fruits[demoListState.selected]
  f.render(paragraph("Selected: " & sel & "\n\nLists are stateful " &
                     "widgets: the app owns a ListState, the widget " &
                     "keeps the selection visible and scrolls as " &
                     "needed.\n\nThis list has " & $fruits.len &
                     " items in a " & $inner.height & "-row viewport.",
                     theme()), cols[1])

proc drawTablePage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [fill(), length(3)], spacing = 1)
  let b = blk(theme(), title = " Nim TUI ecosystem (←/→ to select) ",
              borderType = borderRounded, focused = true)
  f.render(b, rows[0])
  f.render(table(@["package", "version", "style"], tableRows, theme(),
                 widths = @[length(14), length(10), fill()]),
           b.innerArea(rows[0]).inner(1, 0), demoTableState)
  let sel = tableRows[demoTableState.selected]
  f.render(paragraph("Selected: " & sel[0] & " " & sel[1] & " — " &
                     sel[2] & ". Column widths are layout " &
                     "constraints: length, percent, fill, min, max.",
                     style = theme().mutedStyle), rows[1])

proc drawTabsPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [length(3), fill()], spacing = 1)
  let b = blk(theme(), title = " tabs (←/→ to switch) ",
              borderType = borderRounded, focused = true)
  f.render(b, rows[0])
  f.render(tabs(["Overview", "Widgets", "Layout", "Events"], theme(),
                selected = tabSelected),
           b.innerArea(rows[0]).inner(1, 0))
  let bodies = [
    "Overview: an immediate-mode TUI library for Nim, inspired by ratatui.",
    "Widgets: block, paragraph, list, table, tabs, gauge, scrollbar, " &
      "input, textarea, modal, palette, tree, menu, toast.",
    "Layout: split any rect with length / percent / fill / min / max constraints.",
    "Events: keyboard, mouse, resize, bracketed paste, and idle ticks."]
  f.render(paragraph(bodies[tabSelected], theme()),
           rows[1].inner(1, 0))

proc drawGaugePage(f: var Frame, area: Rect) =
  let rows = area.split(vertical,
                        [length(3), length(3), length(3), fill()],
                        spacing = 1)
  let animated = 0.5 + 0.45 * float((tickCount mod 40) - 20) / 20.0
  f.render(gauge(gaugeRatio, theme(),
                 label = "manual " & $(int(gaugeRatio * 100)) &
                         "%  (←/→)"), rows[0])
  f.render(gauge(animated, label = "animated",
                 style = theme().mutedStyle,
                 filledStyle = style(fg = theme().success,
                                     bg = theme().bg)), rows[1])
  f.render(gaugePercent(88, label = "88% of quota",
                        style = theme().mutedStyle,
                        filledStyle = style(fg = theme().warning,
                                            bg = theme().bg)),
           rows[2])
  f.render(paragraph("Gauges render fractional blocks (▏▎▍▌▋▊▉█) " &
                     "for sub-cell precision, with the label centered " &
                     "over the bar.", style = theme().mutedStyle),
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
  f.render(paragraph(text, theme(), wrap = false), cols[0])
  f.render(scrollbar(vertical, lines.len, scrollPos, visible,
                     theme()),
           rect(cols[1].x, cols[1].y, 1, cols[1].height))

proc drawColorsPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [length(2), length(2), fill()],
                        spacing = 1)
  f.render(paragraph("16 ANSI colors:",
                     style = theme().mutedStyle), rows[0])
  let ansiColors = [black, red, green, yellow, blue, magenta, cyan,
                    white, brightBlack, brightRed, brightGreen,
                    brightYellow, brightBlue, brightMagenta,
                    brightCyan, brightWhite]
  var x = rows[0].x
  for c in ansiColors:
    discard f.buf.setString(x, rows[0].y + 1, "██",
                            style(fg = c, bg = theme().bg))
    x += 3
  f.render(paragraph("24-bit truecolor gradient:",
                     style = theme().mutedStyle), rows[1])
  let w = max(rows[1].width, 1)
  for i in 0 ..< w:
    let t = i.float / w.float
    let c = rgb(int(255.0 * t), int(200.0 * (1.0 - t)),
                int(255.0 * (1.0 - t)))
    f.buf.setCell(rows[1].x + i, rows[1].y + 1, "█",
                  style(fg = c, bg = theme().bg))
  f.render(paragraph(
    "Styles combine foreground, background and attributes:\n" &
    "bold · dim · italic · underline · reverse · strikethrough\n\n" &
    "256-color palette indexes are supported too, via indexed(n).",
    theme()), rows[2])

# ------------------------------------------------------------- v0.2 pages

proc drawInputPage(f: var Frame, area: Rect) =
  let b = blk(theme(), title = " form (Tab to cycle fields) ",
              borderType = borderRounded, focused = capture)
  f.render(b, area)
  let inner = b.innerArea(area).inner(2, 1)
  let rows = inner.split(vertical,
                         [length(1), length(1), length(1), length(1),
                          length(1), length(1), length(2), fill()],
                         spacing = 0)
  let labels = ["Name", "Email", "Password"]
  inputRects = @[]
  for i, label in labels:
    let labelRow = rows[i * 2]
    let inputRow = rows[i * 2 + 1]
    let id = focusRing.ids[i]
    let focused = capture and focusRing.isFocused(id)
    discard f.buf.setString(labelRow.x, labelRow.y, label,
                            if focused: theme().accentStyle
                            else: theme().mutedStyle)
    inputRects.add inputRow
    case i
    of 0:
      f.render(input(placeholder = "Your name", prompt = "> ",
                     theme = theme()), inputRow, nameState,
               focused = focused)
    of 1:
      f.render(input(placeholder = "you@example.com", prompt = "> ",
                     theme = theme()), inputRow, emailState,
               focused = focused)
    else:
      f.render(input(placeholder = "••••••••", prompt = "> ",
                     password = true, theme = theme()),
               inputRow, passwordState, focused = focused)
  let status = "name=" & nameState.value &
               "  email=" & emailState.value &
               "  password=" & $passwordState.value.len & " chars" &
               "\nEditing: ←→ Home/End Ctrl-A/E/K/U/W · paste works" &
               " · Enter saves (toast) · Esc exits edit mode"
  f.render(paragraph(status, style = theme().mutedStyle), rows[6])

proc drawTextareaPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [fill(), length(2)], spacing = 1)
  let b = blk(theme(), title = " notes ",
              borderType = borderRounded, focused = capture)
  f.render(b, rows[0])
  f.render(textarea(placeholder = "Write something…",
                    showLineNumbers = true, theme = theme()),
           b.innerArea(rows[0]), notesState, focused = capture)
  f.render(paragraph($notesState.lines.len & " lines · " &
                     $notesState.value.len & " chars · cursor " &
                     $(notesState.row + 1) & ":" &
                     $(notesState.col + 1) &
                     "\nEnter = newline · paste works · Esc exits",
                     style = theme().mutedStyle), rows[1])

proc drawModalPage(f: var Frame, area: Rect) =
  f.render(paragraph(
    "Modal dialogs dim the background and draw a centered box " &
    "over the frame. The app draws content into the inner rect " &
    "the modal returns.\n\n" &
    "Press Enter (or o) to open the demo dialog.\n" &
    "Esc closes it; Enter confirms and pushes a toast.",
    theme()), area.inner(1, 1))

proc drawPalettePage(f: var Frame, area: Rect) =
  f.render(paragraph(
    "The command palette fuzzy-filters a list of commands as you " &
    "type. ↑/↓ select, Enter runs, Esc cancels.\n\n" &
    "Press Ctrl-P (or : or Enter) to open it — it works from " &
    "every page, not just this one.\n\n" &
    "Last command: " & lastCommand,
    theme()), area.inner(1, 1))

proc drawTreePage(f: var Frame, area: Rect) =
  let cols = area.split(horizontal, [percent(60), fill()], spacing = 2)
  let b = blk(theme(), title = " project tree ",
              borderType = borderRounded, focused = capture)
  f.render(b, cols[0])
  treeRect = b.innerArea(cols[0])
  f.render(tree(theme = theme()), treeRect, treeRoots, treeState)
  let rows = visibleRows(treeRoots)
  let sel = if rows.len > 0:
              rows[clamp(treeState.selected, 0, rows.len - 1)].node.label
            else: ""
  f.render(paragraph("Selected: " & sel & "\n\n" &
                     "↑/↓ move · → expand · ← collapse/parent\n" &
                     "Enter/Space toggle · click a row\n" &
                     "Esc exits tree mode",
                     theme()), cols[1])

proc drawMenuPage(f: var Frame, area: Rect) =
  menuRect = area
  let bar = currentMenuBar()
  f.render(bar, area, menuState)
  let body = rect(area.x, area.y + 2, area.width,
                  max(area.height - 2, 0))
  f.render(paragraph(
    "A menubar with dropdowns. Press Enter or F10 to open, " &
    "or click a title.\n" &
    "←/→ switch menus · ↑/↓ move · Enter choose · Esc close\n\n" &
    "Chosen: " & menuStatus,
    theme()), body.inner(1, 0))

proc drawToastPage(f: var Frame, area: Rect) =
  f.render(paragraph(
    "Toasts stack in the bottom-right corner and expire on the " &
    "app tick.\n\n" &
    "1 = info    2 = success    3 = warning    4 = error\n" &
    "d = dismiss oldest\n\n" &
    "Active toasts: " & $toasts.queue.len,
    theme()), area.inner(1, 1))

proc drawThemePage(f: var Frame, area: Rect) =
  var lines = "←/→ (or t) cycles the theme for the whole gallery.\n\n"
  for i, t in builtinThemes:
    lines.add (if i == themeIdx: "> " else: "  ") & t.name & "\n"
  lines.add "\nSemantic colors: bg, panelBg, fg, muted, accent,\n" &
            "border, selection, inputBg, success/warning/error/info.\n" &
            "Widgets take theme = ... or use theme style helpers."
  f.render(paragraph(lines, theme()), area.inner(1, 1))
  # Swatches for the current theme
  let swatches = [("bg", theme().bg), ("panel", theme().panelBg),
                  ("fg", theme().fg), ("muted", theme().muted),
                  ("accent", theme().accent),
                  ("border", theme().border),
                  ("success", theme().success),
                  ("warning", theme().warning),
                  ("error", theme().error)]
  var x = area.x + 1
  let y = area.bottom - 2
  for (name, color) in swatches:
    if x + 4 >= area.right: break
    f.buf.setCell(x, y, "█", style(fg = color, bg = theme().bg))
    f.buf.setCell(x + 1, y, "█", style(fg = color, bg = theme().bg))
    discard f.buf.setString(x, y + 1, name,
                            style(fg = muted(), bg = theme().bg), 8)
    x += max(name.len, 4) + 2

# ------------------------------------------------------------- v0.3 pages

proc drawChartsPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [length(5), length(9), fill()],
                        spacing = 1)
  # Sparkline: animated wave, most recent points on the right.
  let sb = blk(theme(), title = " sparkline (live) ",
               borderType = borderRounded, focused = true)
  f.render(sb, rows[0])
  var wave: seq[float]
  let phase = tickCount.float * 0.15
  for i in 0 ..< 72:
    wave.add 5.0 + 4.0 * sin(phase + i.float * 0.35) +
             1.5 * sin(phase * 1.7 + i.float * 0.11)
  f.render(sparkline(wave, theme()),
           sb.innerArea(rows[0]).inner(1, 1))
  # Bar chart.
  let bb = blk(theme(), title = " bar chart — commits per day ",
               borderType = borderRounded, focused = true)
  f.render(bb, rows[1])
  f.render(barChart(@[
    barItem("Mon", 12.0), barItem("Tue", 7.0), barItem("Wed", 19.0),
    barItem("Thu", 9.0), barItem("Fri", 14.0), barItem("Sat", 4.0),
    barItem("Sun", 6.0)], theme()),
    bb.innerArea(rows[1]).inner(1, 0))
  # Braille line chart, two series.
  let lb = blk(theme(), title = " line chart (braille) — cpu / mem ",
               borderType = borderRounded, focused = true)
  f.render(lb, rows[2])
  var cpu: seq[float]
  var mem: seq[float]
  for i in 0 ..< 36:
    cpu.add 50.0 + 38.0 * sin(i.float * 0.42) +
            10.0 * sin(i.float * 1.3)
    mem.add 55.0 + 30.0 * cos(i.float * 0.3 + 1.0)
  f.render(lineChart(@[lineSeries("cpu", cpu),
                       lineSeries("mem", mem)], theme(),
                     xLabels = @["00:00", "06:00", "12:00",
                                 "18:00", "24:00"]),
           lb.innerArea(rows[2]).inner(1, 0))

proc drawControlsPage(f: var Frame, area: Rect) =
  let b = blk(theme(), title = " controls (Tab to cycle) ",
              borderType = borderRounded, focused = capture)
  f.render(b, area)
  let inner = b.innerArea(area).inner(2, 1)
  let rows = inner.split(vertical,
    [length(1), length(1), length(1), length(3), length(1),
     length(1), length(2), fill()])
  checkboxRects = @[rows[0], rows[1]]
  f.render(checkbox("Email updates", theme()), rows[0],
           updatesState,
           focused = capture and
                     controlsFocus.isFocused("updates"))
  f.render(checkbox("Desktop notifications", theme()), rows[1],
           notificationsState,
           focused = capture and
                     controlsFocus.isFocused("notifications"))
  discard f.buf.setString(rows[2].x, rows[2].y, "Density",
    if capture and controlsFocus.isFocused("density"):
      theme().accentStyle
    else:
      theme().mutedStyle)
  radioRect = rows[3]
  f.render(densityGroup(), rows[3], densityState,
           focused = capture and
                     controlsFocus.isFocused("density"))
  discard f.buf.setString(rows[4].x, rows[4].y, "Editor",
    if capture and controlsFocus.isFocused("editor"):
      theme().accentStyle
    else:
      theme().mutedStyle)
  selectRect = rect(rows[5].x, rows[5].y,
                    min(26, rows[5].width), 1)
  let density = densityGroup().options[densityState.selected]
  let status = "updates=" & (if updatesState.checked: "on"
                             else: "off") &
               "  notifications=" &
               (if notificationsState.checked: "on" else: "off") &
               "  density=" & density &
               "  editor=" & editorSelect().selectedValue(
                 editorState)
  f.render(paragraph(status & "\nSpace toggles/selects · " &
                     "↑/↓ move in radio/select · type a letter " &
                     "in select · Esc navigation",
                     style = theme().mutedStyle), rows[6])
  # Select last: its open dropdown draws over the status text.
  f.render(editorSelect(), selectRect, editorState,
           focused = capture and
                     controlsFocus.isFocused("editor"))

proc drawSpinnerPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical,
    [length(1), length(1), length(1), length(1), length(1), fill()],
    spacing = 1)
  f.render(paragraph("Spinners advance on the app tick; rendering " &
                     "never advances them, and idle frames emit " &
                     "no output.",
                     style = theme().mutedStyle), rows[0])
  let labels = ["braille — building NimTUI",
                "line — linking",
                "dots — waiting for network",
                "arc — indexing"]
  for i in 0 ..< 4:
    f.render(spinner(labels[i], theme()), rows[i + 1],
             spinnerStates[i])

proc copySample() =
  app.copyToClipboard(clipboardSample)
  clipboardStatus = "OSC 52 sequence sent (" &
                    $clipboardSample.len & " bytes)"
  discard toasts.push("Copied via OSC 52", toastSuccess)

proc drawClipboardPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [length(5), fill()], spacing = 1)
  let b = blk(theme(), title = " sample text ",
              borderType = borderRounded, focused = true)
  f.render(b, rows[0])
  f.render(paragraph(clipboardSample, theme()),
           b.innerArea(rows[0]).inner(1, 1))
  f.render(paragraph(
    "Press c (or Enter) to copy the sample text with OSC 52. " &
    "The copy lands on the clipboard of the machine your " &
    "terminal runs on — even over SSH.\n\n" &
    "Copy only: reading the clipboard back is not implemented " &
    "(terminals block it for security). Inside tmux/Zellij the " &
    "sequence may need passthrough/clipboard permission.\n\n" &
    "Status: " & clipboardStatus, theme()),
    rows[1].inner(1, 0))

# ------------------------------------------------------------- v0.4 pages

proc drawSliderPage(f: var Frame, area: Rect) =
  let rows = area.split(vertical,
    [length(2), length(1), length(1), length(1), fill()],
    spacing = 1)
  f.render(paragraph(
    "Tab cycles sliders. ←/→ step, PgUp/PgDn jump by 10, " &
    "Home/End ends. Click or drag on a track.",
    style = theme().mutedStyle), rows[0])
  sliderRects = @[rows[1], rows[2], rows[3]]
  f.render(slider("Volume", theme(), unit = "%"), rows[1],
           volumeState,
           focused = capture and sliderFocus.isFocused("volume"))
  f.render(slider("Brightness", theme(), unit = "%"), rows[2],
           brightnessState,
           focused = capture and
                     sliderFocus.isFocused("brightness"))
  f.render(slider("Zoom", theme(), unit = "x"), rows[3], zoomState,
           focused = capture and sliderFocus.isFocused("zoom"))
  f.render(paragraph(
    "volume=" & sliderValueText(volumeState) &
    "  brightness=" & sliderValueText(brightnessState) &
    "  zoom=" & sliderValueText(zoomState) &
    "\nFloat sliders snap to their step grid (zoom: 0.25).",
    theme()), rows[4])

proc drawCalendarPage(f: var Frame, area: Rect) =
  let cols = area.split(horizontal, [length(25), fill()],
                        spacing = 2)
  let b = blk(theme(), title = " pick a date ",
              borderType = borderRounded, focused = capture)
  f.render(b, cols[0])
  calRect = b.innerArea(cols[0]).inner(1, 1)
  f.render(calendar(theme()), calRect, calState, focused = capture)
  f.render(paragraph(
    "Selected: " & $calState.selected & "\n" &
    "Today:    " & $calState.today & "\n" &
    "Chosen:   " & calStatus & "\n\n" &
    "←/→ day · ↑/↓ week · PgUp/PgDn month\n" &
    "[ ] year · t today · Enter choose\n" &
    "Click a day to select, click again to choose.",
    theme()), cols[1].inner(0, 1))

proc drawMarkdownPage(f: var Frame, area: Rect) =
  mdAreaHeight = area.height
  f.render(markdown(markdownSample, theme()), area, mdState)

proc emitNativeImage(protocol: ImageProtocol) =
  if app.displayImage(demoImage(), imageRect, protocol, id = 42):
    imageStatus = protocolName(protocol) &
      " sequence emitted at the image rect"
    discard toasts.push("Emitted " & protocolName(protocol) &
                        " image", toastInfo)
  else:
    imageStatus = protocolName(protocol) &
      " not queued (half-block renders in-frame)"

proc drawImagePage(f: var Frame, area: Rect) =
  let rows = area.split(vertical, [fill(), length(6)], spacing = 1)
  imageRect = rows[0]
  f.render(halfBlockImage(demoImage(),
                          background = theme().bg), rows[0])
  f.render(paragraph(
    "Half-block rendering (▀ cells, truecolor) of a procedural " &
    "96×96 sunset — visible in every terminal.\n" &
    "Detected protocol: " & protocolName(detectImageProtocol()) &
    " (env only, no probing)\n" &
    "Enter: emit Kitty graphics · s: emit Sixel · " &
    "d: delete Kitty image\n" &
    "Status: " & imageStatus & "\n" &
    "Native sequences are byte-verified; on a terminal without " &
    "support they are ignored or shown as garbage — half-block " &
    "is the safe path. NimTUI does not decode PNG/JPEG.",
    theme()), rows[1])

# ------------------------------------------------------------------- draw

proc footerText(): string =
  if paletteState.open:
    " type to filter · ↑↓ select · Enter run · Esc cancel"
  elif modalState.open:
    " Enter confirm · Esc close"
  elif menuState.isOpen:
    " ←→ menu · ↑↓ item · Enter choose · Esc close"
  elif capture:
    case page
    of pageInput: " Tab next field · Enter save · Esc navigation"
    of pageTextarea: " typing… · Esc navigation"
    of pageTree: " ↑↓ move · → expand · ← collapse · Esc navigation"
    of pageControls:
      if editorState.open:
        " ↑↓ choose · Enter select · Esc close dropdown"
      else:
        " Tab next control · Space toggle/select · Esc navigation"
    of pageSlider:
      " Tab next slider · ←→ adjust · PgUp/PgDn ±10 · Esc navigation"
    of pageCalendar:
      " ←→ day · ↑↓ week · PgUp/PgDn month · Enter choose · Esc nav"
    of pageMarkdown:
      " ↑↓/j/k scroll · PgUp/PgDn page · g/G ends · Esc navigation"
    else: " Esc navigation"
  elif page == pageImage:
    " Enter Kitty · s Sixel · d delete · ↑↓ page · Ctrl-P · q quit"
  elif page == pageClipboard:
    " c copy sample (OSC 52) · ↑↓ page · Ctrl-P palette · q quit"
  else:
    " ↑↓ page · ←→ interact · Ctrl-P palette · click sidebar · q quit"

proc draw(f: var Frame) =
  f.buf.fillRect(f.area, " ", theme().baseStyle)
  let rows = f.area.split(vertical, [length(3), fill(), length(1)])
  # Header
  let hb = blockWidget(borderType = borderRounded,
                       style = theme().panelStyle,
                       borderStyle = style(fg = theme().border,
                                           bg = theme().panelBg))
  f.render(hb, rows[0])
  let hInner = hb.innerArea(rows[0]).inner(1, 0)
  discard f.buf.setString(hInner.x, hInner.y, "NimTUI",
                          style(fg = accent(), bg = theme().panelBg,
                                attrs = {attrBold}))
  discard f.buf.setString(hInner.x + 8, hInner.y,
                          "widget gallery · v0.4.0",
                          style(fg = muted(), bg = theme().panelBg))
  let themeLabel = "theme: " & theme().name
  discard f.buf.setString(hInner.right - themeLabel.len, hInner.y,
                          themeLabel,
                          style(fg = muted(), bg = theme().panelBg))
  # Body: sidebar + main
  let cols = rows[1].split(horizontal, [length(22), fill()], spacing = 1)
  sidebarRect = cols[0]
  mainRect = cols[1]
  let sb = blk(theme(), title = " widgets ",
               borderType = borderRounded)
  f.render(sb, cols[0])
  sidebarState.selected = page
  f.render(list(pages, theme()), sb.innerArea(cols[0]), sidebarState)
  let main = cols[1].inner(1, 1)
  case page
  of 0: drawBlockPage(f, main)
  of 1: drawParagraphPage(f, main)
  of 2: drawListPage(f, main)
  of 3: drawTablePage(f, main)
  of 4: drawTabsPage(f, main)
  of 5: drawGaugePage(f, main)
  of 6: drawScrollbarPage(f, main)
  of 7: drawColorsPage(f, main)
  of pageInput: drawInputPage(f, main)
  of pageTextarea: drawTextareaPage(f, main)
  of pageModal: drawModalPage(f, main)
  of pagePalette: drawPalettePage(f, main)
  of pageTree: drawTreePage(f, main)
  of pageMenu: drawMenuPage(f, main)
  of pageToast: drawToastPage(f, main)
  of pageTheme: drawThemePage(f, main)
  of pageCharts: drawChartsPage(f, main)
  of pageControls: drawControlsPage(f, main)
  of pageSpinner: drawSpinnerPage(f, main)
  of pageClipboard: drawClipboardPage(f, main)
  of pageSlider: drawSliderPage(f, main)
  of pageCalendar: drawCalendarPage(f, main)
  of pageMarkdown: drawMarkdownPage(f, main)
  else: drawImagePage(f, main)
  # Footer
  f.buf.fillRect(rows[2], " ", theme().panelStyle)
  f.render(paragraph(footerText(),
                     style = style(fg = muted(),
                                   bg = theme().panelBg)),
           rows[2])
  # Overlays, back to front: toasts, modal, palette.
  f.render(toasts, f.area, theme())
  if modalState.open:
    let inner = f.render(modal(title = "Confirm", width = 44,
                               height = 9, theme = theme()),
                         f.area, modalState)
    f.render(paragraph(
      "Save changes to " & nameState.value & "'s profile?\n\n" &
      "[ Enter ] Save        [ Esc ] Cancel",
      style = theme().panelStyle), inner)
    f.hideCursor()
  if paletteState.open:
    f.render(currentPalette(), f.area, paletteState)

# ----------------------------------------------------------------- events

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
  of pageTheme:
    themeIdx = (themeIdx + dir + builtinThemes.len) mod
               builtinThemes.len
  else:
    discard

proc applyCommand(id: string): bool =
  ## Returns false when the gallery should quit.
  lastCommand = id
  case id
  of "goto-input": setPage(pageInput)
  of "goto-textarea": setPage(pageTextarea)
  of "goto-tree": setPage(pageTree)
  of "goto-menu": setPage(pageMenu)
  of "goto-theme": setPage(pageTheme)
  of "goto-charts": setPage(pageCharts)
  of "goto-controls": setPage(pageControls)
  of "goto-spinner": setPage(pageSpinner)
  of "goto-clipboard": setPage(pageClipboard)
  of "goto-slider": setPage(pageSlider)
  of "goto-calendar": setPage(pageCalendar)
  of "goto-markdown": setPage(pageMarkdown)
  of "goto-image": setPage(pageImage)
  of "copy-sample": copySample()
  of "open-modal": modalState.open = true
  of "push-toast":
    discard toasts.push("Hello from the command palette", toastSuccess)
  of "cycle-theme": cycleTheme()
  of "quit": return false
  else: discard
  true

proc applyMenuChoice() =
  if menuState.chosenMenu >= 0:
    let bar = currentMenuBar()
    let label = bar.menus[menuState.chosenMenu]
                  .items[menuState.chosenItem].label
    menuStatus = bar.menus[menuState.chosenMenu].title & " → " & label
    case label
    of "Quit":
      discard toasts.push("Use q to quit the gallery", toastWarning)
    of "Cycle theme":
      cycleTheme()
    of "Command palette":
      paletteState.openPalette()
    of "Push toast":
      discard toasts.push("Toast from the menu", toastInfo)
    of "About NimTUI":
      modalState.open = true
    else:
      discard toasts.push(menuStatus, toastInfo)
    menuState.chosenMenu = -1
    menuState.chosenItem = -1

proc onEvent(ev: Event): bool =
  if ev.isCtrl('c'):
    return false
  if ev.kind == evTick:
    tickCount += 1
    discard toasts.update()
    for i in 0 ..< spinnerStates.len:
      discard spinnerStates[i].advance()
    return true
  # Overlays first: palette, modal, menu.
  if paletteState.open:
    if paletteState.handleEvent(currentPalette(), ev):
      if paletteState.chosen >= 0:
        let cmd = currentPalette().commands[paletteState.chosen]
        paletteState.chosen = -1
        return applyCommand(cmd.id)
      return true
    return true
  if modalState.open:
    if modalState.handleEvent(ev):
      return true # Esc closed it
    if ev.kind == evKey and ev.key.kind == keyEnter:
      modalState.open = false
      discard toasts.push("Changes saved", toastSuccess)
    return true
  if ev.isCtrl('p'):
    paletteState.openPalette()
    return true
  if menuState.isOpen:
    if menuState.handleClick(currentMenuBar(), menuRect, ev):
      applyMenuChoice()
      return true
    if menuState.handleEvent(currentMenuBar(), ev):
      applyMenuChoice()
    return true
  # Mouse: sidebar navigation, menu titles, form fields, tree rows.
  if ev.kind == evMouse and ev.mouse.kind == mousePress and
     ev.mouse.button == btnLeft:
    let inner = sidebarRect.inner(1, 1)
    if inner.contains(ev.mouse.x, ev.mouse.y):
      let idx = sidebarState.offset + ev.mouse.y - inner.y
      if idx >= 0 and idx < pages.len:
        setPage(idx)
      return true
    if page == pageMenu and
       menuState.handleClick(currentMenuBar(), menuRect, ev):
      applyMenuChoice()
      return true
    if page == pageInput:
      for i, r in inputRects:
        if r.contains(ev.mouse.x, ev.mouse.y):
          discard focusRing.focus(focusRing.ids[i])
          capture = true
          return true
    if page == pageControls:
      capture = true
      if editorState.open:
        if editorState.handleClick(editorSelect(), selectRect,
                                   mainRect, ev):
          discard controlsFocus.focus("editor")
          return true
      if checkboxRects.len == 2:
        if updatesState.handleClick(
            checkbox("Email updates", theme()), checkboxRects[0],
            ev):
          discard controlsFocus.focus("updates")
          return true
        if notificationsState.handleClick(
            checkbox("Desktop notifications", theme()),
            checkboxRects[1], ev):
          discard controlsFocus.focus("notifications")
          return true
      if densityState.handleClick(densityGroup(), radioRect, ev):
        discard controlsFocus.focus("density")
        return true
      if editorState.handleClick(editorSelect(), selectRect,
                                 mainRect, ev):
        discard controlsFocus.focus("editor")
        return true
    if page == pageCalendar:
      if calState.handleClick(calendar(theme()), calRect, ev):
        capture = true
        if calState.confirmed:
          calStatus = $calState.chosen
          calState.confirmed = false
          discard toasts.push("Date chosen: " & calStatus,
                              toastSuccess)
        return true
    if page == pageTree and treeRect.contains(ev.mouse.x, ev.mouse.y):
      let idx = treeState.offset + ev.mouse.y - treeRect.y
      let rows = visibleRows(treeRoots)
      if idx >= 0 and idx < rows.len:
        treeState.selected = idx
        capture = true
        if rows[idx].node.children.len > 0:
          rows[idx].node.expanded = not rows[idx].node.expanded
      return true
    return true
  if ev.kind == evMouse and page == pageSlider and
     ev.mouse.kind in {mousePress, mouseDrag}:
    capture = true
    let widgets = [slider("Volume", theme(), unit = "%"),
                   slider("Brightness", theme(), unit = "%"),
                   slider("Zoom", theme(), unit = "x")]
    if sliderRects.len == 3:
      if volumeState.handleMouse(widgets[0], sliderRects[0], ev):
        discard sliderFocus.focus("volume")
      elif brightnessState.handleMouse(widgets[1], sliderRects[1],
                                       ev):
        discard sliderFocus.focus("brightness")
      elif zoomState.handleMouse(widgets[2], sliderRects[2], ev):
        discard sliderFocus.focus("zoom")
    return true
  if ev.kind == evMouse:
    if page == pageMarkdown:
      discard mdState.handleEvent(ev, pageHeight = mdAreaHeight)
    elif not capture:
      if ev.mouse.kind == mouseWheelDown:
        setPage(page + 1)
      elif ev.mouse.kind == mouseWheelUp:
        setPage(page - 1)
    return true
  # Captured pages own the keyboard (q types instead of quitting).
  if capture:
    if ev.kind == evKey and ev.key.kind == keyEsc and
       not (page == pageControls and editorState.open):
      capture = false
      return true
    case page
    of pageInput:
      if focusRing.handleEvent(ev):
        return true
      if ev.kind == evKey and ev.key.kind == keyEnter:
        discard toasts.push("Saved profile for " & nameState.value,
                            toastSuccess)
        return true
      case focusRing.current
      of "name": discard nameState.handleEvent(ev)
      of "email": discard emailState.handleEvent(ev)
      of "password": discard passwordState.handleEvent(ev)
      else: discard
    of pageTextarea:
      if ev.kind == evKey and ev.key.kind == keyTab:
        notesState.insertText("  ")
      else:
        discard notesState.handleEvent(ev)
    of pageTree:
      discard treeState.handleEvent(treeRoots, ev)
    of pageSlider:
      if sliderFocus.handleEvent(ev):
        return true
      case sliderFocus.current
      of "volume":
        discard volumeState.handleEvent(
          slider("Volume", theme(), unit = "%"), ev)
      of "brightness":
        discard brightnessState.handleEvent(
          slider("Brightness", theme(), unit = "%"), ev)
      of "zoom":
        discard zoomState.handleEvent(
          slider("Zoom", theme(), unit = "x"), ev)
      else:
        discard
    of pageCalendar:
      if calState.handleEvent(calendar(theme()), ev) and
         calState.confirmed:
        calStatus = $calState.chosen
        calState.confirmed = false
        discard toasts.push("Date chosen: " & calStatus,
                            toastSuccess)
    of pageMarkdown:
      discard mdState.handleEvent(ev, pageHeight = mdAreaHeight)
    of pageControls:
      var consumed = false
      if editorState.open:
        consumed = editorState.handleEvent(editorSelect(), ev)
      if not consumed and controlsFocus.handleEvent(ev):
        consumed = true
      if not consumed:
        case controlsFocus.current
        of "updates":
          discard updatesState.handleEvent(
            checkbox("Email updates", theme()), ev)
        of "notifications":
          discard notificationsState.handleEvent(
            checkbox("Desktop notifications", theme()), ev)
        of "density":
          discard densityState.handleEvent(densityGroup(), ev)
        of "editor":
          discard editorState.handleEvent(editorSelect(), ev)
        else:
          discard
    else:
      discard
    return true
  # Navigation mode.
  if ev.isChar('q'):
    return false
  if ev.isChar(':'):
    paletteState.openPalette()
    return true
  if ev.kind == evKey:
    case ev.key.kind
    of keyDown:
      setPage(page + 1)
    of keyUp:
      setPage(page - 1)
    of keyRight:
      interact(1)
    of keyLeft:
      interact(-1)
    of keyEnter:
      case page
      of pageInput, pageTextarea, pageTree, pageControls,
         pageSlider, pageCalendar, pageMarkdown:
        capture = true
      of pageImage:
        emitNativeImage(imgKitty)
      of pageClipboard:
        copySample()
      of pageModal:
        modalState.open = true
      of pagePalette:
        paletteState.openPalette()
      of pageMenu:
        menuState.openMenu(currentMenuBar(), 0)
      of pageToast:
        discard toasts.push("Hello, toast!", toastInfo)
      of pageTheme:
        cycleTheme()
      else:
        discard
    of keyF:
      if ev.key.f == 10 and page == pageMenu:
        menuState.openMenu(currentMenuBar(), 0)
    of keyChar:
      if ev.isChar('j'):
        setPage(page + 1)
      elif ev.isChar('k'):
        setPage(page - 1)
      elif ev.isChar('i') and
           page in {pageInput, pageTextarea, pageTree,
                    pageControls, pageSlider, pageCalendar,
                    pageMarkdown}:
        capture = true
      elif ev.isChar('c') and page == pageClipboard:
        copySample()
      elif ev.isChar('s') and page == pageImage:
        emitNativeImage(imgSixel)
      elif ev.isChar('d') and page == pageImage:
        app.deleteImages(42)
        imageStatus = "Kitty delete emitted"
        discard toasts.push("Kitty image deleted", toastInfo)
      elif ev.isChar('o') and page == pageModal:
        modalState.open = true
      elif ev.isChar('t') and page == pageTheme:
        cycleTheme()
      elif page == pageToast:
        case ev.key.ch
        of Rune('1'):
          discard toasts.push("Info toast", toastInfo)
        of Rune('2'):
          discard toasts.push("Success toast", toastSuccess)
        of Rune('3'):
          discard toasts.push("Warning toast", toastWarning)
        of Rune('4'):
          discard toasts.push("Error toast", toastError)
        of Rune('d'):
          discard toasts.dismissOldest()
        else:
          discard
    else:
      discard
  true

app.run(draw = draw, onEvent = onEvent)
