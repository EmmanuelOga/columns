local matchesNeeded = 200
local bombs = { "lr", "ud", "14", "23" }

return {
  number = 8,
  name = "Arrow Match Galore",
  message = "Quick! match " .. matchesNeeded .. " to proceed. You'll have a couple arrow matches to help you do it.",

  music = "classic2",
  background = "interference",

  timer = true,
  countDownSpeed = 12, -- subtracted from the countdown every tick (see core/sim.lua)
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | . . . . . . . . . |
    | . . . . . . . . . |
    | F . . . . . . . . |
    | . F . . . . . . . |
    | . . F . . . . . . |
    | . . . F . . . . . |
    | . . . . F . . . . |
    | . . . . . F . . . |
    | . . . . . . F . . |
    | . . . . . . . F . |
    | . . . . . . . . F |
  ]],

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, { "1 in 10", "normal", function(n) piece[n] = cell.wild() end })
    chance(ctx, piece, {
      "1 in 6", "any",    function(n)
        -- only normal gems carry bombs in the core (the old game also armed wildcards)
        if cell.kind(piece[n]) == "normal" then piece[n] = cell.withBomb(piece[n], pick(ctx, bombs)) end
      end,
      "1 in 10", "normal", function() piece[3] = cell.burn() end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded
  end,
}
