local K = require('game.constants')
local LG = love.graphics
local GT = require("game.render.globalTweens")
local gemTweens = require("game.render.gems.tweens")
local gemScale = require("game.render.gems.scale")
local dashedRectangle = require("utils.love").dashedRectangle

local unit = 16
local function selected(x, y, forcedScale)
  LG.push()
  local scale
  if forcedScale then scale = forcedScale else scale = K.NORMAL_GEM_SCALE end
  gemScale(scale, x, y)

  LG.setBlendMode("alpha")
  -- line widths and dashes are scaled by the current transform, but are meant in pixels.
  local px = unit / (K.GEM_SIZE * scale)
  LG.setColor(1, 1, 1, 212/255)
  LG.setLineWidth(2 * px); LG.setLineStyle("smooth")
  dashedRectangle(0, 0, unit + 1, unit + 1, GT.dash * px, GT.dashPhase() * px)

  LG.pop()
end

return selected
