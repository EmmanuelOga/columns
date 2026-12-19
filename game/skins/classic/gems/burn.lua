local LG = love.graphics
local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")

local hsl = require("utils.hsl")

local function render(x, y)
  LG.push()
  LG.translate(x, y)
  LG.scale(E.cell / E.particleSize, E.cell / E.particleSize)

  local b = E.particleSize / 2

  -- (the flames bounce in gem sizes: they were tweens of units made for the gem size)
  local offset1 = anim.burnOffset(1, E.sec) * E.cell
  local offset2 = anim.burnOffset(2, E.sec) * E.cell
  local offset3 = anim.burnOffset(3, E.sec) * E.cell

  LG.setBlendMode("add")

  for i = 1, 4 do
    LG.setColor(hsl(0, 1, i / 16, 0.6))
    LG.circle("fill", b, offset1 + b, i * 16, 20)

    LG.setColor(hsl(0,.3, 1, i / 16, 0.6))
    LG.circle("fill", b, offset2 + b, i * 16, 20)

    LG.setColor(hsl(0.6, 1, i / 16, 0.6))
    LG.circle("fill", b, offset3 + b, i * 16, 20)
  end

  LG.pop()
end

return {
  render = render,
}
