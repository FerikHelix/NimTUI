## The application loop and `Frame`.
##
## Immediate mode: your draw callback rebuilds the whole UI from
## current state every frame; the library diffs it against the
## previous frame and writes only what changed.
##
## ```nim
## var app = newApp()
## app.run(
##   draw = proc(f: var Frame) =
##     f.render(paragraph("hello"), f.area),
##   onEvent = proc(ev: Event): bool =
##     not ev.isChar('q'))
## ```
##
## Returning `false` from `onEvent` quits. The terminal is restored
## on quit, on exception, and on SIGINT/SIGTERM.
##
## Text widgets rendered with `focused = true` set the frame
## cursor; after drawing, the real terminal cursor is shown at the
## caret. Frames where nothing sets a cursor hide it again. You can
## also call `f.setCursor(x, y)` yourself.
##
## `app.copyToClipboard(text)` queues an OSC 52 clipboard copy from
## an event handler; the loop writes it after the event batch, so
## it fires exactly once per action (see `clipboard`).
## `app.displayImage(img, area)` queues a native-protocol image
## (Kitty/Sixel) the same way (see `image`); half-block images
## render into the frame like any widget.

import ./layout
import ./buffer
import ./event
import ./backend
import ./theme
import ./widgets
import ./input
import ./tree
import ./menu
import ./overlay
import ./chart
import ./controls
import ./clipboard
import ./slider
import ./calendar
import ./markdown
import ./image

type
  Frame* = object
    buf*: Buffer
    area*: Rect
    cursorX*: int
    cursorY*: int
    cursorVisible*: bool

  DrawProc* = proc(f: var Frame) {.closure.}
  EventProc* = proc(ev: Event): bool {.closure.}

  App* = object
    tickRateMs*: int ## idle timeout; an evTick fires when it elapses
    mouse*: bool
    clipboard*: Clipboard ## pending OSC 52 copies (shared ref)
    images*: ImageQueue ## pending native image sequences (ref)

proc newApp*(tickRateMs: int = 250, mouse: bool = true): App =
  App(tickRateMs: max(tickRateMs, 1), mouse: mouse,
      clipboard: newClipboard(), images: newImageQueue())

proc copyToClipboard*(app: App, text: string) =
  ## Queue `text` for the terminal clipboard via OSC 52. Call from
  ## an event handler, not from draw; the sequence is written once,
  ## after the current event batch. Copy only — see `clipboard`
  ## for terminal/multiplexer support notes.
  app.clipboard.copy(text)

proc displayImage*(app: App, img: PixelBuffer, area: Rect,
                   protocol: ImageProtocol =
                     detectImageProtocol(),
                   id: int = 1): bool =
  ## Queue a native-protocol image (Kitty/Sixel) at `area`. Call
  ## from an event handler, not from draw; written once after the
  ## event batch. Returns false when nothing was queued
  ## (half-block renders into the frame instead; iTerm2 needs
  ## encoded bytes via `displayEncodedImage`). Reserve blank
  ## cells under the image — see `image` module docs.
  let sequence = imageSequenceAt(img, area, protocol, id)
  if sequence.len == 0:
    return false
  app.images.queueRaw(sequence)
  true

proc displayEncodedImage*(app: App, encodedBytes: string,
                          area: Rect,
                          name: string = "image.png"): bool =
  ## Queue an iTerm2 inline image from encoded file bytes
  ## (PNG/JPEG/...). NimTUI does not encode image formats.
  let move = "\e[" & $(area.y + 1) & ";" & $(area.x + 1) & "H"
  app.images.queueRaw(move & iterm2ImageSequence(
    encodedBytes, area.width, area.height, name))
  true

proc deleteImages*(app: App, id: int = 0) =
  ## Queue a Kitty image delete (one id, or all when id = 0).
  app.images.queueRaw(kittyDeleteSequence(id))

proc setCursor*(f: var Frame, x, y: int) =
  f.cursorX = x
  f.cursorY = y
  f.cursorVisible = true

proc setCursor*(f: var Frame, pos: CursorPos) =
  if pos.visible:
    f.setCursor(pos.x, pos.y)

proc hideCursor*(f: var Frame) =
  f.cursorVisible = false

# ------------------------------------------------------- v0.1 widgets

proc render*(f: var Frame, widget: Block, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: Paragraph, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: Tabs, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: Gauge, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: Scrollbar, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: List, area: Rect,
             state: var ListState) =
  widget.render(f.buf, area, state)

proc render*(f: var Frame, widget: Table, area: Rect,
             state: var TableState) =
  widget.render(f.buf, area, state)

# ------------------------------------------------------- v0.2 widgets

proc render*(f: var Frame, widget: Input, area: Rect,
             state: var InputState, focused: bool = false) =
  f.setCursor(widget.render(f.buf, area, state, focused))

proc render*(f: var Frame, widget: Textarea, area: Rect,
             state: var TextareaState, focused: bool = false) =
  f.setCursor(widget.render(f.buf, area, state, focused))

proc render*(f: var Frame, widget: Tree, area: Rect,
             roots: seq[TreeNode], state: var TreeState) =
  widget.render(f.buf, area, roots, state)

