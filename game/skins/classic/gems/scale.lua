local LG = love.graphics
local E = require("game.skins.classic.env")

local unit = 16
local function gemScale(s, x, y)
  LG.translate(x + (E.cell * (1 - s) / 2), y + (E.cell * (1 - s) / 2))
  LG.scale(E.cell / unit * s, E.cell / unit * s)
end

return gemScale
