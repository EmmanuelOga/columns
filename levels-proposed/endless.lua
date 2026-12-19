-- Proposed revision of levels/endless.lua (docs/level-audit.md, endless). Even random play
-- survived 400 pieces (about 7 minutes) in every game: the mode never ends, so the score is all
-- there is. Here obstacles creep in as the game goes on (none for the first 50 pieces, then one
-- piece in 30, rising to one in 3 by piece 380) and the clock runs a little faster, so a game ends
-- and lasting longer is the skill. Obstacles only go away under a burn gem.
local bombs = "udlr1234"

return {
  number = "endless",
  name = "Endless Mode",
  message = "Match as many gems as you can!",

  music = "trance",
  background = "drops",

  timer = true,
  countDownSpeed = 8, -- subtracted from the countdown every tick (see core/sim.lua)
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  newPiece = function(ctx)
    local piece = ctx.cells
    -- obstacles: one piece in m, m from 30 at piece 50 down to 3 at piece 380
    if ctx.index > 50 then
      local m = math.max(3, 30 - math.floor((ctx.index - 50) / 12))
      if ctx.random(m) == 1 then piece[ctx.random(3)] = cell.obstacle(); return piece end
    end
    chance(ctx, piece, {
      "1 in 10", "normal", function(n) piece[n] = cell.wild() end,
      "1 in 10", "any",    function() piece[3] = cell.burn() end,
      "1 in 10", "normal", function(n)
        local b = ctx.random(#bombs)
        piece[n] = cell.withBomb(piece[n], string.sub(bombs, b, b))
      end,
      "1 in 10", "normal", function(n) piece[n] = cell.withStays(piece[n], ctx.random(5)) end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return false -- never!
  end,
}
