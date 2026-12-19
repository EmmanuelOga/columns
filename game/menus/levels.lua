local K = require("game.constants")
local LG = love.graphics
local LF = love.filesystem
local menus = require('game.menus')
local chunky = require('game.render.chunky')

local levelLoader = require('game.levelLoader')

local function levelMenu()
  local self = menus(K.MENUS_X0, K.MENUS_Y0, 1.1)

  self.onEnter = function()
    chunky.setMode('checkers')
  end

  local maxLevelReached
  if LF.getInfo("mlr.dat", "file") then
    local mlr = LF.read("mlr.dat"); maxLevelReached = tonumber(mlr)
  else
    maxLevelReached = 1
  end

  -- the levels reached so far, from the files in levels/.
  for _, i in ipairs(levelLoader.list()) do
    if i > maxLevelReached then break end
    local level = levelLoader(i)
    self.add(i..". "..level.name, function() return require("game.single")(i) end)
  end

  self.add("Cancel", function() return require("game.menus.main")() end)

  function self.draw()
    LG.setFont(K.DEFAULT_FONT)
    LG.setColor(1, 1, 1, 1)

    LG.setBlendMode("alpha")
    self.render(K.MENUS_X0, K.MENUS_Y0)
  end

  return self
end

return levelMenu
