local K = require("game.constants")
local LG = love.graphics

local loveUtils = require('utils.love')
local display = require('game.display')
local menus = require('game.menus')
local chunky = require('game.render.chunky')

-- fullscreen, vsync and MSAA, applied with Apply. The window size is the player's: the window
-- is resizable, and F11 or alt+return toggle fullscreen anywhere.
local function screenMenu(returnTo)
  local self = menus(K.MENUS_X0, K.MENUS_Y0, 1.1)
  local selection

  self.onEnter = function()
    chunky.setMode('interference')
    self.selectItem(selection or 1)
  end

  self.onExit = function() selection = self.currentSelection() end

  local window = self.add{{label="Fullscreen", data="fullscreen", selected=SCREEN_FULLSCREEN}, {label="Windowed", data="windowed", selected=(not SCREEN_FULLSCREEN)}}
  local vsync = self.add{{label="Enable Vertical Sync", selected=SCREEN_VSYNC, data=true}, {label="Disable Vertical Sync", selected=(not SCREEN_VSYNC), data=false}}

  local msaa = {} do
    for _, val in ipairs{0, 2, 4, 8} do
      msaa[#msaa + 1] = {label=val.."x MSAA", data=val, selected=(SCREEN_MSAA == val)}
    end
  end

  msaa = self.add(msaa)

  self.add("Apply!", function()
    display.apply(window.data == "fullscreen", vsync.data, msaa.data)
  end)

  self.add("Back", function() return returnTo end)

  -- F11 or alt+return while this menu is shown: show the new state.
  self.resize = function() window.choose(SCREEN_FULLSCREEN and "fullscreen" or "windowed") end

  function self.draw()
    LG.setFont(K.MENUS_FONT)
    LG.setColor(0, 1, 0, 1)
    loveUtils.printCenter("Options > Screen", K.MENUS_TITLE_Y0)

    self.render(K.MENUS_X0, K.MENUS_Y0)
  end

  return self
end

return screenMenu
