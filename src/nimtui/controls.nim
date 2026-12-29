## Form controls: checkbox, radio group, select (dropdown), spinner.
##
## Same state-object pattern as the rest of NimTUI. The app owns the
## state, forwards events to `handleEvent` (which returns true when
## it consumed the event), and renders the widget value each frame.
## Tab/Shift-Tab are never consumed, so a `FocusRing` can cycle
## between controls:
##
## ```nim
## var agree = newCheckboxState()
## var density = newRadioState(0)
## var editor = newSelectState(0)
## let densityGroup = radioGroup(@["Compact", "Comfortable"], theme())
## let editorSelect = select(@["micro", "vim", "helix"], theme())
##
## # draw:
## f.render(checkbox("Email updates", theme()), area1, agree,
##          focused = focus.isFocused("updates"))
## f.render(densityGroup, area2, density,
##          focused = focus.isFocused("density"))
## f.render(editorSelect, area3, editor,
##          focused = focus.isFocused("editor"))
## # render the select last: its open dropdown draws over the
## # content below it.
##
## # events (focused control first, then the focus ring):
## if editor.open:
##   if editor.handleEvent(editorSelect, ev): return true
## if focus.handleEvent(ev): return true
## case focus.current
## of "updates": discard agree.handleEvent(checkbox(""), ev)
## ...
## ```
##
## Radio groups move a highlight with ↑/↓ (or j/k) and select with
## Space/Enter — moving does not change the value until confirmed.
## Selects open with Enter/Space/↓, navigate with ↑/↓, choose with
## Enter, cancel with Esc, and jump by typing a letter (type-ahead).

import std/monotimes
import std/strutils
import std/unicode
import ./style
import ./theme
import ./layout
import ./buffer
import ./event

# -------------------------------------------------------------- checkbox

type
  Checkbox* = object
    label*: string
    style*: Style
    checkedStyle*: Style ## the [x] mark when checked
    focusedStyle*: Style

  CheckboxState* = object
    checked*: bool

proc checkbox*(label: string, style: Style = style(),
               checkedStyle: Style = style(fg = green,
                                           attrs = {attrBold}),
               focusedStyle: Style = style(attrs = {attrBold})):
    Checkbox =
  Checkbox(label: label, style: style, checkedStyle: checkedStyle,
           focusedStyle: focusedStyle)

proc checkbox*(label: string, theme: Theme): Checkbox =
  Checkbox(label: label, style: theme.baseStyle,
           checkedStyle: style(fg = theme.success, bg = theme.bg,
                               attrs = {attrBold}),
           focusedStyle: style(fg = theme.accent, bg = theme.bg,
                               attrs = {attrBold}))

proc newCheckboxState*(checked: bool = false): CheckboxState =
  CheckboxState(checked: checked)

proc toggle*(s: var CheckboxState) =
  s.checked = not s.checked

proc handleEvent*(s: var CheckboxState, w: Checkbox,
                  ev: Event): bool =
  ## Space/Enter toggles. Tab/Esc are left for the app/focus ring.
  discard w
  if ev.kind != evKey:
    return false
  if ev.isChar(' ') or ev.key.kind == keyEnter:
    s.toggle()
    return true
  false

proc handleClick*(s: var CheckboxState, w: Checkbox, area: Rect,
                  ev: Event): bool =
  ## Click anywhere on the checkbox row to toggle it.
  discard w
  if ev.kind == evMouse and ev.mouse.kind == mousePress and
     ev.mouse.button == btnLeft and area.contains(ev.mouse.x,
                                                  ev.mouse.y):
    s.toggle()
    return true
  false

proc render*(w: Checkbox, buf: var Buffer, area: Rect,
             state: CheckboxState, focused: bool = false) =
  if area.isEmpty: return
  let rowStyle = if focused: w.focusedStyle else: w.style
  buf.setStyle(rect(area.x, area.y, area.width, 1), rowStyle)
  let mark = if state.checked: "[x]" else: "[ ]"
  let markStyle = if state.checked: w.checkedStyle else: rowStyle
  var x = buf.setString(area.x, area.y, mark, markStyle, area.width)
  if w.label.len > 0 and x < area.right:
    discard buf.setString(x + 1, area.y, w.label, rowStyle,
                          max(area.right - x - 1, 0))

# ----------------------------------------------------------- radio group

