-- Draws the gems of a game.frame (data.gems: the board, cells falling or sliding, cleared
-- cells going away, the piece) and the piece's outline. Positions come from the frame, the
-- gems' sparkle from the playhead (game.skins.classic.anim).
local LG = love.graphics
local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")
local mathx = require("utils.mathx")
local dashedRectangle = require("utils.love").dashedRectangle

local cell  = require("core.cell")

local bgem      = require('game.skins.classic.gems.bgem')
local fixed     = require("game.skins.classic.gems.fixed")
local gemPoly   = require("game.skins.classic.gems.poly")
local gemScale  = require("game.skins.classic.gems.scale")
local obstacle  = require("game.skins.classic.gems.obstacle")
local rbombs    = require("game.skins.classic.gems.bombs")

local sheet, batch, quads

-- creates the gems sprite sheet, the sprite batch object and the quads.
local function createSheet()
  local x, y
  local G = E.cell
  local sheetSize = 2 ^ math.ceil(mathx.log2(math.max(G * 10, G * (E.ncolors + 1))))
  print("Rendering spritesheet of size: " .. sheetSize)

  if sheet then sheet:release() end
  sheet, quads = LG.newCanvas(sheetSize, sheetSize), {}

  sheet:renderTo(function()
    LG.push("all")
    for i, color in ipairs(E.colors) do
      local quadsColor = {}
      for b = 1, 10 do
        LG.push()
        x, y = (b - 1) * G, (i - 1) * G
        gemScale(1, x, y)
        gemPoly(color, 1 + 0.5 * (b / 10))
        LG.pop()
        quadsColor[#quadsColor+1] = LG.newQuad(x, y, G, G, sheetSize, sheetSize)
      end
      quads[#quads + 1] = quadsColor
    end

    x, y = 0, E.ncolors * G
    obstacle.render(x, y)
    quads.obstacle = LG.newQuad(x, y, G, G, sheetSize, sheetSize)

    x, y = G, E.ncolors * G
    fixed.render(x, y)
    quads.fixed = LG.newQuad(x, y, G, G, sheetSize, sheetSize)
    LG.pop()
  end)

  -- a canvas is a texture, the batch can use it directly. Room for the board, the piece and
  -- the cells vanishing on top of the board.
  batch = LG.newSpriteBatch(sheet, E.cols * E.rows * 2 + 3)
end

local function release()
  if batch then batch:release() end
  if sheet then sheet:release() end
  sheet, batch, quads = nil, nil, nil
end

-- adds the sprite of cell c at board position (bx, by) (by may be fractional), scaled
-- around its centre.
local function addGem(c, x0, y0, bx, by, scale)
  local quad
  local kind = cell.kind(c)
  local color = cell.color(c)
  local l = anim.lightIndex(color, E.sec)

  if     kind == "normal"   then quad = quads[color][l]
  elseif kind == "wild"     then quad = quads[anim.wildColor(E.sec)][l]
  elseif kind == "obstacle" then quad = quads.obstacle
  elseif kind == "wall"     then quad = quads.fixed
  end

  if quad then
    local x, y = x0 + (bx - 1) * E.cell, y0 + (by - 1) * E.cell -- screen position
    scale = scale or 1
    local half = E.cell / 2
    batch:add(quad, x + half, y + half, 0, scale, scale, half, half)
  end
end

-- data: game.frame's data; (x0, y0): the screen position of the board's top left corner.
local function renderBoard(data, x0, y0)
  local hidden = E.hidden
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
      LG.setColor(anim.red(E.sec), 0, 0, 1)
    else
      LG.setColor(love.math.colorFromBytes(128, 128, 128, 255))
    end

    dashedRectangle((piece.x - 1) * E.cell + x0,
                    (piece.y - 1 - hidden) * E.cell + y0, E.cell, 3 * E.cell,
                    anim.DASH, anim.dashPhase(E.sec))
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

  rbombs(vanishing, E.cols, E.rows, x0, y0)
end

return {
  createSheet = createSheet,
  release = release,
  render = renderBoard
}
