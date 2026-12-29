import std/unittest
import std/strutils
import std/base64
import std/math
import nimtui

proc key(kind: KeyKind): Event = keyEvent(kind)

proc click(x, y: int): Event =
  Event(kind: evMouse, mouse: MouseEvent(
    kind: mousePress, button: btnLeft, x: x, y: y))

suite "sparkline":
  test "levels scale min to max":
    check sparklineLevels(@[0.0, 5.0, 10.0]) == @[0, 4, 7]
    check sparklineLevels(@[10.0, 0.0]) == @[7, 0]

  test "flat, empty and NaN data":
    check sparklineLevels(@[3.0, 3.0, 3.0]) == @[3, 3, 3]
    check sparklineLevels(newSeq[float]()).len == 0
    check sparklineLevels(@[1.0, NaN, 2.0]) == @[0, -1, 7]
    check sparklineString(@[1.0, NaN, 2.0]) == "▁ █"

  test "explicit range clamps":
    check sparklineLevels(@[-5.0, 50.0, 500.0], 0.0, 100.0) ==
      @[0, 4, 7]
    check sparklineString(@[0.0, 100.0], 0.0, 100.0) == "▁█"

  test "render shows most recent points when wider than area":
    let buf = renderHeadless(4, 1, proc(f: var Frame) =
      f.render(sparkline(@[1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0,
                           9.0, 10.0]), f.area))
    check buf.snapshot() == "▆▆▇█"

suite "bar chart":
  test "bar lengths scale and clamp":
    check barLengths(@[0.0, 5.0, 10.0], 10) == @[0, 5, 10]
    check barLengths(@[-3.0, NaN, 4.0], 8) == @[0, 0, 8]
    check barLengths(@[5.0], 10, maxValue = 20.0) == @[3]
    check barLengths(@[5.0, 5.0], 0) == @[0, 0]
    check barLengths(@[0.0, 0.0], 10) == @[0, 0]

  test "horizontal render has labels, bars and values":
    let buf = renderHeadless(30, 2, proc(f: var Frame) =
      f.render(barChart(@[barItem("Mon", 10.0),
                          barItem("Tue", 5.0)], darkTheme), f.area))
    let snap = buf.snapshot()
    check snap.contains("Mon")
    check snap.contains("Tue")
    check snap.contains("████████")
    check snap.contains("10")
    check snap.contains("5")

  test "vertical render has labels below columns":
    let buf = renderHeadless(20, 6, proc(f: var Frame) =
      f.render(barChart(@[barItem("A", 4.0), barItem("B", 8.0)],
                        darkTheme, orientation = barVertical),
               f.area))
    let lines = buf.snapshot().split('\n')
    check lines[^1].contains("A")
    check lines[^1].contains("B")
    check buf.snapshot().contains("█")
    check buf.snapshot().contains("8")

  test "empty bar chart renders nothing, no crash":
    let buf = renderHeadless(10, 3, proc(f: var Frame) =
      f.render(barChart(newSeq[BarItem](), darkTheme), f.area))
    check buf.snapshot().strip().len == 0

