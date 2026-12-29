import std/unittest
import std/strutils
import nimtui

suite "unicode width":
  test "ascii and latin":
    check stringWidth("hello") == 5
    check stringWidth("héllo") == 5

  test "cjk is wide":
    check stringWidth("你好世界") == 8
    check stringWidth("a你b") == 4

  test "emoji is wide, skin tone and vs16 are free":
    check stringWidth("🎉") == 2
    check stringWidth("👍🏽") == 2
    check stringWidth("❤️") == 1 # heart + VS16: base width 1

  test "combining marks are zero width":
    check stringWidth("e\u0301") == 1
    check stringWidth("cafe\u0301") == 4

  test "zwj sequence is one cluster":
    check stringWidth("👨‍👩‍👧") == 2

  test "flag pair is one cluster":
    check stringWidth("🇮🇩") == 2

  test "truncate respects width":
    check truncateToWidth("你好世界", 5) == "你好"
    check truncateToWidth("hello", 3) == "hel"
    check truncateToWidth("hello", 0) == ""

suite "buffer":
  test "setString and snapshot":
    var buf = newBuffer(10, 2)
    discard buf.setString(0, 0, "hi", style())
    discard buf.setString(2, 1, "yo", style())
    check buf.snapshot() == "hi\n  yo"

  test "wide char occupies continuation cell":
    var buf = newBuffer(6, 1)
    let nextX = buf.setString(0, 0, "你好!", style())
    check nextX == 5
    check buf.cellAt(0, 0).symbol == "你"
    check buf.cellAt(1, 0).skip
    check buf.snapshot() == "你好!"

  test "overwriting half of wide char blanks the other half":
    var buf = newBuffer(4, 1)
    discard buf.setString(0, 0, "你", style())
    discard buf.setString(1, 0, "x", style())
    check buf.cellAt(0, 0).symbol == " "
    check buf.cellAt(1, 0).symbol == "x"

  test "clipping at right edge":
    var buf = newBuffer(4, 1)
    discard buf.setString(2, 0, "hello", style())
    check buf.snapshot() == "  he"

  test "diff of identical frames is empty":
    var a = newBuffer(10, 3)
    discard a.setString(0, 0, "same", style())
    var b = newBuffer(10, 3)
    discard b.setString(0, 0, "same", style())
    check diffAnsi(a, b) == ""

  test "diff emits only changed cells with cursor move":
    var a = newBuffer(10, 3)
    discard a.setString(0, 0, "hello", style())
    var b = newBuffer(10, 3)
    discard b.setString(0, 0, "hallo", style())
    let diff = diffAnsi(a, b)
    check diff.contains("\e[1;2H")
    check diff.contains("a")
    check not diff.contains("hello")

  test "diff emits style changes":
    var a = newBuffer(5, 1)
    var b = newBuffer(5, 1)
    discard b.setString(0, 0, "x", style(fg = red, attrs = {attrBold}))
    let diff = diffAnsi(a, b)
    check diff.contains("31")
    check diff.contains("1")

  test "truecolor sgr":
    check sgrParams(style(fg = rgb(1, 2, 3))) == "38;2;1;2;3"
    check sgrParams(style(bg = indexed(200))) == "48;5;200"
