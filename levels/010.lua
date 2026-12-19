local matchesNeeded = 50
local bombs = { "lr", "ud", "14", "23" }

return {
  number = 10,
  name = "Non diagonals Disabled",
  message = "Ok, for a change, now diagonals are the only matches enabled. Make sure you destroy " .. matchesNeeded .. " to proceed.",

  music = "classic2",
  background = "interference",

  timer = true,
  countDownSpeed = 12, -- subtracted from the countdown every tick (see core/sim.lua)
  mins = { vert = false, horz = false, upDiag = 3, downDiag = 3 },

  map = [[
    | F . . . . . . . F |
    | . F . . . . . F . |
    | . . F . . . F . . |
    | . . . F . F . . . |
    | . . . . F . . . . |
  ]],

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, { "1 in 10", "normal", function(n) piece[n] = cell.wild() end })
    chance(ctx, piece, {
      "1 in 10", "any",    function(n)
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
