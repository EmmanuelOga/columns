-- Proposed revision of levels/012.lua (docs/level-audit.md, level 12). The message asked to
-- "remove all the gems bellow the obstacles" and 100 gems, but checkObjectives wanted every one of
-- 42 selected gems, most of them in two pockets under walls that a piece can only enter sideways
-- through one column: the planner never finished it and the search found a line for few seeds.
-- Here the selected gems are the six the message names, under the walls (the two columns of three);
-- the rest of the pile is plain gems, still in the way. The pinned gem still closes the middle
-- column until it is matched.
local matchesNeeded = 100

return {
  number = 12,
  name = "One little obstacle",
  message = "Unblock the middle column and clear the selected gems under the walls. " ..
    "Also, clear " .. matchesNeeded .. " gems to finish the level.",

  music = "satell",
  background = "drops",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | . . . . A . . . . |
    | . F F F . F F F . |
    | . F G F . F G F . |
    | . F E F . F E F . |
    | . F D F . F D F . |
    | F F 2 3 . 3 2 F F |
    | 6 6 3 2 . 2 3 6 6 |
    | 5 5 2 2 . 2 2 5 5 |
    | 4 4 3 3 . 3 3 4 4 |
    | 3 3 4 4 . 4 4 3 3 |
  ]],
  legend = {
    A = cell.normal{ color = 1, pinned = true },
    D = cell.normal{ color = 4, selected = true },
    E = cell.normal{ color = 5, selected = true },
    G = cell.normal{ color = 6, selected = true },
  },

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, {
      "1 in 100", "any", function()
        piece[1] = cell.normal{ color = 2 }
        piece[2] = cell.normal{ color = 3 }
        piece[3] = cell.normal{ color = 4 }
      end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded and view.selectedCount == 0
  end,
}
