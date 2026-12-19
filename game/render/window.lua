local K = require("game.constants")
local LG = love.graphics
local GT = require("game.render.globalTweens")

local function renderWindow(label, coords, callback, high)
  LG.push()
  LG.translate(coords.x, coords.y)
  LG.setFont(K.DEFAULT_FONT)
  LG.setLineWidth(2); LG.setLineStyle("smooth")
  LG.setBlendMode("alpha")

  local titleOffset = K.DEFAULT_FONT:getWidth(" ") / 2

  if high then
    LG.setColor(GT.red(), 0, 0, 96/255)
  else
    LG.setColor(love.math.colorFromBytes(0, 0, 0, 96))
  end

  LG.rectangle("fill", 0, 0, coords.w, coords.h) -- base panel

  LG.setLineWidth(2); LG.setLineStyle("rough")
  LG.setColor(love.math.colorFromBytes(255, 255, 255, 128))
  LG.rectangle("line", 0, 0, coords.w, coords.h)

  LG.setColor(love.math.colorFromBytes(255, 255, 255, 232))
  LG.print(label, titleOffset, titleOffset)

  if callback then
    local contentOffset = titleOffset + K.DEFAULT_FONT:getHeight(" ")
    LG.translate(titleOffset, contentOffset)
    callback(coords.w - 2 * titleOffset, coords.h - contentOffset - titleOffset - 1)
  end

  LG.pop()
end

return {
  render = renderWindow,
}
