-- Proposed new level (docs/level-audit.md, "new levels"): cascades. Nothing in the set asks for
-- them, and with six colours under one piece in five that clears anything sets off a second round.
-- Here the pieces come in four colours and the pile at the bottom was picked by search for
-- cascades (one placement in six of a random piece on it sets off two rounds or more; on an empty
-- board none can). It would come after level 4, before the special gems.
local matchesNeeded = 150

return {
  number = 17,
  name = "Chain reaction",
  message = "Only four colors here. When gems fall after a match they can line up and clear again: " ..
    "a cascade, worth more each time. Clear " .. matchesNeeded .. " gems to proceed.",

  music = "trance",
  background = "drops",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | 4 . . . 4 3 3 . . |
    | 3 1 1 3 1 4 1 4 3 |
    | 1 4 4 2 3 1 1 4 2 |
    | 4 2 4 2 3 4 3 2 4 |
  ]],

  newPiece = function(ctx)
    return { cell.normal{ color = ctx.random(4) }, cell.normal{ color = ctx.random(4) }, cell.normal{ color = ctx.random(4) } }
  end,

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded
  end,
}
