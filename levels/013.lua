return {
  number = 13,
  name = "Path",
  message = "Remove the selected gem to proceed.",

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
    | . . . . . F . . A |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true },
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
