## Geometry and constraint layout.
##
## A `Rect` is a rectangle of terminal cells. `split` divides a rect
## into rows or columns according to a list of `Constraint`s, the same
## model ratatui uses: fixed lengths and percentages are honored
## first, `min`/`max` get their bound, and `fill` shares whatever
## space remains in proportion to its weight.

type
  Rect* = object
    x*, y*, width*, height*: int

  Direction* = enum
    dirVertical, dirHorizontal

  ConstraintKind* = enum
    conLength, conPercent, conFill, conMin, conMax

  Constraint* = object
    kind*: ConstraintKind
    value*: int

const
  vertical* = dirVertical
  horizontal* = dirHorizontal

proc rect*(x, y, width, height: int): Rect =
  Rect(x: x, y: y, width: max(width, 0), height: max(height, 0))

proc area*(r: Rect): int = r.width * r.height
proc isEmpty*(r: Rect): bool = r.width <= 0 or r.height <= 0
proc right*(r: Rect): int = r.x + r.width
proc bottom*(r: Rect): int = r.y + r.height

proc contains*(r: Rect, x, y: int): bool =
  x >= r.x and x < r.right and y >= r.y and y < r.bottom

proc inner*(r: Rect, horizontalMargin, verticalMargin: int): Rect =
  ## Shrink `r` by the given margins on each side.
  let w = max(r.width - 2 * horizontalMargin, 0)
  let h = max(r.height - 2 * verticalMargin, 0)
  Rect(x: r.x + min(horizontalMargin, r.width),
       y: r.y + min(verticalMargin, r.height), width: w, height: h)

proc inner*(r: Rect, margin: int): Rect = r.inner(margin, margin)

proc intersection*(a, b: Rect): Rect =
  let x = max(a.x, b.x)
  let y = max(a.y, b.y)
  Rect(x: x, y: y,
       width: max(min(a.right, b.right) - x, 0),
       height: max(min(a.bottom, b.bottom) - y, 0))

proc length*(n: int): Constraint = Constraint(kind: conLength, value: max(n, 0))
proc percent*(n: int): Constraint = Constraint(kind: conPercent, value: clamp(n, 0, 100))
proc fill*(weight: int = 1): Constraint = Constraint(kind: conFill, value: max(weight, 1))
proc minSize*(n: int): Constraint = Constraint(kind: conMin, value: max(n, 0))
proc maxSize*(n: int): Constraint = Constraint(kind: conMax, value: max(n, 0))

proc solveSizes(total: int, constraints: openArray[Constraint]): seq[int] =
  ## Distribute `total` cells across `constraints`.
  ##
  ## Fixed claims (length, percent, min, max) are taken first. If they
  ## overflow, they shrink proportionally (later segments lose the
  ## rounding remainder). Leftover space goes to `fill` segments by
  ## weight; without any fill, `max` segments grow up to their cap,
  ## then `min` segments absorb the rest. The result always sums to
  ## exactly `total` when there is at least one segment that can grow,
  ## and never exceeds it.
  let n = constraints.len
  result = newSeq[int](n)
  if n == 0 or total <= 0: return
  var fixedSum = 0
  for i, c in constraints:
    case c.kind
    of conLength, conMin, conMax:
      result[i] = c.value
    of conPercent:
      result[i] = total * c.value div 100
    of conFill:
      result[i] = 0
    fixedSum += result[i]
  if fixedSum > total:
    # Shrink proportionally; hand out the scaled sizes in order and
    # give any rounding remainder to the earliest segments that had
    # a claim, so the sum is exact.
    var assigned = 0
    for i in 0 ..< n:
      if constraints[i].kind == conFill:
        result[i] = 0
      else:
        result[i] = result[i] * total div fixedSum
        assigned += result[i]
    var i = 0
    while assigned < total and i < n:
      if constraints[i].kind != conFill:
        result[i] += 1
        assigned += 1
      i += 1
    return
  var leftover = total - fixedSum
  if leftover == 0: return
  var fillWeight = 0
  for c in constraints:
    if c.kind == conFill: fillWeight += c.value
  if fillWeight > 0:
    var assigned = 0
    var lastFill = -1
    for i, c in constraints:
      if c.kind == conFill:
        result[i] += leftover * c.value div fillWeight
        assigned += leftover * c.value div fillWeight
        lastFill = i
    if lastFill >= 0:
      result[lastFill] += leftover - assigned
    return
  # No fill: grow max segments up to their cap (they already sit at
  # cap), so min segments absorb the leftover; if there are none,
  # the last segment takes it so the split still covers the rect.
  for i, c in constraints:
    if c.kind == conMin:
      result[i] += leftover
      return
  result[n - 1] += leftover

proc split*(r: Rect, direction: Direction,
            constraints: openArray[Constraint],
            spacing: int = 0): seq[Rect] =
  ## Split `r` into one rect per constraint, stacked vertically
  ## (rows) or horizontally (columns), with `spacing` blank cells
  ## between segments.
  let n = constraints.len
  result = newSeq[Rect](n)
  if n == 0: return
  let gaps = spacing * (n - 1)
  let total = max((if direction == dirVertical: r.height else: r.width) - gaps, 0)
  let sizes = solveSizes(total, constraints)
  var pos = if direction == dirVertical: r.y else: r.x
  for i in 0 ..< n:
    if direction == dirVertical:
      result[i] = Rect(x: r.x, y: pos, width: r.width, height: sizes[i])
    else:
      result[i] = Rect(x: pos, y: r.y, width: sizes[i], height: r.height)
    pos += sizes[i] + spacing
