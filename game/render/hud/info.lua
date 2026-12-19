local K = require("game.constants")
local LG = love.graphics

local hsl = require("utils.hsl")

local renderWindow = require('game.render.window')

-- render the last K.NUM_MESSAGES messages (oldest first in messages), the newest on top with
-- brightness light (game.frame's info.light: it flashes while the line is new)
local function renderInfo(messages, coords, light)
  local n
  local s = K.DEFAULT_FONT:getHeight(" ")

  renderWindow.render("Info", coords, function()
    if #messages > K.NUM_MESSAGES then n = K.NUM_MESSAGES else n = #messages end
    for i = 1, n do
      if i == 1 then
        LG.setColor(hsl(0.3, 1, light or 0.5))
      else
        LG.setColor(hsl(0.3, 1, i / (i - 1) / K.NUM_MESSAGES / i * 4))
      end

      LG.print(messages[#messages - i + 1], 10, s * (0.5 + (i - 1)))
    end
  end)
end

return {
  render = renderInfo,
}
