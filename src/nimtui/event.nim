## Input events and the escape-sequence decoder.
##
## `EventDecoder` is a pure state machine: feed it raw bytes from the
## terminal, get back `Event`s. It understands plain and modified
## keys, CSI/SS3 special keys, Kitty-style `CSI codepoint;mod u`,
## SGR mouse reporting, and bracketed paste. Incomplete sequences at
## the end of a chunk are held until the rest arrives; a lone ESC is
## held too (it might be an Alt combination) until `flush` is called,
## which the app loop does when input goes idle.

import std/strutils
import std/unicode

type
  Modifiers* = object
    shift*, alt*, ctrl*: bool

  KeyKind* = enum
    keyChar, keyEnter, keyEsc, keyTab, keyBackTab, keyBackspace,
    keyDelete, keyInsert, keyHome, keyEnd, keyPageUp, keyPageDown,
    keyUp, keyDown, keyLeft, keyRight, keyF

  KeyEvent* = object
    kind*: KeyKind
    ch*: Rune ## for keyChar
    f*: int ## for keyF (1-based)
    mods*: Modifiers

  MouseKind* = enum
    mousePress, mouseRelease, mouseDrag, mouseWheelUp, mouseWheelDown

  MouseButton* = enum
    btnLeft, btnMiddle, btnRight, btnNone

  MouseEvent* = object
    kind*: MouseKind
    button*: MouseButton
    x*, y*: int ## 0-based cell coordinates
    mods*: Modifiers

  EventKind* = enum
    evKey, evMouse, evResize, evPaste, evTick

  Event* = object
    case kind*: EventKind
    of evKey:
      key*: KeyEvent
    of evMouse:
      mouse*: MouseEvent
    of evResize:
      width*, height*: int
    of evPaste:
      text*: string
    of evTick:
      discard

proc keyEvent*(kind: KeyKind, mods: Modifiers = Modifiers()): Event =
  Event(kind: evKey, key: KeyEvent(kind: kind, mods: mods))

proc charEvent*(ch: Rune, mods: Modifiers = Modifiers()): Event =
  Event(kind: evKey, key: KeyEvent(kind: keyChar, ch: ch, mods: mods))

proc charEvent*(ch: char, mods: Modifiers = Modifiers()): Event =
  charEvent(Rune(ch), mods)

proc isChar*(ev: Event, ch: char): bool =
  ev.kind == evKey and ev.key.kind == keyChar and
    ev.key.ch == Rune(ch) and not ev.key.mods.ctrl and not ev.key.mods.alt

proc isCtrl*(ev: Event, ch: char): bool =
  ev.kind == evKey and ev.key.kind == keyChar and
    ev.key.ch == Rune(ch) and ev.key.mods.ctrl

proc modsFromParam(p: int): Modifiers =
  ## xterm modifier parameter: 1 + (shift=1, alt=2, ctrl=4).
  let v = p - 1
  Modifiers(shift: (v and 1) != 0, alt: (v and 2) != 0,
            ctrl: (v and 4) != 0)

type
  EventDecoder* = object
    pending: string
    inPaste: bool
    pasteBuf: string

proc newEventDecoder*(): EventDecoder = EventDecoder()

proc parseCsi(dec: var EventDecoder, body: string, final: char,
              events: var seq[Event]) =
  ## body is everything between "ESC[" and the final byte.
  if body.startsWith("<"):
    # SGR mouse: ESC[<b;x;yM / m
    let parts = body[1 .. ^1].split(';')
    if parts.len == 3:
      try:
        let b = parseInt(parts[0])
        let x = parseInt(parts[1]) - 1
        let y = parseInt(parts[2]) - 1
        let mods = Modifiers(shift: (b and 4) != 0, alt: (b and 8) != 0,
                             ctrl: (b and 16) != 0)
        let code = b and 0x43 # button bits + wheel bit, minus mods/drag
        var ev = MouseEvent(x: x, y: y, mods: mods)
        if (b and 64) != 0:
          ev.kind = if (b and 1) == 0: mouseWheelUp else: mouseWheelDown
          ev.button = btnNone
        else:
          ev.button = case b and 3
            of 0: btnLeft
            of 1: btnMiddle
            of 2: btnRight
            else: btnNone
          if final == 'm':
            ev.kind = mouseRelease
          elif (b and 32) != 0:
            ev.kind = mouseDrag
          else:
            ev.kind = mousePress
        discard code
        events.add Event(kind: evMouse, mouse: ev)
      except ValueError:
        discard
    return
  let parts = body.split(';')
  var nums: seq[int]
  for p in parts:
    try: nums.add parseInt(p)
    except ValueError: nums.add 0
  let first = if nums.len > 0: nums[0] else: 0
  let mods = if nums.len > 1: modsFromParam(nums[1]) else: Modifiers()
  case final
  of 'A': events.add keyEvent(keyUp, mods)
  of 'B': events.add keyEvent(keyDown, mods)
  of 'C': events.add keyEvent(keyRight, mods)
  of 'D': events.add keyEvent(keyLeft, mods)
  of 'E': events.add keyEvent(keyChar, mods) # keypad center; rare
  of 'F': events.add keyEvent(keyEnd, mods)
  of 'H': events.add keyEvent(keyHome, mods)
  of 'Z': events.add keyEvent(keyBackTab, Modifiers(shift: true))
  of 'P', 'Q', 'R', 'S':
    if first <= 1:
      events.add Event(kind: evKey, key: KeyEvent(
        kind: keyF, f: ord(final) - ord('P') + 1, mods: mods))
    # else: cursor position report etc. — ignore
  of 'u':
    # Kitty keyboard protocol, basic form.
    if first > 0:
      var m = mods
      let ch = Rune(first)
      if first >= 97 and first <= 122 and m.ctrl:
        discard
      events.add charEvent(ch, m)
  of '~':
    case first
    of 1, 7: events.add keyEvent(keyHome, mods)
    of 2: events.add keyEvent(keyInsert, mods)
    of 3: events.add keyEvent(keyDelete, mods)
    of 4, 8: events.add keyEvent(keyEnd, mods)
    of 5: events.add keyEvent(keyPageUp, mods)
    of 6: events.add keyEvent(keyPageDown, mods)
    of 11: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 1, mods: mods))
    of 12: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 2, mods: mods))
    of 13: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 3, mods: mods))
    of 14: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 4, mods: mods))
    of 15: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 5, mods: mods))
    of 17: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 6, mods: mods))
    of 18: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 7, mods: mods))
    of 19: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 8, mods: mods))
    of 20: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 9, mods: mods))
    of 21: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 10, mods: mods))
    of 23: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 11, mods: mods))
    of 24: events.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 12, mods: mods))
    of 200:
      dec.inPaste = true
      dec.pasteBuf = ""
    of 201:
      if dec.inPaste:
        dec.inPaste = false
        events.add Event(kind: evPaste, text: dec.pasteBuf)
        dec.pasteBuf = ""
    else: discard
  else:
    discard

