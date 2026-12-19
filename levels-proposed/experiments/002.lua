-- Combo experiments (docs/level-audit.md): plain pieces in four colours instead of six (the piece
-- odds the level files can set), no map, no objective of its own (tools/levelstats.lua --goal).
return {
  number = 2,
  name = "Experiment: plain, four colours",
  message = "",
  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },

  newPiece = function(ctx)
    return { cell.normal{ color = ctx.random(4) }, cell.normal{ color = ctx.random(4) }, cell.normal{ color = ctx.random(4) } }
  end,
}