type
  RadioGroup* = object
    options*: seq[string]
    style*: Style
    selectedStyle*: Style ## the (•) mark
    highlightStyle*: Style ## highlighted row while focused

  RadioState* = object
    selected*: int
    highlighted*: int

proc radioGroup*(options: seq[string], style: Style = style(),
                 selectedStyle: Style = style(fg = green,
                                              attrs = {attrBold}),
                 highlightStyle: Style = style(attrs = {attrReverse})):
    RadioGroup =
  RadioGroup(options: options, style: style,
             selectedStyle: selectedStyle,
             highlightStyle: highlightStyle)

proc radioGroup*(options: seq[string], theme: Theme): RadioGroup =
  RadioGroup(options: options, style: theme.baseStyle,
             selectedStyle: style(fg = theme.success, bg = theme.bg,
                                  attrs = {attrBold}),
             highlightStyle: theme.selectionStyle)

proc newRadioState*(selected: int = 0): RadioState =
  RadioState(selected: selected, highlighted: selected)

proc clampRadio(s: var RadioState, count: int) =
  if count <= 0:
    s.selected = -1
    s.highlighted = -1
  else:
    s.selected = clamp(s.selected, 0, count - 1)
    s.highlighted = clamp(s.highlighted, 0, count - 1)

proc handleEvent*(s: var RadioState, w: RadioGroup,
                  ev: Event): bool =
  ## ↑/↓/j/k move the highlight, Space/Enter selects it,
  ## Home/End jump. Selection only changes on Space/Enter.
  if ev.kind != evKey or w.options.len == 0:
    return false
  s.clampRadio(w.options.len)
  case ev.key.kind
  of keyDown:
    s.highlighted = min(s.highlighted + 1, w.options.len - 1)
    true
  of keyUp:
    s.highlighted = max(s.highlighted - 1, 0)
    true
  of keyHome:
    s.highlighted = 0
    true
  of keyEnd:
    s.highlighted = w.options.len - 1
    true
  of keyEnter:
    s.selected = s.highlighted
    true
  of keyChar:
    if ev.isChar(' '):
      s.selected = s.highlighted
      true
    elif ev.isChar('j'):
      s.highlighted = min(s.highlighted + 1, w.options.len - 1)
      true
    elif ev.isChar('k'):
      s.highlighted = max(s.highlighted - 1, 0)
      true
    else:
      false
  else:
    false

proc handleClick*(s: var RadioState, w: RadioGroup, area: Rect,
                  ev: Event): bool =
  ## Click an option row to highlight and select it.
  if ev.kind == evMouse and ev.mouse.kind == mousePress and
     ev.mouse.button == btnLeft and area.contains(ev.mouse.x,
                                                  ev.mouse.y):
    let idx = ev.mouse.y - area.y
    if idx >= 0 and idx < w.options.len:
      s.highlighted = idx
      s.selected = idx
      return true
  false

proc render*(w: RadioGroup, buf: var Buffer, area: Rect,
             state: var RadioState, focused: bool = false) =
  if area.isEmpty: return
  state.clampRadio(w.options.len)
  for i, option in w.options:
    if i >= area.height: break
    let y = area.y + i
    let highlighted = focused and i == state.highlighted
    let rowStyle = if highlighted: w.highlightStyle else: w.style
    buf.setStyle(rect(area.x, y, area.width, 1), rowStyle)
    let mark = if i == state.selected: "(•)" else: "( )"
    let markStyle = if i == state.selected and not highlighted:
                      w.selectedStyle
                    else: rowStyle
    var x = buf.setString(area.x, y, mark, markStyle, area.width)
    if x < area.right:
      discard buf.setString(x + 1, y, option, rowStyle,
                            max(area.right - x - 1, 0))

# ---------------------------------------------------------------- select

type
  Select* = object
    options*: seq[string]
    placeholder*: string ## shown when nothing is selected
    style*: Style ## closed field
    focusedStyle*: Style
    dropdownStyle*: Style
    highlightStyle*: Style
    borderStyle*: Style
    maxVisible*: int ## dropdown rows before scrolling

  SelectState* = object
    selected*: int ## -1 = nothing selected
    highlighted*: int
    open*: bool
    offset*: int ## first visible dropdown row (managed by render)

