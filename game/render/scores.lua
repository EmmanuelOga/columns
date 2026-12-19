-- draws what game.scoreKeeper computes: the score in the corner and the stats table of the
-- pause, next level and game over screens.
local LG = love.graphics
local K = require("game.constants")

local function renderScore(score, x, y)
  if score > 0 then
    local font, text = K.LCD_FONT, tostring(score)
    local w = font:getWidth(text)
    LG.setFont(font)
    LG.setBlendMode("alpha")
    LG.setColor(1, 1, 1)
    LG.print(text, x - w, y)
  end
end

-- rows: scoreKeeper's stats rows.
local function renderStats(rows, x, y)
  local def, bold = K.DEFAULT_FONT, K.DEFAULT_FONT_BOLD
  local offx, offy = bold:getWidth("A very long title:  "), K.DEFAULT_FONT:getHeight(" ")

  for i, row in ipairs(rows) do
    local kind = row[1]
    if kind == "title" then
      LG.setFont(bold); LG.setColor(1, 1, 1, 1); LG.print(row[2], x, y + (i-1) * offy)
    elseif kind == "data" then
      LG.setFont(def); LG.setColor(love.math.colorFromBytes(255, 212, 212, 255)); LG.print(" " .. row[2], x, y + (i-1) * offy)
      LG.setFont(bold); LG.setColor(love.math.colorFromBytes(232, 232, 232, 252)); LG.print(" " .. tostring(row[3]), x + offx, y + (i-1) * offy)
    else
      -- a gap.
    end
  end
end

return {
  score = renderScore,
  stats = renderStats,
}
