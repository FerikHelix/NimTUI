## Text input and textarea widgets.
##
## Both are stateful: the app owns an `InputState` / `TextareaState`
## and forwards events to `handleEvent`, which returns true when it
## consumed the event. Enter, Tab and Esc are deliberately *not*
## consumed, so the app can submit, cycle focus, or leave edit mode.
## Bracketed paste is handled (single-line input strips newlines).
##
## ```nim
## var name = newInputState()
## # draw:
## f.render(input(placeholder = "Your name"), area, name,
##          focused = true)
## # events:
## if name.handleEvent(ev): return true
## ```
##
## When rendered through `Frame.render` with `focused = true`, the
## real terminal cursor is positioned at the caret after the frame
## is drawn (and hidden again on frames where nothing is focused).
## The textarea does not soft-wrap: long lines scroll horizontally.

import std/strutils
import std/unicode
import ./style
import ./theme
import ./layout
import ./buffer
import ./event
import ./unicode_width

type
  CursorPos* = tuple[x, y: int, visible: bool]

proc noCursor*(): CursorPos = (0, 0, false)

proc drawClipped(buf: var Buffer, x, y: int, text: string,
                 style: Style, offset, width: int) =
  ## Draw `text` showing only the window [offset, offset+width) cells.
  var pos = 0
  for g in graphemes(text):
    if g.width == 0: continue
    if pos + g.width > offset and pos < offset + width:
      let dx = x + pos - offset
      if dx >= x:
        buf.setCell(dx, y, g.text, style)
        if g.width == 2 and dx + 1 < x + width:
          let i = (y - buf.area.y) * buf.area.width + (dx + 1 - buf.area.x)
          if i >= 0 and i < buf.cells.len:
            buf.cells[i] = Cell(symbol: "", style: style, skip: true)
    pos += g.width

proc runesOf(s: string): seq[Rune] = s.toRunes

proc stringOf(runes: openArray[Rune]): string =
  for r in runes: result.add $r

proc isSpaceRune(r: Rune): bool = r == Rune(' ') or r == Rune('\t')

proc deleteRange(runes: var seq[Rune], first, lastExclusive: int) =
  if lastExclusive > first:
    runes = runes[0 ..< first] & runes[lastExclusive .. ^1]

# ------------------------------------------------------------------ input

type
  Input* = object
    placeholder*: string
    password*: bool
    prompt*: string
    theme*: Theme
    style*: Style
    placeholderStyle*: Style
    promptStyle*: Style
    focusedPromptStyle*: Style

  InputState* = object
    value*: string
    cursor*: int ## rune index into value, 0..runeLen
    offset*: int ## first visible cell (managed by render)

proc input*(placeholder: string = "", password: bool = false,
            prompt: string = "", theme: Theme = defaultTheme,
            style: Style = style(),
            placeholderStyle: Style = style()): Input =
  result.placeholder = placeholder
  result.password = password
  result.prompt = prompt
  result.theme = theme
  result.style = if style == Style(): theme.inputStyle else: style
  result.placeholderStyle =
    if placeholderStyle == Style(): theme.placeholderStyle
    else: placeholderStyle
  result.promptStyle = style(fg = theme.muted, bg = theme.inputBg)
  result.focusedPromptStyle = style(fg = theme.accent,
                                    bg = theme.inputBg,
                                    attrs = {attrBold})

proc newInputState*(value: string = ""): InputState =
  InputState(value: value, cursor: value.runeLen, offset: 0)

proc setValue*(s: var InputState, value: string) =
  s.value = value
  s.cursor = value.runeLen
  s.offset = 0

proc insertText*(s: var InputState, text: string) =
  ## Insert at the cursor. Newlines are stripped (single line).
  var clean = ""
  for c in text:
    if c notin {'\n', '\r'}: clean.add c
  if clean.len == 0: return
  var runes = runesOf(s.value)
  s.cursor = clamp(s.cursor, 0, runes.len)
  let ins = runesOf(clean)
  for i, r in ins:
    runes.insert(r, s.cursor + i)
  s.value = stringOf(runes)
  s.cursor += ins.len

proc deleteWordBefore(s: var InputState) =
  var runes = runesOf(s.value)
  s.cursor = clamp(s.cursor, 0, runes.len)
  var i = s.cursor
  while i > 0 and isSpaceRune(runes[i - 1]): i -= 1
  while i > 0 and not isSpaceRune(runes[i - 1]): i -= 1
  runes.deleteRange(i, s.cursor)
  s.value = stringOf(runes)
  s.cursor = i

