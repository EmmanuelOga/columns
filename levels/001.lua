local matchesNeeded = 50

return {
  number = 1,
  name = "Beginning!",
  message = "Welcome!\nMatch at least 3 colors in any direction to destroy the gems. Complete "..
    matchesNeeded.." gems to clear this level.",

  music = "trance",
  background = "drops",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  -- newPiece: the default (three random colours).

  checkObjectives = function(view)
    return view.levelMatches >= matchesNeeded
  end,
}
