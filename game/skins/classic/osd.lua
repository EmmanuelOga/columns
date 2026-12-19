-- the big on-screen message: game.frame decides which one shows and where (o.pos: -1 above
-- the screen, 0 centred, 1 below); this draws it.
local LG = love.graphics
local E = require("game.skins.classic.env")

local function render(o)
  if not o then return end
  local f = E.fonts.osd
  local SCREEN_WIDTH, SCREEN_HEIGHT = E.layout.w, E.layout.h
  local offset = f:getWidth("X") / 10
  local h = f:getHeight(o.text) / SCREEN_HEIGHT
  local mid = (1 - h) / 2
  local y
  if o.pos <= 0 then y = mid + o.pos * (mid + h) else y = mid + o.pos * (1 + h - mid) end
  local py = y * SCREEN_HEIGHT

  -- with printf lines may span more than one line
  local yLine = math.ceil(f:getWidth(o.text) / SCREEN_WIDTH) * f:getHeight("X") / 3

  LG.setFont(f)
  LG.setBlendMode("alpha")
  LG.setColor(love.math.colorFromBytes(0, 0, 0, 128))
  LG.printf(o.text, 0, py + offset - yLine, SCREEN_WIDTH, "center")

  LG.setBlendMode("add")
  LG.setColor(love.math.colorFromBytes(255, 255, 255, 212))
  LG.printf(o.text, 0, py - yLine, SCREEN_WIDTH, "center")
end

return { render = render }
