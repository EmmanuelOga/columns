local bombs = "udlr1234"

return {
  number = "endless",
  name = "Endless Mode",
  message = "Match as many gems as you can!",

  music = "trance",
  background = "drops",

  timer = true,
  countDownSpeed = 5, -- subtracted from the countdown every tick (see core/sim.lua)
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  newPiece = function(ctx)
    local piece = ctx.cells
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
