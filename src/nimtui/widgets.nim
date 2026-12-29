## Built-in widgets: block, paragraph, list, table, tabs, gauge,
## scrollbar.
##
## Widgets are plain values configured with named arguments and
## rendered into a `Buffer` (usually through `Frame.render`).
## Stateful widgets (list, table) keep their selection and scroll
## offset in a small state object owned by the application, the same
## pattern ratatui uses — the widget value itself stays stateless
## and can be rebuilt every frame.

import std/strutils
import ./style
import ./theme
import ./layout
import ./buffer
import ./unicode_width

# ---------------------------------------------------------------- block

type
  BorderType* = enum
    borderSingle, borderDouble, borderRounded, borderThick

  Alignment* = enum
    alignLeft, alignCenter, alignRight

  Block* = object
    title*: string
    borderType*: BorderType
    borders*: bool
    style*: Style
    borderStyle*: Style
    titleStyle*: Style
    titleAlignment*: Alignment

proc blockWidget*(title: string = "",
                  borderType: BorderType = borderSingle,
                  borders: bool = true,
                  style: Style = style(),
                  borderStyle: Style = style(),
                  titleStyle: Style = style(),
                  titleAlignment: Alignment = alignLeft): Block =
  Block(title: title, borderType: borderType, borders: borders,
        style: style, borderStyle: borderStyle, titleStyle: titleStyle,
        titleAlignment: titleAlignment)

# `block` is a Nim keyword, so the constructor is `blockWidget`.
# `blk` is a short alias for frame code.
proc blk*(title: string = "",
          borderType: BorderType = borderSingle): Block =
  blockWidget(title = title, borderType = borderType)

const borderChars: array[BorderType, tuple[tl, tr, bl, br, h, v: string]] = [
  ("┌", "┐", "└", "┘", "─", "│"),
  ("╔", "╗", "╚", "╝", "═", "║"),
  ("╭", "╮", "╰", "╯", "─", "│"),
  ("┏", "┓", "┗", "┛", "━", "┃"),
]

proc innerArea*(b: Block, area: Rect): Rect =
  ## The rect inside the block's borders.
  if b.borders: area.inner(1, 1) else: area

proc render*(b: Block, buf: var Buffer, area: Rect) =
  if area.isEmpty: return
  buf.setStyle(area, b.style)
  if not b.borders:
    if b.title.len > 0:
      discard buf.setString(area.x, area.y, b.title, b.titleStyle,
                            area.width)
    return
  let c = borderChars[b.borderType]
  let bs = b.borderStyle
  if area.width >= 2 and area.height >= 2:
    for x in area.x + 1 ..< area.right - 1:
      buf.setCell(x, area.y, c.h, bs)
      buf.setCell(x, area.bottom - 1, c.h, bs)
    for y in area.y + 1 ..< area.bottom - 1:
      buf.setCell(area.x, y, c.v, bs)
      buf.setCell(area.right - 1, y, c.v, bs)
    buf.setCell(area.x, area.y, c.tl, bs)
    buf.setCell(area.right - 1, area.y, c.tr, bs)
    buf.setCell(area.x, area.bottom - 1, c.bl, bs)
    buf.setCell(area.right - 1, area.bottom - 1, c.br, bs)
  if b.title.len > 0 and area.width > 4:
    let title = truncateToWidth(b.title, area.width - 4)
    let tw = stringWidth(title)
    let tx = case b.titleAlignment
      of alignLeft: area.x + 2
      of alignCenter: area.x + (area.width - tw) div 2
      of alignRight: area.right - 2 - tw
    discard buf.setString(tx, area.y, title, b.titleStyle)

# ------------------------------------------------------------ paragraph

type
  Paragraph* = object
    text*: string
    style*: Style
    alignment*: Alignment
    wrap*: bool

proc paragraph*(text: string, style: Style = style(),
                alignment: Alignment = alignLeft,
                wrap: bool = true): Paragraph =
  Paragraph(text: text, style: style, alignment: alignment, wrap: wrap)

