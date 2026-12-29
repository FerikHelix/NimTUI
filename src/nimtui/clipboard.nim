## Clipboard copy via OSC 52.
##
## `app.copyToClipboard(text)` queues an OSC 52 sequence that the
## app loop writes to the terminal after the current event batch —
## call it from your event handler (a key press, a menu choice),
## never from draw, so it fires exactly once per action:
##
## ```nim
## if ev.isChar('c'):
##   app.copyToClipboard("hello, clipboard")
##   discard toasts.push("Copied", toastSuccess)
## ```
##
## Copy only: reading the clipboard back over OSC 52 is not
## implemented — terminals block or prompt for it because any
## program could otherwise exfiltrate the user's clipboard.
##
## Terminal support varies. Most modern terminals (kitty, WezTerm,
## Alacritty, iTerm2, Windows Terminal, GNOME Terminal) accept
## OSC 52 writes, some behind a setting. Inside a multiplexer the
## sequence must be passed through: tmux needs
## `set -g set-clipboard on` (and `allow-passthrough` for some
## setups); Zellij forwards OSC 52 to the host terminal in recent
## versions but may need clipboard permission granted. Over SSH it
## works when the local terminal accepts it, which is the point:
## the copy lands on the machine you are sitting at.

import std/base64

proc osc52CopySequence*(text: string): string =
  ## The exact bytes that ask the terminal to set the clipboard to
  ## `text`: ESC ] 52 ; c ; <base64> BEL. Pure, for custom loops
  ## and tests.
  "\e]52;c;" & encode(text) & "\a"

type
  Clipboard* = ref object
    ## A queue of pending copy requests. `App` owns one;
    ## `copyToClipboard` enqueues, the app loop drains it after
    ## each event batch and writes the sequences.
    pending: seq[string]

proc newClipboard*(): Clipboard =
  Clipboard(pending: @[])

proc copy*(c: Clipboard, text: string) =
  ## Queue `text` to be copied at the end of the current event
  ## batch. Safe to call multiple times; each call emits once.
  if c != nil:
    c.pending.add osc52CopySequence(text)

proc drain*(c: Clipboard): string =
  ## All queued sequences concatenated; clears the queue.
  if c == nil:
    return ""
  for seqText in c.pending:
    result.add seqText
  c.pending.setLen(0)

proc pendingCount*(c: Clipboard): int =
  if c == nil: 0 else: c.pending.len
