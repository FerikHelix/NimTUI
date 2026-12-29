## The cell buffer every widget draws into, plus diff rendering.
##
## A frame is composed in a `Buffer` (one `Cell` per terminal cell),
## then `diffAnsi` compares it against the previous frame and emits
## only the escape sequences needed to turn one into the other:
## cursor moves for changed runs and SGR sequences when the style
## changes. Wide graphemes occupy a cell plus a continuation cell
## flagged `skip`, which the diff never emits on its own.

import ./style
import ./layout
import ./unicode_width

type
  Cell* = object
    symbol*: string ## grapheme cluster; "" for a wide-char continuation
    style*: Style
    skip*: bool

  Buffer* = object
    area*: Rect
    cells*: seq[Cell]

proc blankCell(): Cell = Cell(symbol: " ", style: style())

proc newBuffer*(area: Rect): Buffer =
  result.area = area
  result.cells = newSeq[Cell](max(area.width, 0) * max(area.height, 0))
  for i in 0 ..< result.cells.len:
    result.cells[i] = blankCell()

proc newBuffer*(width, height: int): Buffer =
  newBuffer(rect(0, 0, width, height))

proc index(b: Buffer, x, y: int): int =
  (y - b.area.y) * b.area.width + (x - b.area.x)

proc cellAt*(b: Buffer, x, y: int): Cell =
  if b.area.contains(x, y): b.cells[b.index(x, y)] else: blankCell()

proc reset*(b: var Buffer) =
  for i in 0 ..< b.cells.len:
    b.cells[i] = blankCell()

proc setCell*(b: var Buffer, x, y: int, symbol: string, style: Style) =
  if not b.area.contains(x, y): return
  let i = b.index(x, y)
  # If we overwrite half of a wide grapheme, blank the other half.
  if b.cells[i].skip and x > b.area.x:
    b.cells[i - 1] = blankCell()
  if not b.cells[i].skip and stringWidth(b.cells[i].symbol) == 2 and
     x + 1 < b.area.right:
    b.cells[i + 1] = blankCell()
  b.cells[i] = Cell(symbol: symbol, style: style)

proc setString*(b: var Buffer, x, y: int, s: string,
                style: Style, maxWidth: int = -1): int =
  ## Write `s` starting at (x, y), clipped to the buffer and to
  ## `maxWidth` cells when given. Returns the x just past the text.
  var cx = x
  let limit = if maxWidth >= 0: min(b.area.right, x + maxWidth)
              else: b.area.right
  for g in graphemes(s):
    if g.width == 0:
      # Stray combining mark with no base in this call: attach it to
      # the previous cell if there is one.
      if cx > x and b.area.contains(cx - 1, y):
        let i = b.index(cx - 1, y)
        if not b.cells[i].skip:
          b.cells[i].symbol.add g.text
      continue
    if cx + g.width > limit: break
    b.setCell(cx, y, g.text, style)
    if g.width == 2 and cx + 1 < b.area.right:
      let i = b.index(cx + 1, y)
      b.cells[i] = Cell(symbol: "", style: style, skip: true)
    cx += g.width
  cx

proc setStyle*(b: var Buffer, area: Rect, style: Style) =
  ## Apply `style` to every cell in `area` (symbols untouched).
  let r = area.intersection(b.area)
  for y in r.y ..< r.bottom:
    for x in r.x ..< r.right:
      b.cells[b.index(x, y)].style = style

proc fillRect*(b: var Buffer, area: Rect, symbol: string, style: Style) =
  let r = area.intersection(b.area)
  for y in r.y ..< r.bottom:
    for x in r.x ..< r.right:
      b.setCell(x, y, symbol, style)

proc snapshot*(b: Buffer): string =
  ## The buffer as plain text lines (trailing blanks trimmed).
  ## This is the headless rendering used by tests and examples.
  for y in b.area.y ..< b.area.bottom:
    var line = ""
    for x in b.area.x ..< b.area.right:
      let c = b.cells[b.index(x, y)]
      if not c.skip:
        line.add c.symbol
    # Trim trailing spaces.
    var endPos = line.len
    while endPos > 0 and line[endPos - 1] == ' ':
      endPos -= 1
    result.add line[0 ..< endPos]
    if y + 1 < b.area.bottom:
      result.add '\n'

proc diffAnsi*(prev, curr: Buffer): string =
  ## Escape sequences that repaint `prev` into `curr`. Both buffers
  ## must have the same area; on resize the caller passes a blank
  ## previous buffer of the new size after clearing the screen.
  ## Emits nothing when the frames are identical.
  if prev.area != curr.area:
    raise newException(ValueError, "diffAnsi: buffer areas differ")
  var lastStyle = style()
  var styleKnown = false
  var cursorX = -1
  var cursorY = -1
  for y in curr.area.y ..< curr.area.bottom:
    for x in curr.area.x ..< curr.area.right:
      let i = curr.index(x, y)
      let c = curr.cells[i]
      if c.skip: continue
      let p = prev.cells[i]
      if c.symbol == p.symbol and c.style == p.style and not p.skip:
        continue
      if cursorX != x or cursorY != y:
        result.add "\e[" & $(y + 1) & ";" & $(x + 1) & "H"
      if not styleKnown or c.style != lastStyle:
        result.add "\e[0m"
        let params = sgrParams(c.style)
        if params.len > 0:
          result.add "\e[" & params & "m"
        lastStyle = c.style
        styleKnown = true
      result.add c.symbol
      cursorX = x + max(stringWidth(c.symbol), 1)
      cursorY = y
  if result.len > 0:
    result.add "\e[0m"
