## Slider: pick a number from a range with keys or mouse.
##
## ```nim
## var volume = newSliderState(42)          # 0..100, step 1
## var zoom = newSliderState(1.0, 0.5, 4.0, step = 0.25)
##
## # draw:
## f.render(slider("Volume", theme()), area, volume,
##          focused = focus.isFocused("volume"))
##
## # events (focused slider first, then the focus ring):
## if focus.isFocused("volume"):
##   discard volume.handleEvent(slider("Volume", theme()), ev)
## discard volume.handleMouse(slider("Volume", theme()), area, ev)
## ```
##
## ←/→ (or h/l) move by `step`, PgUp/PgDn by 10 steps, Home/End
## jump to the ends. Clicking or dragging on the track sets the
## value from the mouse position. Values are always clamped to
## [minValue, maxValue] and snapped to the step grid anchored at
## `minValue`. Tab/Esc are never consumed.

import std/math
import std/strutils
import ./style
import ./theme
import ./layout
import ./buffer
import ./event
import ./unicode_width

type
  Slider* = object
    label*: string
    style*: Style        ## label text
    trackStyle*: Style   ## unfilled track
    fillStyle*: Style    ## filled portion
    thumbStyle*: Style   ## the ● thumb
    focusedStyle*: Style ## label while focused
    showValue*: bool
    unit*: string        ## appended to the value, e.g. "%"

  SliderState* = object
    value*: float
    minValue*: float
    maxValue*: float
    step*: float

proc slider*(label: string = "", style: Style = style(),
             trackStyle: Style = style(fg = brightBlack),
             fillStyle: Style = style(fg = cyan),
             thumbStyle: Style = style(fg = cyan, attrs = {attrBold}),
             focusedStyle: Style = style(attrs = {attrBold}),
             showValue: bool = true, unit: string = ""): Slider =
  Slider(label: label, style: style, trackStyle: trackStyle,
         fillStyle: fillStyle, thumbStyle: thumbStyle,
         focusedStyle: focusedStyle, showValue: showValue, unit: unit)

proc slider*(label: string, theme: Theme,
             showValue: bool = true, unit: string = ""): Slider =
  Slider(label: label, style: theme.baseStyle,
         trackStyle: style(fg = theme.border, bg = theme.bg),
         fillStyle: style(fg = theme.accent, bg = theme.bg),
         thumbStyle: style(fg = theme.accent, bg = theme.bg,
                           attrs = {attrBold}),
         focusedStyle: style(fg = theme.accent, bg = theme.bg,
                             attrs = {attrBold}),
         showValue: showValue, unit: unit)

proc snapValue*(value, minValue, maxValue, step: float): float =
  ## Clamp `value` to [minValue, maxValue] and snap it to the step
  ## grid anchored at `minValue`. Pure; exported for tests.
  let lo = min(minValue, maxValue)
  let hi = max(minValue, maxValue)
  var v = clamp(value, lo, hi)
  if step > 0:
    v = lo + round((v - lo) / step) * step
    # Kill float dust like 0.30000000000000004 from the multiply.
    v = round(v * 1e10) / 1e10
    v = clamp(v, lo, hi)
  v

proc newSliderState*(value: float = 0.0, minValue: float = 0.0,
                     maxValue: float = 100.0,
                     step: float = 1.0): SliderState =
  result = SliderState(minValue: min(minValue, maxValue),
                       maxValue: max(minValue, maxValue),
                       step: abs(step))
  result.value = snapValue(value, result.minValue, result.maxValue,
                           result.step)

proc ratio*(s: SliderState): float =
  ## Where the value sits in the range, 0..1.
  if s.maxValue <= s.minValue:
    return 0.0
  clamp((s.value - s.minValue) / (s.maxValue - s.minValue), 0.0, 1.0)

proc setValue*(s: var SliderState, value: float) =
  s.value = snapValue(value, s.minValue, s.maxValue, s.step)

proc increment*(s: var SliderState, steps: int = 1) =
  let delta = if s.step > 0: s.step * steps.float
              else: (s.maxValue - s.minValue) / 100.0 * steps.float
  s.setValue(s.value + delta)

proc decrement*(s: var SliderState, steps: int = 1) =
  s.increment(-steps)

