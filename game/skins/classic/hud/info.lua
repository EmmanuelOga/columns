local LG = love.graphics
local E = require("game.skins.classic.env")

local hsl = require("utils.hsl")

local renderWindow = require('game.skins.classic.hud.window')

local NUM_MESSAGES = 7

-- render the last NUM_MESSAGES messages (oldest first in messages), the newest on top with
-- brightness light (game.frame's info.light: it flashes while the line is new)
local function renderInfo(messages, coords, light)
  local n
  local s = E.fonts.default:getHeight(" ")

  renderWindow.render("Info", coords, function()
    if #messages > NUM_MESSAGES then n = NUM_MESSAGES else n = #messages end
    for i = 1, n do
      if i == 1 then
        LG.setColor(hsl(0.3, 1, light or 0.5))
      else
        LG.setColor(hsl(0.3, 1, i / (i - 1) / NUM_MESSAGES / i * 4))
      end

      LG.print(messages[#messages - i + 1], 10, s * (0.5 + (i - 1)))
    end
  end)
end

return {
  render = renderInfo,
}
