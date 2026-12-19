local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")
local kitWindow = require("game.skins.kit.window")

local FILL = { 0, 0, 0, 96 / 255 }
local BORDER = { 1, 1, 1, 128 / 255 }
local TITLE = { 1, 1, 1, 232 / 255 }

local style = { fill = FILL, border = BORDER, titleColor = TITLE, lineWidth = 2, lineStyle = "rough" }
local highFill = { 0, 0, 0, 96 / 255 }

-- high: the window flashes red (the timer's last seconds)
local function renderWindow(label, coords, callback, high)
  local font = E.fonts.default
  style.font, style.title, style.pad = font, label, font:getWidth(" ") / 2
  if high then
    highFill[1] = anim.red(E.sec)
    style.fill = highFill
  else
    style.fill = FILL
  end
  kitWindow.draw(coords, style, callback)
end

return {
  render = renderWindow,
}