proc wordLeft(s: var InputState) =
  let runes = runesOf(s.value)
  var i = clamp(s.cursor, 0, runes.len)
  while i > 0 and isSpaceRune(runes[i - 1]): i -= 1
  while i > 0 and not isSpaceRune(runes[i - 1]): i -= 1
  s.cursor = i

proc wordRight(s: var InputState) =
  let runes = runesOf(s.value)
  var i = clamp(s.cursor, 0, runes.len)
  while i < runes.len and isSpaceRune(runes[i]): i += 1
  while i < runes.len and not isSpaceRune(runes[i]): i += 1
  s.cursor = i

proc handleEvent*(s: var InputState, ev: Event): bool =
  ## Editing keys: ←/→, Home/End, Backspace/Delete, Ctrl-A/E/K/U/W,
  ## Ctrl-←/→ and Alt-B/F word jumps, paste. Enter/Tab/Esc pass
  ## through (return false) for the app to handle.
  if ev.kind == evPaste:
    s.insertText(ev.text)
    return true
  if ev.kind != evKey:
    return false
  let key = ev.key
  var runes = runesOf(s.value)
  s.cursor = clamp(s.cursor, 0, runes.len)
  case key.kind
  of keyChar:
    if key.mods.ctrl:
      case char(key.ch)
      of 'a': s.cursor = 0
      of 'e': s.cursor = runes.len
      of 'k':
        runes.setLen(s.cursor)
        s.value = stringOf(runes)
      of 'u':
        runes.deleteRange(0, s.cursor)
        s.value = stringOf(runes)
        s.cursor = 0
      of 'w': s.deleteWordBefore()
      of 'h':
        if s.cursor > 0:
          runes.delete(s.cursor - 1)
          s.value = stringOf(runes)
          s.cursor -= 1
      of 'd':
        if s.cursor < runes.len:
          runes.delete(s.cursor)
          s.value = stringOf(runes)
      else:
        return false
      return true
    elif key.mods.alt:
      case char(key.ch)
      of 'b': s.wordLeft()
      of 'f': s.wordRight()
      else: return false
      return true
    else:
      s.insertText($key.ch)
      return true
  of keyBackspace:
    if key.mods.alt:
      s.deleteWordBefore()
    elif s.cursor > 0:
      runes.delete(s.cursor - 1)
      s.value = stringOf(runes)
      s.cursor -= 1
    return true
  of keyDelete:
    if s.cursor < runes.len:
      runes.delete(s.cursor)
      s.value = stringOf(runes)
    return true
  of keyLeft:
    if key.mods.ctrl or key.mods.alt: s.wordLeft()
    else: s.cursor = max(s.cursor - 1, 0)
    return true
  of keyRight:
    if key.mods.ctrl or key.mods.alt: s.wordRight()
    else: s.cursor = min(s.cursor + 1, runes.len)
    return true
  of keyHome:
    s.cursor = 0
    return true
  of keyEnd:
    s.cursor = runes.len
    return true
  else:
    return false

proc displayText(w: Input, s: InputState): string =
  if w.password:
    result = "•".repeat(s.value.runeLen)
  else:
    result = s.value

proc render*(w: Input, buf: var Buffer, area: Rect,
             state: var InputState, focused: bool = false): CursorPos =
  if area.isEmpty: return noCursor()
  buf.setStyle(area, w.style)
  buf.fillRect(area, " ", w.style)
  var x = area.x
  if w.prompt.len > 0:
    let ps = if focused: w.focusedPromptStyle else: w.promptStyle
    x = buf.setString(x, area.y, w.prompt, ps, area.width)
  let textArea = rect(x, area.y, max(area.right - x, 0), 1)
  if textArea.width <= 0: return noCursor()
  if state.value.len == 0 and w.placeholder.len > 0:
    discard buf.setString(textArea.x, area.y, w.placeholder,
                          w.placeholderStyle, textArea.width)
    state.offset = 0
    if focused:
      return (textArea.x, area.y, true)
    return noCursor()
  let text = w.displayText(state)
  let runes = runesOf(text)
  state.cursor = clamp(state.cursor, 0, runes.len)
  let caretCell = stringWidth(stringOf(runes[0 ..< state.cursor]))
  if caretCell < state.offset:
    state.offset = caretCell
  elif caretCell - state.offset >= textArea.width:
    state.offset = caretCell - textArea.width + 1
  state.offset = max(state.offset, 0)
  drawClipped(buf, textArea.x, area.y, text, w.style, state.offset,
              textArea.width)
  if focused:
    let cx = textArea.x + caretCell - state.offset
    if cx >= textArea.x and cx < textArea.right:
      return (cx, area.y, true)
  noCursor()

