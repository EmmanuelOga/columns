local matchesNeeded = 100

return {
  number = 12,
  name = "One little obstacle",
  message = "Unblock the path and remove all the gems bellow the obstacles to win. Also, complete " ..
    matchesNeeded .. " to clear the level.",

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
    | F F B C . C B F F |
    | G G C B . B C G G |
    | E E B B . B B E E |
    | D D C C . C C D D |
    | C C D D . D D C C |
  ]],
  legend = {
    A = cell.normal{ color = 1, pinned = true },
    B = cell.normal{ color = 2, selected = true },
    C = cell.normal{ color = 3, selected = true },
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
