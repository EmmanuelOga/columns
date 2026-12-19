-- the window settings kept in screen.dat: the window size (when not fullscreen), fullscreen,
-- vsync and MSAA. They live in the globals SCREEN_WIDTH, SCREEN_HEIGHT, SCREEN_FULLSCREEN,
-- SCREEN_VSYNC and SCREEN_MSAA; conf.lua restores them before the window is created and
-- game.display keeps them up to date afterwards (SCREEN_WIDTH and SCREEN_HEIGHT then hold the
-- current size of the drawing area, which is the desktop's while fullscreen).
--
-- normalize, clamp and windowFlags are pure; only restore and store touch love.filesystem.
local loader = require 'utils.loader'

local screen = {}

-- the smallest window the layout is made for.
screen.MIN_WIDTH, screen.MIN_HEIGHT = 640, 480

local defaults = {
  SCREEN_WIDTH      = 800,
  SCREEN_HEIGHT     = 600,
  SCREEN_FULLSCREEN = false,
  SCREEN_VSYNC      = true,
  SCREEN_MSAA       = 0,
}
screen.defaults = defaults

local function positive(v) return type(v) == "number" and v == v and v > 0 and v < math.huge end

-- a complete, valid settings table from whatever screen.dat held (nil, an older version's
-- file, a file with a hole or a value of the wrong type): unknown keys are dropped, missing
-- or invalid ones get their default. Sizes are whole numbers; they are not clamped here.
function screen.normalize(config)
  local out = {}
  for k, v in pairs(defaults) do out[k] = v end
  if type(config) ~= "table" then return out end
  for k, v in pairs(config) do
    if defaults[k] ~= nil and type(v) == type(defaults[k]) then out[k] = v end
  end
  for _, k in ipairs{"SCREEN_WIDTH", "SCREEN_HEIGHT"} do
    out[k] = positive(out[k]) and math.floor(out[k]) or defaults[k]
  end
  if not (out.SCREEN_MSAA >= 0 and out.SCREEN_MSAA <= 16) then out.SCREEN_MSAA = defaults.SCREEN_MSAA end
  out.SCREEN_MSAA = math.floor(out.SCREEN_MSAA)
  return out
end

-- a window size that fits a desktop of desktopW x desktopH: at least the minimum size, at most
-- the desktop (a desktop smaller than the minimum wins). Without desktop dimensions only the
-- minimum applies.
function screen.clamp(w, h, desktopW, desktopH)
  w, h = math.max(w, screen.MIN_WIDTH), math.max(h, screen.MIN_HEIGHT)
  if positive(desktopW) then w = math.min(w, desktopW) end
  if positive(desktopH) then h = math.min(h, desktopH) end
  return math.floor(w), math.floor(h)
end

-- the love.window flags for a settings table (conf.lua's t.window and love.window.setMode).
function screen.windowFlags(config)
  return {
    fullscreen     = config.SCREEN_FULLSCREEN,
    fullscreentype = "desktop",
    vsync          = config.SCREEN_VSYNC and 1 or 0,
    msaa           = config.SCREEN_MSAA,
    resizable      = true,
    highdpi        = true,
    minwidth       = screen.MIN_WIDTH,
    minheight      = screen.MIN_HEIGHT,
  }
end

-- restore screen global variables; returns the settings.
function screen.restore()
  print("Loading screen settings...")

  local config = loader.loadTable("screen.dat")

  if not config then
    print(" * Could not load previous settings, using defaults.")
  else
    print(" * Restored previous screen settings.")
  end

  config = screen.normalize(config)
  for k, v in pairs(config) do _G[k] = v end
  return config
end

-- store screen global variables. windowW, windowH: the window size to remember (the size it
-- had before going fullscreen, while fullscreen); SCREEN_WIDTH and SCREEN_HEIGHT by default.
function screen.store(windowW, windowH)
  print("Saving screen settings.")
  local config = {}
  for k in pairs(defaults) do config[k] = _G[k] end
  config.SCREEN_WIDTH, config.SCREEN_HEIGHT = windowW or SCREEN_WIDTH, windowH or SCREEN_HEIGHT
  return loader.saveTable("screen.dat", screen.normalize(config))
end

return screen
