local K = require("game.constants")
local LG = love.graphics
local menus = require('game.menus')
local chunky = require('game.render.chunky')
local sounds = require('game.sounds')

local tweener = require('tweener.base')
local easing = require('tweener.easing')

local function mainMenu()
  local self = menus(K.MENUS_X0, K.MENUS_Y0, 1.1)

  local title, selection

  -- the title drops in from the top.
  local function newTitle()
    title = tweener("forward")
    title.add({x=K.TITLE_X0, y=-SCREEN_HEIGHT / 3, sx=K.TITLE_SHADOW_X0, sy=K.TITLE_SHADOW_Y0 * 2})
    title.add({x=K.TITLE_X0, y=K.TITLE_Y0, sx=K.TITLE_SHADOW_X0, sy=K.TITLE_SHADOW_Y0}, easing.outBounce)
  end

  -- a new window size: the title where it lands, without dropping in again.
  self.resize = function()
    newTitle()
    title.update(10)
  end

  self.onEnter = function()
    chunky.setMode('interference')
    newTitle()
    sounds.sfx("shock", 5, 0.1);
    self.selectItem(selection or 1)
  end

  self.onExit = function() selection = self.currentSelection() end

  self.add("Choose Level",  function() return require("game.menus.levels")() end)
  self.add("Endless Mode", function() return require("game.single")("endless") end)
  self.add("Options",      function() return require("game.menus.options")(self) end)
  self.add("Credits",      function() return require("game.intros.credits")(self) end)
  self.add("Exit",         function() love.event.quit() end)

  local p
  function self.draw()
    p = title.get()
    LG.setFont(K.TITLE_FONT)
    LG.setBlendMode("alpha")
    LG.setColor(love.math.colorFromBytes(0, 0, 0, 128)); LG.print("COLUMNS!", p.sx, p.sy)

    LG.setBlendMode("add")
    LG.setColor(love.math.colorFromBytes(255, 255, 255, 212)); LG.print("COLUMNS!", p.x, p.y)

    LG.setBlendMode("alpha")
    self.render(K.MENUS_X0, K.MENUS_Y0)
  end

  local update = self.update
  self.update = function(dt)
    title.update(dt)
    update(dt)
  end

  return self
end

return mainMenu