proc wrapLine*(line: string, width: int): seq[string] =
  ## Word-wrap one logical line to `width` cells. Words longer than
  ## the width are hard-broken. Exported for testing and reuse.
  if width <= 0: return @[]
  if line.len == 0: return @[""]
  var current = ""
  var currentWidth = 0
  for word in line.split(' '):
    let ww = stringWidth(word)
    if ww > width:
      if current.len > 0:
        result.add current
        current = ""
        currentWidth = 0
      var rest = word
      while stringWidth(rest) > width:
        let piece = truncateToWidth(rest, width)
        result.add piece
        rest = rest[piece.len .. ^1]
      current = rest
      currentWidth = stringWidth(rest)
      continue
    let needed = if current.len == 0: ww else: currentWidth + 1 + ww
    if needed > width:
      result.add current
      current = word
      currentWidth = ww
    else:
      if current.len > 0:
        current.add ' '
        currentWidth += 1
      current.add word
      currentWidth += ww
  result.add current

proc wrappedLines*(p: Paragraph, width: int): seq[string] =
  for line in p.text.split('\n'):
    if p.wrap:
      result.add wrapLine(line, width)
    else:
      result.add truncateToWidth(line, width)

proc render*(p: Paragraph, buf: var Buffer, area: Rect) =
  if area.isEmpty: return
  buf.setStyle(area, p.style)
  let lines = p.wrappedLines(area.width)
  for i, line in lines:
    if i >= area.height: break
    let lw = stringWidth(line)
    let x = case p.alignment
      of alignLeft: area.x
      of alignCenter: area.x + max((area.width - lw) div 2, 0)
      of alignRight: area.x + max(area.width - lw, 0)
    discard buf.setString(x, area.y + i, line, p.style, area.width)

# ----------------------------------------------------------------- list

type
  ListItem* = object
    text*: string
    style*: Style

  List* = object
    items*: seq[ListItem]
    style*: Style
    highlightStyle*: Style
    highlightSymbol*: string

  ListState* = object
    selected*: int ## -1 = nothing selected
    offset*: int ## first visible item (managed by render)

proc listItem*(text: string, style: Style = style()): ListItem =
  ListItem(text: text, style: style)

proc list*(items: seq[ListItem],
           style: Style = style(),
           highlightStyle: Style = style(attrs = {attrReverse}),
           highlightSymbol: string = "> "): List =
  List(items: items, style: style, highlightStyle: highlightStyle,
       highlightSymbol: highlightSymbol)

proc list*(items: openArray[string],
           style: Style = style(),
           highlightStyle: Style = style(attrs = {attrReverse}),
           highlightSymbol: string = "> "): List =
  var converted: seq[ListItem]
  for it in items: converted.add listItem(it)
  list(converted, style, highlightStyle, highlightSymbol)

proc newListState*(selected: int = 0): ListState =
  ListState(selected: selected, offset: 0)

proc selectNext*(s: var ListState, count: int) =
  if count > 0:
    s.selected = min(s.selected + 1, count - 1)

proc selectPrev*(s: var ListState, count: int) =
  if count > 0:
    s.selected = max(s.selected - 1, 0)

proc render*(l: List, buf: var Buffer, area: Rect, state: var ListState) =
  if area.isEmpty: return
  buf.setStyle(area, l.style)
  if l.items.len == 0: return
  state.selected = clamp(state.selected, -1, l.items.len - 1)
  # Keep the selection visible.
  if state.selected >= 0:
    if state.selected < state.offset:
      state.offset = state.selected
    elif state.selected >= state.offset + area.height:
      state.offset = state.selected - area.height + 1
  state.offset = clamp(state.offset, 0, max(l.items.len - area.height, 0))
  let symbolWidth = stringWidth(l.highlightSymbol)
  for row in 0 ..< area.height:
    let idx = state.offset + row
    if idx >= l.items.len: break
    let item = l.items[idx]
    let y = area.y + row
    if idx == state.selected:
      buf.setStyle(rect(area.x, y, area.width, 1), l.highlightStyle)
      discard buf.setString(area.x, y, l.highlightSymbol,
                            l.highlightStyle, area.width)
      discard buf.setString(area.x + symbolWidth, y, item.text,
                            l.highlightStyle,
                            max(area.width - symbolWidth, 0))
    else:
      discard buf.setString(area.x + symbolWidth, y, item.text,
                            item.style,
                            max(area.width - symbolWidth, 0))

