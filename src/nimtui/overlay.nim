## Overlay widgets: modal dialogs, command palette, toasts.
##
## Overlays draw *over* a frame that has already been composed:
## render your normal UI first, then the overlay, which dims the
## background and draws on top. State objects follow the same
## pattern as the other widgets — the app owns them and forwards
## events while the overlay is open.
##
## ```nim
## var modalState = ModalState(open: false)
## # draw (after the main UI):
## if modalState.open:
##   let inner = f.render(modal(title = " Confirm ",
##                              theme = theme), f.area, modalState)
##   f.render(paragraph("Are you sure?"), inner)
## # events:
## if modalState.handleEvent(ev): return true # Esc closes
## ```

import std/algorithm
import std/monotimes
import std/strutils
import ./style
import ./theme
import ./layout
import ./buffer
import ./event
import ./widgets
import ./input
import ./unicode_width

# ------------------------------------------------------------------ modal

type
  Modal* = object
    title*: string
    width*: int ## cells; 0 = use widthPercent
    height*: int
    widthPercent*: int
    heightPercent*: int
    theme*: Theme
    borderType*: BorderType

  ModalState* = object
    open*: bool

proc modal*(title: string = "", width: int = 0, height: int = 0,
            widthPercent: int = 50, heightPercent: int = 50,
            theme: Theme = defaultTheme,
            borderType: BorderType = borderRounded): Modal =
  Modal(title: title, width: width, height: height,
        widthPercent: clamp(widthPercent, 1, 100),
        heightPercent: clamp(heightPercent, 1, 100),
        theme: theme, borderType: borderType)

proc centeredRect*(area: Rect, width, height: int): Rect =
  ## A `width`×`height` rect centered in `area`, clamped to fit.
  let w = clamp(width, 0, area.width)
  let h = clamp(height, 0, area.height)
  rect(area.x + (area.width - w) div 2,
       area.y + (area.height - h) div 2, w, h)

proc centeredPercentRect*(area: Rect, widthPercent,
                          heightPercent: int): Rect =
  centeredRect(area,
               area.width * clamp(widthPercent, 0, 100) div 100,
               area.height * clamp(heightPercent, 0, 100) div 100)

proc dimBackground*(buf: var Buffer) =
  ## Dim every cell already in the buffer (overlay backdrop).
  for i in 0 ..< buf.cells.len:
    buf.cells[i].style.attrs.incl attrDim

proc modalRect*(m: Modal, area: Rect): Rect =
  let w = if m.width > 0: m.width
          else: area.width * m.widthPercent div 100
  let h = if m.height > 0: m.height
          else: area.height * m.heightPercent div 100
  centeredRect(area, w, h)

proc render*(m: Modal, buf: var Buffer, area: Rect,
             state: ModalState): Rect =
  ## Dim the background, draw the dialog, return its inner rect
  ## (empty when closed) for the app to draw content into.
  if not state.open or area.isEmpty:
    return rect(area.x, area.y, 0, 0)
  dimBackground(buf)
  let r = m.modalRect(area)
  buf.fillRect(r, " ", m.theme.panelStyle)
  let b = blockWidget(title = if m.title.len > 0: " " & m.title & " "
                              else: "",
                      borderType = m.borderType,
                      style = m.theme.panelStyle,
                      borderStyle = style(fg = m.theme.accent,
                                          bg = m.theme.panelBg),
                      titleStyle = style(fg = m.theme.accent,
                                         bg = m.theme.panelBg,
                                         attrs = {attrBold}))
  b.render(buf, r)
  b.innerArea(r).inner(1, 0)

proc handleEvent*(s: var ModalState, ev: Event): bool =
  ## Esc closes an open modal. Returns true when consumed; while
  ## open, other keys are *not* consumed so dialog content (buttons,
  ## inputs) can receive them — the app decides.
  if s.open and ev.kind == evKey and ev.key.kind == keyEsc:
    s.open = false
    return true
  false

# --------------------------------------------------------- command palette

type
  Command* = object
    id*: string ## stable identifier for the app
    title*: string
    hint*: string ## shortcut / description shown right-aligned

  CommandPalette* = object
    commands*: seq[Command]
    title*: string
    theme*: Theme
    maxVisible*: int

  PaletteState* = object
    open*: bool
    query*: InputState
    selected*: int ## index into the filtered list
    chosen*: int ## index into commands, -1 = none
    cancelled*: bool

proc command*(id, title: string, hint: string = ""): Command =
  Command(id: id, title: title, hint: hint)

proc commandPalette*(commands: seq[Command],
                     title: string = "Commands",
                     theme: Theme = defaultTheme,
                     maxVisible: int = 8): CommandPalette =
  CommandPalette(commands: commands, title: title, theme: theme,
                 maxVisible: max(maxVisible, 1))

proc newPaletteState*(): PaletteState =
  PaletteState(open: false, query: newInputState(), selected: 0,
               chosen: -1, cancelled: false)

proc openPalette*(s: var PaletteState) =
  s.open = true
  s.query = newInputState()
  s.selected = 0
  s.chosen = -1
  s.cancelled = false