proc feed*(dec: var EventDecoder, data: string): seq[Event] =
  ## Decode a chunk of input bytes. Unfinished sequences are kept
  ## internally and completed by later chunks.
  dec.pending.add data
  var i = 0
  let s = dec.pending
  while i < s.len:
    if dec.inPaste:
      let endMark = "\e[201~"
      let idx = s.find(endMark, i)
      if idx < 0:
        # Keep a possible partial end marker for the next chunk.
        let keep = min(endMark.len - 1, s.len - i)
        dec.pasteBuf.add s[i ..< s.len - keep]
        i = s.len - keep
        break
      dec.pasteBuf.add s[i ..< idx]
      i = idx + endMark.len
      dec.inPaste = false
      result.add Event(kind: evPaste, text: dec.pasteBuf)
      dec.pasteBuf = ""
      continue
    let c = s[i]
    if c == '\e':
      if i + 1 >= s.len:
        break # lone ESC so far; wait for more or flush()
      let next = s[i + 1]
      if next == '[':
        # CSI: parameter/intermediate bytes 0x20..0x3f, final 0x40..0x7e
        var j = i + 2
        while j < s.len and s[j] >= '\x20' and s[j] <= '\x3f':
          j += 1
        if j >= s.len:
          break # incomplete
        if s[j] >= '\x40' and s[j] <= '\x7e':
          dec.parseCsi(s[i + 2 ..< j], s[j], result)
          i = j + 1
        else:
          i = j # malformed; resync at the offending byte
        continue
      elif next == 'O':
        if i + 2 >= s.len:
          break
        let f = s[i + 2]
        case f
        of 'A': result.add keyEvent(keyUp)
        of 'B': result.add keyEvent(keyDown)
        of 'C': result.add keyEvent(keyRight)
        of 'D': result.add keyEvent(keyLeft)
        of 'H': result.add keyEvent(keyHome)
        of 'F': result.add keyEvent(keyEnd)
        of 'P': result.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 1))
        of 'Q': result.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 2))
        of 'R': result.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 3))
        of 'S': result.add Event(kind: evKey, key: KeyEvent(kind: keyF, f: 4))
        else: discard
        i += 3
        continue
      elif next == '\e':
        result.add keyEvent(keyEsc)
        i += 1
        continue
      else:
        # Alt + key
        if next == '\r':
          result.add keyEvent(keyEnter, Modifiers(alt: true))
          i += 2
        elif next == '\x7f':
          result.add keyEvent(keyBackspace, Modifiers(alt: true))
          i += 2
        else:
          let r = runeAt(s, i + 1)
          if i + 1 + size(r) > s.len:
            break
          result.add charEvent(r, Modifiers(alt: true))
          i += 1 + size(r)
        continue
    elif c == '\r':
      result.add keyEvent(keyEnter)
      i += 1
    elif c == '\n':
      result.add keyEvent(keyEnter, Modifiers(ctrl: true))
      i += 1
    elif c == '\t':
      result.add keyEvent(keyTab)
      i += 1
    elif c == '\x7f':
      result.add keyEvent(keyBackspace)
      i += 1
    elif c < ' ':
      # Ctrl+letter (1..26), Ctrl+Space (0), Ctrl+\ ] ^ _ (28..31)
      let ch = if c == '\0': Rune(' ')
               else: Rune(ord(c) + ord('a') - 1)
      result.add charEvent(ch, Modifiers(ctrl: true))
      i += 1
    else:
      let r = runeAt(s, i)
      if i + size(r) > s.len:
        break # incomplete UTF-8
      result.add charEvent(r)
      i += size(r)
  dec.pending = s[i .. ^1]

proc flush*(dec: var EventDecoder): seq[Event] =
  ## Resolve held bytes when input goes idle: a lone ESC becomes the
  ## Escape key; anything else incomplete is dropped.
  if dec.pending == "\e":
    result.add keyEvent(keyEsc)
  dec.pending = ""

proc hasPending*(dec: EventDecoder): bool = dec.pending.len > 0
