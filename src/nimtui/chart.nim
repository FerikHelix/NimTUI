## Charts: sparkline, bar chart, and a braille line chart.
##
## All three are stateless value widgets — rebuild them from your
## data every frame like everything else in NimTUI:
##
## ```nim
## f.render(sparkline(@[1.0, 4.0, 2.0, 8.0, 3.0], theme()), area)
## f.render(barChart(@[barItem("Mon", 12.0), barItem("Tue", 7.0)],
##                   theme()), area)
## f.render(lineChart(@[lineSeries("cpu", cpuHistory)], theme()),
##          area)
## ```
##
## The scaling/mapping math (`sparklineLevels`, `barLengths`,
## `lineChartDots`, `brailleChar`) is exported as pure functions so
## it can be unit-tested without a terminal. NaN points are skipped
## by the line chart (the line breaks around them); bar values are
## clamped to >= 0.

import std/math
import std/strutils
import std/unicode
import ./style
import ./theme
import ./layout
import ./buffer
import ./unicode_width

proc dataMinMax(data: openArray[float]): tuple[minV, maxV: float] =
  result = (Inf, NegInf)
  for v in data:
    if v.classify == fcNan: continue
    result.minV = min(result.minV, v)
    result.maxV = max(result.maxV, v)
  if result.minV == Inf:
    result = (0.0, 0.0)

proc resolveRange(data: openArray[float], minValue,
                  maxValue: float): tuple[minV, maxV: float] =
  let auto = dataMinMax(data)
  result.minV = if minValue.classify == fcNan: auto.minV else: minValue
  result.maxV = if maxValue.classify == fcNan: auto.maxV else: maxValue
  if result.maxV < result.minV:
    swap(result.minV, result.maxV)

proc formatValue*(v: float): string =
  ## Compact axis/value label: integers without decimals, otherwise
  ## up to two decimals with trailing zeros trimmed.
  if v.classify == fcNan: return "nan"
  if abs(v - round(v)) < 0.005 and abs(v) < 1e15:
    return $int(round(v))
  result = formatFloat(v, ffDecimal, 2)
  while result.endsWith("0"):
    result.setLen(result.len - 1)
  if result.endsWith("."):
    result.setLen(result.len - 1)

# ------------------------------------------------------------- sparkline

const sparkBlocks = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]

type
  Sparkline* = object
    data*: seq[float]
    style*: Style
    minValue*: float ## NaN = auto from data
    maxValue*: float ## NaN = auto from data

proc sparklineLevels*(data: openArray[float],
                      minValue: float = NaN,
                      maxValue: float = NaN): seq[int] =
  ## Map each point to a block level 0..7. Flat data maps to the
  ## middle level (3); NaN points map to -1 (rendered as a space).
  let (minV, maxV) = resolveRange(data, minValue, maxValue)
  for v in data:
    if v.classify == fcNan:
      result.add -1
    elif maxV <= minV:
      result.add 3
    else:
      let t = clamp((v - minV) / (maxV - minV), 0.0, 1.0)
      result.add int(round(t * 7.0))

proc sparklineString*(data: openArray[float],
                      minValue: float = NaN,
                      maxValue: float = NaN): string =
  ## The sparkline as a plain string, one block char per point.
  for level in sparklineLevels(data, minValue, maxValue):
    result.add if level < 0: " " else: sparkBlocks[level]

proc sparkline*(data: seq[float], style: Style = style(fg = green),
                minValue: float = NaN,
                maxValue: float = NaN): Sparkline =
  Sparkline(data: data, style: style, minValue: minValue,
            maxValue: maxValue)

proc sparkline*(data: seq[float], theme: Theme,
                minValue: float = NaN,
                maxValue: float = NaN): Sparkline =
  sparkline(data, style = style(fg = theme.accent, bg = theme.bg),
            minValue = minValue, maxValue = maxValue)

proc render*(w: Sparkline, buf: var Buffer, area: Rect) =
  ## One row of blocks. When there are more points than cells, the
  ## most recent `area.width` points are shown.
  if area.isEmpty or w.data.len == 0: return
  let levels = sparklineLevels(w.data, w.minValue, w.maxValue)
  let start = max(levels.len - area.width, 0)
  var x = area.x
  for i in start ..< levels.len:
    if x >= area.right: break
    let symbol = if levels[i] < 0: " " else: sparkBlocks[levels[i]]
    buf.setCell(x, area.y, symbol, w.style)
    x += 1

