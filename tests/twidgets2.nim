import std/unittest
import std/strutils
import nimtui

proc key(kind: KeyKind): Event = keyEvent(kind)
proc ctrl(ch: char): Event =
  charEvent(ch, Modifiers(ctrl: true))

suite "input editing":
  test "type, backspace, delete":
    var s = newInputState()
    for c in "hello":
      check s.handleEvent(charEvent(c))
    check s.value == "hello"
    check s.cursor == 5
    check s.handleEvent(key(keyBackspace))
    check s.value == "hell"
    check s.handleEvent(key(keyLeft))
    check s.handleEvent(key(keyDelete))
    check s.value == "hel"

  test "home/end and ctrl-a/e/k/u":
    var s = newInputState("hello world")
    check s.handleEvent(ctrl('a'))
    check s.cursor == 0
    check s.handleEvent(ctrl('e'))
    check s.cursor == 11
    s.cursor = 5
    check s.handleEvent(ctrl('k'))
    check s.value == "hello"
    check s.handleEvent(ctrl('u'))
    check s.value == ""
    check s.cursor == 0

  test "ctrl-w deletes word, ctrl-arrows jump words":
    var s = newInputState("foo bar baz")
    check s.handleEvent(ctrl('w'))
    check s.value == "foo bar "
    check s.handleEvent(Event(kind: evKey, key: KeyEvent(
      kind: keyLeft, mods: Modifiers(ctrl: true))))
    check s.cursor == 4

  test "paste strips newlines, enter/tab/esc pass through":
    var s = newInputState()
    check s.handleEvent(Event(kind: evPaste, text: "a\nb\r\nc"))
    check s.value == "abc"
    check not s.handleEvent(key(keyEnter))
    check not s.handleEvent(key(keyTab))
    check not s.handleEvent(key(keyEsc))
    check s.handleEvent(charEvent('q')) # q types, does not quit
    check s.value == "abcq"

  test "placeholder, password mask, cursor position":
    var s = newInputState()
    let frame = renderHeadlessFrame(20, 1, proc(f: var Frame) =
      f.render(input(placeholder = "Name", prompt = "> "),
               f.area, s, focused = true))
    check frame.buf.snapshot().contains("Name")
    check frame.cursorVisible
    check frame.cursorX == 2
    s.setValue("secret")
    let frame2 = renderHeadlessFrame(20, 1, proc(f: var Frame) =
      f.render(input(password = true), f.area, s, focused = true))
    check frame2.buf.snapshot().contains("••••••")
    check not frame2.buf.snapshot().contains("secret")
    check frame2.cursorX == 6

  test "long text scrolls horizontally":
    var s = newInputState("0123456789abcdef")
    let frame = renderHeadlessFrame(8, 1, proc(f: var Frame) =
      f.render(input(), f.area, s, focused = true))
    check s.offset > 0
    check frame.cursorVisible
    check frame.cursorX < 8
    check frame.buf.snapshot().contains("def")

suite "textarea":
  test "enter splits, backspace joins":
    var s = newTextareaState("hello")
    s.col = 2
    check s.handleEvent(key(keyEnter))
    check s.lines == @["he", "llo"]
    check s.row == 1 and s.col == 0
    check s.handleEvent(key(keyBackspace))
    check s.lines == @["hello"]
    check s.col == 2

  test "arrow movement across lines":
    var s = newTextareaState("ab\ncdef\ngh")
    s.row = 0
    s.col = 2
    check s.handleEvent(key(keyRight)) # wraps to next line
    check s.row == 1 and s.col == 0
    check s.handleEvent(key(keyDown))
    check s.row == 2
    check s.handleEvent(key(keyUp))
    check s.handleEvent(key(keyEnd))
    check s.col == 4
    check s.handleEvent(key(keyHome))
    check s.col == 0

  test "paste multiline and value roundtrip":
    var s = newTextareaState("x")
    check s.handleEvent(Event(kind: evPaste, text: "a\nb\nc"))
    check s.value == "xa\nb\nc"
    check s.row == 2 and s.col == 1

  test "render with line numbers and cursor":
    var s = newTextareaState("one\ntwo\nthree")
    let frame = renderHeadlessFrame(20, 3, proc(f: var Frame) =
      f.render(textarea(showLineNumbers = true), f.area, s,
               focused = true))
    let snap = frame.buf.snapshot()
    check snap.contains("1")
    check snap.contains("two")
    check frame.cursorVisible
    check frame.cursorY == 2

