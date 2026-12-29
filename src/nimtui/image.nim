## Terminal images: half-block rendering plus Kitty, Sixel, and
## iTerm2 protocol encoders.
##
## Honest scope: NimTUI does **not** decode PNG/JPEG/etc. The app
## supplies pixels (`PixelBuffer`, RGBA) for the half-block, Kitty,
## and Sixel paths, or already-encoded file bytes for iTerm2.
## Decoding is the app's job (any image library, or procedural
## generation like the gallery does).
##
## ```nim
## var img = newPixelBuffer(64, 64)
## img.setPixel(10, 10, rgba(255, 0, 0))
##
## # Works in every truecolor terminal, drawn into the frame:
## f.render(halfBlockImage(img), area)
##
## # Native protocols are queued side effects, like OSC 52 —
## # call from an event handler, never from draw:
## discard app.displayImage(img, area)          # detected protocol
## discard app.displayImage(img, area, imgKitty)
## app.deleteImages()                            # Kitty cleanup
## ```
##
## The half-block path is visually verified (it is just cells).
## Kitty/Sixel/iTerm2 sequences are byte-level unit-tested, but
## were not visually verified on a supporting terminal from the
## development environment — treat them as implemented-to-spec,
## not proven-on-hardware. Protocol detection reads environment
## variables only; there is no capability query/response probing
## yet, and inside tmux/Zellij the sequences may need passthrough
## configuration. Reserve blank cells where a native image sits:
## the diff renderer does not know the image is there, and
## redrawing those cells can erase it.

import std/base64
import std/math
import std/os
import std/strutils
import std/tables
import ./style
import ./layout
import ./buffer

type
  Rgba* = object
    r*, g*, b*, a*: uint8

  PixelBuffer* = object
    width*: int
    height*: int
    pixels*: seq[Rgba] ## row-major, width*height entries

  ImageProtocol* = enum
    imgHalfBlock, imgKitty, imgSixel, imgIterm2

  HalfBlockImage* = object
    image*: PixelBuffer
    background*: Color ## transparent pixels blend over this

  ImageQueue* = ref object
    ## Pending native-image sequences. `App` owns one;
    ## `displayImage` enqueues, the app loop drains after each
    ## event batch (same pattern as the OSC 52 clipboard queue).
    pending: seq[string]

proc rgba*(r, g, b: int, a: int = 255): Rgba =
  Rgba(r: uint8(clamp(r, 0, 255)), g: uint8(clamp(g, 0, 255)),
       b: uint8(clamp(b, 0, 255)), a: uint8(clamp(a, 0, 255)))

proc newPixelBuffer*(width, height: int,
                     fill: Rgba = rgba(0, 0, 0, 0)): PixelBuffer =
  result = PixelBuffer(width: max(width, 0), height: max(height, 0))
  result.pixels = newSeq[Rgba](result.width * result.height)
  for i in 0 ..< result.pixels.len:
    result.pixels[i] = fill

proc pixelAt*(img: PixelBuffer, x, y: int): Rgba =
  if x < 0 or y < 0 or x >= img.width or y >= img.height:
    return rgba(0, 0, 0, 0)
  img.pixels[y * img.width + x]

proc setPixel*(img: var PixelBuffer, x, y: int, px: Rgba) =
  if x >= 0 and y >= 0 and x < img.width and y < img.height:
    img.pixels[y * img.width + x] = px

proc pixelBufferFromRgba*(width, height: int,
                          bytes: openArray[uint8]): PixelBuffer =
  ## Build from raw RGBA bytes (4 per pixel, row-major). Missing
  ## bytes become transparent black.
  result = newPixelBuffer(width, height)
  for i in 0 ..< result.pixels.len:
    let o = i * 4
    if o + 3 < bytes.len:
      result.pixels[i] = Rgba(r: bytes[o], g: bytes[o + 1],
                              b: bytes[o + 2], a: bytes[o + 3])

