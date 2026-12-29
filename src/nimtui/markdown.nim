## Markdown rendering: a practical subset, styled and wrapped.
##
## ```nim
## var mdState = newMarkdownState()
## # draw:
## f.render(markdown(docSource, theme()), area, mdState)
## # events:
## discard mdState.handleEvent(ev, pageHeight = area.height)
## ```
##
## Supported blocks: `#`–`######` headings, paragraphs, unordered
## and ordered lists (nested by indentation), blockquotes, fenced
## code blocks, horizontal rules, and simple pipe tables with
## alignment. Supported inline: `**bold**`, `*italic*`,
## `***both***`, `__bold__`, `_italic_`, `~~strike~~`,
## `` `code` ``, `[links](url)`, `![images](url)` (rendered as
## their alt text), and `\` escapes. Unclosed markers render
## literally instead of eating the rest of the line.
##
## Not supported (documented, not faked): setext headings, HTML,
## reference links, footnotes, syntax highlighting inside code
## fences, and OSC 8 clickable hyperlinks — link spans carry their
## URL in `MdSpan.link` and render underlined in the accent color,
## but buffer cells have no hyperlink channel yet.
##
## `parseMarkdown` + `wrapMarkdown` are exported and pure, so apps
## can cache or inspect the structure; the widget caches per
## source+width in its state, so rendering every frame is cheap.

import std/strutils
import ./style
import ./theme
import ./layout
import ./buffer
import ./event
import ./unicode_width

type
  MdSpan* = object
    text*: string
    style*: Style
    link*: string ## URL for link spans, "" otherwise

  MdLineKind* = enum
    mdBlank, mdText, mdHeading, mdCode, mdQuote, mdListItem,
    mdRule, mdTable

  MdLine* = object
    kind*: MdLineKind
    level*: int     ## heading level 1..6, else 0
    indent*: int    ## leading cells before the marker/text
    marker*: string ## "•", "1.", "│", or ""
    spans*: seq[MdSpan]

  Markdown* = object
    source*: string
    theme*: Theme

  MarkdownState* = object
    scroll*: int
    cachedSource: string
    cachedWidth: int
    cachedTheme: string
    cachedLines: seq[MdLine]

proc markdown*(source: string, theme: Theme = defaultTheme):
    Markdown =
  Markdown(source: source, theme: theme)

proc newMarkdownState*(): MarkdownState = MarkdownState(scroll: 0)

# ------------------------------------------------------------ inline

proc codeSpanStyle(theme: Theme): Style =
  style(fg = theme.accent, bg = theme.panelBg)

proc linkSpanStyle(theme: Theme, base: Style): Style =
  style(fg = theme.accent, bg = base.bg,
        attrs = base.attrs + {attrUnderline})

proc mergeSpans(spans: seq[MdSpan]): seq[MdSpan] =
  for s in spans:
    if s.text.len == 0:
      continue
    if result.len > 0 and result[^1].style == s.style and
       result[^1].link == s.link:
      result[^1].text.add s.text
    else:
      result.add s

proc parseInline*(s: string, theme: Theme,
                  base: Style): seq[MdSpan] =
  ## Parse inline markdown into styled spans. Exported for tests
  ## and reuse; `base` is the style plain text inherits.
  var spans: seq[MdSpan]
  var plain = ""
  proc flushPlain() =
    if plain.len > 0:
      spans.add MdSpan(text: plain, style: base)
      plain = ""
  var i = 0
  while i < s.len:
    let c = s[i]
    if c == '\\' and i + 1 < s.len and
       s[i + 1] in {'\\', '`', '*', '_', '[', ']', '(', ')', '#',
                    '>', '-', '+', '.', '!', '|', '~'}:
      plain.add s[i + 1]
      i += 2
      continue
    if c == '`':
      let close = s.find('`', i + 1)
      if close > i + 1:
        flushPlain()
        spans.add MdSpan(text: s[i + 1 ..< close],
                         style: codeSpanStyle(theme))
        i = close + 1
        continue
    if c == '!' and i + 1 < s.len and s[i + 1] == '[' or c == '[':
      let start = if c == '!': i + 1 else: i
      let mid = s.find("](", start + 1)
      if mid > start:
        let close = s.find(')', mid + 2)
        if close > mid + 1:
          flushPlain()
          let url = s[mid + 2 ..< close].strip()
          let label = s[start + 1 ..< mid]
          let inner = parseInline(label, theme,
                                  linkSpanStyle(theme, base))
          for span in inner:
            var sp = span
            sp.link = url
            spans.add sp
          i = close + 1
          continue
    var matched = false
    for (marker, attrs) in [("***", {attrBold, attrItalic}),
                            ("**", {attrBold}),
                            ("__", {attrBold}),
                            ("~~", {attrStrikethrough}),
                            ("*", {attrItalic}),
                            ("_", {attrItalic})]:
      if s.continuesWith(marker, i):
        let innerStart = i + marker.len
        let close = s.find(marker, innerStart)
        if close > innerStart:
          flushPlain()
          let innerBase = style(fg = base.fg, bg = base.bg,
                                attrs = base.attrs + attrs)
          spans.add parseInline(s[innerStart ..< close], theme,
                                innerBase)
          i = close + marker.len
          matched = true
        break
    if matched:
      continue
    plain.add c
    i += 1
  flushPlain()
  mergeSpans(spans)

