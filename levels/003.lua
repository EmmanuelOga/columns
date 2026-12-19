local matchesNeeded = 100

return {
  number = 3,
  name = "Let there be obstacles",
  message = "Obstacles cannot be matched, they are there just to annoy you! Complete " ..
    matchesNeeded .. " to proceed.",

  music = "music",
  background = "interference",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | F . . . . . . . . |
    | F . . . . . . . . |
    | F . . . . . . . . |
    | F . . . . . . . . |
    | F F F . . . . . . |
    | . . . . . . . . . |
    | F F F . . . . . . |
    | F . F . . . . . . |
    | F . F . . . . . . |
    | F F F . . . . . . |
    | . . . . . . . . . |
    | F . F . . . . . . |
    | F . F . . . . . . |
    | F . F . . . . . . |
    | . F . . . . . . . |
    | . . . . . . . . . |
    | F F F . . . . . . |
    | F . . . . . . . . |
    | F F . . . . . . . |
    | F . . . . . . . . |
    | F F F . . . . . . |
  ]],

  newPiece = function(ctx)
    local piece = ctx.cells
    if ctx.index == 1 then piece[2] = cell.obstacle() end
    chance(ctx, piece, {
      "1 in 15", "normal", function(n) piece[n] = cell.wild() end,
      "1 in 50", "normal", function(n) piece[n] = cell.obstacle() end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded
  end,
}