proc rgbaBytes*(img: PixelBuffer): string =
  result = newString(img.pixels.len * 4)
  for i, px in img.pixels:
    result[i * 4] = char(px.r)
    result[i * 4 + 1] = char(px.g)
    result[i * 4 + 2] = char(px.b)
    result[i * 4 + 3] = char(px.a)

proc downscale*(img: PixelBuffer, targetW, targetH: int):
    PixelBuffer =
  ## Box-average downscale (also works as nearest-ish upscale).
  ## Alpha is averaged with the colors, so semi-transparent edges
  ## keep their coverage.
  if targetW <= 0 or targetH <= 0 or img.width == 0 or
     img.height == 0:
    return newPixelBuffer(max(targetW, 0), max(targetH, 0))
  result = newPixelBuffer(targetW, targetH)
  for ty in 0 ..< targetH:
    let y0 = ty * img.height div targetH
    let y1 = max((ty + 1) * img.height div targetH, y0 + 1)
    for tx in 0 ..< targetW:
      let x0 = tx * img.width div targetW
      let x1 = max((tx + 1) * img.width div targetW, x0 + 1)
      var sr, sg, sb, sa, count = 0
      for y in y0 ..< min(y1, img.height):
        for x in x0 ..< min(x1, img.width):
          let px = img.pixels[y * img.width + x]
          sr += int(px.r)
          sg += int(px.g)
          sb += int(px.b)
          sa += int(px.a)
          count += 1
      if count > 0:
        result.pixels[ty * targetW + tx] = Rgba(
          r: uint8(sr div count), g: uint8(sg div count),
          b: uint8(sb div count), a: uint8(sa div count))

proc fitCells*(imgW, imgH, cols, rows: int):
    tuple[cols, rows: int] =
  ## Largest cell rect inside cols×rows preserving the image
  ## aspect, assuming cells are twice as tall as wide.
  if imgW <= 0 or imgH <= 0 or cols <= 0 or rows <= 0:
    return (0, 0)
  # Pixel space available: cols wide, rows*2 tall.
  let scale = min(cols.float / imgW.float,
                  (rows * 2).float / imgH.float)
  let w = max(int(floor(imgW.float * scale)), 1)
  let hPixels = max(int(floor(imgH.float * scale)), 1)
  (min(w, cols), min((hPixels + 1) div 2, rows))

# ---------------------------------------------------------- half-block

proc halfBlockImage*(image: PixelBuffer,
                     background: Color = rgb(0, 0, 0)):
    HalfBlockImage =
  HalfBlockImage(image: image, background: background)

proc blendOver(px: Rgba, bg: Color): Color =
  if px.a == 255:
    return rgb(int(px.r), int(px.g), int(px.b))
  var br, bgc, bb = 0
  if bg.kind == ckRgb:
    br = bg.r
    bgc = bg.g
    bb = bg.b
  let a = int(px.a)
  rgb((int(px.r) * a + br * (255 - a)) div 255,
      (int(px.g) * a + bgc * (255 - a)) div 255,
      (int(px.b) * a + bb * (255 - a)) div 255)

proc render*(w: HalfBlockImage, buf: var Buffer, area: Rect) =
  ## Draw the image as ▀ cells: foreground = top pixel,
  ## background = bottom pixel. Aspect preserved, centered.
  if area.isEmpty or w.image.width == 0 or w.image.height == 0:
    return
  let (cols, rows) = fitCells(w.image.width, w.image.height,
                              area.width, area.height)
  if cols == 0 or rows == 0:
    return
  let scaled = w.image.downscale(cols, rows * 2)
  let x0 = area.x + (area.width - cols) div 2
  let y0 = area.y + (area.height - rows) div 2
  for row in 0 ..< rows:
    for col in 0 ..< cols:
      let top = scaled.pixelAt(col, row * 2)
      let bottom = scaled.pixelAt(col, row * 2 + 1)
      if top.a == 0 and bottom.a == 0:
        continue
      buf.setCell(x0 + col, y0 + row, "▀",
                  style(fg = blendOver(top, w.background),
                        bg = blendOver(bottom, w.background)))

