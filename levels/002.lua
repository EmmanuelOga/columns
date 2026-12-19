local matchesNeeded = 100

return {
  number = 2,
  name = "Let there be wildcards",
  message = "Use the wildcard to match any color in any direction. Complete " .. matchesNeeded .. " to proceed.",

  music = "4u",
  background = "checkers",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  newPiece = function(ctx)
    local piece = ctx.cells
    if ctx.index == 1 then piece[2] = cell.wild() end
    chance(ctx, piece, { "1 in 15", "normal", function(n) piece[n] = cell.wild() end })
    return piece
  end,

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded
  end,
}
