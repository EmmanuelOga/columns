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
  for _, name in ipairs(love.filesystem.getDirectoryItems("recordings")) do
    love.filesystem.remove("recordings/" .. name)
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

  -- the game must never move the real cursor (menus get mouse events, see below).
  love.mouse.setPosition = function() error("smoke: the game moved the real mouse cursor") end

  -- ignore real input; only the timeline below presses and releases keys.
  local realKeypressed, realKeyreleased, synthetic = love.keypressed, love.keyreleased, false
  function love.keypressed(key, ...)
    if synthetic then return realKeypressed(key, ...) end
    log("ignored real key %s", tostring(key))
  end
  function love.keyreleased(key, ...)
    if synthetic then return realKeyreleased(key, ...) end
  end

  -- count the events of every sim.step the game makes (the game calls it through the
  -- module table, so wrapping it here sees them all).
  local sim = require("core.sim")
  local seen, onEvent = {}, nil
  local step = sim.step
  sim.step = function(state, actions)
    local events = step(state, actions)
    for _, e in ipairs(events) do
      seen[e.type] = (seen[e.type] or 0) + 1
      if onEvent then onEvent(e) end
    end
    return events
  end
  -- game.frame's cost under LuaJIT: every call timed, by what the game was doing (playing,
  -- rewinding); and the frame rate, sampled every second.
  local frameModule = require("game.frame")
  local frameAt = frameModule.at
  local cost = { play = { n = 0, sum = 0, worst = 0 }, rewind = { n = 0, sum = 0, worst = 0 } }
  local costMode = "play"
  frameModule.at = function(...)
    local t0 = love.timer.getTime()
    local data = frameAt(...)
    local dt = love.timer.getTime() - t0
    local c = cost[costMode]
    c.n, c.sum, c.worst = c.n + 1, c.sum + dt, math.max(c.worst, dt)
    return data
  end
  local fps = {}

  -- real mouse events are ignored; sendMouse below sends synthetic ones.
  local realMouse = {}
  for _, name in ipairs{"mousepressed", "mousemoved", "wheelmoved"} do
    realMouse[name] = love[name]
    love[name] = function()
      if name == "mousepressed" then log("ignored real mouse click") end
    end
  end


  ------------------------------------------------------------------------------
  -- timeline helpers. Each step is {delay, label, fn}: fn runs delay seconds after the
  -- previous step finished. A step whose fn returns a function waits: that function is
  -- called every frame with dt until it returns true (or the step's timeout passes).

  local plan, total, shots, later = {}, 0, {}, {}
  local function at(dt, label, fn) total = total + dt; plan[#plan + 1] = {dt, label, fn} end

  local function sendKey(k, down)
    synthetic = true
    if down then love.keypressed(k, k, false) else love.keyreleased(k, k) end
    synthetic = false
  end

  -- press and release in the same frame: the press must still act on the next tick.
  local function key(k)
    return "key " .. k, function() sendKey(k, true); sendKey(k, false) end
  end
  -- a synthetic mouse event, through main.lua's handler.
  local function sendMouse(name, ...) return realMouse[name](...) end

  local function keyDown(k) return "key down " .. k, function() sendKey(k, true) end end
  local function keyUp(k) return "key up " .. k, function() sendKey(k, false) end end

  -- love.graphics.getStats() of the last frame drawn (they are reset when it is presented).
  local lastStats
  local realDraw = love.draw
  -- per skin, while perfSkin is set: the CPU time of love.draw, the draw calls, the frame time
  local perfSkin, perf = nil, {}
  local currentStep -- the label of the step running (the plan below)
  function love.draw()
    local t0 = love.timer.getTime()
    realDraw()
    local spent = love.timer.getTime() - t0
    lastStats = love.graphics.getStats()
    if perfSkin then
      local p = perf[perfSkin]
      p.n, p.draw, p.worstDraw = p.n + 1, p.draw + spent, math.max(p.worstDraw, spent)
      p.calls, p.worstCalls = p.calls + lastStats.drawcalls, math.max(p.worstCalls, lastStats.drawcalls)
      local dt = love.timer.getDelta()
      if dt > p.worstDt then p.worstAt = currentStep end
      if dt > 0.0125 then -- (slower than 80 frames a second)
        p.slow = p.slow + 1
        local k = tostring(currentStep)
        p.slowAt[k] = (p.slowAt[k] or 0) + 1
      end
      p.dt, p.worstDt = p.dt + dt, math.max(p.worstDt, dt)
    end
  end

  local function capture(name)
    shots[#shots + 1] = name .. ".png"
    love.graphics.captureScreenshot(name .. ".png")
    if lastStats then
      log("stats before %s: %d draw calls (%d batched), %d canvas switches, %d shader switches",
        name, lastStats.drawcalls, lastStats.drawcallsbatched or 0, lastStats.canvasswitches, lastStats.shaderswitches)
    end
  end

  local function shot(name)
    return "screenshot " .. name .. ".png", function() capture(name) end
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

  local function waitFor(label, timeout, predicate)
    return label, function()
      local waited = 0
      return function(dt)
        waited = waited + dt
        if predicate() then return true end
        if waited > timeout then error("smoke: timed out (" .. timeout .. "s) waiting for: " .. label) end
      end
    end
  end

  -- plays the current game with the keys a player would use: for each piece, moves it to the
  -- next column of cols and hard drops it, one key per sim tick, only while a piece falls.
  local function play(label, drops, cols, timeout)
    local done, lastTick, lastX = 0, nil, nil
    return waitFor(label, timeout, function()
      local K = require("game.constants")
      local state = current.getState()
      if done >= drops or state.phase == "over" or state.phase == "won" then return true end
      if game.getState() ~= current or state.phase ~= "falling" or state.tick == lastTick then return false end
      lastTick = state.tick
      local target = cols[done % #cols + 1]
      local x = state.piece.x
      if x == target or x == lastX then -- there, or blocked
        sendKey(K.KEYS_SINGLE.DROP, true); sendKey(K.KEYS_SINGLE.DROP, false)
        done, lastX = done + 1, nil
      else
        local k = target < x and K.KEYS_SINGLE.LEFT or K.KEYS_SINGLE.RIGHT
        sendKey(k, true); sendKey(k, false)
        lastX = x
      end
      return false
    end)
  end

  ------------------------------------------------------------------------------
  -- the tour

  at(0.1, "report screen constants", function()
    local K = require("game.constants")
    log("screen %dx%d  K.MENUS_X0=%s  K.MENUS_TITLE_Y0=%s",
      SCREEN_WIDTH, SCREEN_HEIGHT, tostring(K.MENUS_X0), tostring(K.MENUS_TITLE_Y0))
    local mw, mh, flags = love.window.getMode()
    local pw, ph = love.graphics.getPixelDimensions()
    local dw, dh = love.window.getDesktopDimensions()
    log("units: getDimensions %dx%d, getPixelDimensions %dx%d, DPI scale %s, getMode %dx%d (highdpi=%s), desktop %dx%d, gem %d",
      love.graphics.getWidth(), love.graphics.getHeight(), pw, ph, tostring(love.graphics.getDPIScale()),
      mw, mh, tostring(flags.highdpi), dw, dh, K.GEM_SIZE)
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
  at(0.1, "thunder (the intros' tween)", function() require('game.render.thunder').trigger(0) end)
  at(0.1, shot("04-endless-burst"))
  at(1.5, shot("05-endless"))

  -- pause (stats), options, screen menu and its Apply (which keeps the window as it is).
  at(0.2, key("escape"))
  at(0.8, shot("06-pause"))
  at(0.2, key("return")) -- the first entry: Options
  at(0.8, shot("07-options"))
  at(0.2, key("return"))
  at(0.8, shot("08-screenmenu"))
  for _ = 1, 3 do at(0.2, key("down")) end -- fullscreen, vsync, MSAA, Apply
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

  -- what the driver saw at each spawn: marks[pieces] = { board, cells, next, tick } of the
  -- state right after that piece spawned. Once checkSpawns is set, a spawn of a piece number
  -- seen before must bring the same piece and next piece.
  local marks, checkSpawns, spawnsChecked = {}, false, 0
  local function sameCells(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] end
  local function mark(state)
    local old = marks[state.pieces]
    if checkSpawns and old then
      if not (sameCells(state.piece.cells, old.cells) and sameCells(state.next, old.next)) then
        error(string.format("smoke: piece %d after the rewind is not the piece seen before", state.pieces))
      end
      spawnsChecked = spawnsChecked + 1
    end
    marks[state.pieces] = {
      board = require("core.board").copy(state.board), tick = state.tick,
      cells = { state.piece.cells[1], state.piece.cells[2], state.piece.cells[3] },
      next = { state.next[1], state.next[2], state.next[3] },
    }
  end
  -- level 1 played with scripted keys (fixed seed): pieces lock, gems clear and fall.
  -- The first clear is photographed while its gems vanish and after it.
  at(0.2, single(1))
  at(0.1, "watch for the first clear", function()
    local done = false
    mark(current.getState())
    onEvent = function(e)
      if e.type == "spawned" then mark(current.getState()) end
      if e.type == "cleared" and not done then
        done = true
        log("first clear: %d cells", #e.result.cleared)
        local bursts = require('game.skins.classic.particles')
        local drawnBefore = bursts.total()
        later[#later + 1] = { 0.25, function()
          capture("12-level01-clearing")
          local n = bursts.total() - drawnBefore
          if n == 0 or bursts.count() == 0 then error("smoke: the first clear drew no particles") end
          log("particles OK: %d particle sprites drawn since the clear, %d in the last frame, %d colours",
            n, bursts.count(), bursts.systems)
        end }
        later[#later + 1] = { 1.5, function() capture("13-level01-after-clear") end }
      end
    end
  end)
  at(0.3, keyDown("left")) -- held: auto repeat walks the piece to the wall
  at(0.5, keyUp("left"))
  at(0.1, play("level 1: 12 pieces", 12, { 1, 2, 3, 1, 2, 3 }, 30))
  at(0.1, waitFor("level 1: the clears are over", 10, function()
    return current.getState().phase == "falling"
  end))
  at(1.8, shot("14-level01-play"))
  at(0.1, "check the clear was photographed", function()
    if (seen.cleared or 0) == 0 then error("smoke: no 'cleared' event while playing level 1") end
  end)

  -- pause during play: the stats must be there.
  at(0.2, key("escape"))
  at(0.8, shot("15-pause-stats"))
  at(0.1, "check the pause stats", function()
    local rows, found = current.scores.stats(), {}
    for _, row in ipairs(rows) do if row[1] == "data" then found[row[2]] = row[3] end end
    log("pause stats: Level Play Time=%s Level Matches=%s Total Matches=%s TOTAL SCORE=%s Keys=%s",
      tostring(found["Level Play Time"]), tostring(found["Level Matches"]), tostring(found["Total Matches"]),
      tostring(found["TOTAL SCORE"]), tostring(found["Keys Pressed"]))
    if not (found["Level Matches"] and found["Level Matches"] > 0) then error("smoke: pause stats show no matches") end
    if found["Level Play Time"] == "00:00" then error("smoke: pause stats show no play time") end
    if not (found["TOTAL SCORE"] and found["TOTAL SCORE"] > 0) then error("smoke: pause stats show no score") end
  end)
  at(0.2, key("escape")) -- back to the game
  at(0.5, "check the game is back", function()
    if game.getState() ~= current then error("smoke: escape in the pause menu did not return to the game") end
  end)

  -- the rewind key, held: the playhead goes back (T decreases), faster and faster; every
  -- frame drawn going back is the frame drawn at that T going forward; on release play
  -- resumes from there with the same pieces.
  local K = require("game.constants")
  local framecheck = require("tests.support.framecheck")
  local function noIndicator(data)
    local copy = {}
    for k, v in pairs(data) do copy[k] = v end
    copy.indicator = nil
    return framecheck.serialize(copy)
  end
  local drawnForward = {} -- the last frames drawn going forward: { T, serialized }
  local function watchForward()
    return "record the frames drawn going forward", function()
      local frames = 0
      return function()
        local s = current.getSession()
        if not s.isRewinding and s.rate == 1 then
          drawnForward[#drawnForward + 1] = { s.T, noIndicator(current.frame()) }
          if #drawnForward > 400 then table.remove(drawnForward, 1) end
        end
        frames = frames + 1
        return frames >= 150
      end
    end
  end
  local piecesBefore, T0, head0, rates = nil, nil, nil, {}
  at(0.1, watchForward())
  at(0.1, "before the rewind", function()
    local s = current.getSession()
    if s.state.phase ~= "falling" then error("smoke: level 1 is not falling before the rewind") end
    piecesBefore, T0, head0 = s.state.pieces, s.T, s.state.tick
    log("before the rewind: T = %.3f, head %d, piece %d", T0, head0, piecesBefore)
  end)
  at(0.1, shot("15a-level01-before-rewind"))
  at(0.05, keyDown(K.KEYS_SINGLE.REWIND))
  at(0.05, "rewinding: costs counted apart", function() costMode = "rewind" end)
  local compared = 0
  at(0.01, "compare the frames going back with the forward ones", function()
    local waited = 0
    return function(dt)
      waited = waited + dt
      local s = current.getSession()
      rates[#rates + 1] = -s.rate
      -- this frame's T against the forward frames: the one drawn at exactly this T is rare, so
      -- the game's frame cache draws the forward Ts again and they must be what was drawn
      for _, f in ipairs(drawnForward) do
        if f[1] > s.T and not f.checked then
          f.checked = true
          local again = noIndicator(require("game.frame").at(s.frames, s.timeline, f[1], current.frameOptions()))
          if again ~= f[2] then error(string.format("smoke: the frame at T = %.4f differs from the one drawn going forward", f[1])) end
          compared = compared + 1
        end
      end
      return waited >= 1.4
    end
  end)
  at(0.01, shot("15b-level01-rewinding"))
  at(0.01, "check the rewind so far", function()
    local s = current.getSession()
    if not s.isRewinding then error("smoke: the rewind key is down and the game is not rewinding") end
    if s.T >= T0 then error(string.format("smoke: T did not decrease while rewinding (%.3f -> %.3f)", T0, s.T)) end
    if rates[#rates] <= rates[2] * 1.5 then error(string.format("smoke: the rewind rate did not grow (%.2f -> %.2f)", rates[2], rates[#rates])) end
    if compared == 0 then error("smoke: no forward frame was passed going back") end
    if not current.frame().indicator then error("smoke: no rewind indicator in the frame") end
    log("rewind OK: T %.3f -> %.3f, rate %.2fx -> %.2fx, %d forward frames drawn again identically, indicator %s",
      T0, s.T, rates[2], rates[#rates], compared, framecheck.serialize(current.frame().indicator))
  end)
  local releasedAt
  at(0.01, "key up rewind (and check the truncate)", function()
    local s = current.getSession()
    local T = s.T
    sendKey(K.KEYS_SINGLE.REWIND, false)
    releasedAt = math.floor(T)
    if s.state.tick ~= releasedAt or s.T ~= T then
      error(string.format("smoke: released at T = %.4f, the game is at tick %d, T %.4f", T, s.state.tick, s.T))
    end
    costMode = "play"
    checkSpawns = true
    log("rewind OK: released at T = %.4f, play resumes at tick %d, piece %d", T, releasedAt, s.state.pieces)
  end)
  at(0.3, shot("15c-level01-after-release"))
  -- a different future: other columns. The same pieces must come again.
  at(0.1, play("level 1 after the rewind: 4 pieces elsewhere", 4, { 7, 8, 9 }, 30))
  at(0.1, waitFor("level 1 after the rewind: falling again", 10, function()
    return current.getState().phase == "falling"
  end))
  at(0.5, shot("15d-level01-after-rewind-play"))
  at(0.1, "check the pieces came again", function()
    if spawnsChecked == 0 then error("smoke: no piece spawned after the rewind was compared with the one seen before") end
    log("rewind OK: %d pieces spawned after the rewind, each the same piece and next piece as before", spawnsChecked)
    onEvent, checkSpawns = nil, false
  end)
  -- held down to T = 0: the level's starting board (the frame of tick 0); and MARK while rewinding.
  local markedAt
  at(0.1, keyDown(K.KEYS_SINGLE.REWIND))
  at(0.05, "rewinding to the start", function() costMode = "rewind" end)
  at(0.4, "key mark while rewinding", function()
    markedAt = math.floor(current.getSession().T)
    sendKey(K.KEYS_SINGLE.MARK, true); sendKey(K.KEYS_SINGLE.MARK, false)
  end)
  at(0.01, waitFor("rewound to T = 0", 15, function() return current.getSession().T == 0 end))
  at(0.2, shot("15e-level01-rewound-to-start"))
  at(0.01, "check the start", function()
    local s = current.getSession()
    -- (while the key is held the live state is still the head's; tick 0 is the timeline's)
    if not require("core.board").equals(require("core.timeline").at(s.timeline, 0).board, marks[1].board) then
      error("smoke: at T = 0 the board is not the level's starting board")
    end
    local fresh = noIndicator(require("game.frame").at(require("game.frame").new(), s.timeline, 0, current.frameOptions()))
    if fresh ~= noIndicator(current.frame()) then error("smoke: the frame at T = 0 is not the frame of tick 0") end
    log("rewind OK: held to T = 0 (top rate %.1fx), the level's starting board and the frame of tick 0", -s.rate)
    sendKey(K.KEYS_SINGLE.REWIND, false)
    costMode = "play"
    if s.state.tick ~= 0 then error("smoke: released at T = 0, the game is at tick " .. s.state.tick) end
    if not require("core.board").equals(s.state.board, marks[1].board) then error("smoke: released at T = 0, not the starting board") end
  end)
  at(0.5, play("level 1 from the start again: 3 pieces", 3, { 2, 4, 6 }, 30))

  -- the pause menu has no Rewind any more.
  at(0.2, key("escape"))
  at(0.4, shot("15f-pause-no-rewind"))
  at(0.1, "check the pause menu", function()
    for _, label in ipairs(game.getState().labels()) do
      if label:find("Rewind") then error("smoke: the pause menu still has " .. label) end
    end
    log("pause menu OK: %s", table.concat(game.getState().labels(), ", "))
  end)
  at(0.2, key("escape"))

  -- the MARK key ("that looked wrong"): a mark in the recording, saved at once; the recording
  -- replays headless (tests/support/replayer.lua, what tools/replay.lua runs) with every
  -- invariant and the drawn-versus-simulated check, to the fingerprint the game saved.
  at(0.2, "key mark", function()
    local k = require("game.constants").KEYS_SINGLE.MARK
    sendKey(k, true); sendKey(k, false)
  end)
  at(0.3, "check the recording replays (and the mark made while rewinding)", function()
    local name = current.recordingName()
    if not name then error("smoke: the MARK key saved no recording") end
    local path = require("game.recordings").DIR .. "/" .. name
    local data = require("utils.sandbox")(love.filesystem.read(path), "@" .. path)
    if type(data) ~= "table" or not data.log:find("#") then error("smoke: the recording " .. path .. " has no mark") end
    if not data.log:find("#" .. markedAt .. " ", 1, true) then
      error("smoke: the mark made while rewinding (tick " .. markedAt .. ") is not in " .. path)
    end
    local summary = require("tests.support.replayer").run(data, { loadLevel = require("game.levelLoader") })
    if summary.violation then error("smoke: replaying " .. path .. ": " .. summary.violation.message) end
    if summary.marks < 2 then error("smoke: " .. summary.marks .. " marks replayed, expected 2") end
    if not summary.same then
      error(string.format("smoke: replaying %s ends in %s, the game saved %s", path, summary.final, tostring(data.final)))
    end
    log("recording OK: %s, %d steps, %d rewinds, %d mark(s), replays to the same fingerprint %s",
      path, summary.steps, summary.rewinds, summary.marks, summary.final)
  end)

  -- resizing the window, during play and with a menu shown: the game goes on with the same sim
  -- state (the same table, the same pieces and board), laid out for the new size.
  local display = require("game.display")
  local function resizeTo(w, h)
    return "resize to " .. w .. "x" .. h, function()
      local game0 = current
      local state = game0.getState()
      local pieces, board = state.pieces, require("core.board").copy(state.board)
      love.window.updateMode(w, h)
      display.refresh() -- what love.resize or the next love.update would do
      if SCREEN_WIDTH ~= w or SCREEN_HEIGHT ~= h then
        error(string.format("smoke: asked for a %dx%d window, the game has %dx%d", w, h, SCREEN_WIDTH, SCREEN_HEIGHT))
      end
      local after = game0.getState()
      if after ~= state or after.pieces ~= pieces or not require("core.board").equals(after.board, board) then
        error("smoke: the sim state changed with the resize")
      end
      local K = require("game.constants")
      log("resize OK: %dx%d, gem %d, board at %d,%d; same sim state, piece %d, same board",
        SCREEN_WIDTH, SCREEN_HEIGHT, K.GEM_SIZE, K.SINGLE.BOARD.x, K.SINGLE.BOARD.y, after.pieces)
    end
  end
  at(0.1, resizeTo(1024, 600))
  at(0.6, shot("18-resized-1024x600-game"))
  at(0.1, resizeTo(800, 600))
  at(0.6, shot("18b-resized-back-game"))
  at(0.1, key("escape"))
  at(0.4, resizeTo(1024, 600))
  at(0.6, shot("18c-resized-1024x600-pause"))
  at(0.1, resizeTo(800, 600))
  at(0.6, shot("18d-resized-back-pause"))
  at(0.1, key("escape"))
  at(0.2, "check the game is back after the resizes", function()
    if game.getState() ~= current then error("smoke: escape after the resizes did not return to the game") end
  end)

  -- a timer level: the countdown moves.
  at(0.2, single(4))
  at(0.5, shot("16-level04-timer"))
  local countdownBefore
  at(0.1, "read the countdown", function() countdownBefore = current.getState().countdown end)
  at(3.0, shot("17-level04-timer-later"))
  at(0.1, "check the countdown moved", function()
    local state = current.getState()
    log("countdown %s -> %s (of %d)", tostring(countdownBefore), tostring(state.countdown), state.config.countdownStart)
    if state.countdown >= countdownBefore then error("smoke: the countdown did not move") end
  end)

  -- levels (12 and 15 have pinned blocks and selected gems, 5 arrows).
  for _, n in ipairs{2, 3, 5, 8, 11, 12, 13, 15} do
    at(0.2, single(n))
    at(0.4, key("space"))
    at(0.6, key("space"))
    at(1.0, shot(string.format("11-level-%02d", n)))
  end


  -- the skins (game/skins/): each one on the same games: a level in play, a clear in progress,
  -- a rewind in progress, a timer level, levels with bombs, pinned and selected gems and stays
  -- counters, a wide window; the CPU time of its frames and its draw calls are measured.
  local skinsList = require("game.skins").list()
  local host = require("game.skins.host")
  log("skins installed: %d", #skinsList)
  for _, s in ipairs(skinsList) do
    local name = s.name
    at(0.2, "skin " .. name, function()
      require("game.constants").SKIN = name
      perf[name] = { n = 0, draw = 0, worstDraw = 0, calls = 0, worstCalls = 0, dt = 0, worstDt = 0, slow = 0, slowAt = {} }
    end)
    at(0.1, single(1))
    at(0.2, "skin " .. name .. ": measure, watch for the first clear", function()
      if host.active() ~= name then error("smoke: the skin drawing is " .. tostring(host.active()) .. ", not " .. name) end
      perfSkin = name
      local done = false
      onEvent = function(e)
        if e.type == "cleared" and not done then
          done = true
          later[#later + 1] = { 0.25, function() capture(name .. "-a-clearing") end }
        end
      end
    end)
    at(0.1, play("skin " .. name .. ": level 1, 12 pieces", 12, { 1, 2, 3, 1, 2, 3 }, 30))
    at(0.1, waitFor("skin " .. name .. ": the clears are over", 10, function() return current.getState().phase == "falling" end))
    at(0.6, shot(name .. "-b-play"))
    at(0.05, keyDown(K.KEYS_SINGLE.REWIND))
    at(1.2, shot(name .. "-c-rewinding"))
    at(0.05, keyUp(K.KEYS_SINGLE.REWIND))
    at(0.2, single(4))
    at(1.0, shot(name .. "-d-timer"))
    at(0.2, single(5))
    at(0.3, key("space"))
    at(1.0, shot(name .. "-e-bombs-selected"))
    at(0.2, single(12))
    at(0.3, key("space"))
    at(1.0, shot(name .. "-f-pinned-selected"))
    at(0.2, single(7))
    at(1.0, shot(name .. "-g-stays"))
    at(0.1, resizeTo(1400, 560))
    at(0.8, shot(name .. "-h-wide"))
    at(0.1, resizeTo(800, 600))
    -- the end of a level: a game over (every piece in the middle column) and a win (level 1 with
    -- its goal lowered to one gem for this game only: the first clear wins)
    at(0.2, single(1))
    at(0.1, play("skin " .. name .. ": pile up to game over", 40, { 5 }, 30))
    at(0.1, waitFor("skin " .. name .. ": game over", 10, function() return current.getState().phase == "over" end))
    at(0.8, shot(name .. "-i-over"))
    at(0.2, single(1))
    at(0.1, "skin " .. name .. ": an easy goal", function()
      current.level.checkObjectives = function(v) return v.levelMatches >= 1 end
    end)
    at(0.1, play("skin " .. name .. ": play to a win", 30, { 1, 2, 3, 1, 2, 3 }, 30))
    at(0.1, waitFor("skin " .. name .. ": won", 10, function() return current.getState().phase == "won" end))
    at(0.8, shot(name .. "-j-won"))
    at(0.2, "skin " .. name .. ": done", function() perfSkin = nil; onEvent = nil end)
  end

  -- a skin changed in the middle of a game, from the pause menu's Options > Visuals: the game
  -- goes on, the same state, the playhead where it was
  local switchFrom
  at(0.2, "skins: back to Classic", function() require("game.constants").SKIN = "classic" end)
  at(0.1, single(1))
  at(0.1, play("skins: level 1, 4 pieces", 4, { 2, 8 }, 20))
  at(0.5, "skins: before the switch", function()
    local s = current.getSession()
    switchFrom = { state = s.state, session = s, T = s.T, skin = host.active() }
  end)
  at(0.1, key("escape"))
  at(0.3, key("return")) -- Options
  at(0.3, key("down"))
  at(0.1, key("down"))
  at(0.1, key("return")) -- Visuals
  for _ = 1, 8 do at(0.05, key("down")) end -- the Skin entry
  at(0.2, shot("skins-1-visuals-menu"))
  at(0.1, key("right")) -- the next skin
  at(0.2, key("escape"))
  at(0.2, key("escape"))
  at(0.2, key("escape"))
  at(0.3, "check the skin changed mid-game", function()
    local K = require("game.constants")
    if game.getState() ~= current then error("smoke: not back in the game after the skin switch") end
    local s = current.getSession()
    if s ~= switchFrom.session or s.state ~= switchFrom.state then error("smoke: the game's state is another object after the skin switch") end
    if s.T < switchFrom.T or s.T - switchFrom.T > 40 then
      error(string.format("smoke: the playhead jumped with the skin switch: %.3f -> %.3f", switchFrom.T, s.T))
    end
    if K.SKIN == switchFrom.skin or host.active() ~= K.SKIN then
      error("smoke: the skin did not change: " .. tostring(switchFrom.skin) .. " -> " .. tostring(host.active()) .. " (setting " .. tostring(K.SKIN) .. ")")
    end
    log("skins OK: switched mid-game from %s to %s; same state, T %.3f -> %.3f", switchFrom.skin, host.active(), switchFrom.T, s.T)
  end)
  at(0.2, shot("skins-2-switched-midgame"))

  -- a broken skin (it raises an error in draw; registered for the smoke test only): Classic
  -- takes over, the game goes on
  local brokenFrom
  at(0.1, "skins: the broken test skin", function()
    local skins = require("game.skins")
    skins.register("broken", "tests.skins.broken")
    brokenFrom = { failures = host.failures(), T = current.getSession().T, state = current.getSession().state }
    require("game.constants").SKIN = "broken"
  end)
  at(0.5, shot("skins-3-broken-fallback"))
  at(0.1, "check the fallback to Classic", function()
    local K = require("game.constants")
    if host.failures() ~= brokenFrom.failures + 1 then error("smoke: the broken skin did not fail once (" .. host.failures() - brokenFrom.failures .. ")") end
    if host.active() ~= "classic" or K.SKIN ~= "classic" then error("smoke: after the broken skin the skin is " .. tostring(host.active())) end
    if game.getState() ~= current or current.getSession().T <= brokenFrom.T then error("smoke: the game did not go on after the broken skin") end
    if not host.note() then error("smoke: no note on screen about the broken skin") end
    log("skins OK: the broken skin fell back to Classic (%s); T %.3f -> %.3f", host.note(), brokenFrom.T, current.getSession().T)
    require("game.skins").register("broken", nil)
  end)

  -- a real game over: pile every piece in the middle column.
  at(0.2, single(1))
  at(0.1, play("level 1: pile up to game over", 40, { 5 }, 30))
  at(0.1, waitFor("game over screen", 15, function() return game.getState() ~= current end))
  at(1.0, shot("20-gameover"))
  at(0.1, "check the game over menu", function()
    for _, label in ipairs(game.getState().labels()) do
      if label:find("Rewind") then error("smoke: the game over menu still has " .. label) end
    end
    log("game over menu OK: %s", table.concat(game.getState().labels(), ", "))
  end)
  at(0.2, keyDown(require("game.constants").KEYS_SINGLE.REWIND))
  at(0.05, "check the game over rewind started", function()
    if game.getState() ~= current then error("smoke: the rewind key on the game over screen did not return to the game") end
    if not current.rewinding() then error("smoke: the game is back but not rewinding") end
  end)
  at(0.25, shot("20a-gameover-rewinding"))
  at(0.05, keyUp(require("game.constants").KEYS_SINGLE.REWIND))
  at(0.05, "check the game over rewind", function()
    local state = current.getState()
    if state.phase == "over" then error("smoke: after rewinding from game over the phase is still over") end
    log("rewind OK: from game over back to tick %d, piece %d, phase %s", state.tick, state.pieces, state.phase)
  end)
  at(0.3, shot("20b-gameover-rewound"))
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
  -- the mouse in a long menu (10 items, 7 shown): hover, the wheel on a multiple choice item,
  -- the "..more.." row, the wheel scrolling, a click on Back.
  local visualsMenu
  local function rowY(i) -- the middle of the i-th shown row
    local K = require("game.constants")
    local H = K.MENUS_FONT:getHeight(" ")
    return K.MENUS_Y0 + (i - 1) * H * 1.1 + H / 2
  end
  at(0.1, "mouse: hover and wheel in the visuals menu", function()
    local K = require("game.constants")
    visualsMenu = game.getState()
    sendMouse("mousemoved", SCREEN_WIDTH / 2, rowY(3), 0, 1, false)
    if visualsMenu.currentSelection() ~= 3 then
      error("smoke: hovering row 3 selected " .. tostring(visualsMenu.currentSelection()))
    end
    local thunder = K.THUNDER_ENABLED
    sendMouse("wheelmoved", 0, -1)
    if K.THUNDER_ENABLED == thunder then error("smoke: the wheel on 'Fade to White' did not change it") end
    sendMouse("wheelmoved", 0, 1)
    if K.THUNDER_ENABLED ~= thunder then error("smoke: the wheel back did not restore 'Fade to White'") end
    sendMouse("mousemoved", SCREEN_WIDTH / 2, rowY(6), 0, 1, false)
    if visualsMenu.currentSelection() ~= 6 then error("smoke: hovering row 6 did not select item 6") end
    log("mouse OK: hover selects the row under the pointer, the wheel steps an option and back")
  end)
  at(0.3, shot("24b-visuals-mouse"))
  at(0.1, "mouse: scroll the visuals menu", function()
    sendMouse("mousemoved", SCREEN_WIDTH / 2, rowY(8), 0, 1, false) -- the lower "..more.."
    sendMouse("mousepressed", SCREEN_WIDTH / 2, rowY(8), 1, false, 1)
    if visualsMenu.start ~= 2 then error("smoke: a click on ..more.. left the menu at " .. visualsMenu.start) end
    sendMouse("wheelmoved", 0, 1) -- still over ..more..: the wheel scrolls back up
    if visualsMenu.start ~= 1 then error("smoke: the wheel up left the menu at " .. visualsMenu.start) end
    for _ = 1, 4 do sendMouse("wheelmoved", 0, -1) end -- the fourth one is past the end (10 items, 7 shown)
    if visualsMenu.start ~= 4 then error("smoke: four wheel steps down left the menu at " .. visualsMenu.start) end
    log("mouse OK: ..more.. and the wheel scroll the long menu (start %d)", visualsMenu.start)
  end)
  at(0.3, shot("24c-visuals-scrolled"))
  at(0.1, "mouse: click Back", function()
    sendMouse("mousemoved", SCREEN_WIDTH / 4, rowY(7), 0, 1, false) -- item 10, Back
    if visualsMenu.currentSelection() ~= 10 then error("smoke: hovering the last row did not select Back") end
    sendMouse("mousepressed", SCREEN_WIDTH / 4, rowY(7), 1, false, 1)
    if game.getState() == visualsMenu then error("smoke: clicking Back did not leave the visuals menu") end
    log("mouse OK: a click on Back left the menu")
  end)
  at(0.2, go("controls menu", function() return require('game.menus.controls')(game.getState()) end))
  at(0.8, shot("25-controls"))
  at(0.2, key("return"))
  at(0.8, shot("26-changekeys"))
  at(0.2, go("konami test screen", function()
    return require('game.intros.konami')(require('game.menus.main')())
  end))
  at(0.2, key("right")) -- the first item (BGM) is highlighted from the start
  at(0.8, shot("27-konami"))
  local framesBefore
  for _, mode in ipairs(require('game.render.chunky').modes) do
    at(0.2, "background " .. mode, function()
      local chunky = require('game.render.chunky')
      chunky.setMode(mode)
      framesBefore = chunky.presentedFrames()
    end)
    at(1.2, shot("28-bg-" .. mode))
    at(0.0, "check the background texture: " .. mode, function()
      local frames = require('game.render.chunky').presentedFrames() - framesBefore
      if frames < 1 then error("smoke: no background frame drawn through the texture for " .. mode) end
      log("background OK: %s, %d frames drawn through the texture", mode, frames)
    end)
  end
  at(0.2, go("credits", function() return require('game.intros.credits')(require('game.menus.main')()) end))
  at(2.5, shot("29-credits"))

  -- fullscreen on and off once (desktop fullscreen; on macOS it animates into its own space).
  -- Not a failure if the window manager does not switch within a few seconds: logged as skipped.
  local function waitSize(label, timeout, pred)
    return label, function()
      local waited = 0
      return function(dt)
        waited = waited + dt
        if pred() then log("%s: %dx%d after %.1fs", label, SCREEN_WIDTH, SCREEN_HEIGHT, waited); return true end
        if waited > timeout then log("%s: SKIPPED, still %dx%d after %.1fs", label, SCREEN_WIDTH, SCREEN_HEIGHT, waited); return true end
      end
    end
  end
  at(0.1, "fullscreen on", function() display.setFullscreen(true) end)
  at(0.0, waitSize("fullscreen on", 5, function() return love.window.getFullscreen() and SCREEN_WIDTH ~= 800 end))
  at(1.0, shot("30-fullscreen"))
  at(0.1, "fullscreen off", function() display.setFullscreen(false) end)
  at(0.0, waitSize("fullscreen off", 5, function() return not love.window.getFullscreen() and SCREEN_WIDTH == 800 and SCREEN_HEIGHT == 600 end))
  at(1.0, shot("31-windowed-again"))

  at(0.1, "frame() cost and the frame rate", function()
    for _, mode in ipairs{ "play", "rewind" } do
      local c = cost[mode]
      if c.n > 0 then
        log("game.frame.at while %s: %d calls, average %.3f ms, worst %.3f ms", mode, c.n, c.sum / c.n * 1000, c.worst * 1000)
      end
    end
    table.sort(fps)
    if #fps > 0 then log("frame rate: %d samples, min %d, median %d FPS", #fps, fps[1], fps[math.ceil(#fps / 2)]) end
    for _, s in ipairs(skinsList) do
      local p = perf[s.name]
      if p and p.n > 0 then
        log("skin %s: %d frames, love.draw average %.2f ms, worst %.2f ms; draw calls average %.1f, worst %d; frame time average %.2f ms (%.1f FPS), worst %.2f ms (during: %s)",
          s.name, p.n, p.draw / p.n * 1000, p.worstDraw * 1000, p.calls / p.n, p.worstCalls, p.dt / p.n * 1000, p.n / p.dt, p.worstDt * 1000, tostring(p.worstAt))
        local steps = {}
        for k, v in pairs(p.slowAt) do steps[#steps + 1] = { k, v } end
        table.sort(steps, function(a, b) return a[2] > b[2] end)
        local top = {}
        for i = 1, math.min(4, #steps) do top[i] = steps[i][2] .. " during " .. steps[i][1] end
        log("skin %s: %d frames slower than 12.5 ms (%s)", s.name, p.slow, table.concat(top, "; "))
      end
    end
  end)
  at(0.5, "check screenshots and events, then quit", function()
    local missing = {}
    for _, name in ipairs(shots) do
      if not love.filesystem.getInfo(name, "file") then missing[#missing + 1] = name end
    end
    if #missing > 0 then error("screenshots not written: " .. table.concat(missing, ", ")) end
    local counts = {}
    for k, v in pairs(seen) do counts[#counts + 1] = k .. "=" .. v end
    table.sort(counts)
    log("events: %s", table.concat(counts, " "))
    for _, needed in ipairs{ "cleared", "fell", "locked", "over" } do
      if (seen[needed] or 0) == 0 then error("smoke: no '" .. needed .. "' event during the tour") end
    end
    -- love.quit saves the settings and the window.
    love.filesystem.remove("settings.dat"); love.filesystem.remove("screen.dat")
    love.quit()
    for _, name in ipairs{ "settings.dat", "screen.dat" } do
      if not love.filesystem.getInfo(name, "file") then error("smoke: love.quit did not write " .. name) end
    end
    log("saving OK: love.quit wrote settings.dat and screen.dat")
    log("OK: %d steps, %d screenshots in %s", #plan, #shots, love.filesystem.getSaveDirectory())
    love.event.quit(0)
  end)

  ------------------------------------------------------------------------------
  -- run the plan from love.update.

  local since, index, waiter, update = 0, 1, nil, love.update
  local clock, nextFps = 0, 1
  function love.update(dt)
    update(dt)
    clock = clock + dt
    if clock >= nextFps then nextFps = nextFps + 1; fps[#fps + 1] = love.timer.getFPS() end
    for i = #later, 1, -1 do
      later[i][1] = later[i][1] - dt
      if later[i][1] <= 0 then local fn = table.remove(later, i)[2]; fn() end
    end
    if waiter then
      if not waiter(dt) then return end
      waiter, since = nil, 0
    end
    since = since + dt
    while plan[index] and since >= plan[index][1] do
      local step = plan[index]
      index = index + 1
      since = since - step[1]
      log("%6.2fs  %s", clock, step[2])
      currentStep = step[2]
      local w = step[3]()
      if type(w) == "function" then waiter = w; return end
    end
  end

  log("enabled: %d steps over at least %.1fs, save directory %s", #plan, total, love.filesystem.getSaveDirectory())
end

return smoke
