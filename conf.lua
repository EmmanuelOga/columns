local screenLoader = require('utils.screenLoader')

-- dev smoke test (tools/smoke.lua), off unless COLUMNS_SMOKE=1
local SMOKE = os.getenv("COLUMNS_SMOKE") == "1"

function love.conf(t)
  t.identity = "lovely-columns" -- The name of the save directory (string)
  t.version = "11.5"            -- The LÖVE version this game was made for (string)

  love.filesystem.setIdentity(t.identity)
  if SMOKE then require("tools.smoke").conf(t) end
  screenLoader.restore()

  t.window.title      = "Columns"
  t.window.width      = SCREEN_WIDTH
  t.window.height     = SCREEN_HEIGHT
  t.window.fullscreen = SCREEN_FULLSCREEN
  t.window.vsync      = SCREEN_VSYNC and 1 or 0
  t.window.msaa       = SCREEN_MSAA

  t.modules.joystick = false  -- Enable the joystick module (boolean)
  t.modules.physics = false   -- Enable the physics module (boolean)
end