# ---------------------------------------------------------------- table

type
  Table* = object
    header*: seq[string]
    rows*: seq[seq[string]]
    widths*: seq[Constraint] ## one per column; empty = equal fill
    style*: Style
    headerStyle*: Style
    highlightStyle*: Style
    columnSpacing*: int

  TableState* = object
    selected*: int
    offset*: int

proc table*(header: seq[string], rows: seq[seq[string]],
            widths: seq[Constraint] = @[],
            style: Style = style(),
            headerStyle: Style = style(attrs = {attrBold}),
            highlightStyle: Style = style(attrs = {attrReverse}),
            columnSpacing: int = 1): Table =
  Table(header: header, rows: rows, widths: widths, style: style,
        headerStyle: headerStyle, highlightStyle: highlightStyle,
        columnSpacing: columnSpacing)

proc newTableState*(selected: int = 0): TableState =
  TableState(selected: selected, offset: 0)

proc selectNext*(s: var TableState, count: int) =
  if count > 0:
    s.selected = min(s.selected + 1, count - 1)

proc selectPrev*(s: var TableState, count: int) =
  if count > 0:
    s.selected = max(s.selected - 1, 0)

proc columnRects(t: Table, area: Rect): seq[Rect] =
  let cols = max(t.header.len,
                 if t.rows.len > 0: t.rows[0].len else: 0)
  if cols == 0: return @[]
  var constraints = t.widths
  if constraints.len < cols:
    for _ in constraints.len ..< cols:
      constraints.add fill()
  constraints.setLen(cols)
  area.split(horizontal, constraints, spacing = t.columnSpacing)

proc render*(t: Table, buf: var Buffer, area: Rect, state: var TableState) =
  if area.isEmpty: return
  buf.setStyle(area, t.style)
  let cols = t.columnRects(area)
  if cols.len == 0: return
  var y = area.y
  if t.header.len > 0:
    for i, cell in t.header:
      if i >= cols.len: break
      discard buf.setString(cols[i].x, y, cell, t.headerStyle,
                            cols[i].width)
    y += 1
  let bodyHeight = area.bottom - y
  if bodyHeight <= 0 or t.rows.len == 0: return
  state.selected = clamp(state.selected, -1, t.rows.len - 1)
  if state.selected >= 0:
    if state.selected < state.offset:
      state.offset = state.selected
    elif state.selected >= state.offset + bodyHeight:
      state.offset = state.selected - bodyHeight + 1
  state.offset = clamp(state.offset, 0, max(t.rows.len - bodyHeight, 0))
  for row in 0 ..< bodyHeight:
    let idx = state.offset + row
    if idx >= t.rows.len: break
    let ry = y + row
    let rowStyle = if idx == state.selected: t.highlightStyle
                   else: t.style
    if idx == state.selected:
      buf.setStyle(rect(area.x, ry, area.width, 1), t.highlightStyle)
    for i, cell in t.rows[idx]:
      if i >= cols.len: break
      discard buf.setString(cols[i].x, ry, cell, rowStyle, cols[i].width)

# ----------------------------------------------------------------- tabs

type
  Tabs* = object
    titles*: seq[string]
    selected*: int
    style*: Style
    highlightStyle*: Style
    divider*: string

