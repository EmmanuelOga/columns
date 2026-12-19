-- Draws the gems of a game.frame (data.gems: the board, cells falling or sliding, cleared
-- cells going away, the piece) and the piece's outline. Positions come from the frame; only
-- the ambient sparkle of the gems (game.render.gems.tweens) has a clock of its own.
local K = require("game.constants")
local LG = love.graphics
local mathx = require("utils.mathx")
local GT = require("game.render.globalTweens")
local dashedRectangle = require("utils.love").dashedRectangle

local cell  = require("core.cell")

local bgem      = require('game.render.gems.bgem')
local fixed     = require("game.render.gems.fixed")
local gemPoly   = require("game.render.gems.poly")
local gemScale  = require("game.render.gems.scale")
local gemTweens = require("game.render.gems.tweens")
local obstacle  = require("game.render.gems.obstacle")
local rbombs    = require("game.render.gems.bombs")

local sheet, batch, quads

-- creates the gems sprite sheet, the sprite batch object and the quads.
local function createSheet()
  local x, y
  local sheetSize = 2 ^ math.ceil(mathx.log2(math.max(K.GEM_SIZE * 10, K.GEM_SIZE * (K.NUM_GEMS + 1))))
  print("Rendering spritesheet of size: " .. sheetSize)

  sheet, quads = LG.newCanvas(sheetSize, sheetSize), {}

  sheet:renderTo(function()
    LG.push("all")
    for i, color in ipairs(K.GEM_HSL_COLORS) do
      local quadsColor = {}
      for b = 1, 10 do
        LG.push()
        x, y = (b - 1) * K.GEM_SIZE, (i - 1) * K.GEM_SIZE
        gemScale(1, x, y)
        gemPoly(color, 1 + 0.5 * (b / 10))
        LG.pop()
        quadsColor[#quadsColor+1] = LG.newQuad(x, y, K.GEM_SIZE, K.GEM_SIZE, sheetSize, sheetSize)
      end
      quads[#quads + 1] = quadsColor
    end

    x, y = 0, K.NUM_GEMS * K.GEM_SIZE
    obstacle.render(x, y)
    quads.obstacle = LG.newQuad(x, y, K.GEM_SIZE, K.GEM_SIZE, sheetSize, sheetSize)

    x, y = K.GEM_SIZE, K.NUM_GEMS * K.GEM_SIZE
    fixed.render(x, y)
    quads.fixed = LG.newQuad(x, y, K.GEM_SIZE, K.GEM_SIZE, sheetSize, sheetSize)
    LG.pop()
  end)

  -- a canvas is a texture, the batch can use it directly. Room for the board, the piece and
  -- the cells vanishing on top of the board.
  batch = LG.newSpriteBatch(sheet, K.BOARD_WIDTH * K.BOARD_HEIGHT * 2 + 3)
end

createSheet()
require("game.display").onResize(createSheet)

-- adds the sprite of cell c at board position (bx, by) (by may be fractional), scaled
-- around its centre.
local function addGem(c, x0, y0, bx, by, scale)
  local quad
  local kind = cell.kind(c)
  local color = cell.color(c)
  local l = gemTweens.gems[color > 0 and color or K.NUM_GEMS].lightIndex()

  if     kind == "normal"   then quad = quads[color][l]
  elseif kind == "wild"     then quad = quads[gemTweens.wild.get().gem.color][l]
  elseif kind == "obstacle" then quad = quads.obstacle
  elseif kind == "wall"     then quad = quads.fixed
  end

  if quad then
    local x, y = x0 + (bx - 1) * K.GEM_SIZE, y0 + (by - 1) * K.GEM_SIZE -- screen position
    scale = scale or 1
    local half = K.GEM_SIZE / 2
    batch:add(quad, x + half, y + half, 0, scale, scale, half, half)
  end
end

-- data: game.frame's data; (x0, y0): the screen position of the board's top left corner.
local function renderBoard(data, x0, y0)
  local hidden = K.HIDDEN_LINES
  local items = data.gems
  batch:clear()

  -- the gems (the board, fallen cells sliding, cleared cells going away, the piece)
  local vanishing = {}
  for _, it in ipairs(items) do
    local src = it.source
    if src == "vanishing" or src == "flash" then vanishing[#vanishing + 1] = it end
    if not it.hidden and src ~= "flash" and (src ~= "piece" or not it.blink or it.blinkOn) then
      addGem(it.cell, x0, y0, it.x, it.y - hidden, src == "vanishing" and it.scale or nil)
    end
  end
  local piece = data.piece
  local showPiece = piece and (not piece.blink or piece.blinkOn)

  if showPiece then
    LG.setBlendMode("alpha")
    LG.setLineWidth(2); LG.setLineStyle("smooth")

    if piece.blink then
      LG.setColor(GT.red(), 0, 0, 1)
    else
      LG.setColor(love.math.colorFromBytes(128, 128, 128, 255))
    end

    dashedRectangle((piece.x - 1) * K.GEM_SIZE + x0,
                    (piece.y - 1 - hidden) * K.GEM_SIZE + y0, K.GEM_SIZE, K.COLUMN_HEIGHT * K.GEM_SIZE,
                    GT.dash, GT.dashPhase())
  end

  -- the sheet was rendered to a canvas, so its colors are already multiplied by their alpha.
  local alphaBatch = 242 / 255
  LG.setBlendMode("alpha", "premultiplied")
  LG.setColor(alphaBatch, alphaBatch, alphaBatch, alphaBatch)
  LG.draw(batch)
  LG.setBlendMode("alpha")

  -- now draw the board "artifacts": the board's and the piece's first, then the cleared ones.
  for _, it in ipairs(items) do
    local src = it.source
    if src == "board" or src == "falling" or (src == "piece" and showPiece) then
      bgem(it.cell, x0, y0, it.x, it.y - hidden, true)
    end
  end
  for _, v in ipairs(vanishing) do
    if not v.hidden then bgem(v.cell, x0, y0, v.x, v.y - hidden, true, true, v.highlight) end
  end

  rbombs(vanishing, K.BOARD_WIDTH, K.BOARD_HEIGHT, x0, y0)
end

return {
  update = function() end,
  createSheet = createSheet,
  render = renderBoard
}
