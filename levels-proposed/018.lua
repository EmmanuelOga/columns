-- Proposed new level (docs/level-audit.md, "new levels"): a puzzle with a fixed piece sequence.
-- The same six pieces come every time, then only obstacles: rewind is the tool for trying another
-- line. The sequence was picked by search (tools/levelstats.lua --solve finds a line that needs all
-- six pieces; the greedy and planning players do not find one). It would come after level 7.
local sequence = {
  { 2, 4, 3 }, { 4, 3, 4 }, { 1, 2, 4 }, { 4, 2, 2 }, { 2, 4, 3 }, { 1, 3, 1 },
}

return {
  number = 18,
  name = "Six pieces",
  message = "The same six pieces, every time. Clear the selected gems with them; " ..
    "if it goes wrong, hold rewind and try another way.",

  music = "lum",
  background = "drops",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | 2 . . . . . . . 1 |
    | A 3 . . . . . 4 B |
    | F F 4 . C . 2 F F |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true },
    B = cell.normal{ color = 2, selected = true },
    C = cell.normal{ color = 3, selected = true },
  },

  newPiece = function(ctx)
    local p = sequence[ctx.index]
    if not p then return { cell.obstacle(), cell.obstacle(), cell.obstacle() } end
    return { cell.normal{ color = p[1] }, cell.normal{ color = p[2] }, cell.normal{ color = p[3] } }
  end,

  checkObjectives = function(view)
    return view.selectedCount == 0
  end,
}