proc tabs*(titles: openArray[string], selected: int = 0,
           style: Style = style(),
           highlightStyle: Style = style(attrs = {attrBold, attrUnderline}),
           divider: string = " │ "): Tabs =
  Tabs(titles: @titles, selected: selected, style: style,
       highlightStyle: highlightStyle, divider: divider)

proc render*(t: Tabs, buf: var Buffer, area: Rect) =
  if area.isEmpty: return
  buf.setStyle(area, t.style)
  var x = area.x
  for i, title in t.titles:
    if i > 0:
      x = buf.setString(x, area.y, t.divider, t.style,
                        max(area.right - x, 0))
    let st = if i == t.selected: t.highlightStyle else: t.style
    x = buf.setString(x, area.y, title, st, max(area.right - x, 0))
    if x >= area.right: break

# ---------------------------------------------------------------- gauge

type
  Gauge* = object
    ratio*: float ## 0.0 .. 1.0
    label*: string ## empty = percentage
    style*: Style ## unfilled part
    filledStyle*: Style

proc gauge*(ratio: float, label: string = "",
            style: Style = style(),
            filledStyle: Style = style(fg = green)): Gauge =
  Gauge(ratio: clamp(ratio, 0.0, 1.0), label: label, style: style,
        filledStyle: filledStyle)

proc gaugePercent*(percent: int, label: string = "",
                   style: Style = style(),
                   filledStyle: Style = style(fg = green)): Gauge =
  gauge(clamp(percent, 0, 100).float / 100.0, label, style, filledStyle)

const gaugeBlocks = ["", "▏", "▎", "▍", "▌", "▋", "▊", "▉", "█"]

proc render*(g: Gauge, buf: var Buffer, area: Rect) =
  if area.isEmpty: return
  buf.setStyle(area, g.style)
  let label = if g.label.len > 0: g.label
              else: $(int(g.ratio * 100 + 0.5)) & "%"
  for row in 0 ..< area.height:
    let y = area.y + row
    let filledCells = g.ratio * area.width.float
    let full = int(filledCells)
    for x in 0 ..< area.width:
      if x < full:
        buf.setCell(area.x + x, y, "█", g.filledStyle)
      elif x == full and full < area.width:
        let frac = filledCells - full.float
        let idx = int(frac * 8.0 + 0.5)
        if idx > 0:
          buf.setCell(area.x + x, y, gaugeBlocks[idx], g.filledStyle)
    # Centered label over the bar; keep each cell's background so the
    # label stays readable across the filled/unfilled boundary.
    let lw = stringWidth(label)
    let lx = area.x + max((area.width - lw) div 2, 0)
    var cx = lx
    for gr in graphemes(label):
      if cx >= area.right: break
      let under = buf.cellAt(cx, y)
      var st = g.style
      st.bg = under.style.fg
      if under.symbol == "█" or under.symbol in gaugeBlocks:
        st.fg = g.style.bg
        if st.fg.kind == ckDefault: st.fg = black
        st.attrs = st.attrs + {attrBold}
      buf.setCell(cx, y, gr.text, st)
      cx += max(gr.width, 1)

# ------------------------------------------------------------ scrollbar

type
  Scrollbar* = object
    direction*: Direction
    contentLength*: int ## total items/lines
    position*: int ## first visible item
    viewportLength*: int ## visible items
    style*: Style
    thumbStyle*: Style
    trackSymbol*: string
    thumbSymbol*: string

proc scrollbar*(direction: Direction, contentLength, position,
                viewportLength: int,
                style: Style = style(fg = brightBlack),
                thumbStyle: Style = style(fg = white)): Scrollbar =
  let verticalBar = direction == dirVertical
  Scrollbar(direction: direction, contentLength: max(contentLength, 0),
            position: max(position, 0),
            viewportLength: max(viewportLength, 0),
            style: style, thumbStyle: thumbStyle,
            trackSymbol: if verticalBar: "│" else: "─",
            thumbSymbol: if verticalBar: "█" else: "█")