suite "focus ring":
  test "tab cycles, shift-tab goes back, wraps":
    var ring = newFocusRing(["a", "b", "c"])
    check ring.current == "a"
    check ring.handleEvent(key(keyTab))
    check ring.current == "b"
    check ring.handleEvent(key(keyBackTab))
    check ring.current == "a"
    check ring.handleEvent(key(keyBackTab))
    check ring.current == "c"
    check ring.isFocused("c")
    check not ring.handleEvent(charEvent('x'))

  test "focus by id, blur, add/remove":
    var ring = newFocusRing(["a", "b"])
    check ring.focus("b")
    check not ring.focus("nope")
    ring.blur()
    check ring.current == ""
    ring.add("c")
    check ring.focus("c")
    ring.remove("c")
    check ring.current == "b"

suite "modal":
  test "centered rect math":
    check centeredRect(rect(0, 0, 100, 40), 40, 10) ==
      rect(30, 15, 40, 10)
    check centeredPercentRect(rect(0, 0, 100, 40), 50, 50) ==
      rect(25, 10, 50, 20)
    check centeredRect(rect(0, 0, 10, 10), 40, 40) ==
      rect(0, 0, 10, 10)

  test "render dims background and returns inner, esc closes":
    var state = ModalState(open: true)
    var inner: Rect
    let buf = renderHeadless(40, 12, proc(f: var Frame) =
      f.render(paragraph("background text here"), f.area)
      inner = f.render(modal(title = "Hi", width = 20, height = 7),
                       f.area, state))
    check inner.width == 16
    check inner.height == 5
    check buf.snapshot().contains("Hi")
    check attrDim in buf.cellAt(0, 0).style.attrs
    check state.handleEvent(key(keyEsc))
    check not state.open
    check not state.handleEvent(key(keyEsc))

suite "command palette":
  let palette = commandPalette(@[
    command("open", "Open file", "Ctrl-O"),
    command("save", "Save file", "Ctrl-S"),
    command("quit", "Quit", "q"),
    command("theme", "Cycle theme", "t")])

  test "fuzzy filter ranks matches":
    check palette.filteredCommands("").len == 4
    check palette.filteredCommands("of") == @[0]
    check palette.filteredCommands("sf") == @[1]
    check palette.filteredCommands("zzz").len == 0
    check fuzzyScore("quit", "Quit") > fuzzyScore("qt", "Quit")
    check fuzzyScore("xyz", "Quit") == -1

  test "type to filter, enter chooses, esc cancels":
    var s = newPaletteState()
    s.openPalette()
    check s.open
    for c in "sav":
      check s.handleEvent(palette, charEvent(c))
    check s.query.value == "sav"
    check s.handleEvent(palette, key(keyEnter))
    check not s.open
    check s.chosen == 1
    s.openPalette()
    check s.handleEvent(palette, key(keyEsc))
    check s.cancelled
    check not s.open

  test "arrow selection":
    var s = newPaletteState()
    s.openPalette()
    check s.handleEvent(palette, key(keyDown))
    check s.selected == 1
    check s.handleEvent(palette, key(keyEnter))
    check s.chosen == 1

  test "render shows query and commands":
    var s = newPaletteState()
    s.openPalette()
    s.query.setValue("file")
    let frame = renderHeadlessFrame(60, 16, proc(f: var Frame) =
      f.render(palette, f.area, s))
    let snap = frame.buf.snapshot()
    check snap.contains("Open file")
    check snap.contains("Save file")
    check frame.cursorVisible

suite "tree":
  proc sampleTree(): seq[TreeNode] =
    @[treeNode("root", @[
        treeNode("src", @[treeNode("main.nim"), treeNode("util.nim")],
                 expanded = true),
        treeNode("tests", @[treeNode("tmain.nim")]),
        treeNode("README.md"),
      ], expanded = true)]

  test "visible rows respect expansion":
    let roots = sampleTree()
    let rows = visibleRows(roots)
    check rows.len == 6
    check rows[1].node.label == "src"
    check rows[2].depth == 2

  test "expand collapse navigate":
    let roots = sampleTree()
    var s = newTreeState(0)
    check s.handleEvent(roots, key(keyDown)) # src
    check s.handleEvent(roots, key(keyDown)) # main.nim
    check visibleRows(roots)[s.selected].node.label == "main.nim"
    check s.handleEvent(roots, key(keyLeft)) # parent src
    check visibleRows(roots)[s.selected].node.label == "src"
    check s.handleEvent(roots, key(keyLeft)) # collapse src
    check visibleRows(roots).len == 4
    check s.handleEvent(roots, key(keyRight)) # expand again
    check visibleRows(roots).len == 6
    check s.handleEvent(roots, key(keyEnd))
    check visibleRows(roots)[s.selected].node.label == "README.md"

  test "render guides and markers":
    let roots = sampleTree()
    var s = newTreeState(0)
    let buf = renderHeadless(30, 6, proc(f: var Frame) =
      f.render(tree(), f.area, roots, s))
    let snap = buf.snapshot()
    check snap.contains("▾ root")
    check snap.contains("main.nim")
    check snap.contains("▸ tests")