# --------------------------------------------------------------- kitty

proc kittyImageSequence*(img: PixelBuffer, cols, rows: int,
                         id: int = 1): string =
  ## Kitty graphics protocol: transmit RGBA (f=32) and display
  ## scaled into cols×rows cells, base64 chunked at 4096 bytes.
  ## Pure; the caller positions the cursor first.
  let payload = encode(img.rgbaBytes())
  let chunkSize = 4096
  var offset = 0
  var first = true
  while offset < payload.len or first:
    let last = offset + chunkSize >= payload.len
    let chunk = if payload.len == 0: ""
                else: payload[offset ..< min(offset + chunkSize,
                                             payload.len)]
    var header: string
    if first:
      header = "a=T,f=32,s=" & $img.width & ",v=" & $img.height &
               ",c=" & $max(cols, 1) & ",r=" & $max(rows, 1) &
               ",i=" & $id & ",m=" & (if last: "0" else: "1")
    else:
      header = "m=" & (if last: "0" else: "1")
    result.add "\e_G" & header & ";" & chunk & "\e\\"
    offset += chunkSize
    first = false
    if last:
      break

proc kittyDeleteSequence*(id: int = 0): string =
  ## Delete one image placement by id, or all when id = 0.
  if id == 0:
    "\e_Ga=d,d=A\e\\"
  else:
    "\e_Ga=d,d=I,i=" & $id & "\e\\"

# --------------------------------------------------------------- sixel

proc sixelSequence*(img: PixelBuffer): string =
  ## Sixel (DCS) encoding with a fixed 6×6×6 color cube (216
  ## registers max; only used colors are defined). Simple
  ## quantization — gradients will band; that is the documented
  ## quality limit of this encoder. Fully transparent pixels are
  ## left unpainted. Pure.
  if img.width == 0 or img.height == 0:
    return ""
  proc quant(v: uint8): int = min(int(v) * 6 div 256, 5)
  proc regIndex(px: Rgba): int =
    quant(px.r) * 36 + quant(px.g) * 6 + quant(px.b)
  var used: array[216, bool]
  for px in img.pixels:
    if px.a > 0:
      used[regIndex(px)] = true
  result.add "\ePq"
  result.add "\"1;1;" & $img.width & ";" & $img.height
  for reg in 0 ..< 216:
    if used[reg]:
      let r = reg div 36
      let g = (reg div 6) mod 6
      let b = reg mod 6
      result.add "#" & $reg & ";2;" & $(r * 100 div 5) & ";" &
                 $(g * 100 div 5) & ";" & $(b * 100 div 5)
  let bands = (img.height + 5) div 6
  for band in 0 ..< bands:
    if band > 0:
      result.add "-"
    var firstColor = true
    for reg in 0 ..< 216:
      if not used[reg]:
        continue
      # Build this color's sixel row for the band.
      var row = ""
      var lastX = -1
      for x in 0 ..< img.width:
        var bits = 0
        for dy in 0 ..< 6:
          let y = band * 6 + dy
          if y < img.height:
            let px = img.pixelAt(x, y)
            if px.a > 0 and regIndex(px) == reg:
              bits = bits or (1 shl dy)
        if bits > 0:
          lastX = x
        row.add char(63 + bits)
      if lastX < 0:
        continue
      row.setLen(lastX + 1)
      if not firstColor:
        result.add "$"
      firstColor = false
      result.add "#" & $reg
      # Run-length encode repeated sixel chars.
      var i = 0
      while i < row.len:
        var j = i
        while j < row.len and row[j] == row[i]:
          j += 1
        let run = j - i
        if run >= 4:
          result.add "!" & $run & row[i]
        else:
          result.add row[i ..< j]
        i = j
  result.add "\e\\"

