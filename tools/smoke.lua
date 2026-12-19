-- Smoke test driver: plays through every screen on a fixed timeline, takes
-- screenshots and exits with status 0, or 1 and a traceback on any Lua error.
--
-- Off by default. Enabled only when the environment variable COLUMNS_SMOKE=1 is
-- set (see the hooks in conf.lua and main.lua), e.g.: COLUMNS_SMOKE=1 love .
--
-- In smoke mode the game uses its own save identity (lovely-columns-smoke), so
-- the player's settings are never read or written; that directory is cleared of
-- settings and screenshots at the start of each run. Audio is muted, real
-- keyboard and mouse input is ignored, and the real mouse cursor is never moved.
-- Screenshots land in the save directory, on macOS:
--   ~/Library/Application Support/LOVE/lovely-columns-smoke

local smoke = {}

smoke.IDENTITY = "lovely-columns-smoke"

local function log(fmt, ...)
  print(string.format("smoke " .. fmt, ...))
  io.stdout:flush()
end

-- Called from love.conf: switch to the smoke save directory and reset it, so
-- every run starts from the default settings.
function smoke.conf(t)
  t.identity = smoke.IDENTITY
  love.filesystem.setIdentity(t.identity)
  for _, name in ipairs(love.filesystem.getDirectoryItems("")) do
    if name:match("%.dat$") or name:match("%.png$") then love.filesystem.remove(name) end
  end
end

