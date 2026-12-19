-- The terminal front end: its pure parts (the key decoder and its holds, the frame -> grid
-- renderer, the grid differ) and the whole program against a fake terminal.

local keys     = require("frontends.tui.keys")
local ansi     = require("frontends.tui.ansi")
local screen   = require("frontends.tui.screen")
local loop     = require("frontends.tui.loop")
local viewer   = require("frontends.tui.viewer")
local term     = require("frontends.tui.term")
local headless = require("frontends.headless")
local cell     = require("core.cell")
local stamps   = require("frontends.tui.stamps")
local vt       = require("tests.support.vt")
local prop     = require("tests.support.prop")
local policy   = require("tests.support.policy")
local levels   = require("tests.support.levels")
local recordings = require("game.recordings")
local progress = require("game.progress")
local files    = require("game.files")

local function kinds(events)
  local out = {}
  for _, e in ipairs(events) do out[#out + 1] = e.kind .. ":" .. (e.action or e.key) end
  return table.concat(out, " ")
end

context("frontends.tui.keys: bytes to keys", function()
  test("arrows, function keys, controls, characters", function()
    local names, rest = keys.parse("\27[A\27[B\27[C\27[D\27OQ\27[12~\127\r\3 aZ\27[5~\27x")
    assert_equal(table.concat(names, ","), "up,down,right,left,f2,f2,backspace,enter,ctrl-c,space,a,Z,pageup,alt-x")
    assert_equal(rest, "")
  end)

  test("an escape sequence cut between two reads is finished by the next", function()
    local d = keys.new()
    local e1 = keys.feed(d, "\27[", 0)
    assert_equal(#e1, 0)
    local e2 = keys.feed(d, "D", 0.01)
    assert_equal(kinds(e2), "key:left press:left release:left")
  end)

  test("a lone escape is a key once nothing follows it", function()
    local d = keys.new()
    assert_equal(#keys.feed(d, "\27", 0), 0)
    assert_equal(#keys.poll(d, 0.01), 0)
    assert_equal(kinds(keys.poll(d, 0.06)), "key:escape press:pause release:pause")
  end)

  test("keys and bytes agree", function()
    for _, name in ipairs{ "left", "right", "up", "down", "space", "backspace", "enter", "f2", "home", "end", "q", "ctrl-c", "pagedown" } do
      local names = keys.parse(keys.bytes(name))
      assert_equal(names[1], name)
    end
  end)
end)

context("frontends.tui.keys: taps and holds", function()
  test("a move is a press and a release per key received (the terminal repeats it)", function()
    local d = keys.new()
    assert_equal(kinds(keys.feed(d, "\27[D\27[D", 0)), "key:left press:left release:left key:left press:left release:left")
  end)

  test("the rewind key is held until its repeats stop", function()
    local d = keys.new{ holdFirst = 0.6, holdRepeat = 0.12 }
    assert_equal(kinds(keys.feed(d, "\127", 0)), "key:backspace press:rewind")
    -- the keyboard's repeat delay: still held
    assert_equal(#keys.poll(d, 0.5), 0)
    assert_true(keys.isHeld(d, "rewind"))
    -- repeats every 30 ms keep it held, and are not presses again
    local t = 0.55
    for _ = 1, 20 do
      assert_equal(kinds(keys.feed(d, "\127", t)), "key:backspace")
      t = t + 0.03
    end
    assert_equal(#keys.poll(d, t + 0.05), 0)
    -- no repeat for longer than the timeout: released
    assert_equal(kinds(keys.poll(d, t + 0.2)), "release:rewind")
    assert_false(keys.isHeld(d, "rewind"))
  end)

  test("a tap of the rewind key is released after the repeat delay", function()
    local d = keys.new{ holdFirst = 0.6 }
    keys.feed(d, "r", 1)
    assert_equal(#keys.poll(d, 1.59), 0)
    assert_equal(kinds(keys.poll(d, 1.61)), "release:rewind")
  end)

  test("slow repeats stretch the timeout", function()
    local d = keys.new{ holdFirst = 0.6, holdRepeat = 0.1 }
    keys.feed(d, "r", 0)
    keys.feed(d, "r", 0.5)
    keys.feed(d, "r", 0.6) -- repeats 0.1 s apart: held while they come within 0.25 s
    assert_equal(#keys.poll(d, 0.8), 0)
    assert_equal(kinds(keys.poll(d, 0.86)), "release:rewind")
  end)

  test("leaving a screen releases what is held", function()
    local d = keys.new()
    keys.feed(d, "\127", 0)
    assert_equal(kinds(keys.release(d)), "release:rewind")
    assert_equal(#keys.poll(d, 10), 0)
  end)

  test("a script's hold repeats the key as a keyboard does", function()
    local ev = term.parseScript("1 left\n2 hold:backspace:1 # comment\n", keys.bytes)
    assert_equal(ev[1].t, 1)
    assert_equal(ev[1].bytes, keys.bytes("left"))
    assert_equal(ev[2].t, 2)
    assert_true(#ev > 10)
    assert_true(ev[#ev].t <= 3)
  end)
end)

local function rgb(g) return g:int(0, 255) * 65536 + g:int(0, 255) * 256 + g:int(0, 255) end

-- a random grid, and one with some cells changed
local function randomGrid(g, w, h)
  local grid = screen.new(w, h)
  local glyphs = { " ", "a", "Z", "*", "█", "▓", "◆", "─" }
  for i = 1, w * h do
    grid.ch[i] = g:pick(glyphs)
    grid.fg[i] = g:oneIn(3) and nil or rgb(g)
    grid.bg[i] = g:oneIn(2) and nil or rgb(g)
    grid.bold[i] = g:oneIn(4)
  end
  return grid
end

local function copyGrid(a)
  local b = screen.new(a.w, a.h)
  for i = 1, a.w * a.h do b.ch[i], b.fg[i], b.bg[i], b.bold[i] = a.ch[i], a.fg[i], a.bg[i], a.bold[i] end
  return b
end

context("frontends.tui.ansi: grids to escape sequences", function()
  test("what the differ writes shows the new grid, whatever was on screen (property)", function()
    prop.assert{ name = "ansi.diff", cases = 60, gen = function(g) return g:seed() end, prop = function(seed)
      local g = prop.gen(seed)
      local w, h = g:int(1, 30), g:int(1, 12)
      local a = randomGrid(g, w, h)
      local b = copyGrid(a)
      for _ = 1, g:int(0, 20) do
        local i = g:int(1, w * h)
        b.ch[i] = g:pick{ " ", "x", "▒" }
        b.fg[i] = g:oneIn(2) and nil or rgb(g)
        b.bg[i] = g:oneIn(2) and nil or rgb(g)
        b.bold[i] = g:oneIn(2)
      end
      local mode = g:pick{ "truecolor", "256", "16" }
      local v = vt.new(w, h)
      vt.feed(v, ansi.ENTER .. ansi.diff(nil, a, mode))
      vt.feed(v, ansi.diff(a, b, mode))
      local want = screen.text(b)
      local got = vt.text(v)
      for y = 1, h do
        if got[y] ~= want[y] then return "row " .. y .. ": '" .. got[y] .. "' ~= '" .. want[y] .. "'" end
      end
      for y = 1, h do
        for x = 1, w do
          local i = (y - 1) * w + x
          local _, fg, bg = vt.at(v, x, y)
          local wantFg = b.fg[i] and ansi.color(b.fg[i], mode, false) or nil
          local wantBg = b.bg[i] and ansi.color(b.bg[i], mode, true) or nil
          if fg ~= wantFg or bg ~= wantBg then return "colours of " .. x .. "," .. y end
        end
      end
      return nil
    end }
    assert_true(true)
  end)

  test("an unchanged grid writes nothing; one change writes little", function()
    local g = prop.gen(5)
    local a = randomGrid(g, 40, 10)
    assert_equal(ansi.diff(a, copyGrid(a), "256"), "")
    local b = copyGrid(a)
    b.ch[123] = "Q"
    local out = ansi.diff(a, b, "256")
    assert_true(#out < 40)
    assert_match("Q", out)
  end)

  test("colours in each mode", function()
    assert_equal(ansi.color(0xff0000, "truecolor", false), "38;2;255;0;0")
    assert_equal(ansi.color(0x00ff00, "truecolor", true), "48;2;0;255;0")
    assert_equal(ansi.color(0xff0000, "256", false), "38;5;196")
    assert_equal(ansi.color(0x808080, "256", false), "38;5;244")
    assert_equal(ansi.color(0x000000, "16", false), "30")
    assert_equal(ansi.color(0xffffff, "16", true), "107")
  end)

  test("the colour mode from the environment", function()
    local function env(t) return function(k) return t[k] end end
    assert_equal(ansi.mode(env{ COLORTERM = "truecolor", TERM = "xterm" }), "truecolor")
    assert_equal(ansi.mode(env{ TERM = "xterm-256color" }), "256")
    assert_equal(ansi.mode(env{ TERM = "vt100" }), "16")
  end)
end)

-- a frame with given gems on an otherwise empty board
local function frameWith(gems, extra)
  local data = { gems = gems, particles = { n = 0, x = {}, y = {}, size = {}, angle = {}, alpha = {}, color = {}, id = {} },
                 shake = { x = 0, y = 0 }, thunder = 0, info = { lines = {}, light = 0 }, score = { shown = 0, target = 0 },
                 next = { cell.normal{ color = 1 }, cell.normal{ color = 2 }, cell.normal{ color = 3 } }, danger = false }
  for k, v in pairs(extra or {}) do data[k] = v end
  return data
end

local INFO_X = { number = 1, name = "X", message = "" }

local function boardCell(grid, layout, col, row)
  local x, y = layout.board.x + (col - 1) * 2, layout.board.y + row - 1
  local i = (y - 1) * grid.w + x
  return grid.ch[i] .. grid.ch[i + 1], grid.fg[i], grid.bg[i]
end

context("frontends.tui.screen: frames to grids", function()
  local INFO = { number = 3, name = "Test Level", message = "Clear everything to win this level." }

  test("every kind of cell has its glyphs", function()
    local cases = {
      { cell.normal{ color = 1 }, "  " },
      { cell.normal{ color = 2, selected = true }, "◆ " },
      { cell.normal{ color = 3, pinned = true }, "▪ " },
      { cell.normal{ color = 4, stays = 3 }, " 3" },
      { cell.normal{ color = 5, bomb = "u" }, " ↑" },
      { cell.normal{ color = 6, bomb = "ul" }, " ✛" },
      { cell.wild(), "✦✦" }, { cell.burn(), "▒▒" }, { cell.obstacle(), "░░" }, { cell.wall(), "▓▓" },
    }
    local gems = {}
    for i, c in ipairs(cases) do gems[#gems + 1] = { source = "board", cell = c[1], x = 1 + (i - 1) % 9, y = 10 + math.floor((i - 1) / 9), col = 1 + (i - 1) % 9, row = 10 + math.floor((i - 1) / 9), scale = 1 } end
    local grid = screen.new(80, 24)
    local layout = screen.game(grid, frameWith(gems), INFO)
    for i, c in ipairs(cases) do
      local text = boardCell(grid, layout, 1 + (i - 1) % 9, 10 + math.floor((i - 1) / 9))
      assert_equal(text, c[2])
    end
    local _, _, bg = boardCell(grid, layout, 1, 10)
    assert_equal(bg, screen.gemColor(1))
  end)

  test("ASCII glyphs", function()
    local grid = screen.new(80, 24)
    local layout = screen.game(grid, frameWith{ { source = "board", cell = cell.wall(), x = 2, y = 5, col = 2, row = 5 } }, INFO, { ascii = true })
    assert_equal((boardCell(grid, layout, 2, 5)), "##")
    for _, ch in ipairs(grid.ch) do assert_true(#ch == 1) end
  end)

  test("the level, the score, the next piece, the info lines and the indicator", function()
    local grid = screen.new(80, 24)
    screen.game(grid, frameWith({}, { score = { shown = 12345, target = 12345 }, info = { lines = { "old", "3 Vertical!" }, light = 1 },
      indicator = { rate = -2, rewinding = true }, timer = 50 }), INFO, { help = "keys" })
    local text = table.concat(screen.text(grid), "\n")
    assert_match("Test Level", text)
    assert_match("level 3", text)
    assert_match("Score  12,345", text)
    assert_match("Timer  50%.00", text)
    assert_match("3 Vertical!", text)
    assert_match("<< 2%.0x", text)
    assert_match("Next", text)
    assert_match("keys", text)
  end)

  test("cleared gems shrink, particles sparkle, the big message is centred", function()
    local c = cell.normal{ color = 2 }
    local function at(scale)
      local grid = screen.new(80, 24)
      local layout = screen.game(grid, frameWith{ { source = "vanishing", cell = c, x = 4, y = 20, scale = scale, p = 1 - scale, highlight = 2 } }, INFO)
      return (boardCell(grid, layout, 4, 20))
    end
    assert_equal(at(1), "  ")
    assert_equal(at(0.8), "▓▓")
    assert_equal(at(0.5), "▒▒")
    assert_equal(at(0.2), "░░")
    assert_equal(at(0.01), "  ")
    local grid = screen.new(80, 24)
    local P = { n = 2, x = { 3.2, 3.7 }, y = { 9.5, 9.5 }, size = { 1, 1 }, angle = { 0, 0 }, alpha = { 1, 0.4 }, color = { 1, 2 }, id = { 1, 2 } }
    local layout = screen.game(grid, frameWith({}, { particles = P, osd = { text = "Game Over!", pos = 0 } }), INFO)
    assert_equal((boardCell(grid, layout, 4, 10)), "*+")
    assert_match("Game Over!", table.concat(screen.text(grid), "\n"))
  end)

  test("too small a terminal: a message, no board", function()
    local grid = screen.new(30, 10)
    assert_nil(screen.game(grid, frameWith{}, INFO))
    assert_match("too small", table.concat(screen.text(grid), "\n"))
  end)

  test("the same frame draws the same grid", function()
    local h = headless.new(levels.load(1), { seed = 3 })
    for _ = 1, 200 do headless.frame(h, {}) end
    local a, b = screen.new(80, 24), screen.new(80, 24)
    screen.game(a, h.last, h.game.info)
    screen.game(b, h.last, h.game.info)
    assert_equal(ansi.diff(a, b, "truecolor"), "")
  end)
end)

-- a fake terminal: frames 1/60 s apart, bytes from a driver, everything written kept
local function fakeTerm(cols, rows, driver)
  local t = { out = {}, now = 0, n = 0, clock = "fake" }
  function t.read()
    t.n = t.n + 1
    t.now = t.n / 60
    local bytes = driver(t.n, t.now)
    if bytes == nil then return nil, t.now end
    return bytes, t.now
  end
  function t.write(s) t.out[#t.out + 1] = s end
  function t.size() return cols, rows end
  return t
end

local LETTER_KEY = { l = "left", r = "right", u = "up", d = "z", s = "down", h = "space", w = "backspace" }

-- a policy's frame events as a terminal sends them: a key per press, repeated every other frame
-- while a key is held (the keyboard's repeat)
local function terminalDriver(drv, getSession, extra)
  local held = {}
  return function(n, now)
    local s = getSession()
    local out = {}
    local injected = extra and extra(n, now)
    if injected then return injected end
    if s then
      local evs = drv(n, s) or {}
      for _, ev in ipairs(evs) do
        local sign, letter = ev:sub(1, 1), ev:sub(2)
        local key = LETTER_KEY[letter]
        if key and sign == "+" then out[#out + 1] = keys.bytes(key); held[key] = n end
        if key and sign == "-" then held[key] = nil end
      end
      for key, since in pairs(held) do
        if (n - since) % 2 == 0 and n > since then out[#out + 1] = keys.bytes(key) end
      end
    end
    return table.concat(out)
  end
end

context("frontends.tui.loop: the whole program on a fake terminal", function()
  local dir = (os.getenv("TMPDIR") or "/tmp") .. "/columns-tui-test-" .. tostring(os.time())
  local savedDir, savedFile
  before(function()
    savedDir, savedFile = recordings.DIR, progress.FILE
    files.mkdir(dir)
    recordings.DIR, progress.FILE = dir .. "/recordings", dir .. "/mlr.dat"
  end)
  after(function()
    recordings.DIR, progress.FILE = savedDir, savedFile
    os.execute("rm -rf '" .. dir .. "'")
  end)

  test("a level played with clears and a rewind; the screen reads right; the recording replays", function()
    local ui
    local drv = policy.driver(prop.gen(11), "player")
    local rewindFrom
    local cleared
    local extra = function(n)
      -- once something was cleared: the rewind key held for a second (a key every 33 ms), then
      -- play on; quit after 1500 frames
      if n >= 1500 then return n == 1500 and "q" or nil end
      if not ui or not ui.game then return nil end
      if not cleared and ui.game.scores.totals().matches > 0 then cleared = n end
      if cleared and not rewindFrom and n > cleared + 30 then rewindFrom = n end
      if rewindFrom and n < rewindFrom + 60 then return (n - rewindFrom) % 2 == 0 and keys.bytes("backspace") or "" end
      return nil
    end
    local t = fakeTerm(80, 24, terminalDriver(drv, function() return ui and ui.game and ui.game.session end, extra))
    local Ts = {}
    local stats = loop.run(t, { level = 1, seed = 7, colors = "256", fps = 30, observe = function(u)
      ui = u
      if u.game then Ts[t.n] = u.game.session.T end
    end })
    local maxT, minAfter = Ts[rewindFrom - 1], math.huge
    for n = rewindFrom + 20, rewindFrom + 80 do minAfter = math.min(minAfter, Ts[n]) end
    assert_not_nil(cleared)
    assert_not_nil(rewindFrom)
    if minAfter >= maxT - 20 then error(string.format("the playhead did not go back: %s before, %s after", maxT, minAfter)) end
    assert_true(stats.draws >= 740 and stats.draws <= 760) -- 30 redraws a second of the 60 frames
    assert_true(stats.updates >= 1490)
    -- the screen as the terminal shows it is the last grid drawn
    local v = vt.new(80, 24)
    vt.feed(v, table.concat(t.out))
    local text = vt.text(v)
    local want = screen.text(ui.grid)
    for y = 1, 24 do assert_equal(text[y], want[y]) end
    local all = table.concat(text, "\n")
    assert_match("COLUMNS  level 1", all)
    assert_match(levels.load(1).name, all)
    assert_match("Score", all)
    assert_match("┌──────────────────┐", all)
    -- the recording was saved where the TUI keeps them, and replays exactly
    local names = recordings.list()
    assert_equal(#names, 1)
    local data = require("utils.sandbox")(files.read(recordings.DIR .. "/" .. names[1]))
    local summary = require("tests.support.replayer").run(data, { loadLevel = levels.load })
    assert_nil(summary.violation)
    assert_true(summary.same)
    assert_true(summary.rewinds >= 1)
  end)

  test("menu, pause, quit", function()
    local script = { [5] = keys.bytes("down"), [10] = keys.bytes("up"), [15] = keys.bytes("enter"), [40] = "p",
                     [60] = "q", [70] = "q" }
    local modes = {}
    local t = fakeTerm(80, 24, function(n) if n > 100 then return nil end return script[n] or "" end)
    loop.run(t, { seed = 1, colors = "16", all = true, observe = function(u) modes[t.n] = u.mode end })
    assert_equal(modes[4], "menu")
    assert_equal(modes[20], "play")
    assert_equal(modes[45], "paused")
    assert_equal(modes[65], "menu")
    assert_nil(modes[75]) -- quit
  end)

  test("a terminal too small, then resized", function()
    local size = { 30, 10 }
    local t = fakeTerm(80, 24, function(n) if n > 120 then return nil end return "" end)
    t.size = function() return size[1], size[2] end
    local v
    loop.run(t, { level = 1, seed = 1, colors = "256", observe = function()
      if t.n == 50 then
        v = vt.new(30, 10); vt.feed(v, table.concat(t.out))
        assert_match("too small", table.concat(vt.text(v), "\n"))
        size = { 80, 24 }
        t.out = {}
      end
    end })
    v = vt.new(80, 24)
    vt.feed(v, table.concat(t.out))
    assert_match("Score", table.concat(vt.text(v), "\n"))
  end)
end)

context("frontends.tui.viewer: the replay viewer", function()
  -- a recording with a trip back and two marks
  local function makeRecording()
    local h = headless.new(levels.load(1), { seed = 9 })
    local function run(n, evs) for _ = 1, n do headless.frame(h, evs or {}) end end
    run(100)
    headless.frame(h, { "+m" })
    run(200)
    headless.frame(h, { "<150" })
    run(50)
    headless.frame(h, { "+m" })
    run(30)
    require("game.app").leave(h.game)
    local _, data = next(h.saved)
    return data
  end

  test("branches, marks, steps and speeds", function()
    local data = makeRecording()
    local v = viewer.new(data, levels.load)
    assert_equal(v.branches, 2)
    assert_equal(#v.marks, 2)
    assert_equal(v.b, 2)
    viewer.key(v, "[") -- the first branch, from its start
    viewer.key(v, "home")
    assert_equal(v.b, 1)
    viewer.key(v, "n") -- the first mark: in the first branch
    assert_equal(v.b, 1)
    assert_equal(v.T, v.marks[1].tick)
    assert_true(v.paused)
    local data1 = viewer.frame(v)
    assert_equal(data1.tick, v.marks[1].tick)
    viewer.key(v, "right")
    assert_equal(v.T, v.marks[1].tick + 1)
    viewer.key(v, "left"); viewer.key(v, "left")
    assert_equal(v.T, v.marks[1].tick - 1)
    viewer.key(v, "n") -- the first mark again (it is after the playhead)
    assert_equal(v.T, v.marks[1].tick)
    viewer.key(v, "n") -- the second mark: in the second branch
    assert_equal(v.b, 2)
    assert_equal(v.T, v.marks[2].tick)
    viewer.key(v, "N")
    assert_equal(v.b, 1)
    -- playing backwards at 2x: 60 ticks back in half a second
    viewer.key(v, "end")
    local T0 = v.T
    for _ = 1, 5 do viewer.key(v, "down") end -- 1 -> 0.5 -> 0.25 -> -0.25 -> -0.5 -> -1
    assert_equal(v.speed, -1)
    viewer.key(v, "down")
    assert_equal(v.speed, -2)
    viewer.update(v, 0.5)
    assert_equal(v.T, T0 - 60)
    local _, _, status = viewer.frame(v)
    assert_match("REPLAY tick", status)
    assert_equal(viewer.key(v, "q"), "quit")
  end)
end)


-- ------------------------------------------------------------------------------------------------
-- scales and layouts

local SIZES = { { 48, 24 }, { 80, 24 }, { 80, 50 }, { 120, 40 }, { 200, 60 }, { 250, 70 }, { 100, 100 },
                { 46, 24 }, { 47, 31 }, { 81, 45 }, { 133, 67 }, { 40, 60 }, { 30, 40 }, { 61, 97 }, { 311, 203 } }
local MESSAGE = "Welcome! Match at least 3 colors in any direction to destroy the gems. Complete 50 gems to clear this level."

local function overlap(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

-- frames of a real game (clears, falls, particles, the ghost), and the level's info
local function gameFrames(n, every)
  local h = headless.new(levels.load(1), { seed = 3 })
  local drv = policy.driver(prop.gen(11), "player")
  local out = {}
  for i = 1, n do
    local evs = drv(i, h.game.session)
    if evs == false then break end
    headless.frame(h, evs or {})
    if i % every == 0 then out[#out + 1] = h.last end
  end
  return out, h.game.info
end

-- the colours a cell's gem may be drawn in (its body and edges)
local function shadesOf(c)
  local body = screen.gemColor(cell.color(c))
  local light, dark = stamps.shades(body)
  return { [body] = true, [light] = true, [dark] = true }
end

context("frontends.tui.screen: scales and layouts", function()
  test("the scale is the largest that fits, everything is inside and centred, nothing overlaps", function()
    for _, sz in ipairs(SIZES) do
      local w, h = sz[1], sz[2]
      for _, status in ipairs{ false, "REPLAY tick 1/2  playing 1x  branch 1/1" } do
        local o = { help = true, status = status or nil, message = MESSAGE, timer = true }
        local L = screen.layout(w, h, o)
        local what = w .. "x" .. h .. (status and " (viewer)" or "")
        assert_not_nil(L, what)
        -- the largest: one more does not fit
        local up = screen.layout(w, h, { help = true, status = status or nil, message = MESSAGE, timer = true, scale = L.scale + 1 })
        if up.scale ~= L.scale then error(what .. ": scale " .. L.scale .. " but " .. up.scale .. " fits") end
        assert_not_nil(up.note)
        -- the rows below the composition: the footer and the status line
        local bottom = h - 1 - ((status and L.statusRow) and 1 or 0)
        local rects = { L.frame }
        for _, r in pairs(L.panels) do rects[#rects + 1] = r end
        for _, r in ipairs(rects) do
          if r.x < 1 or r.y < 1 or r.x + r.w - 1 > w or r.y + r.h - 1 > bottom then
            error(string.format("%s: %d,%d %dx%d is outside", what, r.x, r.y, r.w, r.h))
          end
        end
        -- the board's border may move a column with the shake: panels stay 2 columns away
        local shaken = { x = L.frame.x - 1, y = L.frame.y, w = L.frame.w + 2, h = L.frame.h }
        local names = {}
        for name, r in pairs(L.panels) do
          if overlap(r, shaken) then error(what .. ": " .. name .. " overlaps the board") end
          for _, other in ipairs(names) do
            if overlap(r, L.panels[other]) then error(what .. ": " .. name .. " overlaps " .. other) end
          end
          names[#names + 1] = name
        end
        -- centred: the margins differ by a column or a row at most
        local left, right = L.x0 - 1, w - (L.x0 + L.Wc - 1)
        local top, below = L.y0 - 1, bottom - (L.y0 + L.Hc - 1)
        if math.abs(left - right) > 1 or math.abs(top - below) > 1 then
          error(string.format("%s: margins %d / %d, %d / %d", what, left, right, top, below))
        end
        assert_equal(L.board.w, 9 * 2 * L.scale)
        assert_equal(L.board.h, 21 * L.scale)
      end
    end
    -- some sizes and their scales and layouts
    local function pick(w, h) local L = screen.layout(w, h, { help = true, message = MESSAGE }); return L.scale .. " " .. L.kind end
    assert_equal(pick(48, 24), "1 side")
    assert_equal(pick(80, 24), "1 two")
    assert_equal(pick(80, 50), "2 side")
    assert_equal(pick(120, 40), "1 two")
    assert_equal(pick(200, 60), "2 two")
    assert_equal(pick(250, 70), "3 two")
    assert_equal(pick(100, 100), "4 side")
    assert_equal(pick(40, 60), "2 stack")
  end)

  test("drawn at every size: inside the composition, every board gem fills its scaled cell, the message whole", function()
    local frames = gameFrames(900, 30)
    local info = { number = 1, name = "Test Level", message = MESSAGE }
    for _, sz in ipairs(SIZES) do
      local w, h = sz[1], sz[2]
      for _, data in ipairs(frames) do
        local g = screen.new(w, h)
        local L = screen.game(g, data, info, { help = "keys" })
        local s = L.scale
        -- nothing outside the composition but the footer (the particles may fly out of the board)
        for y = 1, h - 1 do
          for x = 1, w do
            local i = (y - 1) * w + x
            if g.ch[i] ~= " " or g.bg[i] then
              local inside = x >= L.x0 - 1 and x <= L.x0 + L.Wc and y >= L.y0 and y < L.y0 + L.Hc
              local particle = g.ch[i] == "*" or g.ch[i] == "+" or g.ch[i] == "." or g.ch[i] == "✦" or g.ch[i] == "•" or g.ch[i] == "·"
              if not inside and not particle then error(string.format("%dx%d: '%s' at %d,%d", w, h, g.ch[i], x, y)) end
            end
          end
        end
        -- the board's gems at rest: their whole rectangle in their colours
        local B = L.board
        local shift = data.shake and math.max(-1, math.min(1, math.floor(data.shake.x + 0.5))) or 0
        for _, it in ipairs(data.gems) do
          if it.source == "board" and it.x == it.col and it.y == it.row and cell.kind(it.cell) == "normal" then
            local ok = shadesOf(it.cell)
            for k = 0, s - 1 do
              for dx = 0, 2 * s - 1 do
                local x, y = B.x + shift + (it.col - 1) * 2 * s + dx, B.y + (it.row - 1) * s + k
                local i = (y - 1) * w + x
                if not (ok[g.bg[i]] or ok[g.fg[i]]) then
                  error(string.format("%dx%d scale %d: the gem at %d,%d is not at %d,%d ('%s')", w, h, s, it.col, it.row, x, y, g.ch[i]))
                end
              end
            end
          end
        end
        -- the level's message, whole, when the panel has room for it
        local head = L.panels.left or L.panels.top or L.panels.right
        local lines = {}
        for y = head.y, head.y + head.h - 1 do
          lines[#lines + 1] = table.concat(g.ch, "", (y - 1) * w + head.x, (y - 1) * w + head.x + head.w - 1)
        end
        local text = table.concat(lines, " "):gsub("%s+", " ")
        assert_match("Test Level", text)
        if L.kind == "two" or L.kind == "stack" or h >= 40 then
          if not text:find(MESSAGE, 1, true) then error(w .. "x" .. h .. ": the message is cut: " .. text) end
        end
      end
    end
  end)

  test("the differ round-trips through a terminal at every scale", function()
    local frames, info = gameFrames(600, 10)
    for _, sz in ipairs{ { 80, 24 }, { 120, 50 }, { 250, 70 }, { 100, 100 } } do
      for _, mode in ipairs{ "truecolor", "256" } do
        local w, h = sz[1], sz[2]
        local v = vt.new(w, h)
        local prev
        for n, data in ipairs(frames) do
          local g = screen.new(w, h)
          screen.game(g, data, info, { help = "keys", ascii = n % 7 == 0 })
          vt.feed(v, (prev and "" or ansi.ENTER) .. ansi.diff(prev, g, mode))
          prev = g
          local want, got = screen.text(g), vt.text(v)
          for y = 1, h do
            if got[y] ~= want[y] then error(w .. "x" .. h .. " frame " .. n .. " row " .. y .. ": '" .. got[y] .. "' ~= '" .. want[y] .. "'") end
          end
          if n % 9 == 0 then
            for i = 1, w * h do
              local x, y = (i - 1) % w + 1, math.floor((i - 1) / w) + 1
              local _, fg, bg = vt.at(v, x, y)
              if fg ~= (g.fg[i] and ansi.color(g.fg[i], mode, false) or nil) or bg ~= (g.bg[i] and ansi.color(g.bg[i], mode, true) or nil) then
                error("colours at " .. x .. "," .. y)
              end
            end
          end
        end
      end
    end
  end)

  test("ASCII at every scale writes only ASCII", function()
    local frames, info = gameFrames(400, 40)
    for s = 1, 4 do
      for _, data in ipairs(frames) do
        local g = screen.new(120, 100)
        local L = screen.game(g, data, info, { ascii = true, scale = s, help = "keys" })
        assert_equal(L.scale, s)
        for _, ch in ipairs(g.ch) do if #ch ~= 1 then error("scale " .. s .. ": '" .. ch .. "'") end end
      end
    end
  end)

  test("a forced scale that fits is used; one that does not falls back with a note", function()
    local g = screen.new(250, 70)
    local L = screen.game(g, frameWith{}, { name = "x" }, { scale = 2, help = "keys" })
    assert_equal(L.scale, 2)
    assert_nil(L.note)
    g = screen.new(80, 24)
    L = screen.game(g, frameWith{}, { name = "x" }, { scale = 3, help = "keys" })
    assert_equal(L.scale, 1)
    assert_match("scale 3 does not fit 80x24: scale 1", table.concat(screen.text(g), "\n"))
    L = screen.game(screen.new(80, 24), frameWith{}, { name = "x" }, { scale = "auto" })
    assert_equal(L.scale, 1)
  end)

  test("a gem between two rows is drawn with half blocks (Unicode), on a whole row in ASCII", function()
    local c = cell.normal{ color = 2 }
    local function at(y, ascii, s)
      local g = screen.new(120, 100)
      local L = screen.game(g, frameWith{ { source = "falling", cell = c, x = 1, y = y, col = 1, row = 11 } }, INFO_X, { ascii = ascii, scale = s })
      local out = {}
      for k = 0, 2 * s do
        local x, yy = L.board.x, L.board.y + math.floor((y - 1) * s) + k - 0
        local i = (yy - 1) * g.w + x
        out[#out + 1] = g.ch[i] .. g.ch[i + 1]
      end
      return table.concat(out, "|")
    end
    assert_equal(at(10, false, 1), "  |  |  ")
    assert_equal(at(10.5, false, 1), "▄▄|▀▀|  ")
    assert_equal(at(10.5, true, 1):sub(1, 5), "  |  ")
    -- scale 2: a quarter of a cell is half a row: the rounded top corners, the body, the bottom edge
    assert_equal(at(10.25, false, 2), " ▄|  | ▀|  |  ")
  end)

  test("each kind of cell at scales 2 and 3", function()
    local function draw(c, s, ascii)
      local g = screen.new(250, 100)
      local L = screen.game(g, frameWith{ { source = "board", cell = c, x = 2, y = 5, col = 2, row = 5 } }, INFO_X, { scale = s, ascii = ascii })
      local rows = {}
      for k = 0, s - 1 do
        local y = L.board.y + 4 * s + k
        local x = L.board.x + 2 * s
        rows[#rows + 1] = table.concat(g.ch, "", (y - 1) * g.w + x, (y - 1) * g.w + x + 2 * s - 1)
      end
      return table.concat(rows, "|")
    end
    -- (▀ in the top and bottom rows: the lighter and darker edges; ▄ ▀ in the corners: rounded)
    assert_equal(draw(cell.normal{ color = 1 }, 2), "▄▀▀▄|▀▀▀▀")
    assert_equal(draw(cell.normal{ color = 1 }, 2, true), "/  \\|\\  /")
    assert_equal(draw(cell.normal{ color = 1, selected = true }, 2), "◆▀▀◆|▀▀▀▀")
    assert_equal(draw(cell.normal{ color = 1, selected = true }, 2, true), "*  *|\\  /")
    assert_equal(draw(cell.normal{ color = 1, pinned = true }, 2), "▀▀▀▀|▪▀▀▪")
    assert_equal(draw(cell.normal{ color = 1, pinned = true }, 2, true), "    |=  =")
    assert_equal(draw(cell.normal{ color = 1, stays = 4 }, 2), "▄4 ▄|▀▀▀▀")
    assert_equal(draw(cell.normal{ color = 1, bomb = "r" }, 2), "▄──▶|▀▀▀▀")
    assert_equal(draw(cell.normal{ color = 1, bomb = "lr" }, 2), "◀✛─▶|▀▀▀▀")
    assert_equal(draw(cell.normal{ color = 1, bomb = "lr" }, 2, true), "<+->|\\  /")
    assert_equal(draw(cell.wild(), 2), "▄✦✦▄|▀▀▀▀")
    assert_equal(draw(cell.wild(), 2, true), "/ *\\|\\* /")
    assert_equal(draw(cell.burn(), 2), "▄░░▄|▀▓▓▀")
    assert_equal(draw(cell.obstacle(), 2), "▄░░▄|▀░░▀")
    assert_equal(draw(cell.wall(), 2), "▓▓▓▓|▓▓▓▓")
    assert_equal(draw(cell.normal{ color = 1, stays = 3 }, 3), "▄▀▀█▀▄| ▀▀█  |▀▀▀▀▀▀") -- a big digit
    assert_equal(draw(cell.normal{ color = 1, bomb = "d" }, 3), "▄▀▀▀▀▄|  │   |▀▀▼▀▀▀")
    assert_equal(draw(cell.normal{ color = 1, bomb = "lr" }, 3), "▄▀▀▀▀▄|◀─✛──▶|▀▀▀▀▀▀")
    assert_equal(draw(cell.burn(), 3), "▄░░░░▄|▒▒▒▒▒▒|▀▓▓▓▓▀")
  end)

  test("the landing ghost and the next piece follow the scale", function()
    for s = 1, 3 do
      local g = screen.new(250, 100)
      local L = screen.game(g, frameWith({}, { ghost = { x = 4, y = 15 } }), INFO_X, { scale = s })
      local x, y = L.board.x + 3 * 2 * s, L.board.y + 14 * s
      assert_equal(g.ch[(y - 1) * g.w + x], "┌")
      assert_equal(g.ch[(y + 3 * s - 2) * g.w + x + 2 * s - 1], "┘")
      local text = table.concat(screen.text(g), "\n")
      assert_match("Next", text)
    end
  end)
end)

context("frontends.tui.loop: resizing", function()
  local dir = (os.getenv("TMPDIR") or "/tmp") .. "/columns-tui-resize-" .. tostring(os.time())
  local savedDir, savedFile
  before(function()
    savedDir, savedFile = recordings.DIR, progress.FILE
    files.mkdir(dir)
    recordings.DIR, progress.FILE = dir .. "/recordings", dir .. "/mlr.dat"
  end)
  after(function()
    recordings.DIR, progress.FILE = savedDir, savedFile
    os.execute("rm -rf '" .. dir .. "'")
  end)

  test("a resize during play lays the screen out again, with nothing left over", function()
    local sizes = { { 250, 70 }, { 80, 24 }, { 120, 50 }, { 30, 10 }, { 100, 100 } }
    local k = 1
    local t = fakeTerm(80, 24, function(n) if n > 520 then return nil end return n % 40 == 0 and keys.bytes("space") or "" end)
    t.size = function() return sizes[k][1], sizes[k][2] end
    local ui
    local scales = {}
    local function check()
      -- the terminal shows junk, then what was written since the resize: only the new screen
      local w, h = sizes[k][1], sizes[k][2]
      local v = vt.new(w, h)
      vt.feed(v, ansi.ENTER)
      local junk = {}
      for i = 1, h do junk[#junk + 1] = string.format("\27[%d;1H%s", i, string.rep("#", w)) end
      vt.feed(v, table.concat(junk))
      vt.feed(v, table.concat(t.out))
      local want, got = screen.text(ui.grid), vt.text(v)
      for y = 1, h do
        if got[y] ~= want[y] then error(w .. "x" .. h .. " row " .. y .. ": '" .. got[y] .. "' ~= '" .. want[y] .. "'") end
      end
    end
    loop.run(t, { level = 1, seed = 2, colors = "256", observe = function(u)
      ui = u
      if t.n % 100 == 0 and t.n <= 100 * #sizes then
        check()
        do
          local L = screen.layout(sizes[k][1], sizes[k][2], { help = true })
          scales[#scales + 1] = L and L.scale or 0
        end
        k = math.min(#sizes, k + 1)
        t.out = {}
      end
    end })
    assert_equal(table.concat(scales, " "), "3 1 2 0 4")
  end)

  test("the replay viewer keeps its status line at every size", function()
    local h = headless.new(levels.load(1), { seed = 9 })
    for _ = 1, 200 do headless.frame(h, {}) end
    require("game.app").leave(h.game)
    local _, data = next(h.saved)
    for _, sz in ipairs{ { 48, 24 }, { 80, 24 }, { 120, 50 }, { 250, 70 }, { 40, 60 } } do
      local t = fakeTerm(sz[1], sz[2], function(n) if n > 40 then return nil end return "" end)
      local ui
      loop.run(t, { replay = data, colors = "256", observe = function(u) ui = u end })
      local text = table.concat(screen.text(ui.grid), "\n")
      assert_match("REPLAY", text)
      assert_match("tick", text)
      if sz[1] >= 80 then assert_match("space pause", text) end
    end
  end)
end)