# --------------------------------------------------------------- textarea

type
  Textarea* = object
    placeholder*: string
    showLineNumbers*: bool
    theme*: Theme
    style*: Style
    placeholderStyle*: Style
    lineNumberStyle*: Style

  TextareaState* = object
    lines*: seq[string]
    row*: int
    col*: int ## rune index within the current line
    offsetRow*: int
    offsetCol*: int ## first visible cell horizontally

proc textarea*(placeholder: string = "",
               showLineNumbers: bool = false,
               theme: Theme = defaultTheme,
               style: Style = style(),
               placeholderStyle: Style = style()): Textarea =
  result.placeholder = placeholder
  result.showLineNumbers = showLineNumbers
  result.theme = theme
  result.style = if style == Style(): theme.inputStyle else: style
  result.placeholderStyle =
    if placeholderStyle == Style(): theme.placeholderStyle
    else: placeholderStyle
  result.lineNumberStyle = style(fg = theme.muted, bg = theme.inputBg)

proc newTextareaState*(value: string = ""): TextareaState =
  result.lines = value.split('\n')
  if result.lines.len == 0: result.lines = @[""]
  result.row = result.lines.len - 1
  result.col = result.lines[result.row].runeLen

proc value*(s: TextareaState): string = s.lines.join("\n")

proc setValue*(s: var TextareaState, value: string) =
  s = newTextareaState(value)

proc clampCursor(s: var TextareaState) =
  if s.lines.len == 0: s.lines = @[""]
  s.row = clamp(s.row, 0, s.lines.len - 1)
  s.col = clamp(s.col, 0, s.lines[s.row].runeLen)

proc insertText*(s: var TextareaState, text: string) =
  ## Insert text at the cursor; newlines split lines (paste-safe).
  s.clampCursor()
  let normalized = text.replace("\r\n", "\n").replace('\r', '\n')
  let parts = normalized.split('\n')
  var runes = runesOf(s.lines[s.row])
  let before = stringOf(runes[0 ..< s.col])
  let after = stringOf(runes[s.col .. ^1])
  if parts.len == 1:
    s.lines[s.row] = before & parts[0] & after
    s.col += parts[0].runeLen
  else:
    s.lines[s.row] = before & parts[0]
    for i in 1 ..< parts.len - 1:
      s.lines.insert(parts[i], s.row + i)
    let lastRow = s.row + parts.len - 1
    s.lines.insert(parts[^1] & after, lastRow)
    s.row = lastRow
    s.col = parts[^1].runeLen

