-- Proposed revision of levels/003.lua (docs/level-audit.md, level 3): obstacles come in one piece
-- in twelve instead of one in fifty (under two per game before, so the level was about the walls,
-- not the obstacles), the message tells walls from obstacles, and the goal counts gems.
local matchesNeeded = 100

return {
  number = 3,
  name = "Let there be obstacles",
  message = "Obstacles cannot be matched: they fall like gems and stay where they land, just to annoy you! " ..
    "Walls never move. Clear " .. matchesNeeded .. " gems to proceed.",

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
      "1 in 12", "normal", function(n) piece[n] = cell.obstacle() end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded
  end,
}
