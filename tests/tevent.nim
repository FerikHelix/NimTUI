import std/unittest
import std/unicode
import nimtui

proc decodeAll(data: string): seq[Event] =
  var dec = newEventDecoder()
  result = dec.feed(data)
  result.add dec.flush()

suite "event decoder":
  test "plain chars":
    let evs = decodeAll("ab")
    check evs.len == 2
    check evs[0].isChar('a')
    check evs[1].isChar('b')

  test "utf8 char":
    let evs = decodeAll("é")
    check evs.len == 1
    check evs[0].key.ch == Rune(0xe9)

  test "enter tab backspace":
    let evs = decodeAll("\r\t\x7f")
    check evs[0].key.kind == keyEnter
    check evs[1].key.kind == keyTab
    check evs[2].key.kind == keyBackspace

  test "ctrl combos":
    let evs = decodeAll("\x03\x01")
    check evs[0].isCtrl('c')
    check evs[1].isCtrl('a')

  test "arrows csi and ss3":
    let evs = decodeAll("\e[A\e[B\eOC\eOD")
    check evs[0].key.kind == keyUp
    check evs[1].key.kind == keyDown
    check evs[2].key.kind == keyRight
    check evs[3].key.kind == keyLeft

  test "modified arrow":
    let evs = decodeAll("\e[1;5A") # ctrl+up
    check evs.len == 1
    check evs[0].key.kind == keyUp
    check evs[0].key.mods.ctrl
    check not evs[0].key.mods.shift

  test "home end pageup pagedown delete insert":
    let evs = decodeAll("\e[H\e[F\e[5~\e[6~\e[3~\e[2~")
    check evs[0].key.kind == keyHome
    check evs[1].key.kind == keyEnd
    check evs[2].key.kind == keyPageUp
    check evs[3].key.kind == keyPageDown
    check evs[4].key.kind == keyDelete
    check evs[5].key.kind == keyInsert

  test "shift tab":
    let evs = decodeAll("\e[Z")
    check evs[0].key.kind == keyBackTab
    check evs[0].key.mods.shift

  test "f keys":
    let evs = decodeAll("\eOP\e[15~\e[24~")
    check evs[0].key.kind == keyF and evs[0].key.f == 1
    check evs[1].key.kind == keyF and evs[1].key.f == 5
    check evs[2].key.kind == keyF and evs[2].key.f == 12

  test "alt char":
    let evs = decodeAll("\ex")
    check evs.len == 1
    check evs[0].key.ch == Rune('x')
    check evs[0].key.mods.alt

  test "lone esc flushes to escape key":
    var dec = newEventDecoder()
    check dec.feed("\e").len == 0
    let evs = dec.flush()
    check evs.len == 1
    check evs[0].key.kind == keyEsc

  test "split sequence across chunks":
    var dec = newEventDecoder()
    check dec.feed("\e[").len == 0
    let evs = dec.feed("A")
    check evs.len == 1
    check evs[0].key.kind == keyUp

  test "sgr mouse press release wheel":
    let evs = decodeAll("\e[<0;10;5M\e[<0;10;5m\e[<64;3;4M\e[<65;3;4M")
    check evs[0].kind == evMouse
    check evs[0].mouse.kind == mousePress
    check evs[0].mouse.button == btnLeft
    check evs[0].mouse.x == 9 and evs[0].mouse.y == 4
    check evs[1].mouse.kind == mouseRelease
    check evs[2].mouse.kind == mouseWheelUp
    check evs[3].mouse.kind == mouseWheelDown

  test "sgr mouse drag with ctrl":
    let evs = decodeAll("\e[<48;7;8M") # 32 drag + 16 ctrl + 0 left
    check evs[0].mouse.kind == mouseDrag
    check evs[0].mouse.mods.ctrl

  test "bracketed paste":
    let evs = decodeAll("\e[200~hello\nworld\e[201~")
    check evs.len == 1
    check evs[0].kind == evPaste
    check evs[0].text == "hello\nworld"

  test "paste split across chunks":
    var dec = newEventDecoder()
    check dec.feed("\e[200~hel").len == 0
    check dec.feed("lo\e[20").len == 0
    let evs = dec.feed("1~")
    check evs.len == 1
    check evs[0].text == "hello"

  test "kitty csi u":
    let evs = decodeAll("\e[97;5u") # ctrl+a
    check evs.len == 1
    check evs[0].isCtrl('a')
