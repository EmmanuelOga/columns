local LG = love.graphics
local E = require("game.skins.classic.env")

local renderWindow = require('game.skins.classic.hud.window')

local function renderLevel(level, coords)
  renderWindow.render(level.name, coords, function(w, h)
    local s = E.fonts.medium:getHeight(" ")
    LG.setColor(0, 1, 0)
    LG.setFont(E.fonts.medium)
    LG.printf(level.message, w / 40, s * 0.5, w - w / 20)
  end)
end

return renderLevel
