## Calendar: a month-view date picker.
##
## ```nim
## var cal = newCalendarState()        # selected = today
## # draw (needs 21×8 cells):
## f.render(calendar(theme()), area, cal, focused = true)
## # events:
## if cal.handleEvent(calendar(theme()), ev) and cal.confirmed:
##   echo "picked ", cal.selected
## ```
##
## ←/→ move a day, ↑/↓ a week, PgUp/PgDn a month, [ and ] a year,
## `t` jumps back to today, Enter confirms (sets `confirmed` and
## `chosen`). The displayed month follows the selection. Days from
## adjacent months are shown dimmed so the grid is always 6 rows.
## `today` is injectable in the state, which keeps tests and
## screenshots deterministic.
##
## Date math is pure (days-from-civil), no timezone surprises;
## only `todayDate()` reads the local clock.

import std/strutils
import std/times
import ./style
import ./theme
import ./layout
import ./buffer
import ./event
import ./unicode_width

type
  CalDate* = object
    year*: int
    month*: int ## 1..12
    day*: int   ## 1..31

  Calendar* = object
    firstWeekday*: int ## 0 = Monday (default) .. 6 = Sunday
    style*: Style
    headerStyle*: Style
    weekdayStyle*: Style
    adjacentStyle*: Style ## days of neighbouring months
    todayStyle*: Style
    selectedStyle*: Style
    focusedStyle*: Style  ## header while focused

  CalendarState* = object
    selected*: CalDate
    viewYear*: int
    viewMonth*: int
    today*: CalDate
    confirmed*: bool  ## Enter was pressed; app may reset it
    chosen*: CalDate  ## the date Enter confirmed

const monthNames = ["January", "February", "March", "April", "May",
                    "June", "July", "August", "September", "October",
                    "November", "December"]
const weekdayNames = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

proc calDate*(year, month, day: int): CalDate =
  CalDate(year: year, month: month, day: day)

proc `$`*(d: CalDate): string =
  ## ISO form, e.g. `2026-12-28`.
  $d.year & "-" & align($d.month, 2, '0') & "-" &
    align($d.day, 2, '0')

proc `==`*(a, b: CalDate): bool =
  a.year == b.year and a.month == b.month and a.day == b.day

proc isLeapYear*(year: int): bool =
  (year mod 4 == 0 and year mod 100 != 0) or year mod 400 == 0

proc daysInMonth*(year, month: int): int =
  case month
  of 1, 3, 5, 7, 8, 10, 12: 31
  of 4, 6, 9, 11: 30
  of 2: (if isLeapYear(year): 29 else: 28)
  else: 30

proc daysFromCivil(y0, m, d: int): int =
  ## Days since 1970-01-01 (Howard Hinnant's algorithm).
  let y = if m <= 2: y0 - 1 else: y0
  let era = (if y >= 0: y else: y - 399) div 400
  let yoe = y - era * 400
  let mp = (m + 9) mod 12
  let doy = (153 * mp + 2) div 5 + d - 1
  let doe = yoe * 365 + yoe div 4 - yoe div 100 + doy
  era * 146097 + doe - 719468

proc civilFromDays(z0: int): CalDate =
  let z = z0 + 719468
  let era = (if z >= 0: z else: z - 146096) div 146097
  let doe = z - era * 146097
  let yoe = (doe - doe div 1460 + doe div 36524 - doe div 146096) div 365
  let y = yoe + era * 400
  let doy = doe - (365 * yoe + yoe div 4 - yoe div 100)
  let mp = (5 * doy + 2) div 153
  let d = doy - (153 * mp + 2) div 5 + 1
  let m = if mp < 10: mp + 3 else: mp - 9
  calDate(if m <= 2: y + 1 else: y, m, d)

proc dayOfWeek*(d: CalDate): int =
  ## 0 = Monday .. 6 = Sunday. (1970-01-01 was a Thursday.)
  let days = daysFromCivil(d.year, d.month, d.day)
  ((days + 3) mod 7 + 7) mod 7

proc addDays*(d: CalDate, n: int): CalDate =
  civilFromDays(daysFromCivil(d.year, d.month, d.day) + n)

proc addMonths*(d: CalDate, n: int): CalDate =
  ## Move `n` months, clamping the day to the target month
  ## (Jan 31 + 1 month = Feb 28/29).
  let total = d.year * 12 + (d.month - 1) + n
  let year = total div 12
  let month = total mod 12 + 1
  calDate(year, month, min(d.day, daysInMonth(year, month)))

proc todayDate*(): CalDate =
  let t = now()
  calDate(t.year, ord(t.month), t.monthday)

proc calendar*(firstWeekday: int = 0,
               style: Style = style(),
               headerStyle: Style = style(attrs = {attrBold}),
               weekdayStyle: Style = style(fg = brightBlack),
               adjacentStyle: Style = style(fg = brightBlack,
                                            attrs = {attrDim}),
               todayStyle: Style = style(fg = cyan,
                                         attrs = {attrBold,
                                                  attrUnderline}),
               selectedStyle: Style = style(attrs = {attrReverse,
                                                     attrBold}),
               focusedStyle: Style = style(attrs = {attrBold})):
    Calendar =
  Calendar(firstWeekday: ((firstWeekday mod 7) + 7) mod 7,
           style: style, headerStyle: headerStyle,
           weekdayStyle: weekdayStyle, adjacentStyle: adjacentStyle,
           todayStyle: todayStyle, selectedStyle: selectedStyle,
           focusedStyle: focusedStyle)

