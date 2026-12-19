local matchesNeeded = 200

return {
  number = 4,
  name = "Time constraints",
  message = "On some levels you'll be running against the clock. Don't let the timer reach 0! Complete " ..
    matchesNeeded .. " matches to proceed.",

  music = "satell",
  background = "interference",

  timer = true,
  countDownSpeed = 15, -- subtracted from the countdown every tick (see core/sim.lua)
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | F . . . . . . . F |
    | F F . . . . . F F |
    | F F F . . . F F F |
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
