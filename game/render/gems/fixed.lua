local LG = love.graphics
local K = require("game.constants")
local hsl = require("utils.hsl")

local blockPolys = require("game.render.gems.blockPolys")
local unit, polysGem = blockPolys.unit, blockPolys.polys

local function render(x, y)
  local s = 1
  LG.push()
  LG.translate(x + (K.GEM_SIZE * (1 - s) / 2), y + (K.GEM_SIZE * (1 - s) / 2))
  LG.scale(K.GEM_SIZE / unit * s, K.GEM_SIZE / unit * s)
  LG.setBlendMode("alpha")

  for i, current in ipairs(polysGem) do
    local light, alpha, poly = current[1], current[2], current[3]
    LG.setColor(hsl(0, 0, 0.5 * light, alpha))
    LG.polygon("fill", poly)
  end

  LG.setColor(love.math.colorFromBytes(128, 128, 128, 64))
  LG.circle("fill", 4, 4, 2, 6)
  LG.circle("fill", 4, 12, 2, 6)
  LG.circle("fill", 12, 4, 2, 6)
  LG.circle("fill", 12, 12, 2, 6)

  LG.setColor(love.math.colorFromBytes(128, 128, 128, 128))
  LG.circle("fill", 4, 4, 1, 6)
  LG.circle("fill", 4, 12, 1, 6)
  LG.circle("fill", 12, 4, 1, 6)
  LG.circle("fill", 12, 12, 1, 6)

  LG.pop()
end

return {
  render = render
}
