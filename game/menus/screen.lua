local K = require("game.constants")
local LG = love.graphics

local loveUtils = require('utils.love')
local screenLoader = require('utils.screenLoader')
local menus = require('game.menus')
local chunky = require('game.render.chunky')
local bt = require('game.render.bursts')
local rboard = require('game.render.gems.board')

local function soundMenu(returnTo)
  local self = menus(K.MENUS_X0, K.MENUS_Y0, 1.1)
  local selection

  self.onEnter = function()
    chunky.setMode('interference')
    self.selectItem(selection or 1); self.setMousePosition()
  end

  self.onExit = function() selection = self.currentSelection() end

  local modes = {} do
    local available = love.window.getFullscreenModes()
    table.sort(available, function(a, b) return a.width * a.height < b.width * b.height end)
    for i, mode in ipairs(available) do
      modes[#modes + 1] = {label = ( mode.width .. "x" .. mode.height ), data=mode, selected=(SCREEN_WIDTH==mode.width and SCREEN_HEIGHT==mode.height)}
    end
  end

  local resolution = self.add(modes)
  local window = self.add{{label="Fullscreen", data="fullscreen", selected=SCREEN_FULLSCREEN}, {label="Windowed", data="windowed", selected=(not SCREEN_FULLSCREEN)}}
  local vsync = self.add{{label="Enable Vertical Sync", selected=SCREEN_VSYNC, data=true}, {label="Disable Vertical Sync", selected=(not SCREEN_VSYNC), data=false}}

  local msaa = {} do
    for _, val in ipairs{0, 2, 4, 8} do
      msaa[#msaa + 1] = {label=val.."x MSAA", data=val, selected=(SCREEN_MSAA == val)}
    end
  end

  msaa = self.add(msaa)

  self.add("Apply!", function(mode)
    local flags = { fullscreen = window.data == "fullscreen", vsync = vsync.data and 1 or 0, msaa = msaa.data }
    if love.window.setMode(resolution.data.width, resolution.data.height, flags) then
      -- ask what we actually got: desktop fullscreen ignores the requested size.
      SCREEN_WIDTH, SCREEN_HEIGHT = LG.getDimensions()
      SCREEN_FULLSCREEN, SCREEN_VSYNC, SCREEN_MSAA = flags.fullscreen, vsync.data, msaa.data
      K.update()
      K.restore() -- overwrite the defaults of update with the stored settings.
      chunky.initialize()
      bt.initialize()
      rboard.createSheet()
      screenLoader.store()
    end
  end)

  self.add("Back", function() return returnTo end)

  function self.draw()
    LG.setFont(K.MENUS_FONT)
    LG.setColor(0, 1, 0, 1)
    loveUtils.printCenter("Options > Screen", K.MENUS_TITLE_Y0)

    self.render(K.MENUS_X0, K.MENUS_Y0)
  end

  return self
end

return soundMenu