proc closePalette*(s: var PaletteState) =
  s.open = false

proc fuzzyScore*(query, title: string): int =
  ## Subsequence match score; -1 when `query` does not match.
  ## Consecutive characters and word starts score higher, earlier
  ## and shorter matches win ties. Case-insensitive.
  if query.len == 0:
    return 0
  let q = query.toLowerAscii
  let t = title.toLowerAscii
  var qi = 0
  var score = 0
  var prevMatched = false
  for i, c in t:
    if qi < q.len and c == q[qi]:
      score += 10
      if prevMatched: score += 15
      if i == 0 or t[i - 1] in {' ', '-', '_', '/', ':'}:
        score += 20
      if i == qi: score += 5 # prefix-ish
      qi += 1
      prevMatched = true
    else:
      prevMatched = false
  if qi < q.len:
    return -1
  score - t.len

proc filteredCommands*(p: CommandPalette,
                       query: string): seq[int] =
  ## Indices into `p.commands` matching `query`, best first.
  var scored: seq[tuple[idx, score: int]]
  for i, cmd in p.commands:
    let s = fuzzyScore(query, cmd.title)
    if s >= 0:
      scored.add (i, s)
  scored.sort(proc(a, b: tuple[idx, score: int]): int =
    if a.score != b.score: b.score - a.score
    else: a.idx - b.idx)
  for entry in scored:
    result.add entry.idx

proc handleEvent*(s: var PaletteState, p: CommandPalette,
                  ev: Event): bool =
  ## While open: typing filters, ↑/↓ select, Enter chooses
  ## (`s.chosen` = command index, palette closes), Esc or Ctrl-P
  ## cancels (`s.cancelled` = true). Returns true when consumed.
  if not s.open:
    return false
  if ev.isCtrl('p'):
    s.open = false
    s.cancelled = true
    return true
  if ev.kind == evKey:
    case ev.key.kind
    of keyEsc:
      s.open = false
      s.cancelled = true
      return true
    of keyEnter:
      let filtered = p.filteredCommands(s.query.value)
      if filtered.len > 0:
        s.selected = clamp(s.selected, 0, filtered.len - 1)
        s.chosen = filtered[s.selected]
      s.open = false
      return true
    of keyDown:
      let count = p.filteredCommands(s.query.value).len
      if count > 0:
        s.selected = min(s.selected + 1, count - 1)
      return true
    of keyUp:
      s.selected = max(s.selected - 1, 0)
      return true
    else:
      discard
  if s.query.handleEvent(ev):
    s.selected = 0
    return true
  # Swallow everything else while open (modal behavior).
  ev.kind in {evKey, evPaste, evMouse}

proc render*(p: CommandPalette, buf: var Buffer, area: Rect,
             state: var PaletteState): CursorPos =
  ## Draw the palette overlay; returns the query caret position.
  if not state.open or area.isEmpty:
    return noCursor()
  dimBackground(buf)
  let filtered = p.filteredCommands(state.query.value)
  state.selected = clamp(state.selected, 0, max(filtered.len - 1, 0))
  let visible = min(filtered.len, p.maxVisible)
  let w = min(64, max(area.width - 4, 10))
  let h = min(visible + 4, max(area.height - 2, 4))
  let x = area.x + (area.width - w) div 2
  let y = area.y + max((area.height - h) div 4, 0)
  let r = rect(x, y, w, h)
  buf.fillRect(r, " ", p.theme.panelStyle)
  let b = blockWidget(title = " " & p.title & " ",
                      borderType = borderRounded,
                      style = p.theme.panelStyle,
                      borderStyle = style(fg = p.theme.accent,
                                          bg = p.theme.panelBg),
                      titleStyle = style(fg = p.theme.accent,
                                         bg = p.theme.panelBg,
                                         attrs = {attrBold}))
  b.render(buf, r)
  let inner = b.innerArea(r).inner(1, 0)
  if inner.isEmpty:
    return noCursor()
  let queryInput = input(placeholder = "Type a command…",
                         prompt = "> ", theme = p.theme,
                         style = style(fg = p.theme.fg,
                                       bg = p.theme.panelBg))
  let cursor = queryInput.render(
    buf, rect(inner.x, inner.y, inner.width, 1), state.query,
    focused = true)
  # Separator under the query.
  if inner.height > 1:
    for cx in inner.x ..< inner.right:
      buf.setCell(cx, inner.y + 1, "─",
                  style(fg = p.theme.border, bg = p.theme.panelBg))
  let listY = inner.y + 2
  let listHeight = max(inner.bottom - listY, 0)
  var offset = 0
  if state.selected >= listHeight and listHeight > 0:
    offset = state.selected - listHeight + 1
  if filtered.len == 0 and listHeight > 0:
    discard buf.setString(inner.x, listY, "No matching commands",
                          style(fg = p.theme.muted,
                                bg = p.theme.panelBg,
                                attrs = {attrItalic}), inner.width)
  for i in 0 ..< listHeight:
    let fi = offset + i
    if fi >= filtered.len: break
    let cmd = p.commands[filtered[fi]]
    let rowY = listY + i
    let selected = fi == state.selected
    let st = if selected: p.theme.selectionStyle
             else: p.theme.panelStyle
    if selected:
      buf.fillRect(rect(inner.x, rowY, inner.width, 1), " ", st)
    let marker = if selected: "> " else: "  "
    discard buf.setString(inner.x, rowY, marker & cmd.title, st,
                          inner.width)
    if cmd.hint.len > 0:
      let hw = stringWidth(cmd.hint)
      discard buf.setString(inner.right - hw, rowY, cmd.hint,
                            if selected: st
                            else: style(fg = p.theme.muted,
                                        bg = p.theme.panelBg),
                            hw)
  cursor

