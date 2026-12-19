local LG = love.graphics
local E = require("game.skins.classic.env")

local renderWindow = require('game.skins.classic.hud.window')
local renderBoardGems = require('game.skins.classic.gems.bgem')

-- cells: the next piece, { top, middle, bottom } core.cell integers (state.next).
local function renderNext(cells, coords)
  renderWindow.render("Next!", coords, function(w, h)
    local scale = h / ( E.cell * 3.25 )
    local x, y = ( w / scale - E.cell ) / 2, ( h / scale - E.cell * 3 ) / 2

    LG.push()
    LG.scale(scale, scale)

    for j = 1, 3 do
      renderBoardGems(cells[j], x, y, 1, j)
    end

    LG.pop()
  end)
end

return renderNext