proc spansText*(spans: seq[MdSpan]): string =
  for s in spans:
    result.add s.text

proc spansWidth*(spans: seq[MdSpan]): int =
  for s in spans:
    result += stringWidth(s.text)

# -------------------------------------------------------------- blocks

proc headingStyle(theme: Theme, level: int): Style =
  case level
  of 1:
    style(fg = theme.accent, bg = theme.bg, attrs = {attrBold})
  of 2:
    style(fg = theme.fg, bg = theme.bg, attrs = {attrBold})
  else:
    style(fg = theme.muted, bg = theme.bg,
          attrs = {attrBold, attrItalic})

proc isRuleLine(s: string): bool =
  let t = s.strip().replace(" ", "")
  if t.len < 3:
    return false
  let c = t[0]
  if c notin {'-', '*', '_'}:
    return false
  for ch in t:
    if ch != c:
      return false
  true

proc splitTableRow(s: string): seq[string] =
  var t = s.strip()
  if t.startsWith("|"):
    t = t[1 .. ^1]
  if t.endsWith("|"):
    t = t[0 ..< t.len - 1]
  for cell in t.split('|'):
    result.add cell.strip()

proc isTableSeparator(s: string): bool =
  if '|' notin s and '-' notin s:
    return false
  let cells = splitTableRow(s)
  if cells.len == 0:
    return false
  for cell in cells:
    if cell.len == 0:
      return false
    for ch in cell:
      if ch notin {'-', ':', ' '}:
        return false
    if '-' notin cell:
      return false
  true

proc tableAlignments(s: string): seq[int] =
  ## 0 left, 1 center, 2 right per column.
  for cell in splitTableRow(s):
    let left = cell.startsWith(":")
    let right = cell.endsWith(":")
    result.add(if left and right: 1 elif right: 2 else: 0)

proc padCell(text: string, width, alignKind: int): string =
  let w = stringWidth(text)
  if w >= width:
    return text
  let extra = width - w
  case alignKind
  of 2:
    repeat(" ", extra) & text
  of 1:
    repeat(" ", extra div 2) & text & repeat(" ", extra - extra div 2)
  else:
    text & repeat(" ", extra)

proc parseTable(lines: seq[string], start: int, theme: Theme,
                outLines: var seq[MdLine]): int =
  ## Parse a pipe table starting at `start` (header row; separator
  ## at start+1). Returns the index just past the table.
  let header = splitTableRow(lines[start])
  let aligns = tableAlignments(lines[start + 1])
  var rows: seq[seq[string]]
  var i = start + 2
  while i < lines.len and lines[i].strip().len > 0 and
        '|' in lines[i]:
    rows.add splitTableRow(lines[i])
    i += 1
  let cols = header.len
  var widths = newSeq[int](cols)
  proc cellText(row: seq[string], col: int): string =
    if col >= row.len:
      return ""
    spansText(parseInline(row[col], theme, theme.baseStyle))
  for col in 0 ..< cols:
    widths[col] = stringWidth(cellText(header, col))
    for row in rows:
      widths[col] = max(widths[col], stringWidth(cellText(row, col)))
  proc renderRow(row: seq[string], rowStyle: Style): MdLine =
    var text = ""
    for col in 0 ..< cols:
      if col > 0:
        text.add " │ "
      let a = if col < aligns.len: aligns[col] else: 0
      text.add padCell(cellText(row, col), widths[col], a)
    MdLine(kind: mdTable,
           spans: @[MdSpan(text: text, style: rowStyle)])
  outLines.add renderRow(header, style(fg = theme.fg, bg = theme.bg,
                                       attrs = {attrBold}))
  var sep = ""
  for col in 0 ..< cols:
    if col > 0:
      sep.add "─┼─"
    sep.add repeat("─", widths[col])
  outLines.add MdLine(kind: mdTable, spans: @[MdSpan(
    text: sep, style: theme.mutedStyle)])
  for row in rows:
    outLines.add renderRow(row, theme.baseStyle)
  i

