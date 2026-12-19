return {
  number = 6,
  name = "Gem Destroyers",
  message = "Gem Destroyers will clear every gem of the color where they lay on (if the gems are not selected). You'll need to clear the selected gems to proceed.",

  music = "lum",
  background = "interference",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | 4 5 6 1 2 3 4 5 6 |
    | 1 2 3 4 5 6 1 2 3 |
    | 4 5 6 1 2 3 4 5 6 |
    | A 2 3 4 A 5 6 1 A |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true },
  },

  newPiece = function(ctx)
    local piece = ctx.cells
    if ctx.index == 1 then piece[3] = cell.burn() end -- the first piece brings a gem destroyer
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