proc thumbRange*(s: Scrollbar, trackLength: int): tuple[start, length: int] =
  ## Where the thumb sits within a track of `trackLength` cells.
  if trackLength <= 0 or s.contentLength <= 0:
    return (0, 0)
  if s.viewportLength >= s.contentLength:
    return (0, trackLength)
  let thumbLen = max(trackLength * s.viewportLength div s.contentLength, 1)
  let maxPos = s.contentLength - s.viewportLength
  let pos = clamp(s.position, 0, maxPos)
  let start = if maxPos == 0: 0
              else: pos * (trackLength - thumbLen) div maxPos
  (start, thumbLen)

proc render*(s: Scrollbar, buf: var Buffer, area: Rect) =
  if area.isEmpty: return
  if s.direction == dirVertical:
    let (start, length) = s.thumbRange(area.height)
    for i in 0 ..< area.height:
      let inThumb = i >= start and i < start + length
      buf.setCell(area.x, area.y + i,
                  if inThumb: s.thumbSymbol else: s.trackSymbol,
                  if inThumb: s.thumbStyle else: s.style)
  else:
    let (start, length) = s.thumbRange(area.width)
    for i in 0 ..< area.width:
      let inThumb = i >= start and i < start + length
      buf.setCell(area.x + i, area.y,
                  if inThumb: s.thumbSymbol else: s.trackSymbol,
                  if inThumb: s.thumbStyle else: s.style)

# ------------------------------------------------- theme-aware variants
# Same widgets, styled from a Theme. The plain constructors above
# keep working unchanged; these are for apps that theme.

proc blockWidget*(theme: Theme, title: string = "",
                  borderType: BorderType = borderSingle,
                  borders: bool = true,
                  focused: bool = false): Block =
  blockWidget(title = title, borderType = borderType,
              borders = borders, style = theme.baseStyle,
              borderStyle = theme.borderStyle(focused),
              titleStyle = theme.titleStyle(focused))

proc blk*(theme: Theme, title: string = "",
          borderType: BorderType = borderSingle,
          focused: bool = false): Block =
  blockWidget(theme, title = title, borderType = borderType,
              focused = focused)

proc paragraph*(text: string, theme: Theme,
                alignment: Alignment = alignLeft,
                wrap: bool = true): Paragraph =
  paragraph(text, style = theme.baseStyle, alignment = alignment,
            wrap = wrap)

proc list*(items: seq[ListItem], theme: Theme): List =
  list(items, style = theme.baseStyle,
       highlightStyle = theme.selectionStyle)

proc list*(items: openArray[string], theme: Theme): List =
  list(items, style = theme.baseStyle,
       highlightStyle = theme.selectionStyle)

proc table*(header: seq[string], rows: seq[seq[string]],
            theme: Theme, widths: seq[Constraint] = @[]): Table =
  table(header, rows, widths = widths, style = theme.baseStyle,
        headerStyle = style(fg = theme.accent, bg = theme.bg,
                            attrs = {attrBold}),
        highlightStyle = theme.selectionStyle)

proc tabs*(titles: openArray[string], theme: Theme,
           selected: int = 0): Tabs =
  tabs(titles, selected = selected,
       style = theme.mutedStyle,
       highlightStyle = style(fg = theme.accent, bg = theme.bg,
                              attrs = {attrBold, attrUnderline}))

proc gauge*(ratio: float, theme: Theme, label: string = ""): Gauge =
  gauge(ratio, label = label, style = theme.mutedStyle,
        filledStyle = style(fg = theme.accent, bg = theme.bg))

proc scrollbar*(direction: Direction, contentLength, position,
                viewportLength: int, theme: Theme): Scrollbar =
  scrollbar(direction, contentLength, position, viewportLength,
            style = style(fg = theme.border, bg = theme.bg),
            thumbStyle = style(fg = theme.accent, bg = theme.bg))