-- Called at the end of main.lua. game gives access to main.lua's locals:
--   game.getState(), game.setState(newState), game.transition(current, new)
function smoke.install(game)
  -- any Lua error: print it with a traceback and exit non-zero.
  function love.errorhandler(msg)
    print("smoke FAILED: " .. debug.traceback(tostring(msg), 2))
    io.stdout:flush()
    os.exit(1)
  end

  -- mute, and keep the game from turning the volume back up.
  love.audio.setVolume(0)
  love.audio.setVolume = function() end

  -- never move the real cursor, and keep it away from the menus so a
  -- mouse that happens to be over the window cannot select anything.
  love.mouse.setPosition = function() end
  love.mouse.getX = function() return -100 end
  love.mouse.getY = function() return -100 end
  love.mouse.getPosition = function() return -100, -100 end

  -- ignore real input; only the timeline below presses keys.
  local realKeypressed, synthetic = love.keypressed, false
  function love.keypressed(key, ...)
    if synthetic then return realKeypressed(key, ...) end
    log("ignored real key %s", tostring(key))
  end
  love.mousepressed = function() log("ignored real mouse click") end

  -- the screen menu's Apply sets the resolution picked in its list, which
  -- comes from the fullscreen modes; make sure the current window size is
  -- there so Apply keeps it and later screenshots stay comparable.
  local getFullscreenModes = love.window.getFullscreenModes
  love.window.getFullscreenModes = function(...)
    local modes = getFullscreenModes(...)
    local w, h = love.graphics.getDimensions()
    for _, m in ipairs(modes) do if m.width == w and m.height == h then return modes end end
    modes[#modes + 1] = {width = w, height = h}
    return modes
  end

  ------------------------------------------------------------------------------
  -- timeline helpers. Each step is {time, label, fn}.

  local plan, t, shots = {}, 0, {}
  local function at(dt, label, fn) t = t + dt; plan[#plan + 1] = {t, label, fn} end

  local function key(k)
    return "key " .. k, function()
      synthetic = true
      love.keypressed(k, k, false)
      synthetic = false
    end
  end

  local function shot(name)
    shots[#shots + 1] = name .. ".png"
    return "screenshot " .. name .. ".png", function() love.graphics.captureScreenshot(name .. ".png") end
  end

  local function go(label, makeState)
    return "go " .. label, function()
      game.setState(game.transition(game.getState(), makeState()))
    end
  end

  local current -- the last single-player game started
  local function single(n)
    return go("level " .. tostring(n), function()
      current = require('game.single')(n)
      return current
    end)
  end

  ------------------------------------------------------------------------------
  -- the tour

  at(0.1, "report screen constants", function()
    local K = require("game.constants")
    log("screen %dx%d  K.MENUS_X0=%s  K.MENUS_TITLE_Y0=%s",
      SCREEN_WIDTH, SCREEN_HEIGHT, tostring(K.MENUS_X0), tostring(K.MENUS_TITLE_Y0))
  end)
  at(0.9, shot("01-delay"))
  at(3.0, shot("02-intro"))
  at(0.2, key("return"))
  at(1.8, shot("03-mainmenu"))

  -- endless mode, with a forced particle burst, thunder and a message.
  at(0.2, single("endless"))
  for i = 1, 12 do
    at(0.25, key(i % 3 == 0 and "left" or "space"))
    at(0.05, key("up"))
  end
  at(0.1, "burst + thunder + message", function()
    local bursts = require('game.render.bursts')
    for c = 1, 6 do bursts.explode(c, c + 1, 10, 0.3) end
    require('game.render.thunder').trigger(0)
    current.addMessage("COMBO 3X !!!", true)
  end)
  at(0.4, shot("04-endless-burst"))
  at(1.5, shot("05-endless"))

  -- pause (stats), options, screen menu and its Apply.
  at(0.2, key("escape"))
  at(0.8, shot("06-pause"))
  at(0.2, key("down"))
  at(0.2, key("return"))
  at(0.8, shot("07-options"))
  at(0.2, key("return"))
  at(0.8, shot("08-screenmenu"))
  for _ = 1, 4 do at(0.2, key("down")) end
  at(0.3, shot("09-screenmenu-apply"))
  at(0.2, key("return"))
  at(1.0, "report screen after Apply", function()
    log("after Apply: %dx%d fullscreen=%s vsync=%s msaa=%s window=%dx%d",
      SCREEN_WIDTH, SCREEN_HEIGHT, tostring(SCREEN_FULLSCREEN), tostring(SCREEN_VSYNC),
      tostring(SCREEN_MSAA), love.graphics.getDimensions())
  end)
  at(0.2, key("escape"))
  at(0.3, key("escape"))
  at(0.3, key("escape"))
  at(0.8, shot("10-back-in-game"))

  -- levels (12 and 15 have pinned blocks).
  for _, n in ipairs{2, 3, 5, 8, 11, 12, 13, 15} do
    at(0.2, single(n))
    at(0.4, key("space"))
    at(0.6, key("space"))
    at(1.0, shot(string.format("11-level-%02d", n)))
  end

  at(0.2, go("game over", function() return require('game.menus.gameOver')(current) end))
  at(1.0, shot("20-gameover"))
  at(0.2, single(1))
  at(0.2, go("next level", function() return require('game.menus.next')(current) end))
  at(1.0, shot("21-next"))
  at(0.2, go("level list", function() return require('game.menus.levels')() end))
  at(1.0, shot("22-levels"))
  at(0.2, go("sound menu", function() return require('game.menus.sound')(game.getState()) end))
  at(0.2, key("right"))
  at(0.8, shot("23-sound"))
  at(0.2, go("visuals menu", function() return require('game.menus.visuals')(game.getState()) end))
  at(0.8, shot("24-visuals"))
  at(0.2, go("controls menu", function() return require('game.menus.controls')(game.getState()) end))
  at(0.8, shot("25-controls"))
  at(0.2, key("return"))
  at(0.8, shot("26-changekeys"))
  at(0.2, go("konami test screen", function()
    return require('game.intros.konami')(require('game.menus.main')())
  end))
  at(0.2, key("down"))
  at(0.2, key("right"))
  at(0.8, shot("27-konami"))
  for _, mode in ipairs(require('game.render.chunky').modes) do
    at(0.2, "background " .. mode, function() require('game.render.chunky').setMode(mode) end)
    at(1.2, shot("28-bg-" .. mode))
  end
  at(0.2, go("credits", function() return require('game.intros.credits')(require('game.menus.main')()) end))
  at(2.5, shot("29-credits"))

  at(0.5, "check screenshots and quit", function()
    local missing = {}
    for _, name in ipairs(shots) do
      if not love.filesystem.getInfo(name, "file") then missing[#missing + 1] = name end
    end
    if #missing > 0 then error("screenshots not written: " .. table.concat(missing, ", ")) end
    log("OK: %d steps, %d screenshots in %s", #plan, #shots, love.filesystem.getSaveDirectory())
    love.event.quit(0)
  end)

  ------------------------------------------------------------------------------
  -- run the plan from love.update.

  local clock, index, update = 0, 1, love.update
  function love.update(dt)
    update(dt)
    clock = clock + dt
    while plan[index] and clock >= plan[index][1] do
      local step = plan[index]
      index = index + 1
      log("%6.2fs  %s", clock, step[2])
      step[3]()
    end
  end

  log("enabled: %d steps over %.1fs, save directory %s", #plan, t, love.filesystem.getSaveDirectory())
end

return smoke
