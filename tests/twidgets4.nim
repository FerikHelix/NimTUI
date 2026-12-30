import std/unittest
import std/strutils
import std/base64
import std/tables
import std/sequtils
import std/math
import nimtui

proc key(kind: KeyKind): Event = keyEvent(kind)

proc mouse(kind: MouseKind, x, y: int): Event =
  Event(kind: evMouse, mouse: MouseEvent(
    kind: kind, button: btnLeft, x: x, y: y))

suite "slider":
  test "snap and clamp pure logic":
    check snapValue(42.4, 0, 100, 1) == 42.0
    check snapValue(42.5, 0, 100, 1) == 43.0
    check snapValue(-5, 0, 100, 1) == 0.0
    check snapValue(500, 0, 100, 1) == 100.0
    check snapValue(1.13, 0.5, 4.0, 0.25) == 1.25
    check snapValue(0.3, 0, 1, 0.1) == 0.3

  test "state construction snaps and orders bounds":
    let s = newSliderState(42.6)
    check s.value == 43.0
    let r = newSliderState(5, 10, 0, 1)
    check r.minValue == 0.0
    check r.maxValue == 10.0
    check r.ratio == 0.5

  test "keys step, page, home, end":
    var s = newSliderState(50)
    let w = slider("Volume", darkTheme)
    check s.handleEvent(w, key(keyRight))
    check s.value == 51.0
    check s.handleEvent(w, charEvent('h'))
    check s.value == 50.0
    check s.handleEvent(w, key(keyPageUp))
    check s.value == 60.0
    check s.handleEvent(w, key(keyPageDown))
    check s.handleEvent(w, key(keyPageDown))
    check s.value == 40.0
    check s.handleEvent(w, key(keyHome))
    check s.value == 0.0
    check s.handleEvent(w, key(keyEnd))
    check s.value == 100.0
    check not s.handleEvent(w, key(keyTab))
    check not s.handleEvent(w, charEvent('q'))

  test "float step and value text":
    var s = newSliderState(1.0, 0.5, 4.0, step = 0.25)
    s.increment()
    check s.value == 1.25
    check sliderValueText(s) == "1.25"
    s.setValue(2.0)
    check sliderValueText(s) == "2"
    check sliderValueText(newSliderState(42)) == "42"

  test "mouse click and drag set value from track geometry":
    var s = newSliderState(0)
    let w = slider("Volume", darkTheme)
    let area = rect(0, 0, 30, 1)
    let track = w.trackRect(area, s)
    check s.handleMouse(w, area, mouse(mousePress, track.right - 1, 0))
    check s.value == 100.0
    check s.handleMouse(w, area, mouse(mouseDrag, track.x, 0))
    check s.value == 0.0
    check not s.handleMouse(w, area, mouse(mousePress, track.x, 5))
    check not s.handleMouse(w, area, mouse(mouseRelease, track.x, 0))
    check s.valueAtX(track, track.x) == 0.0
    check s.valueAtX(track, track.right - 1) == 100.0

  test "render shows label, thumb and value":
    let buf = renderHeadless(30, 1, proc(f: var Frame) =
      f.render(slider("Volume", darkTheme), f.area,
               newSliderState(50), focused = true))
    let snap = buf.snapshot()
    check snap.contains("Volume")
    check snap.contains("●")
    check snap.contains("━")
    check snap.contains("─")
    check snap.contains("50")