proc handleEvent*(s: var TextareaState, ev: Event): bool =
  ## Editing keys: arrows (←/→ wrap across lines), Home/End,
  ## PgUp/PgDn, Enter, Backspace/Delete (join lines at edges),
  ## Ctrl-A/E/K/U/W, paste. Tab/Esc pass through.
  if ev.kind == evPaste:
    s.insertText(ev.text)
    return true
  if ev.kind != evKey:
    return false
  s.clampCursor()
  let key = ev.key
  var runes = runesOf(s.lines[s.row])
  case key.kind
  of keyChar:
    if key.mods.ctrl:
      case char(key.ch)
      of 'a': s.col = 0
      of 'e': s.col = runes.len
      of 'k':
        if s.col < runes.len:
          runes.setLen(s.col)
          s.lines[s.row] = stringOf(runes)
        elif s.row + 1 < s.lines.len:
          s.lines[s.row].add s.lines[s.row + 1]
          s.lines.delete(s.row + 1)
      of 'u':
        runes.deleteRange(0, s.col)
        s.lines[s.row] = stringOf(runes)
        s.col = 0
      of 'w':
        var i = s.col
        while i > 0 and isSpaceRune(runes[i - 1]): i -= 1
        while i > 0 and not isSpaceRune(runes[i - 1]): i -= 1
        runes.deleteRange(i, s.col)
        s.lines[s.row] = stringOf(runes)
        s.col = i
      else:
        return false
      return true
    elif key.mods.alt:
      return false
    else:
      s.insertText($key.ch)
      return true
  of keyEnter:
    s.insertText("\n")
    return true
  of keyBackspace:
    if s.col > 0:
      runes.delete(s.col - 1)
      s.lines[s.row] = stringOf(runes)
      s.col -= 1
    elif s.row > 0:
      let prevLen = s.lines[s.row - 1].runeLen
      s.lines[s.row - 1].add s.lines[s.row]
      s.lines.delete(s.row)
      s.row -= 1
      s.col = prevLen
    return true
  of keyDelete:
    if s.col < runes.len:
      runes.delete(s.col)
      s.lines[s.row] = stringOf(runes)
    elif s.row + 1 < s.lines.len:
      s.lines[s.row].add s.lines[s.row + 1]
      s.lines.delete(s.row + 1)
    return true
  of keyLeft:
    if s.col > 0:
      s.col -= 1
    elif s.row > 0:
      s.row -= 1
      s.col = s.lines[s.row].runeLen
    return true
  of keyRight:
    if s.col < runes.len:
      s.col += 1
    elif s.row + 1 < s.lines.len:
      s.row += 1
      s.col = 0
    return true
  of keyUp:
    if s.row > 0:
      s.row -= 1
      s.col = min(s.col, s.lines[s.row].runeLen)
    return true
  of keyDown:
    if s.row + 1 < s.lines.len:
      s.row += 1
      s.col = min(s.col, s.lines[s.row].runeLen)
    return true
  of keyHome:
    s.col = 0
    return true
  of keyEnd:
    s.col = runes.len
    return true
  of keyPageUp:
    s.row = max(s.row - 10, 0)
    s.col = min(s.col, s.lines[s.row].runeLen)
    return true
  of keyPageDown:
    s.row = min(s.row + 10, s.lines.len - 1)
    s.col = min(s.col, s.lines[s.row].runeLen)
    return true
  else:
    return false

proc render*(w: Textarea, buf: var Buffer, area: Rect,
             state: var TextareaState,
             focused: bool = false): CursorPos =
  if area.isEmpty: return noCursor()
  state.clampCursor()
  buf.setStyle(area, w.style)
  buf.fillRect(area, " ", w.style)
  let gutter = if w.showLineNumbers:
                 max(($state.lines.len).len, 2) + 1
               else: 0
  let textArea = rect(area.x + gutter, area.y,
                      max(area.width - gutter, 0), area.height)
  if textArea.width <= 0: return noCursor()
  # Keep the cursor visible vertically and horizontally.
  if state.row < state.offsetRow:
    state.offsetRow = state.row
  elif state.row >= state.offsetRow + area.height:
    state.offsetRow = state.row - area.height + 1
  state.offsetRow = clamp(state.offsetRow, 0,
                          max(state.lines.len - area.height, 0))
  let lineRunes = runesOf(state.lines[state.row])
  let caretCell = stringWidth(stringOf(lineRunes[0 ..< state.col]))
  if caretCell < state.offsetCol:
    state.offsetCol = caretCell
  elif caretCell - state.offsetCol >= textArea.width:
    state.offsetCol = caretCell - textArea.width + 1
  state.offsetCol = max(state.offsetCol, 0)
  let isEmpty = state.lines.len == 1 and state.lines[0].len == 0
  for row in 0 ..< area.height:
    let idx = state.offsetRow + row
    if idx >= state.lines.len: break
    let y = area.y + row
    if w.showLineNumbers:
      let num = align($(idx + 1), gutter - 1)
      discard buf.setString(area.x, y, num, w.lineNumberStyle, gutter)
    if isEmpty and idx == 0 and w.placeholder.len > 0:
      discard buf.setString(textArea.x, y, w.placeholder,
                            w.placeholderStyle, textArea.width)
    else:
      drawClipped(buf, textArea.x, y, state.lines[idx], w.style,
                  state.offsetCol, textArea.width)
  if focused:
    let cy = area.y + state.row - state.offsetRow
    let cx = textArea.x + caretCell - state.offsetCol
    if cy >= area.y and cy < area.bottom and
       cx >= textArea.x and cx < textArea.right:
      return (cx, cy, true)
  noCursor()