suite "line chart":
  test "braille char encoding":
    check brailleChar(0) == "⠀"
    check brailleChar(0xFF) == "⣿"
    check brailleChar(0x01) == "⠁" # top-left dot
    check brailleChar(0x80) == "⢀" # bottom-right dot

  test "dots map endpoints and interpolate":
    let dots = lineChartDots(@[0.0, 10.0], 5, 5)
    check (0, 4) in dots
    check (4, 0) in dots
    check dots.len >= 5 # interpolated, not just endpoints

  test "flat and single point":
    let flat = lineChartDots(@[2.0, 2.0, 2.0], 5, 8)
    check flat.len > 0
    for d in flat:
      check d.y == 4 # vertical middle of 8 dot rows
    let single = lineChartDots(@[7.0], 10, 8)
    check single == @[(5, 4)]

  test "empty and NaN breaks the line":
    check lineChartDots(newSeq[float](), 10, 8).len == 0
    let dots = lineChartDots(@[0.0, NaN, 10.0], 5, 5)
    check dots == @[(0, 4), (4, 0)]

  test "render has braille, axis labels and x labels":
    let buf = renderHeadless(40, 8, proc(f: var Frame) =
      f.render(lineChart(
        @[lineSeries("cpu", @[0.0, 5.0, 2.0, 9.0, 4.0, 10.0]),
          lineSeries("mem", @[8.0, 6.0, 7.0, 3.0, 5.0, 1.0])],
        darkTheme, xLabels = @["00:00", "12:00"]), f.area))
    let snap = buf.snapshot()
    check snap.contains("10")
    check snap.contains("00:00")
    check snap.contains("12:00")
    check snap.contains("│")
    var braille = 0
    for line in snap.split('\n'):
      for ch in line:
        if ch >= '\xE2': # rough: braille is 3-byte UTF-8 E2 A0..
          braille += 1
    check braille > 10

  test "empty and flat series do not crash":
    let buf = renderHeadless(30, 6, proc(f: var Frame) =
      f.render(lineChart(@[lineSeries("flat", @[3.0, 3.0, 3.0]),
                           lineSeries("none", newSeq[float]())],
                         darkTheme), f.area))
    check buf.snapshot().len > 0

  test "formatValue trims":
    check formatValue(10.0) == "10"
    check formatValue(2.5) == "2.5"
    check formatValue(0.126) == "0.13"
    check formatValue(-3.0) == "-3"

suite "checkbox":
  test "space and enter toggle, tab passes through":
    var s = newCheckboxState()
    let w = checkbox("Updates", darkTheme)
    check not s.checked
    check s.handleEvent(w, charEvent(' '))
    check s.checked
    check s.handleEvent(w, key(keyEnter))
    check not s.checked
    check not s.handleEvent(w, key(keyTab))
    check not s.handleEvent(w, charEvent('x'))

  test "render checked and unchecked":
    var s = newCheckboxState(true)
    var buf = renderHeadless(20, 1, proc(f: var Frame) =
      f.render(checkbox("Email updates", darkTheme), f.area, s,
               focused = true))
    check buf.snapshot().contains("[x] Email updates")
    s.checked = false
    buf = renderHeadless(20, 1, proc(f: var Frame) =
      f.render(checkbox("Email updates", darkTheme), f.area, s))
    check buf.snapshot().contains("[ ] Email updates")

  test "click toggles":
    var s = newCheckboxState()
    let w = checkbox("Updates", darkTheme)
    check s.handleClick(w, rect(0, 0, 20, 1), click(2, 0))
    check s.checked
    check not s.handleClick(w, rect(0, 0, 20, 1), click(2, 5))

suite "radio group":
  test "move highlights, space selects":
    var s = newRadioState(0)
    let w = radioGroup(@["Compact", "Comfortable", "Spacious"],
                       darkTheme)
    check s.handleEvent(w, key(keyDown))
    check s.highlighted == 1
    check s.selected == 0 # not yet selected
    check s.handleEvent(w, charEvent(' '))
    check s.selected == 1
    check s.handleEvent(w, charEvent('j'))
    check s.highlighted == 2
    check s.handleEvent(w, key(keyEnter))
    check s.selected == 2
    check s.handleEvent(w, key(keyHome))
    check s.highlighted == 0
    check s.handleEvent(w, key(keyEnd))
    check s.highlighted == 2
    check not s.handleEvent(w, key(keyTab))

  test "render marks selected":
    var s = newRadioState(1)
    let buf = renderHeadless(20, 3, proc(f: var Frame) =
      f.render(radioGroup(@["Compact", "Comfortable", "Spacious"],
                          darkTheme), f.area, s, focused = true))
    let snap = buf.snapshot()
    check snap.contains("( ) Compact")
    check snap.contains("(•) Comfortable")

  test "click selects":
    var s = newRadioState(0)
    let w = radioGroup(@["A", "B", "C"], darkTheme)
    check s.handleClick(w, rect(0, 0, 10, 3), click(1, 2))
    check s.selected == 2
    check not s.handleClick(w, rect(0, 0, 10, 3), click(1, 9))

