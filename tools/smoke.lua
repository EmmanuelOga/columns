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
  function love.draw()
    realDraw()
    lastStats = love.graphics.getStats()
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
  at(0.1, "burst + thunder + message", function()
    local bursts = require('game.render.bursts')
    for c = 1, 6 do bursts.explode(c, c + 1, 10, 0.3) end
    require('game.render.thunder').trigger(0)
    current.addMessage("COMBO 3X !!!", true)
  end)
  at(0.4, shot("04-endless-burst"))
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

  -- checkpoints as the driver saw them: marks[pieces] = { board, cells, next, tick } of the
  -- state right after that piece spawned (the ticks game.session's rewind goes back to). Once checkSpawns is
  -- set, a spawn of a piece number seen before must bring the same piece and next piece.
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
  local function rewindKey()
    return "key rewind", function()
      local k = require("game.constants").KEYS_SINGLE.REWIND
      sendKey(k, true); sendKey(k, false)
    end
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
        local bursts = require('game.render.bursts')
        local emittedBefore = bursts.emitted()
        later[#later + 1] = { 0.25, function()
          capture("12-level01-clearing")
          local n = bursts.emitted() - emittedBefore
          if n == 0 or bursts.count() == 0 then error("smoke: the first clear emitted no particles") end
          log("particles OK: the clear emitted %d particles so far, %d alive in %d particle systems",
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

  -- rewind: four taps of the rewind key, 0.15 s apart (less than the grace period, so each
  -- tap after the first goes one piece further back).
  local piecesBefore, rewindTo
  at(0.1, "before the rewind", function()
    local state = current.getState()
    if state.phase ~= "falling" then error("smoke: level 1 is not falling before the rewind") end
    piecesBefore = state.pieces
    local fresh = state.tick - marks[piecesBefore].tick <= require("game.session").GRACE_TICKS
    rewindTo = piecesBefore - 3 - (fresh and 1 or 0)
    log("before the rewind: piece %d, its checkpoint %d ticks ago", piecesBefore, state.tick - marks[piecesBefore].tick)
  end)
  at(0.1, shot("15a-level01-before-rewind"))
  for _ = 1, 4 do at(0.15, rewindKey()) end
  at(0.05, shot("15b-level01-rewound"))
  at(0.05, "check the rewind", function()
    local state = current.getState()
    local m = marks[rewindTo]
    if state.pieces ~= rewindTo then
      error(string.format("smoke: 4 rewinds from piece %d left piece %d, expected %d", piecesBefore, state.pieces, rewindTo))
    end
    if not require("core.board").equals(state.board, m.board) then
      error("smoke: the board after the rewind is not the board of checkpoint " .. rewindTo)
    end
    if not (sameCells(state.piece.cells, m.cells) and sameCells(state.next, m.next)) then
      error("smoke: the piece or next piece after the rewind differ from checkpoint " .. rewindTo)
    end
    local rewinds
    for _, row in ipairs(current.scores.stats()) do if row[2] == "Level Rewinds" then rewinds = row[3] end end
    if rewinds ~= 4 then error("smoke: the stats show " .. tostring(rewinds) .. " level rewinds, expected 4") end
    log("rewind OK: 4 rewinds took piece %d back to piece %d; board, piece and next equal that checkpoint's", piecesBefore, state.pieces)
    checkSpawns = true
  end)
  -- a different future: other columns. The same pieces must come again.
  at(0.1, play("level 1 after the rewind: 5 pieces elsewhere", 5, { 7, 8, 9 }, 30))
  at(0.1, waitFor("level 1 after the rewind: falling again", 10, function()
    return current.getState().phase == "falling"
  end))
  at(0.8, shot("15c-level01-after-rewind-play"))
  at(0.1, "check the pieces came again", function()
    -- the pieces after the rewind point that had been seen before: rewindTo + 1 .. piecesBefore.
    if spawnsChecked ~= piecesBefore - rewindTo then
      error(string.format("smoke: %d pieces compared after the rewind, expected %d", spawnsChecked, piecesBefore - rewindTo))
    end
    log("rewind OK: %d pieces spawned after the rewind, each the same piece and next piece as before", spawnsChecked)
  end)
  -- the pause menu's Rewind (up from Options wraps to Return to Game, up again is Rewind).
  local piecesAtPause
  at(0.2, key("escape"))
  at(0.6, shot("15d-pause-rewind"))
  at(0.1, "pieces at pause", function() piecesAtPause = current.getState().pieces end)
  at(0.2, key("up"))
  at(0.2, key("up"))
  at(0.2, key("return"))
  at(0.1, "check the pause menu's rewind", function()
    if game.getState() ~= current then error("smoke: the pause menu's Rewind did not return to the game") end
    local state = current.getState()
    if state.pieces ~= piecesAtPause or not require("core.board").equals(state.board, marks[state.pieces].board) then
      error(string.format("smoke: the pause menu's Rewind left piece %d (was %d) or a different board", state.pieces, piecesAtPause))
    end
    log("rewind OK: the pause menu's Rewind restarted piece %d", state.pieces)
    onEvent, checkSpawns = nil, false
  end)
  at(0.5, shot("15e-after-pause-rewind"))

  -- the MARK key ("that looked wrong"): a mark in the recording, saved at once; the recording
  -- replays headless (tests/support/replayer.lua, what tools/replay.lua runs) with every
  -- invariant and the drawn-versus-simulated check, to the fingerprint the game saved.
  at(0.2, "key mark", function()
    local k = require("game.constants").KEYS_SINGLE.MARK
    sendKey(k, true); sendKey(k, false)
  end)
  at(0.3, "check the recording replays", function()
    local name = current.recordingName()
    if not name then error("smoke: the MARK key saved no recording") end
    local path = require("game.recordings").DIR .. "/" .. name
    local data = require("utils.sandbox")(love.filesystem.read(path), "@" .. path)
    if type(data) ~= "table" or not data.log:find("#") then error("smoke: the recording " .. path .. " has no mark") end
    local summary = require("tests.support.replayer").run(data, { loadLevel = require("game.levelLoader") })
    if summary.violation then error("smoke: replaying " .. path .. ": " .. summary.violation.message) end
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

  -- a real game over: pile every piece in the middle column.
  at(0.2, single(1))
  at(0.1, play("level 1: pile up to game over", 40, { 5 }, 30))
  at(0.1, waitFor("game over screen", 15, function() return game.getState() ~= current end))
  at(1.0, shot("20-gameover"))
  at(0.2, key("return")) -- the highlighted first entry: Rewind
  at(0.05, "check the game-over rewind", function()
    if game.getState() ~= current then error("smoke: the game over menu's Rewind did not return to the game") end
    local state = current.getState()
    if state.phase ~= "falling" then error("smoke: after the game over menu's Rewind the phase is " .. state.phase) end
    log("rewind OK: the game over menu's Rewind is back at piece %d, phase %s", state.pieces, state.phase)
  end)
  at(0.1, shot("20b-gameover-rewound"))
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
  -- the mouse in a long menu (9 items, 7 shown): hover, the wheel on a multiple choice item,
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
    for _ = 1, 3 do sendMouse("wheelmoved", 0, -1) end -- the third one is past the end
    if visualsMenu.start ~= 3 then error("smoke: three wheel steps down left the menu at " .. visualsMenu.start) end
    log("mouse OK: ..more.. and the wheel scroll the long menu (start %d)", visualsMenu.start)
  end)
  at(0.3, shot("24c-visuals-scrolled"))
  at(0.1, "mouse: click Back", function()
    sendMouse("mousemoved", SCREEN_WIDTH / 4, rowY(7), 0, 1, false) -- item 9, Back
    if visualsMenu.currentSelection() ~= 9 then error("smoke: hovering the last row did not select Back") end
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
  local clock = 0
  function love.update(dt)
    update(dt)
    clock = clock + dt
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
      local w = step[3]()
      if type(w) == "function" then waiter = w; return end
    end
  end

  log("enabled: %d steps over at least %.1fs, save directory %s", #plan, total, love.filesystem.getSaveDirectory())
end

return smoke