# ------------------------------------------------------------- bar chart

type
  BarOrientation* = enum
    barHorizontal, barVertical

  BarItem* = object
    label*: string
    value*: float
    style*: Style ## default Style() = chart/theme color

  BarChart* = object
    items*: seq[BarItem]
    orientation*: BarOrientation
    style*: Style ## labels and value text
    barStyle*: Style ## bars without their own style
    theme*: Theme
    useTheme*: bool
    maxValue*: float ## NaN = auto from data
    showValues*: bool

proc barItem*(label: string, value: float,
              style: Style = Style()): BarItem =
  BarItem(label: label, value: value, style: style)

proc barLengths*(values: openArray[float], width: int,
                 maxValue: float = NaN): seq[int] =
  ## Bar length in cells for each value, scaled so the maximum
  ## fills `width`. Negative values clamp to 0; NaN counts as 0.
  if width <= 0:
    return newSeq[int](values.len)
  var maxV = maxValue
  if maxV.classify == fcNan:
    maxV = 0.0
    for v in values:
      if v.classify != fcNan:
        maxV = max(maxV, v)
  for v in values:
    if v.classify == fcNan or v <= 0 or maxV <= 0:
      result.add 0
    else:
      result.add clamp(int(round(v / maxV * width.float)), 0, width)

proc barChart*(items: seq[BarItem],
               orientation: BarOrientation = barHorizontal,
               style: Style = style(),
               barStyle: Style = style(fg = green),
               maxValue: float = NaN,
               showValues: bool = true): BarChart =
  BarChart(items: items, orientation: orientation, style: style,
           barStyle: barStyle, theme: defaultTheme, useTheme: false,
           maxValue: maxValue, showValues: showValues)

proc barChart*(items: seq[BarItem], theme: Theme,
               orientation: BarOrientation = barHorizontal,
               maxValue: float = NaN,
               showValues: bool = true): BarChart =
  ## Theme variant: bars cycle through accent/success/info/warning/
  ## error unless an item carries its own style.
  BarChart(items: items, orientation: orientation,
           style: theme.baseStyle,
           barStyle: style(fg = theme.accent, bg = theme.bg),
           theme: theme, useTheme: true, maxValue: maxValue,
           showValues: showValues)

proc itemBarStyle(w: BarChart, index: int): Style =
  let item = w.items[index]
  if item.style != Style():
    return item.style
  if w.useTheme:
    let colors = [w.theme.accent, w.theme.success, w.theme.info,
                  w.theme.warning, w.theme.error]
    return style(fg = colors[index mod colors.len], bg = w.theme.bg)
  w.barStyle

proc valuesOf(w: BarChart): seq[float] =
  for item in w.items:
    result.add item.value

proc renderHorizontal(w: BarChart, buf: var Buffer, area: Rect) =
  var labelWidth = 0
  for item in w.items:
    labelWidth = max(labelWidth, stringWidth(item.label))
  labelWidth = min(labelWidth, max(area.width div 3, 0))
  var valueWidth = 0
  if w.showValues:
    for item in w.items:
      valueWidth = max(valueWidth, formatValue(item.value).len)
  let barArea = max(area.width - labelWidth - 1 -
                    (if w.showValues: valueWidth + 1 else: 0), 0)
  let lengths = barLengths(w.valuesOf, barArea, w.maxValue)
  for i, item in w.items:
    if i >= area.height: break
    let y = area.y + i
    if labelWidth > 0:
      let label = truncateToWidth(item.label, labelWidth)
      discard buf.setString(
        area.x + labelWidth - stringWidth(label), y, label, w.style,
        labelWidth)
    let barX = area.x + labelWidth + 1
    let barStyle = w.itemBarStyle(i)
    for x in 0 ..< lengths[i]:
      buf.setCell(barX + x, y, "█", barStyle)
    if w.showValues:
      discard buf.setString(barX + lengths[i] + 1, y,
                            formatValue(item.value), w.style,
                            max(area.right - barX - lengths[i] - 1, 0))

