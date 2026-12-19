return {
  number = 5,
  name = "Arrow Match!",
  message = "Match arrow blocks to destroy the whole line in the direction the arrow goes. Destroy the selected gems to clear the level.",

  music = "economic",
  background = "interference",

  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  map = [[
    | F F F . . . F F F |
    | F C F . . . F D F |
    | F F F . . . F F F |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . F F F . F F F |
    | . . F G F . F E F |
    | . . F F F . F F F |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
    | F F F . . . F 5 F |
    | F B F . . . F A F |
    | F F F . . . F F F |
  ]],
  legend = {
    A = cell.normal{ color = 1, selected = true, bomb = "l" },
    B = cell.normal{ color = 2, selected = true, bomb = "u" },
    C = cell.normal{ color = 3, selected = true, bomb = "r" },
    D = cell.normal{ color = 4, selected = true, bomb = "d" },
    E = cell.normal{ color = 5, selected = true, bomb = "l" },
    G = cell.normal{ color = 6, selected = true },
  },

  newPiece = function(ctx)
    local piece = ctx.cells
    chance(ctx, piece, { "1 in 10", "normal", function(n) piece[n] = cell.wild() end })
    return piece
  end,

  checkObjectives = function(view)
    return view.selectedCount == 0
  end,
}
