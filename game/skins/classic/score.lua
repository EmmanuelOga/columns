-- the score in the corner (right-aligned at x).
local LG = love.graphics
local E = require("game.skins.classic.env")

local function renderScore(score, x, y)
  if score > 0 then
    local font, text = E.fonts.lcd, tostring(score)
    local w = font:getWidth(text)
    LG.setFont(font)
    LG.setBlendMode("alpha")
    LG.setColor(1, 1, 1)
    LG.print(text, x - w, y)
  end
end

return renderScore
