-- frontends.tui.loop: the terminal front end's program: level select, play, pause, the end of a
-- level, and the replay viewer. It implements game.app's contract (game/app.lua) with a terminal
-- given to it (frontends/tui/term.lua, or a fake in the tests): the time and the keys come from
-- term.read, frames are drawn by frontends.tui.screen into a grid and written by
-- frontends.tui.ansi as the difference from the last grid drawn. Pure apart from term and
-- game.files (recordings and progress).
--
--   loop.run(term, o) -> stats
--     o = { level = n | "endless" (play it at once), seed, replay = recording data (the viewer),
--           replayName, ascii, scale = n | "auto" (the board's scale, frontends/tui/screen.lua:
--           the largest that fits by default), colors = "truecolor" | "256" | "16", fps = redraws per second
--           (30), all = true (every level can be chosen), version,
--           observe = function(ui) after every iteration (tests) }
--     stats = { iterations, draws, bytes, seconds, updates }
--   ui (observe): { mode = "menu" | "play" | "paused" | "result" | "replay", game = the game.app
--   game, grid = the grid drawn last, result, viewer }
--
-- The simulation always runs at 60 ticks per second (game.app turns the real time between two
-- reads into ticks); the screen is redrawn at most fps times a second, and only what changed.

local app        = require("game.app")
local loader     = require("game.levelLoader")
local recordings = require("game.recordings")
local progress   = require("game.progress")
local scoreKeeper = require("game.scoreKeeper")
local screen     = require("frontends.tui.screen")
local ansi       = require("frontends.tui.ansi")
local keys       = require("frontends.tui.keys")
local viewer     = require("frontends.tui.viewer")

local floor, max, min = math.floor, math.max, math.min

local loop = {}

local HELP = {
  play   = "arrows move  up/x/z rotate  space drop  bksp/r rewind (hold)  m mark  p pause  q quit",
  paused = "p/esc resume   q leave the level",
  result = "n next level   t try again   backspace/r rewind (hold)   esc menu   q quit",
  menu   = "up/down choose   enter play   q quit",
  replay = "space pause  left/right step  up/down speed  n/N marks  [ ] branch  home/end  q quit",
}

