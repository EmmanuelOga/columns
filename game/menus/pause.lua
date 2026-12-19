local K = require("game.constants")
local menus = require('game.menus')
local chunky = require('game.render.chunky')
local rscores = require('game.render.scores')

local function pauseMenu(game)
  local self = menus(K.MENUS_X0, K.MENUS_Y0, 1.1)

  local selection
  self.onEnter = function()
    chunky.setMode('drops')
    -- highlight the first item, or the one used last (when coming back from Options).
    self.selectItem(selection or 1); self.setMousePosition()
  end
  self.onExit = function() selection = self.currentSelection() end

  self.add("Options", function() return require("game.menus.options")(self) end)
  self.add("Restart this Level", function() return require('game.single')(game.level.number) end)
  self.add("Exit to Menu", function() return require('game.menus.main')() end)
  if game.canRewind() then
    self.add("Rewind", function() game.rewind(); return game end)
  end
  self.add("Return to Game", function() return game end)

  function self.draw()
    rscores.stats(game.scores.stats(), K.MENUS_X0, SCREEN_HEIGHT / 20)
    self.render(K.MENUS_X0, K.MENUS_Y0 * 1.5)
  end

  return self
end

return pauseMenu