proc select*(options: seq[string], placeholder: string = "Select…",
             style: Style = style(),
             focusedStyle: Style = style(attrs = {attrBold}),
             dropdownStyle: Style = style(),
             highlightStyle: Style = style(attrs = {attrReverse}),
             borderStyle: Style = style(),
             maxVisible: int = 8): Select =
  Select(options: options, placeholder: placeholder, style: style,
         focusedStyle: focusedStyle, dropdownStyle: dropdownStyle,
         highlightStyle: highlightStyle, borderStyle: borderStyle,
         maxVisible: max(maxVisible, 1))

proc select*(options: seq[string], theme: Theme,
             placeholder: string = "Select…",
             maxVisible: int = 8): Select =
  Select(options: options, placeholder: placeholder,
         style: theme.inputStyle,
         focusedStyle: style(fg = theme.fg, bg = theme.inputBg,
                             attrs = {attrBold}),
         dropdownStyle: theme.panelStyle,
         highlightStyle: theme.selectionStyle,
         borderStyle: style(fg = theme.border, bg = theme.panelBg),
         maxVisible: max(maxVisible, 1))

proc newSelectState*(selected: int = 0): SelectState =
  SelectState(selected: selected,
              highlighted: max(selected, 0), open: false, offset: 0)

proc selectedValue*(w: Select, s: SelectState): string =
  ## The chosen option, or "" when nothing is selected.
  if s.selected >= 0 and s.selected < w.options.len:
    w.options[s.selected]
  else:
    ""

proc openSelect*(s: var SelectState, w: Select) =
  if w.options.len > 0:
    s.open = true
    s.highlighted = clamp(max(s.selected, 0), 0, w.options.len - 1)

proc closeSelect*(s: var SelectState) =
  s.open = false

proc selectDropdownRect*(area: Rect, optionCount: int, frame: Rect,
                         maxVisible: int = 8): Rect =
  ## Where the open dropdown goes: below the field when it fits,
  ## flipped above when below is too small and above has more room,
  ## always clamped inside `frame`. Height includes the border.
  let rows = min(max(optionCount, 0), max(maxVisible, 1))
  let wanted = rows + 2
  let below = frame.bottom - area.bottom
  let above = area.y - frame.y
  var height = min(wanted, max(below, 0))
  var y = area.bottom
  if height < wanted and above > below:
    height = min(wanted, above)
    y = area.y - height
  if height < 3:
    # Not even one row + border fits on the chosen side; take
    # whatever room exists (rendering clips gracefully).
    height = max(height, 0)
  let width = clamp(area.width, 0, frame.width)
  let x = clamp(area.x, frame.x, max(frame.right - width, frame.x))
  rect(x, clamp(y, frame.y, max(frame.bottom - height, frame.y)),
       width, height)

proc typeAhead(s: var SelectState, w: Select, ch: Rune): bool =
  ## Jump to the next option starting with `ch` (case-insensitive),
  ## cycling. Returns true when a match was found.
  if w.options.len == 0:
    return false
  let needle = toLower($ch)
  let start = if s.open: s.highlighted else: s.selected
  for step in 1 .. w.options.len:
    let idx = (start + step) mod w.options.len
    if w.options[idx].len > 0 and
       toLower(w.options[idx][0 .. 0]) == needle:
      if s.open:
        s.highlighted = idx
      else:
        s.selected = idx
        s.highlighted = idx
      return true
  false

proc handleEvent*(s: var SelectState, w: Select, ev: Event): bool =
  ## Closed: Enter/Space/↓ opens, letters type-ahead-select.
  ## Open: ↑/↓/j/k/Home/End navigate, Enter/Space chooses,
  ## Esc cancels, letters type-ahead-highlight. Tab is never
  ## consumed; when open it closes the dropdown first so a
  ## FocusRing can move on.
  if ev.kind != evKey or w.options.len == 0:
    return false
  if ev.key.kind == keyTab or ev.key.kind == keyBackTab:
    if s.open:
      s.open = false
      s.highlighted = max(s.selected, 0)
    return false
  if not s.open:
    case ev.key.kind
    of keyEnter, keyDown:
      s.openSelect(w)
      true
    of keyChar:
      if ev.isChar(' '):
        s.openSelect(w)
        true
      elif not ev.key.mods.ctrl and not ev.key.mods.alt:
        s.typeAhead(w, ev.key.ch)
      else:
        false
    else:
      false
  else:
    case ev.key.kind
    of keyEsc:
      s.open = false
      s.highlighted = max(s.selected, 0)
      true
    of keyEnter:
      s.selected = s.highlighted
      s.open = false
      true
    of keyDown:
      s.highlighted = min(s.highlighted + 1, w.options.len - 1)
      true
    of keyUp:
      s.highlighted = max(s.highlighted - 1, 0)
      true
    of keyHome:
      s.highlighted = 0
      true
    of keyEnd:
      s.highlighted = w.options.len - 1
      true
    of keyPageDown:
      s.highlighted = min(s.highlighted + w.maxVisible,
                          w.options.len - 1)
      true
    of keyPageUp:
      s.highlighted = max(s.highlighted - w.maxVisible, 0)
      true
    of keyChar:
      if ev.isChar(' '):
        s.selected = s.highlighted
        s.open = false
        true
      elif ev.isChar('j'):
        s.highlighted = min(s.highlighted + 1, w.options.len - 1)
        true
      elif ev.isChar('k'):
        s.highlighted = max(s.highlighted - 1, 0)
        true
      elif not ev.key.mods.ctrl and not ev.key.mods.alt:
        s.typeAhead(w, ev.key.ch)
      else:
        false
    else:
      false

