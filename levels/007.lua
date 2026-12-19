return {
  number = 7,
  name = "Some Persistent Gems...",
  message = "You might need to match the same gem more than once sometimes. Destroy the selected gems to proceed.",

  music = "classic1",
  background = "interference",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | F A F B F C F D F |
    | F F F F F F F F F |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true, stays = 2 },
    B = cell.normal{ color = 2, selected = true, stays = 3 },
    C = cell.normal{ color = 3, selected = true, stays = 4 },
    D = cell.normal{ color = 4, selected = true, stays = 5 },
  },

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, {
      "1 in 10", "normal", function(n) piece[n] = cell.wild() end,
      "1 in 10", "normal", function() piece[3] = cell.burn() end,
    })
    return piece
  end,

  checkObjectives = function(view)
    return view.selectedCount == 0
  end,
}