proc calendar*(theme: Theme, firstWeekday: int = 0): Calendar =
  Calendar(
    firstWeekday: ((firstWeekday mod 7) + 7) mod 7,
    style: theme.baseStyle,
    headerStyle: style(fg = theme.fg, bg = theme.bg,
                       attrs = {attrBold}),
    weekdayStyle: theme.mutedStyle,
    adjacentStyle: style(fg = theme.muted, bg = theme.bg,
                         attrs = {attrDim}),
    todayStyle: style(fg = theme.accent, bg = theme.bg,
                      attrs = {attrBold, attrUnderline}),
    selectedStyle: theme.selectionStyle,
    focusedStyle: style(fg = theme.accent, bg = theme.bg,
                        attrs = {attrBold}))

proc newCalendarState*(selected: CalDate = todayDate(),
                       today: CalDate = todayDate()):
    CalendarState =
  CalendarState(selected: selected, viewYear: selected.year,
                viewMonth: selected.month, today: today,
                confirmed: false, chosen: selected)

proc syncView(s: var CalendarState) =
  s.viewYear = s.selected.year
  s.viewMonth = s.selected.month

proc selectDate*(s: var CalendarState, d: CalDate) =
  s.selected = d
  s.syncView()

proc handleEvent*(s: var CalendarState, w: Calendar,
                  ev: Event): bool =
  ## ←/→ day, ↑/↓ week, PgUp/PgDn month, [ ] year, t today,
  ## Enter confirms. Tab/Esc are left for the app.
  discard w
  if ev.kind != evKey:
    return false
  case ev.key.kind
  of keyLeft:
    s.selectDate(s.selected.addDays(-1))
    true
  of keyRight:
    s.selectDate(s.selected.addDays(1))
    true
  of keyUp:
    s.selectDate(s.selected.addDays(-7))
    true
  of keyDown:
    s.selectDate(s.selected.addDays(7))
    true
  of keyPageUp:
    s.selectDate(s.selected.addMonths(-1))
    true
  of keyPageDown:
    s.selectDate(s.selected.addMonths(1))
    true
  of keyEnter:
    s.confirmed = true
    s.chosen = s.selected
    true
  of keyChar:
    if ev.isChar('['):
      s.selectDate(s.selected.addMonths(-12))
      true
    elif ev.isChar(']'):
      s.selectDate(s.selected.addMonths(12))
      true
    elif ev.isChar('t'):
      s.selectDate(s.today)
      true
    elif ev.isChar('h'):
      s.selectDate(s.selected.addDays(-1))
      true
    elif ev.isChar('l'):
      s.selectDate(s.selected.addDays(1))
      true
    elif ev.isChar('k'):
      s.selectDate(s.selected.addDays(-7))
      true
    elif ev.isChar('j'):
      s.selectDate(s.selected.addDays(7))
      true
    else:
      false
  else:
    false

proc handleClick*(s: var CalendarState, w: Calendar, area: Rect,
                  ev: Event): bool =
  ## Click a day cell to select it; double-purpose: clicking the
  ## already-selected day confirms it.
  if ev.kind != evMouse or ev.mouse.kind != mousePress or
     ev.mouse.button != btnLeft:
    return false
  let gridY = area.y + 2
  if ev.mouse.y < gridY or ev.mouse.y >= gridY + 6:
    return false
  let col = (ev.mouse.x - area.x) div 3
  if col < 0 or col > 6 or ev.mouse.x < area.x:
    return false
  let first = calDate(s.viewYear, s.viewMonth, 1)
  let lead = (first.dayOfWeek - w.firstWeekday + 7) mod 7
  let offset = (ev.mouse.y - gridY) * 7 + col - lead
  let clicked = first.addDays(offset)
  if clicked == s.selected:
    s.confirmed = true
    s.chosen = clicked
  else:
    s.selectDate(clicked)
  true

proc calendarSize*(): tuple[width, height: int] =
  ## Cells the month grid needs: 7 columns × 3, header + weekday
  ## row + 6 week rows.
  (21, 8)

proc render*(w: Calendar, buf: var Buffer, area: Rect,
             state: CalendarState, focused: bool = false) =
  if area.isEmpty:
    return
  buf.setStyle(rect(area.x, area.y, min(area.width, 21),
                    min(area.height, 8)), w.style)
  # Header: "December 2026", centered over the 21-cell grid.
  let title = monthNames[state.viewMonth - 1] & " " & $state.viewYear
  let titleX = area.x + max((21 - stringWidth(title)) div 2, 0)
  discard buf.setString(titleX, area.y, title,
                        if focused: w.focusedStyle
                        else: w.headerStyle,
                        max(area.right - titleX, 0))
  if area.height < 2:
    return
  # Weekday header.
  for col in 0 ..< 7:
    let name = weekdayNames[(w.firstWeekday + col) mod 7]
    discard buf.setString(area.x + col * 3 + 1, area.y + 1, name,
                          w.weekdayStyle, 2)
  # Day grid: always 6 rows, adjacent-month days dimmed.
  let first = calDate(state.viewYear, state.viewMonth, 1)
  let lead = (first.dayOfWeek - w.firstWeekday + 7) mod 7
  let start = first.addDays(-lead)
  for row in 0 ..< 6:
    let y = area.y + 2 + row
    if y >= area.bottom:
      break
    for col in 0 ..< 7:
      let d = start.addDays(row * 7 + col)
      let x = area.x + col * 3
      if x + 2 > area.right:
        continue
      var cellStyle = w.style
      if d.month != state.viewMonth:
        cellStyle = w.adjacentStyle
      if d == state.today:
        cellStyle = w.todayStyle
      if d == state.selected:
        cellStyle = w.selectedStyle
      let text = align($d.day, 2)
      buf.setStyle(rect(x, y, 3, 1), cellStyle)
      discard buf.setString(x + 1, y, text, cellStyle, 2)