suite "calendar":
  test "leap years and month lengths":
    check isLeapYear(2024)
    check not isLeapYear(2026)
    check isLeapYear(2000)
    check not isLeapYear(1900)
    check daysInMonth(2024, 2) == 29
    check daysInMonth(2026, 2) == 28
    check daysInMonth(2026, 12) == 31
    check daysInMonth(2026, 4) == 30

  test "day of week known dates":
    check calDate(1970, 1, 1).dayOfWeek == 3 # Thursday
    check calDate(2026, 12, 28).dayOfWeek == 0 # Monday
    check calDate(2024, 2, 29).dayOfWeek == 3 # Thursday
    check calDate(2026, 1, 1).dayOfWeek == 3 # Thursday

  test "addDays across month and year boundaries":
    check calDate(2026, 12, 31).addDays(1) == calDate(2027, 1, 1)
    check calDate(2027, 1, 1).addDays(-1) == calDate(2026, 12, 31)
    check calDate(2024, 2, 28).addDays(1) == calDate(2024, 2, 29)
    check calDate(2026, 2, 28).addDays(1) == calDate(2026, 3, 1)
    check calDate(2026, 12, 28).addDays(7) == calDate(2027, 1, 4)

  test "addMonths clamps day":
    check calDate(2026, 1, 31).addMonths(1) == calDate(2026, 2, 28)
    check calDate(2024, 1, 31).addMonths(1) == calDate(2024, 2, 29)
    check calDate(2026, 12, 15).addMonths(1) == calDate(2027, 1, 15)
    check calDate(2026, 1, 15).addMonths(-1) == calDate(2025, 12, 15)
    check calDate(2026, 12, 28).addMonths(12) == calDate(2027, 12, 28)

  test "navigation keys and confirm":
    var s = newCalendarState(calDate(2026, 12, 28),
                             today = calDate(2026, 12, 28))
    let w = calendar(darkTheme)
    check s.handleEvent(w, key(keyRight))
    check s.selected == calDate(2026, 12, 29)
    check s.handleEvent(w, key(keyDown))
    check s.selected == calDate(2027, 1, 5)
    check s.viewYear == 2027
    check s.viewMonth == 1
    check s.handleEvent(w, key(keyPageUp))
    check s.selected == calDate(2026, 12, 5)
    check s.handleEvent(w, charEvent(']'))
    check s.selected == calDate(2027, 12, 5)
    check s.handleEvent(w, charEvent('t'))
    check s.selected == calDate(2026, 12, 28)
    check not s.confirmed
    check s.handleEvent(w, key(keyEnter))
    check s.confirmed
    check s.chosen == calDate(2026, 12, 28)
    check not s.handleEvent(w, key(keyEsc))

  test "render month grid with injected today":
    let state = newCalendarState(calDate(2026, 12, 28),
                                 today = calDate(2026, 12, 28))
    let buf = renderHeadless(21, 8, proc(f: var Frame) =
      f.render(calendar(darkTheme), f.area, state, focused = true))
    let lines = buf.snapshot().split('\n')
    check lines[0].contains("December 2026")
    check lines[1].contains("Mo")
    check lines[1].contains("Su")
    # Dec 1 2026 is a Tuesday; Monday-first grid starts Nov 30.
    check lines[2].contains("30")
    check lines[2].contains(" 1")
    check buf.snapshot().contains("28")
    # Selected/today cell carries the selection style.
    var foundSelected = false
    for cell in buf.cells:
      if cell.style == darkTheme.selectionStyle:
        foundSelected = true
    check foundSelected

  test "sunday-first header and click select/confirm":
    var s = newCalendarState(calDate(2026, 12, 28),
                             today = calDate(2026, 12, 28))
    let w = calendar(darkTheme, firstWeekday = 6)
    let buf = renderHeadless(21, 8, proc(f: var Frame) =
      f.render(w, f.area, s))
    check buf.snapshot().split('\n')[1].strip().startsWith("Su")
    # Click Dec 25: Monday-first view, grid row for week of 21..27.
    let wMon = calendar(darkTheme)
    # Dec 2026 Monday-first: row0 = Nov30..Dec6, row3 = Dec21..27,
    # Dec 25 is column 4 (Fri), x = 4*3+1, y = 2+3.
    check s.handleClick(wMon, rect(0, 0, 21, 8),
                        mouse(mousePress, 13, 5))
    check s.selected == calDate(2026, 12, 25)
    check not s.confirmed
    check s.handleClick(wMon, rect(0, 0, 21, 8),
                        mouse(mousePress, 13, 5))
    check s.confirmed
    check s.chosen == calDate(2026, 12, 25)

