## Tree widget: nested nodes with expand/collapse.
##
## Nodes are `ref` objects so expansion state lives in the tree
## itself; the app owns a `TreeState` for selection/scroll.
## Navigation over visible rows: ↑/↓ move, → expands (or moves to
## the first child), ← collapses (or moves to the parent),
## Enter/Space toggles, Home/End jump.
##
## ```nim
## let roots = @[treeNode("src", @[treeNode("nimtui.nim")],
##                        expanded = true)]
## var state = newTreeState()
## f.render(tree(theme = theme), area, roots, state)
## discard state.handleEvent(roots, ev)
## ```

import ./style
import ./theme
import ./layout
import ./buffer
import ./event
import ./unicode_width

type
  TreeNode* = ref object
    label*: string
    children*: seq[TreeNode]
    expanded*: bool

  TreeRow* = object
    node*: TreeNode
    depth*: int
    isLast*: bool ## last among its siblings (guide lines)
    ancestorsLast*: seq[bool] ## per ancestor level, root first

  Tree* = object
    theme*: Theme
    style*: Style
    highlightStyle*: Style
    guideStyle*: Style

  TreeState* = object
    selected*: int ## index into visible rows
    offset*: int

proc treeNode*(label: string, children: seq[TreeNode] = @[],
               expanded: bool = false): TreeNode =
  TreeNode(label: label, children: children, expanded: expanded)

proc tree*(theme: Theme = defaultTheme, style: Style = style(),
           highlightStyle: Style = style(),
           guideStyle: Style = style()): Tree =
  Tree(theme: theme,
       style: if style == Style(): theme.baseStyle else: style,
       highlightStyle: if highlightStyle == Style():
                         theme.selectionStyle
                       else: highlightStyle,
       guideStyle: if guideStyle == Style():
                     style(fg = theme.border, bg = theme.bg)
                   else: guideStyle)

proc newTreeState*(selected: int = 0): TreeState =
  TreeState(selected: selected, offset: 0)

proc visibleRows*(roots: seq[TreeNode]): seq[TreeRow] =
  ## Flatten the tree to the rows currently visible.
  proc walk(nodes: seq[TreeNode], depth: int,
            ancestors: seq[bool], rows: var seq[TreeRow]) =
    for i, node in nodes:
      let isLast = i == nodes.len - 1
      rows.add TreeRow(node: node, depth: depth, isLast: isLast,
                       ancestorsLast: ancestors)
      if node.expanded and node.children.len > 0:
        walk(node.children, depth + 1, ancestors & @[isLast], rows)
  walk(roots, 0, @[], result)

proc parentIndex(rows: seq[TreeRow], idx: int): int =
  let depth = rows[idx].depth
  if depth == 0: return -1
  for i in countdown(idx - 1, 0):
    if rows[i].depth == depth - 1:
      return i
  -1

proc handleEvent*(s: var TreeState, roots: seq[TreeNode],
                  ev: Event): bool =
  if ev.kind != evKey:
    return false
  let rows = visibleRows(roots)
  if rows.len == 0:
    return false
  s.selected = clamp(s.selected, 0, rows.len - 1)
  let node = rows[s.selected].node
  case ev.key.kind
  of keyDown:
    s.selected = min(s.selected + 1, rows.len - 1)
  of keyUp:
    s.selected = max(s.selected - 1, 0)
  of keyRight:
    if node.children.len > 0 and not node.expanded:
      node.expanded = true
    elif node.expanded and node.children.len > 0:
      s.selected = min(s.selected + 1, rows.len - 1)
  of keyLeft:
    if node.children.len > 0 and node.expanded:
      node.expanded = false
    else:
      let p = parentIndex(rows, s.selected)
      if p >= 0: s.selected = p
  of keyEnter:
    if node.children.len > 0:
      node.expanded = not node.expanded
    else:
      return false
  of keyHome:
    s.selected = 0
  of keyEnd:
    s.selected = rows.len - 1
  of keyPageDown:
    s.selected = min(s.selected + 10, rows.len - 1)
  of keyPageUp:
    s.selected = max(s.selected - 10, 0)
  of keyChar:
    if ev.isChar(' ') and node.children.len > 0:
      node.expanded = not node.expanded
    elif ev.isChar('j'):
      s.selected = min(s.selected + 1, rows.len - 1)
    elif ev.isChar('k'):
      s.selected = max(s.selected - 1, 0)
    else:
      return false
  else:
    return false
  true

proc rowPrefix(row: TreeRow): string =
  for last in row.ancestorsLast:
    result.add(if last: "   " else: "│  ")
  if row.depth > 0:
    result.add(if row.isLast: "└─ " else: "├─ ")
  if row.node.children.len > 0:
    result.add(if row.node.expanded: "▾ " else: "▸ ")
  else:
    result.add "  "

proc render*(w: Tree, buf: var Buffer, area: Rect,
             roots: seq[TreeNode], state: var TreeState) =
  if area.isEmpty: return
  buf.setStyle(area, w.style)
  let rows = visibleRows(roots)
  if rows.len == 0: return
  state.selected = clamp(state.selected, 0, rows.len - 1)
  if state.selected < state.offset:
    state.offset = state.selected
  elif state.selected >= state.offset + area.height:
    state.offset = state.selected - area.height + 1
  state.offset = clamp(state.offset, 0,
                       max(rows.len - area.height, 0))
  for i in 0 ..< area.height:
    let idx = state.offset + i
    if idx >= rows.len: break
    let y = area.y + i
    let selected = idx == state.selected
    if selected:
      buf.setStyle(rect(area.x, y, area.width, 1), w.highlightStyle)
      buf.fillRect(rect(area.x, y, area.width, 1), " ",
                   w.highlightStyle)
    let prefix = rowPrefix(rows[idx])
    let prefixStyle = if selected: w.highlightStyle else: w.guideStyle
    let labelStyle = if selected: w.highlightStyle else: w.style
    let x = buf.setString(area.x, y, prefix, prefixStyle, area.width)
    discard buf.setString(x, y, rows[idx].node.label, labelStyle,
                          max(area.right - x, 0))
    discard stringWidth(prefix) # prefix is single-width by design
