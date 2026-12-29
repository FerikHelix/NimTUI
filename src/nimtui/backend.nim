## POSIX terminal backend: raw mode, alternate screen, mouse and
## bracketed-paste reporting, resize/interrupt signals, and writing
## diffed frames as ANSI escape sequences.
##
## The backend only talks to stdin/stdout file descriptors. All
## drawing logic lives in `buffer` and `widgets`, which is what makes
## headless rendering and testing possible.

import std/posix
import posix/termios
import ./buffer

var SIGWINCH {.importc, header: "<signal.h>".}: cint

var resizePending* = false
var interruptPending* = false

proc onResize(sig: cint) {.noconv.} =
  resizePending = true

proc onInterrupt(sig: cint) {.noconv.} =
  interruptPending = true

type
  Terminal* = object
    origMode: Termios
    active*: bool
    mouse*: bool

proc terminalSize*(): tuple[width, height: int] =
  ## Current terminal size in cells, (80, 24) as a last resort.
  var win: IOctl_WinSize
  for fd in [1.cint, 0.cint, 2.cint]:
    if ioctl(fd, TIOCGWINSZ, addr win) != -1 and win.ws_col > 0:
      return (int(win.ws_col), int(win.ws_row))
  (80, 24)

proc writeRaw*(data: string) =
  if data.len == 0: return
  var written = 0
  while written < data.len:
    let n = posix.write(1.cint, unsafeAddr data[written],
                        data.len - written)
    if n <= 0: break
    written += n

proc enter*(t: var Terminal, mouse: bool = true) =
  ## Raw mode + alternate screen + hidden cursor + mouse/paste
  ## reporting. Pair every `enter` with `leave`; `app.run` does this
  ## for you, including when the draw/event callbacks raise.
  if t.active: return
  # Install handlers first so an early SIGINT/SIGTERM is recorded
  # (and acted on by the app loop) instead of killing the process
  # before the terminal can be restored.
  resizePending = false
  interruptPending = false
  discard signal(SIGWINCH, onResize)
  discard signal(SIGINT, onInterrupt)
  discard signal(SIGTERM, onInterrupt)
  if tcGetAttr(0.cint, addr t.origMode) != 0:
    raise newException(IOError, "nimtui: stdin is not a terminal")
  var raw = t.origMode
  raw.c_iflag = raw.c_iflag and not Cflag(BRKINT or ICRNL or INPCK or
                                          ISTRIP or IXON)
  raw.c_oflag = raw.c_oflag and not Cflag(OPOST)
  raw.c_cflag = raw.c_cflag or Cflag(CS8)
  raw.c_lflag = raw.c_lflag and not Cflag(ECHO or ICANON or IEXTEN or ISIG)
  raw.c_cc[VMIN] = 0.char
  raw.c_cc[VTIME] = 0.char
  if tcSetAttr(0.cint, TCSANOW, addr raw) != 0:
    raise newException(IOError, "nimtui: could not set raw mode")
  t.mouse = mouse
  t.active = true
  var seqs = "\e[?1049h" & # alternate screen
             "\e[2J\e[H" & # clear + home
             "\e[?25l" & # hide cursor
             "\e[?2004h" # bracketed paste
  if mouse:
    seqs.add "\e[?1000h\e[?1002h\e[?1006h" # press/release, drag, SGR
  writeRaw(seqs)

proc leave*(t: var Terminal) =
  ## Restore the terminal exactly as it was before `enter`.
  if not t.active: return
  var seqs = "\e[0m"
  if t.mouse:
    seqs.add "\e[?1006l\e[?1002l\e[?1000l"
  seqs.add "\e[?2004l" & # bracketed paste off
           "\e[?25h" & # show cursor
           "\e[?1049l" # leave alternate screen
  writeRaw(seqs)
  discard tcSetAttr(0.cint, TCSANOW, addr t.origMode)
  t.active = false

proc clearScreen*() =
  writeRaw("\e[2J\e[H")

proc drawFrame*(prev, curr: Buffer) =
  writeRaw(diffAnsi(prev, curr))

proc showCursorAt*(x, y: int) =
  writeRaw("\e[" & $(y + 1) & ";" & $(x + 1) & "H\e[?25h")

proc hideCursor*() =
  writeRaw("\e[?25l")

proc drawFrame*(prev, curr: Buffer, cursorX, cursorY: int,
                cursorVisible: bool) =
  ## Diff-draw a frame, then position/show the real cursor (for
  ## text input carets) or hide it.
  var data = diffAnsi(prev, curr)
  if cursorVisible:
    data.add "\e[" & $(cursorY + 1) & ";" & $(cursorX + 1) &
             "H\e[?25h"
  else:
    data.add "\e[?25l"
  writeRaw(data)

proc readInput*(timeoutMs: int): tuple[data: string, eof: bool] =
  ## Wait up to `timeoutMs` for input; returns the bytes read
  ## (possibly "" on timeout) and whether stdin hit EOF.
  var pfd = TPollfd(fd: 0.cint, events: POLLIN)
  let ready = poll(addr pfd, Tnfds(1), cint(timeoutMs))
  if ready <= 0:
    return ("", false)
  var buf: array[8192, char]
  let n = posix.read(0.cint, addr buf[0], buf.len)
  if n <= 0:
    return ("", true)
  result.data = newString(n)
  copyMem(addr result.data[0], addr buf[0], n)
