-- Proposed revision of levels/005.lua (docs/level-audit.md, level 5). The level is a chain of
-- arrows set off by one trigger, the arrow gem at the bottom right; the others can only be reached
-- by the chain. In the shipped map the trigger sits under a gem and inside a pocket four rows high
-- that a piece reaches only by sliding twice under walls, and the whole map leaves one open column
-- at the top, so most games are lost long before the trigger is reached. Here the trigger is open
-- from above and reached by one slide under the top right box, the middle boxes moved to the left
-- (the arrow from the top right box now fires down-left), and the message says where to start.
return {
  number = 5,
  name = "Arrow Match!",
  message = "An arrow gem destroys the whole line it points at when it clears, and sets off any arrow on that line. " ..
    "Clear the arrow at the bottom right to start the chain and destroy the selected gems.",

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
    | F F F F . . . . . |
    | G F E F . . . . . |
    | F F F F . . . . . |
    | . . . . . . . . . |
    | . . . . . . . . . |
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
    D = cell.normal{ color = 4, selected = true, bomb = "3" },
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