function loop.run(term, o)
  o = o or {}
  local fps = o.fps or 30
  local colors = o.colors or ansi.mode()
  local G = { ascii = o.ascii }
  local kd = keys.new()
  local ui = { mode = "menu", menuIndex = 1 }
  local stats = { iterations = 0, draws = 0, bytes = 0, updates = 0 }
  local prev, cols, rows
  local lastNow, lastDraw, lastSize = nil, -math.huge, -math.huge
  local quit = false
  local scores -- carried from level to level, as the LÖVE game does

  local frontend = {
    present = function(data) ui.data = data end,
    save = recordings.save,
    reach = progress.reach,
  }

  local levelList = loader.list()
  levelList[#levelList + 1] = "endless"
  local reached = progress.reached()
  for i, n in ipairs(levelList) do if n == reached then ui.menuIndex = i end end

  local function selectable(n) return o.all or n == "endless" or n <= reached end

  local function start(number, keepScores)
    local level = loader(number)
    if not level then error("frontends.tui: there is no level " .. tostring(number)) end
    if not keepScores then scores = nil end
    ui.game = app.new(level, { frontend = frontend, number = number, seed = o.seed or os.time(),
                               version = o.version, scores = scores or scoreKeeper() })
    scores = ui.game.scores
    ui.number, ui.mode, ui.result = number, "play", nil
    keys.release(kd)
  end

  local function leave()
    if ui.game then app.leave(ui.game) end
    ui.game = nil
    reached = progress.reached()
  end

  if o.replay then
    ui.mode = "replay"
    ui.viewer = viewer.new(o.replay, loader, {})
  elseif o.level then
    start(o.level)
  end

  local function menuKey(name)
    if name == "up" then ui.menuIndex = max(1, ui.menuIndex - 1)
    elseif name == "down" then ui.menuIndex = min(#levelList, ui.menuIndex + 1)
    elseif name == "enter" or name == "space" then
      local n = levelList[ui.menuIndex]
      if selectable(n) then start(n) end
    elseif name == "q" or name == "ctrl-c" or name == "escape" then quit = true
    end
  end

  local function playEvent(e)
    local g = ui.game
    if e.kind == "key" then
      if e.key == "q" or e.key == "ctrl-c" then leave(); quit = true end
      return
    end
    if e.kind == "press" then
      if app.press(g, e.action) == "pause" then
        ui.mode = "paused"
        for _, r in ipairs(keys.release(kd)) do app.release(g, r.action) end
      end
    else
      app.release(g, e.action)
    end
  end

  local function pausedKey(name)
    if name == "p" or name == "escape" or name == "space" or name == "enter" then
      app.resume(ui.game)
      ui.mode = "play"
    elseif name == "q" or name == "ctrl-c" then
      leave()
      ui.mode = "menu"
      if o.level then quit = true end
    end
  end

  local function resultEvent(e)
    local g = ui.game
    if e.kind == "press" or e.kind == "release" then
      -- only the rewind key works here: from game over it brings the game back
      if e.action == "rewind" then
        if e.kind == "press" then
          if app.press(g, "rewind") == "rewind" then ui.mode, ui.result = "play", nil end
        else
          app.release(g, "rewind")
        end
      end
      return
    end
    local name = e.key
    if name == "n" and ui.result == "won" then
      local nextLevel = loader.after(ui.number)
      leave()
      if nextLevel then start(nextLevel, true) else ui.mode = "menu" end
    elseif name == "t" then
      local n = ui.number
      leave()
      start(n)
    elseif name == "escape" then
      leave()
      ui.mode = "menu"
    elseif name == "q" or name == "ctrl-c" then
      leave()
      quit = true
    end
  end

  local function draw(now)
    local g = screen.new(cols, rows)
    if ui.mode == "menu" then
      screen.fill(g, 1, 1, cols, rows, nil)
      local lines = {}
      for i, n in ipairs(levelList) do
        local level = loader(n)
        local label = (type(n) == "number" and string.format("%2d  ", n) or "    ") .. (level and level.name or "?")
        local fg = selectable(n) and 0xd8d8d8 or 0x606060
        if i == ui.menuIndex then label = "> " .. label; fg = 0xffff60 else label = "  " .. label end
        lines[#lines + 1] = { label, fg, i == ui.menuIndex }
      end
      local w = min(cols - 2, 44)
      local h = min(rows - 2, #lines + 2)
      -- scroll so the chosen one is visible
      local first = max(1, min(ui.menuIndex - floor((h - 2) / 2), #lines - (h - 2) + 1))
      local shown = {}
      for i = first, min(#lines, first + h - 3) do shown[#shown + 1] = lines[i] end
      screen.box(g, max(1, floor((cols - w) / 2) + 1), max(1, floor((rows - h) / 2)), w, h, "COLUMNS: choose a level", shown, G)
      screen.put(g, max(1, floor((cols - #HELP.menu) / 2) + 1), rows, HELP.menu, 0x808080)
    elseif ui.mode == "replay" then
      local data, info, status = viewer.frame(ui.viewer)
      screen.game(g, data, info, { ascii = o.ascii, help = HELP.replay, title = "REPLAY", status = status, scale = o.scale })
    else
      local layout = screen.game(g, ui.data, ui.game.info, { ascii = o.ascii, help = HELP[ui.mode], scale = o.scale })
      if layout and (ui.mode == "paused" or ui.mode == "result") then
        local b = layout.board
        local title, lines
        if ui.mode == "paused" then
          title, lines = "PAUSED", {}
        else
          title = ui.result == "won" and "YOU WON!" or "GAME OVER"
          lines = { { "Final score: " .. ui.game.scores.totalScore(), 0xffffff, true } }
        end
        for _, row in ipairs(ui.game.scores.stats()) do
          if row[1] == "title" then lines[#lines + 1] = { row[2], 0x80c0ff, true }
          elseif row[1] == "data" then lines[#lines + 1] = string.format("%-17s %s", row[2], tostring(row[3])) end
        end
        local w = min(cols - 2, 38)
        screen.box(g, max(1, floor((cols - w) / 2) + 1), b.y + 1, w, min(b.h - 2, #lines + 2), title, lines, G)
      end
    end
    local out = ansi.diff(prev, g, colors)
    term.write(out)
    stats.draws, stats.bytes = stats.draws + 1, stats.bytes + #out
    prev = g
    ui.grid = g
    lastDraw = now
  end

  term.write(ansi.ENTER)
  while not quit do
    local bytes, now = term.read()
    if bytes == nil then break end
    stats.iterations = stats.iterations + 1
    local dt = lastNow and max(0, now - lastNow) or 0
    lastNow = now
    if now - lastSize >= 0.5 then
      local c, r = term.size()
      if c ~= cols or r ~= rows then cols, rows, prev = c, r, nil end
      lastSize = now
    end

    local skip -- a key that changed the screen: its press and release are not seen by the next one
    for _, e in ipairs(keys.feed(kd, bytes, now)) do
      if quit then break end
      local mode = ui.mode
      if e.kind == "key" then skip = nil end
      if skip and e.kind ~= "key" then
        -- (the rest of a key already handled)
      elseif mode == "play" then playEvent(e)
      elseif mode == "result" then
        resultEvent(e)
        if e.kind == "key" and (ui.mode ~= mode or ui.game == nil) then skip = true end
      elseif e.kind == "key" then
        if mode == "menu" then menuKey(e.key)
        elseif mode == "paused" then pausedKey(e.key)
        elseif mode == "replay" then if viewer.key(ui.viewer, e.key) == "quit" then quit = true end
        end
        if ui.mode ~= mode then skip = true end
      end
    end
    if quit then break end

    if ui.mode == "play" or ui.mode == "result" then
      local result = app.update(ui.game, dt)
      stats.updates = stats.updates + 1
      if result and ui.mode == "play" then ui.mode, ui.result = "result", result
      elseif not result and ui.mode == "result" then ui.mode, ui.result = "play", nil end
    elseif ui.mode == "replay" then
      viewer.update(ui.viewer, dt)
    end

    -- (at most fps redraws a second; the clock's frames are 1 / fps apart, give or take)
    if now - lastDraw >= 0.75 / fps then draw(now) end
    if o.observe then o.observe(ui) end
  end
  if ui.game then leave() end
  term.write(ansi.LEAVE)
  stats.seconds = lastNow or 0
  return stats
end

return loop
