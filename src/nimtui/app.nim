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

import ./layout
import ./buffer
import ./event
import ./backend
import ./widgets

type
  Frame* = object
    buf*: Buffer
    area*: Rect

  DrawProc* = proc(f: var Frame) {.closure.}
  EventProc* = proc(ev: Event): bool {.closure.}

  App* = object
    tickRateMs*: int ## idle timeout; an evTick fires when it elapses
    mouse*: bool

proc newApp*(tickRateMs: int = 250, mouse: bool = true): App =
  App(tickRateMs: max(tickRateMs, 1), mouse: mouse)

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

proc renderHeadless*(width, height: int, draw: DrawProc): Buffer =
  ## Render one frame without a terminal. The returned buffer can be
  ## inspected cell by cell or turned into text with `snapshot`.
  var frame = Frame(buf: newBuffer(width, height),
                    area: rect(0, 0, width, height))
  draw(frame)
  frame.buf

proc run*(app: App, draw: DrawProc, onEvent: EventProc) =
  var term: Terminal
  term.enter(mouse = app.mouse)
  try:
    var decoder = newEventDecoder()
    var (w, h) = terminalSize()
    var prev = newBuffer(w, h)
    var needsClear = true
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
      if needsClear:
        clearScreen()
        needsClear = false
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
      if quit:
        break
  finally:
    term.leave()