proc renderVertical(w: BarChart, buf: var Buffer, area: Rect) =
  ## Columns with the value on top and the label below. Needs at
  ## least 3 rows (value, bars, label); with fewer it degrades to
  ## bars only.
  let n = w.items.len
  if n == 0: return
  let colWidth = max(area.width div n, 1)
  let labelRows = if area.height >= 3: 1 else: 0
  let valueRows = if w.showValues and area.height >= 3: 1 else: 0
  let barHeight = max(area.height - labelRows - valueRows, 0)
  let lengths = barLengths(w.valuesOf, barHeight, w.maxValue)
  for i, item in w.items:
    let x = area.x + i * colWidth
    if x >= area.right: break
    let wCells = min(colWidth - 1, area.right - x)
    if wCells <= 0: continue
    let barStyle = w.itemBarStyle(i)
    let top = area.y + valueRows + (barHeight - lengths[i])
    for y in top ..< area.y + valueRows + barHeight:
      for cx in x ..< x + wCells:
        buf.setCell(cx, y, "█", barStyle)
    if valueRows > 0:
      discard buf.setString(x, max(top - 1, area.y),
                            formatValue(item.value), w.style, colWidth)
    if labelRows > 0:
      discard buf.setString(x, area.bottom - 1,
                            truncateToWidth(item.label, colWidth),
                            w.style, colWidth)

proc render*(w: BarChart, buf: var Buffer, area: Rect) =
  if area.isEmpty or w.items.len == 0: return
  buf.setStyle(area, w.style)
  case w.orientation
  of barHorizontal: w.renderHorizontal(buf, area)
  of barVertical: w.renderVertical(buf, area)

# ------------------------------------------------------------ line chart

type
  LineSeries* = object
    name*: string
    data*: seq[float]
    style*: Style ## default Style() = chart/theme color

  LineChart* = object
    series*: seq[LineSeries]
    style*: Style ## axis and labels
    theme*: Theme
    useTheme*: bool
    minValue*: float ## NaN = auto across all series
    maxValue*: float ## NaN = auto across all series
    showAxes*: bool
    xLabels*: seq[string] ## spread under the axis when non-empty

proc lineSeries*(name: string, data: seq[float],
                 style: Style = Style()): LineSeries =
  LineSeries(name: name, data: data, style: style)

proc lineChart*(series: seq[LineSeries],
                style: Style = style(fg = brightBlack),
                minValue: float = NaN, maxValue: float = NaN,
                showAxes: bool = true,
                xLabels: seq[string] = @[]): LineChart =
  LineChart(series: series, style: style, theme: defaultTheme,
            useTheme: false, minValue: minValue, maxValue: maxValue,
            showAxes: showAxes, xLabels: xLabels)

proc lineChart*(series: seq[LineSeries], theme: Theme,
                minValue: float = NaN, maxValue: float = NaN,
                showAxes: bool = true,
                xLabels: seq[string] = @[]): LineChart =
  ## Theme variant: series without their own style cycle through
  ## accent/success/info/warning/error.
  LineChart(series: series,
            style: style(fg = theme.muted, bg = theme.bg),
            theme: theme, useTheme: true, minValue: minValue,
            maxValue: maxValue, showAxes: showAxes, xLabels: xLabels)

const brailleBit: array[2, array[4, int]] = [
  [0x01, 0x02, 0x04, 0x40], # left column, top to bottom
  [0x08, 0x10, 0x20, 0x80], # right column, top to bottom
]

proc brailleChar*(dots: int): string =
  ## The braille pattern for a dot mask. Bit layout matches
  ## `brailleBit`: dot (dx, dy) within a cell is
  ## `brailleBit[dx][dy]`, dy 0 = top.
  $Rune(0x2800 + (dots and 0xFF))

proc lineChartDots*(data: openArray[float], widthDots,
                    heightDots: int, minValue: float = NaN,
                    maxValue: float = NaN): seq[tuple[x, y: int]] =
  ## Map a series to braille dot coordinates in a
  ## `widthDots` × `heightDots` grid (y 0 = top), interpolating
  ## straight segments between points. NaN points break the line.
  ## A single point lands in the horizontal center; flat data in
  ## the vertical middle.
  if widthDots <= 0 or heightDots <= 0 or data.len == 0:
    return
  let (minV, maxV) = resolveRange(data, minValue, maxValue)
  var points: seq[tuple[x, y: int]]
  for i in 0 ..< data.len:
    let x = if data.len == 1: widthDots div 2
            else: int(round(i.float * (widthDots - 1).float /
                            (data.len - 1).float))
    let t = if maxV <= minV: 0.5
            else: clamp((data[i] - minV) / (maxV - minV), 0.0, 1.0)
    let y = int(round((1.0 - t) * (heightDots - 1).float))
    points.add (x, y)
  var prev = -1
  for i in 0 ..< data.len:
    if data[i].classify == fcNan:
      prev = -1
      continue
    let p = points[i]
    if prev >= 0:
      let q = points[prev]
      let steps = max(abs(p.x - q.x), abs(p.y - q.y))
      if steps == 0:
        result.add p
      else:
        for s in 0 .. steps:
          result.add (q.x + (p.x - q.x) * s div steps,
                      q.y + (p.y - q.y) * s div steps)
    else:
      result.add p
    prev = i

