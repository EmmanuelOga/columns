-- Proposed revision of levels/002.lua (docs/level-audit.md, level 2): the wildcard comes in one
-- piece in six instead of one in fifteen (about 3 per game at the old odds, so the lesson barely
-- happened) and the goal is 60 gems instead of 100 (level 1 again, twice as long).
local matchesNeeded = 60

return {
  number = 2,
  name = "Let there be wildcards",
  message = "The wildcard matches any color in any direction. Clear " .. matchesNeeded .. " gems to proceed.",

  music = "4u",
  background = "checkers",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  newPiece = function(ctx)
    local piece = ctx.cells
    if ctx.index == 1 then piece[2] = cell.wild() end
    chance(ctx, piece, { "1 in 6", "normal", function(n) piece[n] = cell.wild() end })
    return piece
  end,

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded
  end,
}
