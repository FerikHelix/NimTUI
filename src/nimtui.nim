## NimTUI — an immediate-mode terminal UI library for Nim.
##
## Describe your UI as a function of your application state, redraw
## it every frame, and NimTUI diffs the result against the previous
## frame so only changed cells reach the terminal.
##
## ```nim
## import nimtui
##
## var app = newApp()
## app.run(
##   draw = proc(f: var Frame) =
##     let rows = f.area.split(vertical, [length(3), fill(), length(1)])
##     f.render(blk(title = " NimTUI "), rows[0])
##     f.render(paragraph("hello, terminal"), rows[1])
##     f.render(paragraph("q: quit"), rows[2]),
##   onEvent = proc(ev: Event): bool =
##     not ev.isChar('q'))
## ```

import nimtui/style
import nimtui/theme
import nimtui/unicode_width
import nimtui/layout
import nimtui/buffer
import nimtui/event
import nimtui/backend
import nimtui/widgets
import nimtui/focus
import nimtui/input
import nimtui/tree
import nimtui/menu
import nimtui/overlay
import nimtui/chart
import nimtui/controls
import nimtui/clipboard
import nimtui/slider
import nimtui/calendar
import nimtui/markdown
import nimtui/image
import nimtui/app

export style, theme, unicode_width, layout, buffer, event, backend,
       widgets, focus, input, tree, menu, overlay, chart, controls,
       clipboard, slider, calendar, markdown, image, app
