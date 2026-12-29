## Colors and text styles.
##
## A `Style` is a foreground color, a background color, and a set of
## attributes. Colors can be the terminal default, one of the 16 ANSI
## colors, a 256-color palette index, or a 24-bit RGB value.

type
  ColorKind* = enum
    ckDefault, ckAnsi, ckIndexed, ckRgb

  Color* = object
    case kind*: ColorKind
    of ckDefault:
      discard
    of ckAnsi:
      ansi*: int ## 0..15 (0-7 normal, 8-15 bright)
    of ckIndexed:
      index*: int ## 0..255
    of ckRgb:
      r*, g*, b*: int ## 0..255 each

  Attr* = enum
    attrBold, attrDim, attrItalic, attrUnderline,
    attrReverse, attrStrikethrough

  Style* = object
    fg*: Color
    bg*: Color
    attrs*: set[Attr]

const
  defaultColor* = Color(kind: ckDefault)
  black* = Color(kind: ckAnsi, ansi: 0)
  red* = Color(kind: ckAnsi, ansi: 1)
  green* = Color(kind: ckAnsi, ansi: 2)
  yellow* = Color(kind: ckAnsi, ansi: 3)
  blue* = Color(kind: ckAnsi, ansi: 4)
  magenta* = Color(kind: ckAnsi, ansi: 5)
  cyan* = Color(kind: ckAnsi, ansi: 6)
  white* = Color(kind: ckAnsi, ansi: 7)
  brightBlack* = Color(kind: ckAnsi, ansi: 8)
  brightRed* = Color(kind: ckAnsi, ansi: 9)
  brightGreen* = Color(kind: ckAnsi, ansi: 10)
  brightYellow* = Color(kind: ckAnsi, ansi: 11)
  brightBlue* = Color(kind: ckAnsi, ansi: 12)
  brightMagenta* = Color(kind: ckAnsi, ansi: 13)
  brightCyan* = Color(kind: ckAnsi, ansi: 14)
  brightWhite* = Color(kind: ckAnsi, ansi: 15)

proc rgb*(r, g, b: int): Color =
  ## 24-bit truecolor.
  Color(kind: ckRgb, r: clamp(r, 0, 255), g: clamp(g, 0, 255),
        b: clamp(b, 0, 255))

proc indexed*(i: int): Color =
  ## 256-color palette index.
  Color(kind: ckIndexed, index: clamp(i, 0, 255))

proc style*(fg: Color = defaultColor, bg: Color = defaultColor,
            attrs: set[Attr] = {}): Style =
  Style(fg: fg, bg: bg, attrs: attrs)

proc withFg*(s: Style, fg: Color): Style =
  result = s
  result.fg = fg

proc withBg*(s: Style, bg: Color): Style =
  result = s
  result.bg = bg

proc withAttrs*(s: Style, attrs: set[Attr]): Style =
  result = s
  result.attrs = result.attrs + attrs

proc bold*(s: Style): Style = s.withAttrs({attrBold})
proc dim*(s: Style): Style = s.withAttrs({attrDim})
proc italic*(s: Style): Style = s.withAttrs({attrItalic})
proc underline*(s: Style): Style = s.withAttrs({attrUnderline})
proc reverse*(s: Style): Style = s.withAttrs({attrReverse})
proc strikethrough*(s: Style): Style = s.withAttrs({attrStrikethrough})

proc `==`*(a, b: Color): bool =
  if a.kind != b.kind: return false
  case a.kind
  of ckDefault: true
  of ckAnsi: a.ansi == b.ansi
  of ckIndexed: a.index == b.index
  of ckRgb: a.r == b.r and a.g == b.g and a.b == b.b

proc `==`*(a, b: Style): bool =
  a.fg == b.fg and a.bg == b.bg and a.attrs == b.attrs

proc sgrParams*(s: Style): string =
  ## The SGR parameter list (without the surrounding ESC[ ... m) that
  ## selects exactly this style, assuming a reset was emitted first.
  var parts: seq[string]
  if attrBold in s.attrs: parts.add "1"
  if attrDim in s.attrs: parts.add "2"
  if attrItalic in s.attrs: parts.add "3"
  if attrUnderline in s.attrs: parts.add "4"
  if attrReverse in s.attrs: parts.add "7"
  if attrStrikethrough in s.attrs: parts.add "9"
  case s.fg.kind
  of ckDefault: discard
  of ckAnsi:
    parts.add $(if s.fg.ansi < 8: 30 + s.fg.ansi else: 90 + s.fg.ansi - 8)
  of ckIndexed: parts.add "38;5;" & $s.fg.index
  of ckRgb: parts.add "38;2;" & $s.fg.r & ";" & $s.fg.g & ";" & $s.fg.b
  case s.bg.kind
  of ckDefault: discard
  of ckAnsi:
    parts.add $(if s.bg.ansi < 8: 40 + s.bg.ansi else: 100 + s.bg.ansi - 8)
  of ckIndexed: parts.add "48;5;" & $s.bg.index
  of ckRgb: parts.add "48;2;" & $s.bg.r & ";" & $s.bg.g & ";" & $s.bg.b
  for i, p in parts:
    if i > 0: result.add ';'
    result.add p
