local LG = love.graphics
local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")
local gemScale = require("game.skins.classic.gems.scale")
local dashedRectangle = require("utils.love").dashedRectangle

local unit = 16
local function selected(x, y, forcedScale)
  LG.push()
  local scale
  if forcedScale then scale = forcedScale else scale = E.NORMAL_GEM_SCALE end
  gemScale(scale, x, y)

  LG.setBlendMode("alpha")
  -- line widths and dashes are scaled by the current transform, but are meant in pixels.
  local px = unit / (E.cell * scale)
  LG.setColor(love.math.colorFromBytes(255, 255, 255, 212))
  LG.setLineWidth(2 * px); LG.setLineStyle("smooth")
  dashedRectangle(0, 0, unit + 1, unit + 1, anim.DASH * px, anim.dashPhase(E.sec) * px)

  LG.pop()
end

return selected