proc listMarker(s: string): tuple[indent: int, marker: string,
                                   rest: string, ok: bool] =
  var i = 0
  while i < s.len and s[i] == ' ':
    i += 1
  let indent = (i div 2) * 2
  if i + 1 < s.len and s[i] in {'-', '*', '+'} and s[i + 1] == ' ':
    return (indent, "•", s[i + 2 .. ^1].strip(), true)
  var j = i
  while j < s.len and s[j].isDigit:
    j += 1
  if j > i and j + 1 < s.len and s[j] in {'.', ')'} and
     s[j + 1] == ' ':
    return (indent, s[i ..< j] & ".", s[j + 2 .. ^1].strip(), true)
  (0, "", s, false)

proc parseMarkdown*(source: string,
                    theme: Theme = defaultTheme): seq[MdLine] =
  ## Parse markdown source into logical lines (unwrapped).
  let lines = source.split('\n')
  var i = 0
  var inFence = false
  while i < lines.len:
    let raw = lines[i]
    let trimmed = raw.strip()
    if trimmed.startsWith("```"):
      inFence = not inFence
      i += 1
      continue
    if inFence:
      result.add MdLine(kind: mdCode, spans: @[MdSpan(
        text: raw,
        style: style(fg = theme.fg, bg = theme.panelBg))])
      i += 1
      continue
    if trimmed.len == 0:
      result.add MdLine(kind: mdBlank)
      i += 1
      continue
    if i + 1 < lines.len and '|' in raw and
       isTableSeparator(lines[i + 1]):
      i = parseTable(lines, i, theme, result)
      continue
    if isRuleLine(raw):
      result.add MdLine(kind: mdRule)
      i += 1
      continue
    var hashes = 0
    while hashes < raw.len and raw[hashes] == '#':
      hashes += 1
    if hashes >= 1 and hashes <= 6 and hashes < raw.len and
       raw[hashes] == ' ':
      let text = raw[hashes + 1 .. ^1].strip()
      result.add MdLine(kind: mdHeading, level: hashes,
        spans: parseInline(text, theme, headingStyle(theme, hashes)))
      i += 1
      continue
    if trimmed.startsWith(">"):
      var text = trimmed[1 .. ^1]
      if text.startsWith(" "):
        text = text[1 .. ^1]
      result.add MdLine(kind: mdQuote, marker: "│",
        spans: parseInline(text, theme,
          style(fg = theme.muted, bg = theme.bg,
                attrs = {attrItalic})))
      i += 1
      continue
    let (indent, marker, rest, isList) = listMarker(raw)
    if isList:
      result.add MdLine(kind: mdListItem, indent: indent,
        marker: marker,
        spans: parseInline(rest, theme, theme.baseStyle))
      i += 1
      continue
    result.add MdLine(kind: mdText,
      spans: parseInline(trimmed, theme, theme.baseStyle))
    i += 1

# --------------------------------------------------------------- wrap

type Word = object
  text: string
  style: Style
  link: string
  width: int

proc tokenize(spans: seq[MdSpan]): seq[Word] =
  ## Split spans into words; spaces attach to the preceding word's
  ## style as their own token so wrapping can drop them at breaks.
  for span in spans:
    var cur = ""
    for ch in span.text:
      if ch == ' ':
        if cur.len > 0:
          result.add Word(text: cur, style: span.style,
                          link: span.link,
                          width: stringWidth(cur))
          cur = ""
        result.add Word(text: " ", style: span.style,
                        link: span.link, width: 1)
      else:
        cur.add ch
    if cur.len > 0:
      result.add Word(text: cur, style: span.style, link: span.link,
                      width: stringWidth(cur))

proc hardBreak(word: Word, width: int): seq[Word] =
  var rest = word.text
  while stringWidth(rest) > width:
    let piece = truncateToWidth(rest, max(width, 1))
    if piece.len == 0:
      break
    result.add Word(text: piece, style: word.style, link: word.link,
                    width: stringWidth(piece))
    rest = rest[piece.len .. ^1]
  if rest.len > 0:
    result.add Word(text: rest, style: word.style, link: word.link,
                    width: stringWidth(rest))

