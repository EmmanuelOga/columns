local LG = love.graphics
local E = require("game.skins.classic.env")

local gem = require('game.skins.classic.gems.gem').render
local renderWindow = require('game.skins.classic.hud.window')

local function renderStats(stats, coords)
  renderWindow.render("Stats", coords, function(w, h)
    LG.setBlendMode("alpha")

    local tx, ty, y
    local scale = (E.ncolors - 1) * E.cell / h
    local fh = E.fonts.default:getHeight(" ") / 2

    for i = 1, E.ncolors do
      y = (i - 0.95) / (E.ncolors - 2) * (E.ncolors - 1) * (E.cell * scale)

      gem(0, y, i, scale)

      if stats and stats[i] and stats[i] > 0 then
        tx, ty = E.cell * scale * 1.25, y + fh
        LG.print(string.format("%.2f", stats[i]) .. '%', tx, ty)
      end
    end
  end)
end

return renderStats
