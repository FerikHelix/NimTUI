import std/unittest
import std/strutils
import nimtui

suite "paragraph wrap":
  test "wraps on word boundaries":
    check wrapLine("the quick brown fox", 10) ==
      @["the quick", "brown fox"]

  test "long word hard-breaks":
    check wrapLine("abcdefghij", 4) == @["abcd", "efgh", "ij"]

  test "empty line stays a line":
    check wrapLine("", 10) == @[""]

  test "wide chars count double":
    check wrapLine("你好 世界", 5) == @["你好", "世界"]

suite "widgets headless":
  test "block draws border and title":
    let buf = renderHeadless(12, 4, proc(f: var Frame) =
      f.render(blk(title = " Hi "), f.area))
    let lines = buf.snapshot().split('\n')
    check lines[0].startsWith("┌─ Hi ")
    check lines[0].endsWith("┐")
    check lines[3].startsWith("└")
    check lines[3].endsWith("┘")

  test "rounded block corners":
    let buf = renderHeadless(6, 3, proc(f: var Frame) =
      f.render(blockWidget(borderType = borderRounded), f.area))
    check buf.cellAt(0, 0).symbol == "╭"
    check buf.cellAt(5, 2).symbol == "╯"

  test "list selection and scroll offset":
    var state = newListState(0)
    let items = @["a", "b", "c", "d", "e", "f", "g"]
    discard renderHeadless(10, 3, proc(f: var Frame) =
      f.render(list(items), f.area, state))
    check state.offset == 0
    state.selected = 6
    let buf = renderHeadless(10, 3, proc(f: var Frame) =
      f.render(list(items), f.area, state))
    check state.offset == 4
    check buf.snapshot().contains("> g")

  test "list select next/prev clamp":
    var state = newListState(0)
    state.selectPrev(3)
    check state.selected == 0
    state.selectNext(3)
    state.selectNext(3)
    state.selectNext(3)
    check state.selected == 2

  test "table header rows and selection":
    var state = newTableState(1)
    let buf = renderHeadless(30, 4, proc(f: var Frame) =
      f.render(table(@["name", "ver"],
                     @[@["nimtui", "0.1"], @["illwill", "0.4"]],
                     widths = @[length(12), fill()]),
               f.area, state))
    let snap = buf.snapshot()
    check snap.contains("name")
    check snap.contains("nimtui")
    check snap.contains("illwill")
    # Selected row carries the highlight style.
    check buf.cellAt(0, 2).style.attrs == {attrReverse}

  test "tabs render titles":
    let buf = renderHeadless(30, 1, proc(f: var Frame) =
      f.render(tabs(["One", "Two", "Three"], selected = 1), f.area))
    let snap = buf.snapshot()
    check snap.contains("One")
    check snap.contains("Two")
    check snap.contains("Three")

  test "gauge fills proportionally with label":
    let buf = renderHeadless(20, 1, proc(f: var Frame) =
      f.render(gauge(0.5), f.area))
    let snap = buf.snapshot()
    check snap.contains("50%")
    check buf.cellAt(0, 0).symbol == "█"
    check buf.cellAt(19, 0).symbol == " "

  test "gauge percent constructor clamps":
    check gaugePercent(150).ratio == 1.0
    check gaugePercent(-5).ratio == 0.0

  test "scrollbar thumb position":
    let top = scrollbar(vertical, 100, 0, 10)
    check top.thumbRange(10) == (0, 1)
    let bottom = scrollbar(vertical, 100, 90, 10)
    check bottom.thumbRange(10) == (9, 1)
    let fits = scrollbar(vertical, 5, 0, 10)
    check fits.thumbRange(10) == (0, 10)

  test "composed frame snapshot":
    var state = newListState(1)
    let buf = renderHeadless(24, 6, proc(f: var Frame) =
      let rows = f.area.split(vertical, [length(3), fill(), length(1)])
      f.render(blk(title = " App "), rows[0])
      f.render(list(@["one", "two", "three"]), rows[1], state)
      f.render(paragraph("q quit"), rows[2]))
    let lines = buf.snapshot().split('\n')
    check lines.len == 6
    check lines[0].startsWith("┌─ App ")
    check lines[4].startsWith("> two")
    check lines[5] == "q quit"