# -------------------------------------------------------------- iterm2

proc iterm2ImageSequence*(encodedBytes: string, cols, rows: int,
                          name: string = "image.png"): string =
  ## iTerm2 inline image (OSC 1337). Takes already-encoded file
  ## bytes (PNG/JPEG/...); NimTUI does not encode image formats.
  "\e]1337;File=name=" & encode(name) &
    ";size=" & $encodedBytes.len &
    ";width=" & $max(cols, 1) & ";height=" & $max(rows, 1) &
    ";inline=1:" & encode(encodedBytes) & "\a"

# ------------------------------------------------------------ detection

proc detectImageProtocol*(env: Table[string, string]):
    ImageProtocol =
  ## Pick a protocol from environment variables. Pure table form
  ## for tests. `NIMTUI_IMAGE_PROTOCOL` (kitty|sixel|iterm2|
  ## halfblock) overrides everything.
  let override = env.getOrDefault("NIMTUI_IMAGE_PROTOCOL")
                       .toLowerAscii()
  case override
  of "kitty": return imgKitty
  of "sixel": return imgSixel
  of "iterm2", "iterm": return imgIterm2
  of "halfblock", "half-block", "none": return imgHalfBlock
  else: discard
  let term = env.getOrDefault("TERM").toLowerAscii()
  let program = env.getOrDefault("TERM_PROGRAM")
  if env.hasKey("KITTY_WINDOW_ID") or "kitty" in term or
     "ghostty" in term or program == "ghostty" or
     program == "WezTerm":
    return imgKitty
  if program == "iTerm.app":
    return imgIterm2
  if "foot" in term or "contour" in term or "mlterm" in term or
     "yaft" in term or "sixel" in term:
    return imgSixel
  imgHalfBlock

proc detectImageProtocol*(): ImageProtocol =
  ## Detect from the process environment. Env-only: no terminal
  ## capability probing is performed.
  var env = initTable[string, string]()
  for key in ["NIMTUI_IMAGE_PROTOCOL", "TERM", "TERM_PROGRAM",
              "KITTY_WINDOW_ID"]:
    if existsEnv(key):
      env[key] = getEnv(key)
  detectImageProtocol(env)

proc protocolName*(p: ImageProtocol): string =
  case p
  of imgHalfBlock: "half-block"
  of imgKitty: "kitty"
  of imgSixel: "sixel"
  of imgIterm2: "iterm2"

# --------------------------------------------------------------- queue

proc newImageQueue*(): ImageQueue =
  ImageQueue(pending: @[])

proc queueRaw*(q: ImageQueue, sequence: string) =
  if q != nil and sequence.len > 0:
    q.pending.add sequence

proc drain*(q: ImageQueue): string =
  if q == nil:
    return ""
  for s in q.pending:
    result.add s
  q.pending.setLen(0)

proc pendingCount*(q: ImageQueue): int =
  if q == nil: 0 else: q.pending.len

proc imageSequenceAt*(img: PixelBuffer, area: Rect,
                      protocol: ImageProtocol,
                      id: int = 1): string =
  ## Cursor-move + protocol sequence placing `img` at `area`.
  ## Returns "" for imgHalfBlock/imgIterm2 (half-block renders
  ## into the frame; iTerm2 needs encoded bytes — see
  ## `iterm2ImageSequence`). Pure.
  let move = "\e[" & $(area.y + 1) & ";" & $(area.x + 1) & "H"
  case protocol
  of imgKitty:
    move & kittyImageSequence(img, area.width, area.height, id)
  of imgSixel:
    # Sixel has no cell scaling: downscale pixels to roughly the
    # cell rect (cells ≈ 1:2) so it lands at the intended size.
    let (cols, rows) = fitCells(img.width, img.height,
                                area.width, area.height)
    if cols == 0:
      return ""
    move & sixelSequence(img.downscale(cols * 8, rows * 16))
  of imgHalfBlock, imgIterm2:
    ""