suite "markdown":
  test "inline bold italic code link":
    let spans = parseInline(
      "a **bold** and *it* and `code` and [site](https://x.dev) end",
      darkTheme, darkTheme.baseStyle)
    check spansText(spans) == "a bold and it and code and site end"
    var bold, italic, code, link = false
    for s in spans:
      if s.text == "bold" and attrBold in s.style.attrs: bold = true
      if s.text == "it" and attrItalic in s.style.attrs: italic = true
      if s.text == "code" and s.style.bg == darkTheme.panelBg:
        code = true
      if s.text == "site" and s.link == "https://x.dev" and
         attrUnderline in s.style.attrs: link = true
    check bold and italic and code and link

  test "nested emphasis and escapes":
    let spans = parseInline("**bold *both* end** \\*literal\\*",
                            darkTheme, darkTheme.baseStyle)
    check spansText(spans) == "bold both end *literal*"
    var both = false
    for s in spans:
      if s.text == "both" and attrBold in s.style.attrs and
         attrItalic in s.style.attrs:
        both = true
    check both

  test "unclosed markers render literally":
    check spansText(parseInline("a **bold", darkTheme,
                                darkTheme.baseStyle)) == "a **bold"
    check spansText(parseInline("a `code", darkTheme,
                                darkTheme.baseStyle)) == "a `code"
    check spansText(parseInline("a [link](url", darkTheme,
                                darkTheme.baseStyle)) ==
      "a [link](url"

  test "block parsing headings lists quote code rule":
    let doc = "# Title\n\n- one\n  - nested\n1. first\n\n" &
              "> quoted\n\n```\nlet x = 1\n```\n\n---\n\npara"
    let lines = parseMarkdown(doc, darkTheme)
    var kinds: seq[MdLineKind]
    for l in lines:
      kinds.add l.kind
    check kinds == @[mdHeading, mdBlank, mdListItem, mdListItem,
                     mdListItem, mdBlank, mdQuote, mdBlank, mdCode,
                     mdBlank, mdRule, mdBlank, mdText]
    check lines[0].level == 1
    check spansText(lines[0].spans) == "Title"
    check lines[2].marker == "•"
    check lines[3].indent == 2
    check lines[4].marker == "1."
    check lines[6].marker == "│"
    check spansText(lines[8].spans) == "let x = 1"

  test "pipe table with alignment":
    let doc = "| Name | Value |\n|:-----|------:|\n" &
              "| alpha | 3 |\n| b | 100 |"
    let lines = parseMarkdown(doc, darkTheme)
    check lines.len == 4
    check lines[0].kind == mdTable
    check spansText(lines[0].spans).contains("Name")
    check spansText(lines[1].spans).contains("┼")
    check spansText(lines[2].spans).contains("alpha")
    # Right-aligned value column: "3" padded to width of "Value".
    check spansText(lines[2].spans).endsWith("    3")
    check spansText(lines[3].spans).endsWith("  100")

  test "wrap preserves styles and hanging indent":
    let lines = parseMarkdown(
      "- a very long list item that must wrap somewhere", darkTheme)
    let wrapped = wrapMarkdown(lines, 20)
    check wrapped.len >= 2
    check wrapped[0].marker == "•"
    check wrapped[1].marker == ""
    check wrapped[1].indent == 2
    for l in wrapped:
      check l.indent + spansWidth(l.spans) +
            (if l.marker.len > 0: 2 else: 0) <= 20

  test "render and scroll state":
    var state = newMarkdownState()
    let doc = "# Head\n\n- item one\n- item two\n\n" &
              "```\ncode line\n```\n\n> note\n\ntail"
    let buf = renderHeadless(30, 6, proc(f: var Frame) =
      f.render(markdown(doc, darkTheme), f.area, state))
    let snap = buf.snapshot()
    check snap.contains("Head")
    check snap.contains("• item one")
    check state.handleEvent(key(keyEnd), pageHeight = 6)
    let buf2 = renderHeadless(30, 6, proc(f: var Frame) =
      f.render(markdown(doc, darkTheme), f.area, state))
    check buf2.snapshot().contains("tail")
    check state.scroll > 0
    check state.handleEvent(key(keyHome), pageHeight = 6)
    check state.scroll == 0

