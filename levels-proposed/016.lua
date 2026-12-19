-- Proposed new level (docs/level-audit.md, "new levels"): sliding under a ledge. Levels 13, 14
-- and 15 can only be won by moving a piece sideways while it falls, under walls, and no level
-- says so. This one teaches it with nothing else going on; it would come before level 13.
return {
  number = 16,
  name = "Under the ledge",
  message = "A falling piece can still move sideways, also under a ledge. Slide pieces under the shelf " ..
    "and clear the selected gems to proceed.",

  music = "economic",
  background = "drops",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | F F F F F F . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | A . B . . . . . . |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true },
    B = cell.normal{ color = 2, selected = true },
  },

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, { "1 in 8", "normal", function(n) piece[n] = cell.wild() end })
    return piece
  end,

  checkObjectives = function(view)
    return view.selectedCount == 0
  end,
}
