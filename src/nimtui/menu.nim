## Menubar with dropdown menus.
##
## The app owns a `MenuBarState`. Open it with `openMenu(state, 0)`
## (bind it to F10, Alt-M, or a click), then forward events:
## ←/→ switch menus, ↑/↓ move (separators and disabled items are
## skipped), Enter chooses, Esc closes. After `handleEvent`, check
## `state.chosenMenu` / `state.chosenItem` (-1 = nothing chosen);
## choosing closes the menu automatically.
##
## ```nim
## let bar = menuBar(@[
##   menu("File", @[menuItem("New", "Ctrl-N"), menuSeparator(),
##                  menuItem("Quit", "q")]),
##   menu("Edit", @[menuItem("Undo", "Ctrl-Z")])], theme = theme)
## f.render(bar, area, menuState) # renders bar + open dropdown
## ```

import ./style
import ./theme
import ./layout
import ./buffer
import ./event
import ./unicode_width

type
  MenuItem* = object
    label*: string
    shortcut*: string
    enabled*: bool
    separator*: bool

  Menu* = object
    title*: string
    items*: seq[MenuItem]

  MenuBar* = object
    menus*: seq[Menu]
    theme*: Theme
    style*: Style
    highlightStyle*: Style
    dropdownStyle*: Style
    disabledStyle*: Style

  MenuBarState* = object
    openIndex*: int ## -1 = closed
    selected*: int ## item index in the open menu
    chosenMenu*: int
    chosenItem*: int

proc menuItem*(label: string, shortcut: string = "",
               enabled: bool = true): MenuItem =
  MenuItem(label: label, shortcut: shortcut, enabled: enabled)

proc menuSeparator*(): MenuItem =
  MenuItem(separator: true)

proc menu*(title: string, items: seq[MenuItem]): Menu =
  Menu(title: title, items: items)

proc menuBar*(menus: seq[Menu], theme: Theme = defaultTheme,
              style: Style = style(),
              highlightStyle: Style = style()): MenuBar =
  MenuBar(menus: menus, theme: theme,
          style: if style == Style(): theme.panelStyle else: style,
          highlightStyle: if highlightStyle == Style():
                            theme.selectionStyle
                          else: highlightStyle,
          dropdownStyle: theme.panelStyle,
          disabledStyle: style(fg = theme.muted, bg = theme.panelBg))

proc newMenuBarState*(): MenuBarState =
  MenuBarState(openIndex: -1, selected: 0,
               chosenMenu: -1, chosenItem: -1)

proc isOpen*(s: MenuBarState): bool = s.openIndex >= 0

proc firstEnabled(m: Menu): int =
  for i, item in m.items:
    if item.enabled and not item.separator:
      return i
  0

proc openMenu*(s: var MenuBarState, bar: MenuBar, index: int = 0) =
  if bar.menus.len == 0: return
  s.openIndex = clamp(index, 0, bar.menus.len - 1)
  s.selected = firstEnabled(bar.menus[s.openIndex])
  s.chosenMenu = -1
  s.chosenItem = -1

proc closeMenu*(s: var MenuBarState) =
  s.openIndex = -1

proc moveSelection(s: var MenuBarState, bar: MenuBar, dir: int) =
  let items = bar.menus[s.openIndex].items
  if items.len == 0: return
  var i = s.selected
  for _ in 0 ..< items.len:
    i = (i + dir + items.len) mod items.len
    if items[i].enabled and not items[i].separator:
      s.selected = i
      return

proc handleEvent*(s: var MenuBarState, bar: MenuBar,
                  ev: Event): bool =
  ## Returns true when consumed. Only active while a menu is open,
  ## except mouse clicks on the bar titles, which open that menu
  ## (the app must tell the state where the bar was drawn via
  ## `barArea` — see `handleClick`).
  if not s.isOpen or bar.menus.len == 0:
    return false
  if ev.kind == evMouse:
    if ev.mouse.kind == mousePress and ev.mouse.button == btnLeft:
      # Clicks are resolved by handleClick, which knows geometry.
      return false
    return true
  if ev.kind != evKey:
    return false
  case ev.key.kind
  of keyEsc:
    s.closeMenu()
  of keyLeft:
    s.openIndex = (s.openIndex - 1 + bar.menus.len) mod bar.menus.len
    s.selected = firstEnabled(bar.menus[s.openIndex])
  of keyRight:
    s.openIndex = (s.openIndex + 1) mod bar.menus.len
    s.selected = firstEnabled(bar.menus[s.openIndex])
  of keyDown:
    s.moveSelection(bar, 1)
  of keyUp:
    s.moveSelection(bar, -1)
  of keyHome:
    s.selected = firstEnabled(bar.menus[s.openIndex])
  of keyEnter:
    let item = bar.menus[s.openIndex].items[s.selected]
    if item.enabled and not item.separator:
      s.chosenMenu = s.openIndex
      s.chosenItem = s.selected
      s.closeMenu()
  of keyChar:
    if ev.isChar('j'):
      s.moveSelection(bar, 1)
    elif ev.isChar('k'):
      s.moveSelection(bar, -1)
    elif ev.isChar('h'):
      s.openIndex = (s.openIndex - 1 + bar.menus.len) mod bar.menus.len
      s.selected = firstEnabled(bar.menus[s.openIndex])
    elif ev.isChar('l'):
      s.openIndex = (s.openIndex + 1) mod bar.menus.len
      s.selected = firstEnabled(bar.menus[s.openIndex])
    else:
      return false
  else:
    return false
  true