suite "image":
  test "pixel buffer and downscale box average":
    var img = newPixelBuffer(2, 2)
    img.setPixel(0, 0, rgba(0, 0, 0))
    img.setPixel(1, 0, rgba(100, 0, 0))
    img.setPixel(0, 1, rgba(200, 0, 0))
    img.setPixel(1, 1, rgba(255, 0, 0))
    let small = img.downscale(1, 1)
    check small.width == 1
    check small.pixelAt(0, 0).r == uint8((0 + 100 + 200 + 255) div 4)
    check img.pixelAt(9, 9).a == 0
    let fromBytes = pixelBufferFromRgba(1, 1, [255'u8, 0, 0, 255])
    check fromBytes.pixelAt(0, 0) == rgba(255, 0, 0)

  test "fitCells preserves aspect with 1:2 cells":
    check fitCells(100, 100, 40, 40) == (40, 20)
    check fitCells(200, 100, 40, 40) == (40, 10)
    check fitCells(100, 200, 40, 40) == (40, 40)
    check fitCells(0, 10, 40, 40) == (0, 0)

  test "half-block render cells":
    var img = newPixelBuffer(2, 2)
    img.setPixel(0, 0, rgba(255, 0, 0))
    img.setPixel(1, 0, rgba(0, 255, 0))
    img.setPixel(0, 1, rgba(0, 0, 255))
    img.setPixel(1, 1, rgba(255, 255, 0))
    let buf = renderHeadless(2, 1, proc(f: var Frame) =
      f.render(halfBlockImage(img), f.area))
    check buf.snapshot() == "▀▀"
    check buf.cellAt(0, 0).style.fg == rgb(255, 0, 0)
    check buf.cellAt(0, 0).style.bg == rgb(0, 0, 255)
    check buf.cellAt(1, 0).style.fg == rgb(0, 255, 0)
    check buf.cellAt(1, 0).style.bg == rgb(255, 255, 0)

  test "half-block alpha blends over background":
    var img = newPixelBuffer(1, 2)
    img.setPixel(0, 0, rgba(255, 255, 255, 128))
    img.setPixel(0, 1, rgba(0, 0, 0, 0))
    let buf = renderHeadless(1, 1, proc(f: var Frame) =
      f.render(halfBlockImage(img, background = rgb(0, 0, 0)),
               f.area))
    check buf.cellAt(0, 0).style.fg == rgb(128, 128, 128)
    check buf.cellAt(0, 0).style.bg == rgb(0, 0, 0)

  test "kitty sequence headers and chunking":
    let img = newPixelBuffer(2, 2, rgba(10, 20, 30))
    let seqText = kittyImageSequence(img, 10, 5, id = 7)
    check seqText.startsWith("\e_Ga=T,f=32,s=2,v=2,c=10,r=5,i=7,m=0;")
    check seqText.endsWith("\e\\")
    check seqText.contains(encode(img.rgbaBytes()))
    # Big image: payload must chunk at 4096 with m=1 then m=0.
    let big = newPixelBuffer(64, 64, rgba(1, 2, 3))
    let bigSeq = kittyImageSequence(big, 32, 16, id = 1)
    check bigSeq.count("\e_G") >= 2
    check bigSeq.contains(",m=1;")
    check bigSeq.contains("\e_Gm=0;")
    for chunk in bigSeq.split("\e_G"):
      if chunk.len > 0:
        let payload = chunk.split(';', 1)[1].replace("\e\\", "")
        check payload.len <= 4096
    check kittyDeleteSequence(7) == "\e_Ga=d,d=I,i=7\e\\"
    check kittyDeleteSequence() == "\e_Ga=d,d=A\e\\"

  test "sixel structure and palette bounds":
    var img = newPixelBuffer(4, 12)
    for y in 0 ..< 12:
      for x in 0 ..< 4:
        img.setPixel(x, y, rgba(x * 60, y * 20, 128))
    let seqText = sixelSequence(img)
    check seqText.startsWith("\ePq\"1;1;4;12")
    check seqText.endsWith("\e\\")
    check seqText.contains("#")
    check seqText.contains("-") # band separator (12 rows = 2 bands)
    # Every color register defined is within the 216 cube and
    # components are 0..100.
    for part in seqText.split('#'):
      if part.len > 0 and part[0].isDigit and ';' in part:
        let fields = part.split(';')
        if fields.len >= 5 and fields[1] == "2":
          check parseInt(fields[0]) < 216
          for i in 2 .. 4:
            let v = parseInt(fields[i].filterIt(it.isDigit).join(""))
            check v >= 0 and v <= 100
    check sixelSequence(newPixelBuffer(0, 0)) == ""

  test "iterm2 sequence":
    let seqText = iterm2ImageSequence("PNGDATA", 20, 10, "x.png")
    check seqText.startsWith("\e]1337;File=name=" & encode("x.png"))
    check seqText.contains(";size=7;width=20;height=10;inline=1:")
    check seqText.endsWith(encode("PNGDATA") & "\a")

  test "protocol detection table":
    check detectImageProtocol(initTable[string, string]()) ==
      imgHalfBlock
    check detectImageProtocol({"KITTY_WINDOW_ID": "1"}.toTable) ==
      imgKitty
    check detectImageProtocol({"TERM": "xterm-kitty"}.toTable) ==
      imgKitty
    check detectImageProtocol({"TERM": "xterm-ghostty"}.toTable) ==
      imgKitty
    check detectImageProtocol({"TERM_PROGRAM": "WezTerm"}.toTable) ==
      imgKitty
    check detectImageProtocol({"TERM_PROGRAM": "iTerm.app"}.toTable) ==
      imgIterm2
    check detectImageProtocol({"TERM": "foot"}.toTable) == imgSixel
    check detectImageProtocol({"TERM": "xterm-256color"}.toTable) ==
      imgHalfBlock
    check detectImageProtocol(
      {"TERM": "xterm-kitty",
       "NIMTUI_IMAGE_PROTOCOL": "sixel"}.toTable) == imgSixel
    check detectImageProtocol(
      {"NIMTUI_IMAGE_PROTOCOL": "halfblock"}.toTable) == imgHalfBlock
    check protocolName(imgKitty) == "kitty"

  test "app displayImage queues once, halfblock queues nothing":
    var app = newApp()
    let img = newPixelBuffer(4, 4, rgba(9, 9, 9))
    check app.displayImage(img, rect(2, 3, 10, 5), imgKitty, id = 3)
    check app.images.pendingCount == 1
    let drained = app.images.drain()
    check drained.startsWith("\e[4;3H\e_Ga=T")
    check app.images.pendingCount == 0
    check not app.displayImage(img, rect(0, 0, 10, 5), imgHalfBlock)
    check not app.displayImage(img, rect(0, 0, 10, 5), imgIterm2)
    app.deleteImages(3)
    check app.images.drain() == kittyDeleteSequence(3)
    check imageSequenceAt(img, rect(0, 0, 10, 5), imgSixel)
      .contains("\ePq")

suite "v0.4 composed snapshot":
  test "slider calendar markdown image together":
    var mdState = newMarkdownState()
    var img = newPixelBuffer(8, 8)
    for y in 0 ..< 8:
      for x in 0 ..< 8:
        img.setPixel(x, y, rgba(x * 32, y * 32, 200))
    let calState = newCalendarState(calDate(2026, 12, 28),
                                    today = calDate(2026, 12, 28))
    let buf = renderHeadless(60, 16, proc(f: var Frame) =
      f.render(slider("Volume", darkTheme, unit = "%"),
               rect(0, 0, 40, 1), newSliderState(65), focused = true)
      f.render(calendar(darkTheme), rect(0, 2, 21, 8), calState,
               focused = true)
      f.render(markdown("# Notes\n\n- **bold** item\n- `code`",
                        darkTheme),
               rect(24, 2, 36, 8), mdState)
      f.render(halfBlockImage(img), rect(24, 11, 16, 4)))
    let snap = buf.snapshot()
    check snap.contains("Volume")
    check snap.contains("65%")
    check snap.contains("December 2026")
    check snap.contains("Notes")
    check snap.contains("• bold item")
    check snap.contains("▀")
