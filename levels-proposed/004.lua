-- Proposed revision of levels/004.lua (docs/level-audit.md, level 4): the countdown runs twice as
-- fast (the floor rises after 3.7 s without a clear instead of 7.3 s, which the greedy and planning
-- players never reached) and the goal is 120 gems instead of 200 (the longest early level).
local matchesNeeded = 120

return {
  number = 4,
  name = "Time constraints",
  message = "On some levels you'll be running against the clock: when it reaches 0 the floor rises. " ..
    "Every clear winds it back up. Clear " .. matchesNeeded .. " gems to proceed.",

  music = "satell",
  background = "interference",

  timer = true,
  countDownSpeed = 30, -- subtracted from the countdown every tick (see core/sim.lua)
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