proc handleClick*(s: var SelectState, w: Select, area: Rect,
                  frame: Rect, ev: Event): bool =
  ## Click the field to toggle the dropdown, an option to choose
  ## it, or anywhere else to close. `area` is the field rect from
  ## the last draw; `frame` is the whole frame rect.
  if ev.kind != evMouse or ev.mouse.kind != mousePress or
     ev.mouse.button != btnLeft:
    return false
  if s.open:
    let dd = selectDropdownRect(area, w.options.len, frame,
                                w.maxVisible)
    if dd.contains(ev.mouse.x, ev.mouse.y):
      let idx = s.offset + ev.mouse.y - dd.y - 1
      if idx >= 0 and idx < w.options.len and
         ev.mouse.y > dd.y and ev.mouse.y < dd.bottom - 1:
        s.selected = idx
        s.highlighted = idx
        s.open = false
      return true
    s.open = false
    s.highlighted = max(s.selected, 0)
    if area.contains(ev.mouse.x, ev.mouse.y):
      return true # clicked the field itself: just close
    return false # let the app handle clicks elsewhere
  if area.contains(ev.mouse.x, ev.mouse.y):
    s.openSelect(w)
    return true
  false

proc render*(w: Select, buf: var Buffer, area: Rect,
             state: var SelectState, focused: bool = false) =
  ## Draw the closed field; when open, also draw the dropdown over
  ## whatever is below (or above) it — render selects last, after
  ## the content they overlap. The dropdown is clamped to the
  ## buffer, so it composes with modals and other overlays as long
  ## as render order is back-to-front.
  if area.isEmpty: return
  let fieldStyle = if focused or state.open: w.focusedStyle
                   else: w.style
  buf.setStyle(rect(area.x, area.y, area.width, 1), fieldStyle)
  let value = if state.selected >= 0 and
                 state.selected < w.options.len:
                w.options[state.selected]
              else:
                w.placeholder
  discard buf.setString(area.x + 1, area.y, value, fieldStyle,
                        max(area.width - 4, 0))
  if area.width >= 2:
    discard buf.setString(area.right - 2, area.y, "▾", fieldStyle, 1)
  if not state.open or w.options.len == 0:
    return
  let dd = selectDropdownRect(area, w.options.len, buf.area,
                              w.maxVisible)
  if dd.height < 3 or dd.width < 4:
    return
  buf.fillRect(dd, " ", w.dropdownStyle)
  # Border (rounded) around the dropdown.
  for x in dd.x + 1 ..< dd.right - 1:
    buf.setCell(x, dd.y, "─", w.borderStyle)
    buf.setCell(x, dd.bottom - 1, "─", w.borderStyle)
  for y in dd.y + 1 ..< dd.bottom - 1:
    buf.setCell(dd.x, y, "│", w.borderStyle)
    buf.setCell(dd.right - 1, y, "│", w.borderStyle)
  buf.setCell(dd.x, dd.y, "╭", w.borderStyle)
  buf.setCell(dd.right - 1, dd.y, "╮", w.borderStyle)
  buf.setCell(dd.x, dd.bottom - 1, "╰", w.borderStyle)
  buf.setCell(dd.right - 1, dd.bottom - 1, "╯", w.borderStyle)
  let rows = dd.height - 2
  state.highlighted = clamp(state.highlighted, 0,
                            w.options.len - 1)
  if state.highlighted < state.offset:
    state.offset = state.highlighted
  elif state.highlighted >= state.offset + rows:
    state.offset = state.highlighted - rows + 1
  state.offset = clamp(state.offset, 0,
                       max(w.options.len - rows, 0))
  for row in 0 ..< rows:
    let idx = state.offset + row
    if idx >= w.options.len: break
    let y = dd.y + 1 + row
    let rowStyle = if idx == state.highlighted: w.highlightStyle
                   else: w.dropdownStyle
    buf.setStyle(rect(dd.x + 1, y, dd.width - 2, 1), rowStyle)
    let marker = if idx == state.selected: "• " else: "  "
    discard buf.setString(dd.x + 2, y, marker & w.options[idx],
                          rowStyle, max(dd.width - 4, 0))
  if w.options.len > rows:
    # Scroll hints on the border.
    if state.offset > 0:
      buf.setCell(dd.right - 2, dd.y, "▴", w.borderStyle)
    if state.offset + rows < w.options.len:
      buf.setCell(dd.right - 2, dd.bottom - 1, "▾", w.borderStyle)