proc wrapLine(line: MdLine, width: int): seq[MdLine] =
  if line.kind in {mdBlank, mdRule, mdCode, mdTable} or width <= 0:
    return @[line]
  let markerWidth = if line.marker.len > 0:
                      stringWidth(line.marker) + 1
                    else: 0
  let avail = max(width - line.indent - markerWidth, 1)
  var words: seq[Word]
  for word in tokenize(line.spans):
    if word.width > avail and word.text != " ":
      words.add hardBreak(word, avail)
    else:
      words.add word
  var cur: seq[MdSpan]
  var curWidth = 0
  var first = true
  var wrapped: seq[MdLine]
  proc emit() =
    var outLine = MdLine(kind: line.kind, level: line.level,
                         spans: mergeSpans(cur))
    if first:
      outLine.indent = line.indent
      outLine.marker = line.marker
    elif line.kind == mdQuote:
      outLine.indent = line.indent
      outLine.marker = line.marker
    else:
      outLine.indent = line.indent + markerWidth
      outLine.marker = ""
    wrapped.add outLine
    cur = @[]
    curWidth = 0
    first = false
  for word in words:
    if word.text == " ":
      if curWidth == 0 or curWidth + 1 > avail:
        continue
      cur.add MdSpan(text: " ", style: word.style, link: word.link)
      curWidth += 1
      continue
    if curWidth + word.width > avail and curWidth > 0:
      # Drop a trailing space token before breaking.
      if cur.len > 0 and cur[^1].text == " ":
        cur.setLen(cur.len - 1)
      emit()
    cur.add MdSpan(text: word.text, style: word.style,
                   link: word.link)
    curWidth += word.width
  if cur.len > 0 or wrapped.len == 0:
    if cur.len > 0 and cur[^1].text == " ":
      cur.setLen(cur.len - 1)
    emit()
  wrapped

proc wrapMarkdown*(lines: seq[MdLine], width: int): seq[MdLine] =
  ## Wrap logical lines to `width` cells, preserving span styles.
  ## Code and table lines are not wrapped (rendering clips them).
  for line in lines:
    result.add wrapLine(line, width)

proc markdownLines*(w: Markdown, width: int): seq[MdLine] =
  ## Parsed + wrapped lines for `width`, without caching.
  wrapMarkdown(parseMarkdown(w.source, w.theme), width)

# ------------------------------------------------------------ widget

proc handleEvent*(s: var MarkdownState, ev: Event,
                  pageHeight: int = 10): bool =
  ## ↑/↓/j/k scroll a line, PgUp/PgDn a page, Home/End jump,
  ## mouse wheel scrolls. Scroll is clamped at render time.
  if ev.kind == evMouse:
    case ev.mouse.kind
    of mouseWheelDown:
      s.scroll += 3
      return true
    of mouseWheelUp:
      s.scroll = max(s.scroll - 3, 0)
      return true
    else:
      return false
  if ev.kind != evKey:
    return false
  case ev.key.kind
  of keyDown:
    s.scroll += 1
    true
  of keyUp:
    s.scroll = max(s.scroll - 1, 0)
    true
  of keyPageDown:
    s.scroll += max(pageHeight, 1)
    true
  of keyPageUp:
    s.scroll = max(s.scroll - max(pageHeight, 1), 0)
    true
  of keyHome:
    s.scroll = 0
    true
  of keyEnd:
    s.scroll = int.high div 2 # clamped in render
    true
  of keyChar:
    if ev.isChar('j'):
      s.scroll += 1
      true
    elif ev.isChar('k'):
      s.scroll = max(s.scroll - 1, 0)
      true
    elif ev.isChar('g'):
      s.scroll = 0
      true
    elif ev.isChar('G'):
      s.scroll = int.high div 2
      true
    else:
      false
  else:
    false

proc render*(w: Markdown, buf: var Buffer, area: Rect,
             state: var MarkdownState) =
  if area.isEmpty:
    return
  if state.cachedSource != w.source or
     state.cachedWidth != area.width or
     state.cachedTheme != w.theme.name:
    state.cachedLines = w.markdownLines(area.width)
    state.cachedSource = w.source
    state.cachedWidth = area.width
    state.cachedTheme = w.theme.name
  let lines = state.cachedLines
  let maxScroll = max(lines.len - area.height, 0)
  state.scroll = clamp(state.scroll, 0, maxScroll)
  buf.setStyle(area, w.theme.baseStyle)
  for row in 0 ..< area.height:
    let idx = state.scroll + row
    if idx >= lines.len:
      break
    let line = lines[idx]
    let y = area.y + row
    case line.kind
    of mdBlank:
      discard
    of mdRule:
      discard buf.setString(area.x, y, repeat("─", area.width),
                            w.theme.mutedStyle, area.width)
    of mdCode:
      buf.setStyle(rect(area.x, y, area.width, 1),
                   style(fg = w.theme.fg, bg = w.theme.panelBg))
      var x = area.x + 1
      for span in line.spans:
        x = buf.setString(x, y, span.text, span.style,
                          max(area.right - x, 0))
    else:
      var x = area.x + line.indent
      if line.marker.len > 0:
        let markerStyle = if line.kind == mdQuote:
                            style(fg = w.theme.accent,
                                  bg = w.theme.bg)
                          else:
                            style(fg = w.theme.accent,
                                  bg = w.theme.bg,
                                  attrs = {attrBold})
        x = buf.setString(x, y, line.marker, markerStyle,
                          max(area.right - x, 0)) + 1
      for span in line.spans:
        if x >= area.right:
          break
        x = buf.setString(x, y, span.text, span.style,
                          area.right - x)