# ------------------------------------------------------------------ toasts

type
  ToastLevel* = enum
    toastInfo, toastSuccess, toastWarning, toastError

  Toast* = object
    id*: int
    message*: string
    level*: ToastLevel
    expiresAt*: float ## monotonic seconds

  Toasts* = object
    queue*: seq[Toast]
    nextId*: int
    maxVisible*: int
    defaultDuration*: float ## seconds

proc newToasts*(maxVisible: int = 4,
                defaultDuration: float = 4.0): Toasts =
  Toasts(queue: @[], nextId: 1, maxVisible: max(maxVisible, 1),
         defaultDuration: defaultDuration)

proc nowSeconds*(): float =
  ## Monotonic clock in seconds, for toast expiry and animations.
  getMonoTime().ticks.float / 1_000_000_000.0

proc push*(t: var Toasts, message: string,
           level: ToastLevel = toastInfo,
           duration: float = -1.0,
           now: float = -1.0): int =
  ## Queue a toast; returns its id (for `dismiss`). `now` is
  ## injectable for tests; -1 uses the monotonic clock.
  let start = if now >= 0: now else: nowSeconds()
  let dur = if duration >= 0: duration else: t.defaultDuration
  result = t.nextId
  t.nextId += 1
  t.queue.add Toast(id: result, message: message, level: level,
                    expiresAt: start + dur)

proc dismiss*(t: var Toasts, id: int): bool =
  for i, toast in t.queue:
    if toast.id == id:
      t.queue.delete(i)
      return true
  false

proc dismissOldest*(t: var Toasts): bool =
  if t.queue.len == 0: return false
  t.queue.delete(0)
  true

proc clearToasts*(t: var Toasts) =
  t.queue.setLen(0)

proc update*(t: var Toasts, now: float = -1.0): int =
  ## Drop expired toasts; call on every tick. Returns how many
  ## were removed. `now` is injectable for tests.
  let current = if now >= 0: now else: nowSeconds()
  var kept: seq[Toast]
  for toast in t.queue:
    if toast.expiresAt > current:
      kept.add toast
    else:
      result += 1
  t.queue = kept

proc levelColor(theme: Theme, level: ToastLevel): Color =
  case level
  of toastInfo: theme.info
  of toastSuccess: theme.success
  of toastWarning: theme.warning
  of toastError: theme.error

proc levelIcon(level: ToastLevel): string =
  case level
  of toastInfo: "ℹ"
  of toastSuccess: "✓"
  of toastWarning: "⚠"
  of toastError: "✕"

proc render*(t: Toasts, buf: var Buffer, area: Rect,
             theme: Theme = defaultTheme) =
  ## Draw the newest toasts stacked in the bottom-right corner of
  ## `area`. Call after the main UI; call `update` on ticks so
  ## expired toasts disappear.
  if area.isEmpty or t.queue.len == 0: return
  let visible = t.queue[max(t.queue.len - t.maxVisible, 0) .. ^1]
  var bottom = area.bottom - 1
  for i in countdown(visible.len - 1, 0):
    let toast = visible[i]
    let msgWidth = min(stringWidth(toast.message), 40)
    let w = min(msgWidth + 6, area.width)
    let h = 3
    if bottom - h + 1 < area.y: break
    let r = rect(area.right - w - 1, bottom - h + 1, w, h)
    let color = levelColor(theme, toast.level)
    buf.fillRect(r, " ", theme.panelStyle)
    let border = style(fg = color, bg = theme.panelBg)
    for x in r.x ..< r.right:
      buf.setCell(x, r.y, "─", border)
      buf.setCell(x, r.bottom - 1, "─", border)
    for y in r.y ..< r.bottom:
      buf.setCell(r.x, y, "│", border)
      buf.setCell(r.right - 1, y, "│", border)
    buf.setCell(r.x, r.y, "╭", border)
    buf.setCell(r.right - 1, r.y, "╮", border)
    buf.setCell(r.x, r.bottom - 1, "╰", border)
    buf.setCell(r.right - 1, r.bottom - 1, "╯", border)
    let iconStyle = style(fg = color, bg = theme.panelBg,
                          attrs = {attrBold})
    discard buf.setString(r.x + 2, r.y + 1,
                          levelIcon(toast.level) & " ",
                          iconStyle, 3)
    discard buf.setString(r.x + 4, r.y + 1,
                          truncateToWidth(toast.message,
                                          max(w - 6, 0)),
                          theme.panelStyle, max(w - 6, 0))
    bottom -= h
