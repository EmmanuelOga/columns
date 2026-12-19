return {
  number = 15,
  name = "Tower",
  message = "Remove the selected gems to proceed.",

  music = "lum",
  background = "drops",

  timer = true,
  countDownSpeed = 5, -- subtracted from the countdown every tick (see core/sim.lua)
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | . . . . . . . . . |
    | . F . F . F . F . |
    | . F F F F F F F . |
    | . F F F F F F F . |
    | . . F F F F F . . |
    | . . . A F F . . . |
    | . . . F . F . . . |
    | . . . F F B . . . |
    | . . . F F F . . . |
    | . . . F F F . . . |
    | . . . F F D . . . |
    | . . . F . F . . . |
    | . . . C F F . . . |
    | . . . F F F . . . |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true },
    B = cell.normal{ color = 2, selected = true },
    C = cell.normal{ color = 3, selected = true },
    D = cell.normal{ color = 4, selected = true },
  },

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, {
      "1 in 10", "normal", function(n) piece[n] = cell.wild() end,
      "1 in 10", "normal", function() piece[3] = cell.burn() end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return view.selectedCount == 0
  end,
}
