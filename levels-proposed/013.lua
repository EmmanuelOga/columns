-- Proposed revision of levels/013.lua (docs/level-audit.md, level 13). Once a player knows a piece
-- can slide under walls while it falls, the one selected gem at the end of the path went in four
-- pieces (planner median); a player who does not know it has nothing in the message to go on.
-- Here the message names the move, two selected gems of different colours wait at the end of the
-- path, so it has to be walked more than once, and wildcards come one piece in six (one in ten
-- before) so a long walk is less often wasted on the wrong colour.
return {
  number = 13,
  name = "Path",
  message = "Guide pieces down the path: move them sideways as they fall. Remove the selected gems to proceed.",

  music = "economic",
  background = "drops",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . F . . . . . . . |
    | . . F . . . . . . |
    | . . . F . . . . . |
    | . . . . F . . . . |
    | F . . . . F . . . |
    | . F . . . . F . . |
    | . . F . . . . F . |
    | . . . F . . . . F |
    | . . . . F . . . . |
    | . . . . . F . . . |
    | . . . . . F . . . |
    | . . . . . F . C A |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true },
    C = cell.normal{ color = 3, selected = true },
  },

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, {
      "1 in 6", "normal", function(n) piece[n] = cell.wild() end,
      "1 in 10", "normal", function() piece[3] = cell.burn() end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return view.selectedCount == 0
  end,
}