proc seriesStyle(w: LineChart, index: int): Style =
  let s = w.series[index]
  if s.style != Style():
    return s.style
  if w.useTheme:
    let colors = [w.theme.accent, w.theme.success, w.theme.info,
                  w.theme.warning, w.theme.error]
    return style(fg = colors[index mod colors.len], bg = w.theme.bg)
  let colors = [cyan, green, magenta, yellow, red]
  style(fg = colors[index mod colors.len])

proc render*(w: LineChart, buf: var Buffer, area: Rect) =
  ## Braille line chart: each cell carries 2×4 dots, so lines are
  ## much smoother than block characters allow. When series share
  ## a cell their dots merge and the later series' color wins.
  if area.isEmpty: return
  buf.setStyle(area, w.style)
  var allData: seq[float]
  for s in w.series:
    allData.add s.data
  let (minV, maxV) = resolveRange(allData, w.minValue, w.maxValue)
  let xLabelRows = if w.xLabels.len > 0 and area.height >= 3: 1 else: 0
  let axisRows = if w.showAxes and area.height >= 2: 1 else: 0
  let plotHeight = max(area.height - xLabelRows - axisRows, 0)
  if plotHeight <= 0: return
  var labelWidth = 0
  if w.showAxes and area.width >= 10:
    labelWidth = max(formatValue(minV).len, formatValue(maxV).len)
    labelWidth = min(labelWidth + 1, area.width div 3)
  let plotX = area.x + labelWidth + (if w.showAxes: 1 else: 0)
  let plotWidth = max(area.right - plotX, 0)
  if plotWidth <= 0: return
  if w.showAxes:
    if labelWidth > 0:
      let maxLabel = formatValue(maxV)
      let minLabel = formatValue(minV)
      discard buf.setString(plotX - 2 - maxLabel.len + 1, area.y,
                            maxLabel, w.style, labelWidth)
      discard buf.setString(plotX - 2 - minLabel.len + 1,
                            area.y + plotHeight - 1, minLabel,
                            w.style, labelWidth)
    for y in area.y ..< area.y + plotHeight:
      buf.setCell(plotX - 1, y, "│", w.style)
    if axisRows > 0:
      let ay = area.y + plotHeight
      buf.setCell(plotX - 1, ay, "└", w.style)
      for x in plotX ..< area.right:
        buf.setCell(x, ay, "─", w.style)
  if xLabelRows > 0:
    let ly = area.bottom - 1
    if w.xLabels.len == 1:
      discard buf.setString(plotX, ly, w.xLabels[0], w.style,
                            plotWidth)
    else:
      for i, label in w.xLabels:
        let lx = plotX + i * (plotWidth - 1) div (w.xLabels.len - 1)
        let startX = if i == w.xLabels.len - 1:
                       max(lx - stringWidth(label) + 1, plotX)
                     else: lx
        discard buf.setString(startX, ly,
                              truncateToWidth(label, plotWidth),
                              w.style, max(area.right - startX, 0))
  # Accumulate dot masks per cell; later series recolor shared cells.
  var masks = newSeq[int](plotWidth * plotHeight)
  var styles = newSeq[Style](plotWidth * plotHeight)
  for si, s in w.series:
    let st = w.seriesStyle(si)
    for (dx, dy) in lineChartDots(s.data, plotWidth * 2,
                                  plotHeight * 4, minV, maxV):
      let cx = dx div 2
      let cy = dy div 4
      if cx < 0 or cx >= plotWidth or cy < 0 or cy >= plotHeight:
        continue
      let idx = cy * plotWidth + cx
      masks[idx] = masks[idx] or brailleBit[dx mod 2][dy mod 4]
      styles[idx] = st
  for cy in 0 ..< plotHeight:
    for cx in 0 ..< plotWidth:
      let idx = cy * plotWidth + cx
      if masks[idx] != 0:
        buf.setCell(plotX + cx, area.y + cy, brailleChar(masks[idx]),
                    styles[idx])
