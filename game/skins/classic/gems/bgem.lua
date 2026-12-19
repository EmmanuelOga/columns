-- draws one board cell (a core.cell integer) and its accessories: arrows, stays counter,
-- the 'selected' frame, the destroy highlight.
local E = require("game.skins.classic.env")
local cell = require("core.cell")

local arrows    = require("game.skins.classic.gems.arrows")
local burn      = require('game.skins.classic.gems.burn').render
local fixed     = require("game.skins.classic.gems.fixed").render
local highlight = require("game.skins.classic.gems.highlight")
local number    = require("game.skins.classic.gems.number")
local obstacle  = require("game.skins.classic.gems.obstacle").render
local rgem      = require('game.skins.classic.gems.gem').render
local selected  = require("game.skins.classic.gems.selected")

-- bypassGem: only draw the accessories (the gem itself went into a sprite batch).
-- destroying: the cell is being cleared: highlight it (in colour highlightColor, a wild one
-- in the first colour if none is given) instead of its arrows and frame.
local function render(c, x0, y0, bx, by, bypassGem, destroying, highlightColor)
  local x, y = x0 + (bx - 1) * E.cell, y0 + (by - 1) * E.cell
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
