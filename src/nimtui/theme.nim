## Semantic color themes.
##
## A `Theme` names colors by role (background, accent, border,
## selection, ...) instead of by value, so an app can restyle every
## widget by swapping one value. Built-in themes: `darkTheme`
## (also `defaultTheme`), `lightTheme`, `highContrastTheme`, and
## `draculaTheme`. Make your own by copying one and changing fields:
##
## ```nim
## var myTheme = darkTheme
## myTheme.accent = rgb(255, 120, 180)
## ```
##
## Apply a theme by passing it to the theme-aware widget
## constructors — `blk(theme, title = ...)`,
## `paragraph(text, theme)`, `list(items, theme)`, `table(h, r,
## theme)`, `tabs(titles, theme)`, `gauge(ratio, theme)`,
## `scrollbar(dir, len, pos, view, theme)`, and the v0.2 widgets
## (`input`, `textarea`, `tree`, `menuBar`, `commandPalette`,
## `modal`, `toasts`) which all accept `theme = ...` — or by using
## the style helpers (`theme.baseStyle`, `theme.selectionStyle`,
## ...) in your own draw code. The plain v0.1 constructors keep
## working unchanged.

import ./style

type
  Theme* = object
    name*: string
    bg*: Color ## app background
    panelBg*: Color ## raised surfaces (header, modal, palette)
    fg*: Color ## main text
    muted*: Color ## secondary text
    accent*: Color ## highlights, focused borders, links
    accentFg*: Color ## text drawn on top of `accent`
    border*: Color ## unfocused borders
    selectionBg*: Color
    selectionFg*: Color
    inputBg*: Color
    success*: Color
    warning*: Color
    error*: Color
    info*: Color

const darkTheme* = Theme(
  name: "dark",
  bg: rgb(16, 19, 27), panelBg: rgb(24, 28, 38),
  fg: rgb(220, 228, 240), muted: rgb(130, 140, 160),
  accent: rgb(0, 200, 255), accentFg: rgb(8, 20, 28),
  border: rgb(70, 84, 110),
  selectionBg: rgb(0, 200, 255), selectionFg: rgb(8, 20, 28),
  inputBg: rgb(30, 36, 50),
  success: rgb(120, 230, 140), warning: rgb(255, 180, 80),
  error: rgb(255, 100, 110), info: rgb(0, 200, 255))

const defaultTheme* = darkTheme

const lightTheme* = Theme(
  name: "light",
  bg: rgb(244, 246, 250), panelBg: rgb(232, 236, 244),
  fg: rgb(30, 38, 54), muted: rgb(100, 112, 134),
  accent: rgb(0, 110, 200), accentFg: rgb(255, 255, 255),
  border: rgb(170, 182, 202),
  selectionBg: rgb(0, 110, 200), selectionFg: rgb(255, 255, 255),
  inputBg: rgb(255, 255, 255),
  success: rgb(20, 140, 60), warning: rgb(190, 110, 0),
  error: rgb(200, 30, 45), info: rgb(0, 110, 200))

const highContrastTheme* = Theme(
  name: "high-contrast",
  bg: rgb(0, 0, 0), panelBg: rgb(0, 0, 0),
  fg: rgb(255, 255, 255), muted: rgb(200, 200, 200),
  accent: rgb(255, 255, 0), accentFg: rgb(0, 0, 0),
  border: rgb(255, 255, 255),
  selectionBg: rgb(255, 255, 0), selectionFg: rgb(0, 0, 0),
  inputBg: rgb(0, 0, 0),
  success: rgb(0, 255, 0), warning: rgb(255, 200, 0),
  error: rgb(255, 60, 60), info: rgb(0, 255, 255))

const draculaTheme* = Theme(
  name: "dracula",
  bg: rgb(40, 42, 54), panelBg: rgb(52, 55, 70),
  fg: rgb(248, 248, 242), muted: rgb(98, 114, 164),
  accent: rgb(189, 147, 249), accentFg: rgb(40, 42, 54),
  border: rgb(98, 114, 164),
  selectionBg: rgb(189, 147, 249), selectionFg: rgb(40, 42, 54),
  inputBg: rgb(52, 55, 70),
  success: rgb(80, 250, 123), warning: rgb(241, 250, 140),
  error: rgb(255, 85, 85), info: rgb(139, 233, 253))

const builtinThemes* = [darkTheme, lightTheme, highContrastTheme,
                        draculaTheme]

# ---------------------------------------------------------- style helpers

proc baseStyle*(t: Theme): Style = style(fg = t.fg, bg = t.bg)
proc panelStyle*(t: Theme): Style = style(fg = t.fg, bg = t.panelBg)
proc mutedStyle*(t: Theme): Style = style(fg = t.muted, bg = t.bg)
proc accentStyle*(t: Theme): Style = style(fg = t.accent, bg = t.bg)
proc borderStyle*(t: Theme, focused: bool = false): Style =
  style(fg = if focused: t.accent else: t.border, bg = t.bg)
proc titleStyle*(t: Theme, focused: bool = false): Style =
  style(fg = if focused: t.accent else: t.fg, bg = t.bg,
        attrs = {attrBold})
proc selectionStyle*(t: Theme): Style =
  style(fg = t.selectionFg, bg = t.selectionBg, attrs = {attrBold})
proc inputStyle*(t: Theme, focused: bool = false): Style =
  # Focus is shown by the caret and prompt color; the field colors
  # stay the same so text does not shift while tabbing.
  discard focused
  style(fg = t.fg, bg = t.inputBg)
proc placeholderStyle*(t: Theme): Style =
  style(fg = t.muted, bg = t.inputBg, attrs = {attrItalic})
