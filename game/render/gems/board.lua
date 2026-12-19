-- Draws the board from the core.sim state: the cells (core.cell integers), the falling
-- piece sliding towards its next row, and the presentation animations of game.anim
-- (cleared cells vanishing, fallen cells sliding down). Reads the state, never changes it.
local K = require("game.constants")
local LG = love.graphics
local mathx = require("utils.mathx")
local GT = require("game.render.globalTweens")
local dashedRectangle = require("utils.love").dashedRectangle

local tweener = require("tweener.base")

local cell  = require("core.cell")
local board = require("core.board")
local anim  = require("game.anim")
local view  = require("game.view")

local bgem      = require('game.render.gems.bgem')
local fixed     = require("game.render.gems.fixed")
local gemPoly   = require("game.render.gems.poly")
local gemScale  = require("game.render.gems.scale")
local gemTweens = require("game.render.gems.tweens")
local obstacle  = require("game.render.gems.obstacle")
local rbombs    = require("game.render.gems.bombs")

-- a cleared cell keeps its full size (with the destroy highlight) for this part of the
-- clearing phase, then shrinks away.
local VANISH_HOLD = 0.6

local sheet, batch, quads

local blink = tweener('loopforward') do
  blink.add({now=true}, 1/30)
  blink.add({now=false}, 1/30)
end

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

-- state: the core.sim state; a: game.anim; now: state.tick plus alpha, the elapsed part of
-- the next tick (0..1).
local function renderBoard(state, a, now, alpha, x0, y0)
  local b, hidden = state.board, K.HIDDEN_LINES
  batch:clear()

  -- board, fallen cells at their sliding position
  local drawn = {}
  for y = hidden + 1, b.h do
    for x = 1, b.w do
      local c = board.get(b, x, y)
      if c ~= cell.HOLE then
        local row = anim.slideFrom(a, x, y, now) or y
        addGem(c, x0, y0, x, row - hidden)
        drawn[#drawn + 1] = { c, x, row - hidden }
      end
    end
  end

  -- cleared cells: the board already has holes there; draw what was there going away.
  local vanishing = anim.vanishing(a, now)
  for _, v in ipairs(vanishing) do
    if not v.stays and v.y > hidden then
      local scale = 1
      if v.p > VANISH_HOLD then scale = 1 - (v.p - VANISH_HOLD) / (1 - VANISH_HOLD) end
      addGem(v.cell, x0, y0, v.x, v.y - hidden, scale)
    end
  end

  -- the falling piece, sliding towards the next row
  local piece, pieceY = state.piece, nil
  local fits = view.pieceFits(state)
  if piece and (fits or blink.get().now) then
    pieceY = piece.y + view.fallProgress(state, alpha)
    for i = 1, 3 do addGem(piece.cells[i], x0, y0, piece.x, pieceY + i - 1 - hidden) end

    LG.setBlendMode("alpha")
    LG.setLineWidth(2); LG.setLineStyle("smooth")

    if not fits then
      LG.setColor(GT.red(), 0, 0, 1)
    else
      LG.setColor(love.math.colorFromBytes(128, 128, 128, 255))
    end

    dashedRectangle((piece.x - 1) * K.GEM_SIZE + x0,
                    (pieceY - 1 - hidden) * K.GEM_SIZE + y0, K.GEM_SIZE, K.COLUMN_HEIGHT * K.GEM_SIZE,
                    GT.dash, GT.dashPhase())
  end

  -- the sheet was rendered to a canvas, so its colors are already multiplied by their alpha.
  local alphaBatch = 242 / 255
  LG.setBlendMode("alpha", "premultiplied")
  LG.setColor(alphaBatch, alphaBatch, alphaBatch, alphaBatch)
  LG.draw(batch)
  LG.setBlendMode("alpha")

  -- now draw the board "artifacts"
  for _, d in ipairs(drawn) do bgem(d[1], x0, y0, d[2], d[3], true) end
  if pieceY then
    for i = 1, 3 do bgem(piece.cells[i], x0, y0, piece.x, pieceY + i - 1 - hidden, true) end
  end
  for _, v in ipairs(vanishing) do
    if v.y > hidden then bgem(v.cell, x0, y0, v.x, v.y - hidden, true, true) end
  end

  rbombs(vanishing, b.w, b.h, x0, y0)
end

return {
  update = blink.update,
  createSheet = createSheet,
  render = renderBoard
}
