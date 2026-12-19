local screenLoader = require('utils.screenLoader')

-- dev smoke test (tools/smoke.lua), off unless COLUMNS_SMOKE=1
local SMOKE = os.getenv("COLUMNS_SMOKE") == "1"

function love.conf(t)
  t.identity = "lovely-columns" -- The name of the save directory (string)
  t.version = "11.5"            -- The LÖVE version this game was made for (string)

  love.filesystem.setIdentity(t.identity)
  if SMOKE then require("tools.smoke").conf(t) end
  local config = screenLoader.restore()

  -- the saved size is clamped to the desktop by game.display once the window exists.
  t.window.title  = "Columns"
  t.window.width  = math.max(config.SCREEN_WIDTH, screenLoader.MIN_WIDTH)
  t.window.height = math.max(config.SCREEN_HEIGHT, screenLoader.MIN_HEIGHT)
  for k, v in pairs(screenLoader.windowFlags(config)) do t.window[k] = v end

  t.modules.joystick = false  -- Enable the joystick module (boolean)
  t.modules.physics = false   -- Enable the physics module (boolean)
end
