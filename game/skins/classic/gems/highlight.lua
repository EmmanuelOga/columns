local LG = love.graphics
local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")

local glitter = require("game.skins.classic.gems.glitter")
local gemScale = require("game.skins.classic.gems.scale")

local hsl = require("utils.hsl")
local rotateAround = require("utils.love").rotateAround

local unit = 16
local function highlight(x, y, index, forcedScale)
  if not index or index > E.ncolors or index < 1 then index = 1 end
  local color = E.colors[index]
  local angle, scale = anim.glitter(index, E.sec)

  LG.push()

  if forcedScale then
    gemScale(scale * forcedScale, x, y)
  else
    gemScale(scale, x, y)
  end

  rotateAround(unit / 2, unit / 2, angle)

  LG.setBlendMode("alpha")
  glitter(hsl(color[1], color[2], color[3]))

  LG.pop()
end

return highlight
