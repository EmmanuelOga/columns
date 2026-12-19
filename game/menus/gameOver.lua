local K = require("game.constants")
local LG = love.graphics
local menus = require('game.menus')
local loveUtils = require('utils.love')
local chunky = require('game.render.chunky')

local function optionsMenu(game)
  local self = menus(K.MENUS_X0, K.MENUS_Y0, 1.1)

  self.onEnter = function()
    chunky.setMode('fire')
    -- the first entry (after the four titles).
    self.selectItem(5)
  end

  local rewinds = game.scores.totals().rewinds
  self.title("")
  self.title("")
  self.title("Final Score: "..game.scores.totalScore())
  self.title(rewinds > 0 and "Rewinds: " .. rewinds or "")

  self.add("Back to Menu", function()
    return require('game.menus.main')()
  end)

  if game.level.number == "endless" then
    self.add("Play Again", function() return require('game.single')("endless") end)
  else
    self.add("Replay Level", function() return require('game.single')(game.level.number) end)
  end

  -- the rewind key brings the game back, rewinding while it is held (game.single's key
  -- release resumes play)
  local menuKeypressed = self.keypressed
  self.keypressed = function(key, ...)
    if key == K.KEYS_SINGLE.REWIND and game.canRewind() then
      game.startRewind()
      return game
    end
    return menuKeypressed(key, ...)
  end

  function self.draw()
    LG.setBlendMode("alpha")

    LG.setFont(K.TITLE_FONT)
    LG.setColor(1, 0, 0, 1)
    local d = K.TITLE_FONT:getHeight("X") / 3
    local y = K.MENUS_TITLE_Y0
    loveUtils.printCenter("GAME", y - d)
    loveUtils.printCenter("OVER", y + d)

    LG.setFont(K.DEFAULT_FONT)
    LG.setColor(1, 1, 1, 0.75)
    loveUtils.printCenter("Hold " .. string.upper(K.KEYS_SINGLE.REWIND) .. " to rewind", SCREEN_HEIGHT * 0.9)

    self.render(K.MENUS_X0, K.MENUS_Y0)
  end

  return self
end

return optionsMenu