suite "select":
  test "open, navigate, choose":
    var s = newSelectState(0)
    let w = select(@["micro", "vim", "helix", "emacs"], darkTheme)
    check s.handleEvent(w, key(keyEnter))
    check s.open
    check s.handleEvent(w, key(keyDown))
    check s.handleEvent(w, key(keyDown))
    check s.highlighted == 2
    check s.selected == 0
    check s.handleEvent(w, key(keyEnter))
    check not s.open
    check s.selected == 2
    check w.selectedValue(s) == "helix"

  test "esc cancels, tab closes without consuming":
    var s = newSelectState(1)
    let w = select(@["a", "b", "c"], darkTheme)
    check s.handleEvent(w, key(keyDown)) # opens
    check s.open
    check s.handleEvent(w, key(keyDown))
    check s.handleEvent(w, key(keyEsc))
    check not s.open
    check s.selected == 1
    check s.highlighted == 1
    check s.handleEvent(w, charEvent(' '))
    check s.open
    check not s.handleEvent(w, key(keyTab)) # focus ring gets it
    check not s.open

  test "type-ahead closed selects, open highlights":
    var s = newSelectState(0)
    let w = select(@["apple", "banana", "avocado", "cherry"],
                   darkTheme)
    check s.handleEvent(w, charEvent('a'))
    check s.selected == 2 # next a-option after apple
    check s.handleEvent(w, charEvent('a'))
    check s.selected == 0 # cycles
    check s.handleEvent(w, key(keyEnter))
    check s.handleEvent(w, charEvent('c'))
    check s.highlighted == 3
    check s.selected == 0
    check not s.handleEvent(w, charEvent('z'))

  test "dropdown rect below, flipped, clamped":
    let below = selectDropdownRect(rect(0, 0, 20, 1), 3,
                                   rect(0, 0, 40, 20))
    check below.y == 1
    check below.height == 5
    let flipped = selectDropdownRect(rect(0, 18, 20, 1), 5,
                                     rect(0, 0, 40, 20))
    check flipped.height == 7
    check flipped.y == 11
    check flipped.bottom == 18
    let clamped = selectDropdownRect(rect(35, 0, 20, 1), 3,
                                     rect(0, 0, 40, 20))
    check clamped.right <= 40
    let capped = selectDropdownRect(rect(0, 0, 20, 1), 30,
                                    rect(0, 0, 40, 20),
                                    maxVisible = 8)
    check capped.height == 10

  test "render closed and open with scrolling":
    var s = newSelectState(0)
    let w = select(@["one", "two", "three", "four", "five"],
                   darkTheme, maxVisible = 3)
    var buf = renderHeadless(20, 8, proc(f: var Frame) =
      f.render(w, rect(0, 0, 20, 1), s, focused = true))
    check buf.snapshot().contains("one")
    check buf.snapshot().contains("▾")
    s.openSelect(w)
    s.highlighted = 4
    buf = renderHeadless(20, 8, proc(f: var Frame) =
      f.render(w, rect(0, 0, 20, 1), s, focused = true))
    let snap = buf.snapshot()
    check snap.contains("five")
    check snap.contains("╭")
    check not snap.contains("one\n") # scrolled out of dropdown
    check s.offset == 2

  test "click opens, chooses, outside closes":
    var s = newSelectState(0)
    let w = select(@["a", "b", "c"], darkTheme)
    let area = rect(0, 0, 20, 1)
    let frame = rect(0, 0, 40, 20)
    check s.handleClick(w, area, frame, click(3, 0))
    check s.open
    # dropdown rows start at y=2; "c" is row index 2 -> y=4
    check s.handleClick(w, area, frame, click(3, 4))
    check not s.open
    check s.selected == 2
    check s.handleClick(w, area, frame, click(3, 0))
    check s.open
    check not s.handleClick(w, area, frame, click(35, 15))
    check not s.open

