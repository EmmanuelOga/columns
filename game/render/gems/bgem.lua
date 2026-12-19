-- draws one board cell (a core.cell integer) and its accessories: arrows, stays counter,
-- the 'selected' frame, the destroy highlight.
local K  = require("game.constants")
local cell = require("core.cell")

local arrows    = require("game.render.gems.arrows")
local burn      = require('game.render.gems.burn').render
local fixed     = require("game.render.gems.fixed").render
local highlight = require("game.render.gems.highlight")
local number    = require("game.render.gems.number")
local obstacle  = require("game.render.gems.obstacle").render
local rgem      = require('game.render.gems.gem').render
local selected  = require("game.render.gems.selected")

-- bypassGem: only draw the accessories (the gem itself went into a sprite batch).
-- destroying: the cell is being cleared: highlight it (in colour highlightColor, a wild one
-- in the first colour if none is given) instead of its arrows and frame.
local function render(c, x0, y0, bx, by, bypassGem, destroying, highlightColor)
  local x, y = x0 + (bx - 1) * K.GEM_SIZE, y0 + (by - 1) * K.GEM_SIZE
  local kind = cell.kind(c)

  if not bypassGem then
    if     kind == "wall"     then fixed(x, y)
    elseif kind == "obstacle" then obstacle(x, y)
    elseif kind == "normal"   then rgem(x, y, cell.color(c))
    elseif kind == "wild"     then rgem(x, y, "wild")
    end
  end

  if kind == "burn" then burn(x, y) end

  if not destroying and kind == "normal" and cell.bomb(c) ~= "" then arrows.render(x, y, cell.bomb(c), false) end

  if not destroying and cell.stays(c) > 1 then number(x, y, cell.stays(c) - 1) end

  if destroying then
    highlight(x, y, highlightColor or (kind == "wild" and 1 or cell.color(c)))
  elseif cell.selected(c) then
    selected(x, y)
  end
end

return render