proc render*(f: var Frame, widget: MenuBar, area: Rect,
             state: var MenuBarState) =
  widget.render(f.buf, area, state)

proc render*(f: var Frame, widget: Modal, area: Rect,
             state: ModalState): Rect =
  ## Draw a modal over the frame; returns the inner rect to draw
  ## dialog content into (empty when closed).
  widget.render(f.buf, area, state)

proc render*(f: var Frame, widget: CommandPalette, area: Rect,
             state: var PaletteState) =
  f.setCursor(widget.render(f.buf, area, state))

proc render*(f: var Frame, toasts: Toasts, area: Rect,
             theme: Theme = defaultTheme) =
  toasts.render(f.buf, area, theme)

# ------------------------------------------------------- v0.3 widgets

proc render*(f: var Frame, widget: Sparkline, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: BarChart, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: LineChart, area: Rect) =
  widget.render(f.buf, area)

proc render*(f: var Frame, widget: Checkbox, area: Rect,
             state: CheckboxState, focused: bool = false) =
  widget.render(f.buf, area, state, focused)

proc render*(f: var Frame, widget: RadioGroup, area: Rect,
             state: var RadioState, focused: bool = false) =
  widget.render(f.buf, area, state, focused)

proc render*(f: var Frame, widget: Select, area: Rect,
             state: var SelectState, focused: bool = false) =
  ## Render selects after the content below them: an open dropdown
  ## draws over it.
  widget.render(f.buf, area, state, focused)

proc render*(f: var Frame, widget: Spinner, area: Rect,
             state: SpinnerState) =
  widget.render(f.buf, area, state)

# ------------------------------------------------------- v0.4 widgets

proc render*(f: var Frame, widget: Slider, area: Rect,
             state: SliderState, focused: bool = false) =
  widget.render(f.buf, area, state, focused)

proc render*(f: var Frame, widget: Calendar, area: Rect,
             state: CalendarState, focused: bool = false) =
  widget.render(f.buf, area, state, focused)

proc render*(f: var Frame, widget: Markdown, area: Rect,
             state: var MarkdownState) =
  widget.render(f.buf, area, state)

proc render*(f: var Frame, widget: HalfBlockImage, area: Rect) =
  widget.render(f.buf, area)

# ------------------------------------------------------------- headless

proc renderHeadless*(width, height: int, draw: DrawProc): Buffer =
  ## Render one frame without a terminal. The returned buffer can be
  ## inspected cell by cell or turned into text with `snapshot`.
  var frame = Frame(buf: newBuffer(width, height),
                    area: rect(0, 0, width, height))
  draw(frame)
  frame.buf

proc renderHeadlessFrame*(width, height: int,
                          draw: DrawProc): Frame =
  ## Like `renderHeadless`, but returns the whole frame, including
  ## the cursor position a focused text widget requested.
  result = Frame(buf: newBuffer(width, height),
                 area: rect(0, 0, width, height))
  draw(result)

proc run*(app: App, draw: DrawProc, onEvent: EventProc) =
  var term: Terminal
  term.enter(mouse = app.mouse)
  try:
    var decoder = newEventDecoder()
    var (w, h) = terminalSize()
    var prev = newBuffer(w, h)
    var needsClear = true
    var lastCursorVisible = false
    var lastCursorX = -1
    var lastCursorY = -1
    while true:
      let (cw, ch) = terminalSize()
      if cw != w or ch != h:
        w = cw
        h = ch
        prev = newBuffer(w, h)
        needsClear = true
        if not onEvent(Event(kind: evResize, width: w, height: h)):
          break
      var frame = Frame(buf: newBuffer(w, h), area: rect(0, 0, w, h))
      draw(frame)
      let cleared = needsClear
      if needsClear:
        clearScreen()
        needsClear = false
      # Only emit cursor sequences when the cursor state changes,
      # so idle frames produce no output at all.
      if frame.cursorVisible != lastCursorVisible or
         (frame.cursorVisible and
          (frame.cursorX != lastCursorX or
           frame.cursorY != lastCursorY)) or cleared:
        drawFrame(prev, frame.buf, frame.cursorX, frame.cursorY,
                  frame.cursorVisible)
        lastCursorVisible = frame.cursorVisible
        lastCursorX = frame.cursorX
        lastCursorY = frame.cursorY
      else:
        drawFrame(prev, frame.buf)
      prev = frame.buf
      if interruptPending:
        break
      let (data, eof) = readInput(app.tickRateMs)
      if eof:
        break
      if interruptPending:
        break
      var events: seq[Event]
      if data.len > 0:
        events = decoder.feed(data)
      else:
        # Idle: resolve a held lone ESC, then tick.
        events = decoder.flush()
        events.add Event(kind: evTick)
      var quit = false
      for ev in events:
        if not onEvent(ev):
          quit = true
          break
      # Clipboard copies queued by event handlers go out once,
      # after the batch — including on the quitting batch.
      writeRaw(app.clipboard.drain())
      writeRaw(app.images.drain())
      if quit:
        break
  finally:
    writeRaw(app.clipboard.drain())
    writeRaw(app.images.drain())
    term.leave()