proc titleRects*(bar: MenuBar, area: Rect): seq[Rect] =
  ## Where each menu title sits inside the bar row.
  var x = area.x
  for m in bar.menus:
    let w = stringWidth(m.title) + 2
    result.add rect(x, area.y, w, 1)
    x += w

proc dropdownRect*(bar: MenuBar, area: Rect, index: int): Rect =
  ## The dropdown rect for menu `index`, drawn below the bar.
  ## `area` is the full frame area the bar row sits in (bar at its
  ## top row); height is clamped to the area.
  let titles = bar.titleRects(area)
  if index < 0 or index >= bar.menus.len:
    return rect(area.x, area.y + 1, 0, 0)
  var w = stringWidth(bar.menus[index].title) + 2
  for item in bar.menus[index].items:
    if item.separator: continue
    var iw = stringWidth(item.label) + 4
    if item.shortcut.len > 0:
      iw += stringWidth(item.shortcut) + 2
    w = max(w, iw)
  let h = bar.menus[index].items.len + 2
  let x = min(titles[index].x, max(area.right - w, area.x))
  rect(x, area.y + 1, min(w, area.width),
       min(h, max(area.height - 1, 0)))

proc handleClick*(s: var MenuBarState, bar: MenuBar, area: Rect,
                  ev: Event): bool =
  ## Mouse support: click a title to open/close, click an item to
  ## choose it, click elsewhere to close. `area` must be the same
  ## rect passed to render. Returns true when consumed.
  if ev.kind != evMouse or ev.mouse.kind != mousePress or
     ev.mouse.button != btnLeft:
    return false
  let titles = bar.titleRects(area)
  for i, tr in titles:
    if tr.contains(ev.mouse.x, ev.mouse.y):
      if s.openIndex == i:
        s.closeMenu()
      else:
        s.openMenu(bar, i)
      return true
  if s.isOpen:
    let dd = bar.dropdownRect(area, s.openIndex)
    if dd.contains(ev.mouse.x, ev.mouse.y):
      let idx = ev.mouse.y - dd.y - 1
      let items = bar.menus[s.openIndex].items
      if idx >= 0 and idx < items.len and items[idx].enabled and
         not items[idx].separator:
        s.chosenMenu = s.openIndex
        s.chosenItem = idx
        s.closeMenu()
      return true
    s.closeMenu()
    return true
  false

proc render*(bar: MenuBar, buf: var Buffer, area: Rect,
             state: var MenuBarState) =
  ## Draw the bar row at `area.y` and, when open, the dropdown
  ## below it. Pass the full frame area so the dropdown has room;
  ## the bar itself only occupies the first row.
  if area.isEmpty: return
  buf.setStyle(rect(area.x, area.y, area.width, 1), bar.style)
  buf.fillRect(rect(area.x, area.y, area.width, 1), " ", bar.style)
  let titles = bar.titleRects(area)
  for i, m in bar.menus:
    let st = if i == state.openIndex: bar.highlightStyle
             else: bar.style
    buf.setStyle(titles[i], st)
    buf.fillRect(titles[i], " ", st)
    discard buf.setString(titles[i].x + 1, area.y, m.title, st,
                          titles[i].width - 1)
  if not state.isOpen or state.openIndex >= bar.menus.len:
    return
  let dd = bar.dropdownRect(area, state.openIndex)
  if dd.isEmpty: return
  let border = style(fg = bar.theme.border, bg = bar.theme.panelBg)
  buf.fillRect(dd, " ", bar.dropdownStyle)
  # Border
  for x in dd.x ..< dd.right:
    buf.setCell(x, dd.y, "─", border)
    buf.setCell(x, dd.bottom - 1, "─", border)
  for y in dd.y ..< dd.bottom:
    buf.setCell(dd.x, y, "│", border)
    buf.setCell(dd.right - 1, y, "│", border)
  buf.setCell(dd.x, dd.y, "┌", border)
  buf.setCell(dd.right - 1, dd.y, "┐", border)
  buf.setCell(dd.x, dd.bottom - 1, "└", border)
  buf.setCell(dd.right - 1, dd.bottom - 1, "┘", border)
  let items = bar.menus[state.openIndex].items
  for i, item in items:
    let y = dd.y + 1 + i
    if y >= dd.bottom - 1: break
    if item.separator:
      for x in dd.x + 1 ..< dd.right - 1:
        buf.setCell(x, y, "─", border)
      continue
    let selected = i == state.selected
    let st = if selected: bar.highlightStyle
             elif not item.enabled: bar.disabledStyle
             else: bar.dropdownStyle
    if selected:
      buf.fillRect(rect(dd.x + 1, y, max(dd.width - 2, 0), 1), " ", st)
    discard buf.setString(dd.x + 2, y, item.label, st,
                          max(dd.width - 4, 0))
    if item.shortcut.len > 0:
      let sw = stringWidth(item.shortcut)
      discard buf.setString(dd.right - 2 - sw, y, item.shortcut,
                            if selected: st else: bar.disabledStyle,
                            sw)
