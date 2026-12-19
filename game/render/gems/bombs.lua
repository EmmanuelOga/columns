-- the big arrows drawn along the lines a bomb fires on while its gem is being cleared.
local K  = require("game.constants")
local cell = require("core.cell")
local arrows = require("game.render.gems.arrows")

local STEPS = {
  u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 },
  ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 },
}

-- vanishing: the frame's cleared cells (game.frame "vanishing" and "flash" gems); w, h: the
-- board size. The arrows are drawn on whole cells.
local function renderBombs(vanishing, w, h, x0, y0)
  local marks, colors = {}, {}
  for _, v in ipairs(vanishing) do
    local dirs = cell.bomb(v.cell)
    for i = 1, #dirs do
      local d = string.sub(dirs, i, i)
      local step = STEPS[d]
      local x, y = math.floor(v.x + 0.5), math.floor(v.y + 0.5)
      while x >= 1 and y >= 1 and x <= w and y <= h do
        local key = (y - 1) * w + x
        marks[key] = (marks[key] or "") .. d
        colors[key] = cell.color(v.cell)
        x, y = x + step[1], y + step[2]
      end
    end
  end

  for key, dirs in pairs(marks) do
    local bx, by = (key - 1) % w + 1, math.floor((key - 1) / w) + 1
    if by > K.HIDDEN_LINES then
      arrows.render(x0 + (bx - 1) * K.GEM_SIZE, y0 + (by - 1 - K.HIDDEN_LINES) * K.GEM_SIZE, dirs, true, colors[key])
    end
  end
end

return renderBombs
