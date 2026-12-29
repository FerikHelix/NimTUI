## A lightweight focus ring for immediate-mode apps.
##
## There is no retained widget tree to walk, so focus is just an
## ordered list of string ids and a current index. Register the
## focusable things on a screen, let Tab / Shift-Tab cycle, and ask
## `isFocused(id)` while drawing to pick the focused style:
##
## ```nim
## var focus = newFocusRing(["name", "email", "password"])
## # in draw:
## f.render(input(placeholder = "Name"), area, nameState,
##          focused = focus.isFocused("name"))
## # in onEvent:
## if focus.handleEvent(ev): return true
## ```

import ./event

type
  FocusRing* = object
    ids*: seq[string]
    index*: int ## -1 = nothing focused

proc newFocusRing*(ids: openArray[string] = []): FocusRing =
  FocusRing(ids: @ids, index: if ids.len > 0: 0 else: -1)

proc len*(f: FocusRing): int = f.ids.len

proc current*(f: FocusRing): string =
  ## The focused id, or "" when nothing is focused.
  if f.index >= 0 and f.index < f.ids.len: f.ids[f.index] else: ""

proc isFocused*(f: FocusRing, id: string): bool =
  f.current == id

proc focus*(f: var FocusRing, id: string): bool =
  ## Focus `id`; returns false when it is not in the ring.
  for i, existing in f.ids:
    if existing == id:
      f.index = i
      return true
  false

proc blur*(f: var FocusRing) =
  f.index = -1

proc focusNext*(f: var FocusRing) =
  if f.ids.len == 0:
    f.index = -1
  else:
    f.index = (f.index + 1) mod f.ids.len

proc focusPrev*(f: var FocusRing) =
  if f.ids.len == 0:
    f.index = -1
  elif f.index <= 0:
    f.index = f.ids.len - 1
  else:
    f.index -= 1

proc add*(f: var FocusRing, id: string) =
  if id notin f.ids:
    f.ids.add id
    if f.index < 0: f.index = 0

proc remove*(f: var FocusRing, id: string) =
  for i, existing in f.ids:
    if existing == id:
      f.ids.delete(i)
      if f.ids.len == 0:
        f.index = -1
      elif f.index >= f.ids.len:
        f.index = f.ids.len - 1
      return

proc handleEvent*(f: var FocusRing, ev: Event): bool =
  ## Tab cycles forward, Shift-Tab backward. Returns true when the
  ## event was consumed.
  if ev.kind != evKey or f.ids.len == 0:
    return false
  case ev.key.kind
  of keyTab:
    f.focusNext()
    true
  of keyBackTab:
    f.focusPrev()
    true
  else:
    false
