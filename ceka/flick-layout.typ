#let res = 24 // touchpad units per mm (assumed)
#let size = 300mm / res

#set page(width: auto, height: auto, margin: 0pt)
#set text(font: "Noto Sans CJK JP", lang: "ja")

#let small(s) = text(size: size * 0.2, fill: luma(90), s)

#let flick(tap, left: none, up: none, right: none, down: none) = grid(
  columns: (1fr, 1fr, 1fr),
  rows: (1fr, 1fr, 1fr),
  align: center + horizon,
  [], small(up), [],
  small(left), text(size: size * 0.38, weight: "bold", tap), small(right),
  [], small(down), [],
)

#let special(label, sub: none) = align(center + horizon, stack(
  spacing: size * 0.06,
  text(size: size * 0.26, weight: "bold", label),
  if sub != none { text(size: size * 0.11, fill: luma(90), sub) },
))

#let k(s) = { let c = s.clusters(); flick(c.at(0), left: c.at(1), up: c.at(2), right: c.at(3), down: c.at(4, default: none)) }

#grid(
  columns: (size,) * 4,
  rows: (size,) * 4,
  stroke: 0.3pt,
  k("あいうえお"), k("かきくけこ"), k("さしすせそ"), special("⌫"),
  k("たちつてと"), k("なにぬねの"), k("はひふへほ"), special("空白", sub: "← →"),
  k("まみむめも"), k("や（ゆ）よ"), k("らりるれろ"), special("改行"),
  special("小゛゜"), k("わをんー"), k("、。？！"), special("終了"),
)