suite "spinner":
  test "frame sets and pure lookup":
    check spinnerFrames(spinBraille).len == 10
    check spinnerFrameAt(spinBraille, 0) == "⠋"
    check spinnerFrameAt(spinBraille, 80) == "⠙"
    check spinnerFrameAt(spinBraille, 800) == "⠋" # wraps
    check spinnerFrameAt(spinLine, 0) == "-"
    check spinnerFrameAt(spinDots, 200, intervalMs = 100) == "..."

  test "advance with injected clock":
    var s = newSpinnerState(spinBraille, intervalMs = 80)
    check not s.advance(1000) # first call starts the clock
    check s.currentFrame == "⠋"
    check not s.advance(1079)
    check s.advance(1080)
    check s.currentFrame == "⠙"
    check s.advance(1000 + 80 * 3)
    check s.currentFrame == spinnerFrames(spinBraille)[3]
    check s.advance(1000 + 80 * 10)
    check s.currentFrame == "⠋"

  test "render frame and label":
    var s = newSpinnerState()
    discard s.advance(0)
    discard s.advance(80)
    let buf = renderHeadless(20, 1, proc(f: var Frame) =
      f.render(spinner("Loading", darkTheme), f.area, s))
    check buf.snapshot().contains("⠙ Loading")

suite "osc52 clipboard":
  test "exact sequence bytes":
    check osc52CopySequence("hello") == "\e]52;c;aGVsbG8=\a"
    check osc52CopySequence("") == "\e]52;c;\a"

  test "unicode payload round-trips":
    let text = "héllo 🎉 世界"
    let seqText = osc52CopySequence(text)
    check seqText.startsWith("\e]52;c;")
    check seqText.endsWith("\a")
    let payload = seqText[7 ..< seqText.len - 1]
    check decode(payload) == text

  test "queue drains once":
    let c = newClipboard()
    c.copy("one")
    c.copy("two")
    check c.pendingCount == 2
    check c.drain() == osc52CopySequence("one") &
                       osc52CopySequence("two")
    check c.pendingCount == 0
    check c.drain() == ""

  test "app.copyToClipboard queues on the app clipboard":
    var app = newApp()
    app.copyToClipboard("from handler")
    check app.clipboard.pendingCount == 1
    check app.clipboard.drain() ==
      osc52CopySequence("from handler")

suite "composed v0.3 frame":
  test "controls and chart together snapshot":
    var agree = newCheckboxState(true)
    var density = newRadioState(1)
    var editor = newSelectState(2)
    let buf = renderHeadless(44, 12, proc(f: var Frame) =
      f.render(checkbox("Email updates", darkTheme),
               rect(0, 0, 30, 1), agree, focused = true)
      f.render(radioGroup(@["Compact", "Comfortable"], darkTheme),
               rect(0, 1, 30, 2), density)
      f.render(select(@["micro", "vim", "helix"], darkTheme),
               rect(0, 3, 20, 1), editor)
      f.render(sparkline(@[1.0, 3.0, 2.0, 5.0, 4.0], darkTheme),
               rect(0, 5, 20, 1))
      f.render(lineChart(
        @[lineSeries("x", @[0.0, 4.0, 2.0, 6.0, 3.0])], darkTheme),
        rect(0, 6, 40, 6)))
    let snap = buf.snapshot()
    check snap.contains("[x] Email updates")
    check snap.contains("(•) Comfortable")
    check snap.contains("helix")
    check snap.contains("▁")
