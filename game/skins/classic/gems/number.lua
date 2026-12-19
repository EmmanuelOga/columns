local LG = love.graphics
local E = require("game.skins.classic.env")

local function number(i, j, num)
  local font = E.fonts.small
  local w, h = font:getWidth(" "), font:getHeight(" ")
  local x, y = i + E.cell / 2 - w / 2 - 1, j + E.cell / 2 - h / 2

  LG.setFont(font)
  LG.setBlendMode("subtract")
  LG.setColor(1, 1, 1, 1)
  LG.print(num, x, y)
end

return number
