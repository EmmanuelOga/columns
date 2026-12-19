-- Proposed revision of levels/008.lua (docs/level-audit.md, level 8). With one piece in six
-- carrying an arrow, the planner was no faster than the greedy player (72 against 73 pieces) and
-- random play won 83% of games: where a piece goes hardly mattered, and the timer (9.2 s without
-- a clear) never ran out for a player who clears. Here the clock is twice as fast (4.6 s), so
-- keeping clears coming is the skill, and the goal is 150 gems (it was the longest level but one).
local matchesNeeded = 150
local bombs = { "lr", "ud", "14", "23" }

return {
  number = 8,
  name = "Arrow Match Galore",
  message = "Quick! Clear " .. matchesNeeded .. " gems before the clock runs out; arrows will help you do it.",

  music = "classic2",
  background = "interference",

  timer = true,
  countDownSpeed = 24, -- subtracted from the countdown every tick (see core/sim.lua)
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