proc sliderValueText*(s: SliderState): string =
  ## The value as shown next to the track: integers without a
  ## decimal point, fractions trimmed of trailing zeros.
  if s.value == round(s.value) and abs(s.value) < 1e15:
    return $int(round(s.value))
  result = formatFloat(s.value, ffDecimal, 4)
  while result.endsWith("0"):
    result.setLen(result.len - 1)
  if result.endsWith("."):
    result.setLen(result.len - 1)

proc trackRect*(w: Slider, area: Rect, s: SliderState): Rect =
  ## The track portion of the slider row inside `area`: after the
  ## label, before the value text. Exported so mouse handling and
  ## tests agree with rendering.
  var x = area.x
  if w.label.len > 0:
    x += stringWidth(w.label) + 1
  var right = area.right
  if w.showValue:
    right -= stringWidth(sliderValueText(s) & w.unit) + 1
  rect(x, area.y, max(right - x, 0), 1)

proc thumbX*(w: Slider, area: Rect, s: SliderState): int =
  ## Cell column of the thumb inside `area`.
  let track = w.trackRect(area, s)
  if track.width <= 1:
    return track.x
  track.x + int(round(s.ratio * (track.width - 1).float))

proc valueAtX*(s: SliderState, track: Rect, x: int): float =
  ## The (snapped) value a click at column `x` on `track` selects.
  if track.width <= 1:
    return s.minValue
  let r = clamp((x - track.x).float / (track.width - 1).float,
                0.0, 1.0)
  snapValue(s.minValue + r * (s.maxValue - s.minValue),
            s.minValue, s.maxValue, s.step)

proc handleEvent*(s: var SliderState, w: Slider, ev: Event): bool =
  ## ←/→/h/l step, PgUp/PgDn 10 steps, Home/End ends.
  discard w
  if ev.kind != evKey:
    return false
  case ev.key.kind
  of keyRight:
    s.increment()
    true
  of keyLeft:
    s.decrement()
    true
  of keyPageUp:
    s.increment(10)
    true
  of keyPageDown:
    s.decrement(10)
    true
  of keyHome:
    s.setValue(s.minValue)
    true
  of keyEnd:
    s.setValue(s.maxValue)
    true
  of keyChar:
    if ev.isChar('l'):
      s.increment()
      true
    elif ev.isChar('h'):
      s.decrement()
      true
    else:
      false
  else:
    false

proc handleMouse*(s: var SliderState, w: Slider, area: Rect,
                  ev: Event): bool =
  ## Click or drag on the slider row to set the value from the
  ## mouse column. The app must pass the same `area` it rendered
  ## into. Returns true when the event was consumed.
  if ev.kind != evMouse or ev.mouse.button != btnLeft:
    return false
  if ev.mouse.kind notin {mousePress, mouseDrag}:
    return false
  if ev.mouse.y != area.y:
    return false
  let track = w.trackRect(area, s)
  if track.width == 0:
    return false
  # Accept clicks on the label/value too, clamped to the track.
  if ev.mouse.x < area.x or ev.mouse.x >= area.right:
    return false
  s.setValue(s.valueAtX(track, ev.mouse.x))
  true

proc render*(w: Slider, buf: var Buffer, area: Rect,
             state: SliderState, focused: bool = false) =
  if area.isEmpty:
    return
  let labelStyle = if focused: w.focusedStyle else: w.style
  buf.setStyle(rect(area.x, area.y, area.width, 1), w.style)
  var x = area.x
  if w.label.len > 0:
    x = buf.setString(x, area.y, w.label, labelStyle, area.width) + 1
  let track = w.trackRect(area, state)
  if track.width > 0:
    let tx = w.thumbX(area, state)
    for cx in track.x ..< track.right:
      if cx < tx:
        buf.setCell(cx, area.y, "━", w.fillStyle)
      elif cx == tx:
        buf.setCell(cx, area.y, "●", w.thumbStyle)
      else:
        buf.setCell(cx, area.y, "─", w.trackStyle)
  if w.showValue:
    let text = sliderValueText(state) & w.unit
    let vx = area.right - stringWidth(text)
    if vx > x:
      discard buf.setString(vx, area.y, text, labelStyle,
                            area.right - vx)