suite "menu":
  let bar = menuBar(@[
    menu("File", @[menuItem("New", "Ctrl-N"), menuSeparator(),
                   menuItem("Quit", "q")]),
    menu("Edit", @[menuItem("Undo"), menuItem("Redo",
                   enabled = false), menuItem("Paste")])])

  test "open, navigate skipping separator, choose":
    var s = newMenuBarState()
    s.openMenu(bar, 0)
    check s.isOpen
    check s.selected == 0
    check s.handleEvent(bar, key(keyDown)) # skips separator
    check s.selected == 2
    check s.handleEvent(bar, key(keyEnter))
    check not s.isOpen
    check s.chosenMenu == 0
    check s.chosenItem == 2

  test "switch menus, skip disabled, esc closes":
    var s = newMenuBarState()
    s.openMenu(bar, 0)
    check s.handleEvent(bar, key(keyRight))
    check s.openIndex == 1
    check s.handleEvent(bar, key(keyDown)) # skips disabled Redo
    check s.selected == 2
    check s.handleEvent(bar, key(keyEsc))
    check not s.isOpen

  test "render bar and dropdown":
    var s = newMenuBarState()
    s.openMenu(bar, 0)
    let buf = renderHeadless(40, 8, proc(f: var Frame) =
      f.render(bar, f.area, s))
    let snap = buf.snapshot()
    check snap.contains("File")
    check snap.contains("Edit")
    check snap.contains("New")
    check snap.contains("Ctrl-N")
    check snap.contains("Quit")

suite "toasts":
  test "push, expire with injected clock, dismiss":
    var t = newToasts()
    let id1 = t.push("hello", toastInfo, duration = 5.0, now = 100.0)
    discard t.push("bye", toastError, duration = 1.0, now = 100.0)
    check t.queue.len == 2
    check t.update(now = 101.5) == 1
    check t.queue.len == 1
    check t.dismiss(id1)
    check t.queue.len == 0
    check not t.dismiss(999)

  test "render corner overlay with level icon":
    var t = newToasts()
    discard t.push("Saved!", toastSuccess, now = 0.0)
    let buf = renderHeadless(40, 10, proc(f: var Frame) =
      f.render(t, f.area, darkTheme))
    let snap = buf.snapshot()
    check snap.contains("✓")
    check snap.contains("Saved!")

suite "theme":
  test "builtin themes have distinct semantic colors":
    check darkTheme.name == "dark"
    check lightTheme.name == "light"
    check highContrastTheme.accent != darkTheme.accent
    check builtinThemes.len >= 3
    for t in builtinThemes:
      check t.selectionStyle.bg == t.selectionBg
      check t.baseStyle.fg == t.fg

  test "theme-aware constructors style widgets":
    var state = newListState(0)
    let buf = renderHeadless(20, 3, proc(f: var Frame) =
      f.render(list(@["one", "two"], lightTheme), f.area, state))
    check buf.cellAt(0, 0).style.bg == lightTheme.selectionBg
    let buf2 = renderHeadless(20, 3, proc(f: var Frame) =
      f.render(blk(lightTheme, title = " T "), f.area))
    check buf2.cellAt(0, 0).style.fg == lightTheme.border

suite "v0.2 composed snapshot":
  test "form with input and modal overlay":
    var name = newInputState("Ferik")
    var modalState = ModalState(open: true)
    let frame = renderHeadlessFrame(50, 14, proc(f: var Frame) =
      let b = blk(darkTheme, title = " Profile ",
                  borderType = borderRounded)
      f.render(b, f.area)
      f.render(input(placeholder = "Name", prompt = "> ",
                     theme = darkTheme),
               rect(2, 2, 30, 1), name, focused = true)
      let inner = f.render(modal(title = "Confirm", width = 30,
                                 height = 7, theme = darkTheme),
                           f.area, modalState)
      f.render(paragraph("Are you sure?", darkTheme), inner))
    let snap = frame.buf.snapshot()
    check snap.contains("Confirm")
    check snap.contains("Are you sure?")
