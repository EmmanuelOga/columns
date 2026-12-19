-- gem renders only the gem w/o any addons (number, arrows, selection, etc...)
-- bgem uses gem to render the base and then add all those artifacts.
local LG = love.graphics
local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")

local gemPoly =  require("game.skins.classic.gems.poly")
local gemScale = require("game.skins.classic.gems.scale")

-- scale and angle are optional.
local function render(x, y, gemIdx, forcedScale)
  local scale, color, bright

  if gemIdx == "wild" then
    bright = anim.bright(E.ncolors, E.sec) -- arbitrarily picking the last one.
    color = E.colors[anim.wildColor(E.sec)]
  else
    bright, color = anim.bright(gemIdx, E.sec), E.colors[gemIdx]
  end

  if forcedScale then
    scale = forcedScale
  else
    -- this used to read an undefined global 'highlight' (always nil) to choose
    -- tweens.scale.get().scale; keep the branch that always ran.
    scale = E.NORMAL_GEM_SCALE
  end

  LG.push()
  gemScale(scale, x, y)
  LG.setBlendMode("alpha")
  gemPoly(color, 1 + 0.5 * (bright / 10))
  LG.pop()
end

return {
  render = render,
}