# --------------------------------------------------------------- spinner

type
  SpinnerKind* = enum
    spinBraille, spinLine, spinDots, spinArc

  Spinner* = object
    label*: string
    style*: Style
    frameStyle*: Style

  SpinnerState* = object
    kind*: SpinnerKind
    intervalMs*: int
    frameIndex*: int
    startedAtMs*: int64 ## -1 until first advance

const spinnerFrameSets: array[SpinnerKind, seq[string]] = [
  @["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"],
  @["-", "\\", "|", "/"],
  @[".  ", ".. ", "...", "   "],
  @["◐", "◓", "◑", "◒"],
]

proc spinnerFrames*(kind: SpinnerKind): seq[string] =
  spinnerFrameSets[kind]

proc spinnerFrameAt*(kind: SpinnerKind, elapsedMs: int64,
                     intervalMs: int = 80): string =
  ## Pure frame lookup: which frame shows `elapsedMs` after start.
  let frames = spinnerFrameSets[kind]
  let interval = max(intervalMs, 1).int64
  let idx = int(max(elapsedMs, 0'i64) div interval) mod frames.len
  frames[idx]

proc spinner*(label: string = "", style: Style = style(),
              frameStyle: Style = style(fg = cyan)): Spinner =
  Spinner(label: label, style: style, frameStyle: frameStyle)

proc spinner*(label: string, theme: Theme): Spinner =
  Spinner(label: label, style: theme.baseStyle,
          frameStyle: style(fg = theme.accent, bg = theme.bg))

proc newSpinnerState*(kind: SpinnerKind = spinBraille,
                      intervalMs: int = 80): SpinnerState =
  SpinnerState(kind: kind, intervalMs: max(intervalMs, 1),
               frameIndex: 0, startedAtMs: -1)

proc nowMs*(): int64 =
  ## Monotonic clock in milliseconds, for spinner animation.
  getMonoTime().ticks div 1_000_000

proc advance*(s: var SpinnerState, now: int64 = -1): bool =
  ## Advance the animation to time `now` (monotonic ms; -1 = real
  ## clock). Call on every app tick. Returns true when the visible
  ## frame changed, so idle apps can skip redraw work. The frame is
  ## derived from elapsed time, so a slow tick jumps ahead instead
  ## of drifting.
  let current = if now >= 0: now else: nowMs()
  if s.startedAtMs < 0:
    s.startedAtMs = current
  let frames = spinnerFrameSets[s.kind]
  let idx = int(max(current - s.startedAtMs, 0'i64) div
                max(s.intervalMs, 1).int64) mod frames.len
  result = idx != s.frameIndex
  s.frameIndex = idx

proc currentFrame*(s: SpinnerState): string =
  spinnerFrameSets[s.kind][s.frameIndex mod
                           spinnerFrameSets[s.kind].len]

proc render*(w: Spinner, buf: var Buffer, area: Rect,
             state: SpinnerState) =
  ## Frame glyph plus optional label. Rendering never advances the
  ## animation — call `state.advance()` from your tick handler.
  if area.isEmpty: return
  let frame = state.currentFrame
  var x = buf.setString(area.x, area.y, frame, w.frameStyle,
                        area.width)
  if w.label.len > 0 and x < area.right:
    discard buf.setString(x + 1, area.y, w.label, w.style,
                          max(area.right - x - 1, 0))
