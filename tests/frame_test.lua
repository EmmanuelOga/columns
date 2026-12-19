-- game.frame: everything on screen as a pure function of the timeline and T. Unit checks here;
-- the fuzzer (tools/fuzz.lua, through tests.support.harness) scrubs, rewinds and replays at
-- random rates and checks purity, continuity, reversal symmetry and the drawing of every frame.
local session    = require("game.session")
local timeline   = require("core.timeline")
local cell       = require("core.cell")
local frame      = require("game.frame")
local framecheck = require("tests.support.framecheck")
local harness    = require("tests.support.harness")
local levels     = require("tests.support.levels")

local function scripted(t)
  return { hardDrop = t % 41 == 0, left = t % 11 == 0 and t % 3 == 0, right = t % 13 == 0,
           rotateUp = t % 17 == 0, softDrop = t % 5 == 0 }
end
local HOOKS = { actions = function(t) return scripted(t) end }

local function played(frames, number)
  local s = session.new(levels.load(number or 1), { seed = 20261218, w = 9, h = 21 })
  for _ = 1, frames do session.advance(s, 1, nil, HOOKS) end
  return s
end

-- T values over (0, last): integers, fractions, near-integers
local function times(last, n)
  local out = {}
  for i = 1, n do
    local T = (i * 7.31) % last
    out[#out + 1] = T
    out[#out + 1] = math.floor(T)
    out[#out + 1] = math.floor(T) + 0.999
  end
  return out
end

-- runs f with math.random, os.time and os.clock replaced by functions that fail
-- luacheck: push ignore 122
local function noClocks(f)
  local r, t, c = math.random, os.time, os.clock
  local function nope() error("game.frame used a clock or math.random") end
  math.random, os.time, os.clock = nope, nope, nope
  local ok, err = pcall(f)
  math.random, os.time, os.clock = r, t, c
  if not ok then error(err, 0) end
end
-- luacheck: pop

context("game.frame", function()
  test("plain data: numbers, strings, booleans and tables only", function()
    local s = played(600)
    local function walk(v, path)
      local tv = type(v)
      if tv == "table" then
        for k, x in pairs(v) do walk(x, path .. "." .. tostring(k)) end
      else
        assert_true(tv == "number" or tv == "string" or tv == "boolean", path .. " is a " .. tv)
      end
    end
    for _, T in ipairs(times(600, 40)) do walk(frame.at(s.frames, s.timeline, T, {}), "data") end
  end)

  test("at tick 0 the drawn set is exactly the board plus the piece", function()
    local s = session.new(levels.load(3), { seed = 3, w = 9, h = 21 })
    local data = frame.at(frame.new(), s.timeline, 0)
    local b, p = s.state.board, s.state.piece
    local want = 3
    for i = 1, b.w * b.h do if b[i] ~= cell.HOLE then want = want + 1 end end
    assert_equal(#data.gems, want)
    for _, g in ipairs(data.gems) do
      if g.source == "board" then
        assert_equal(g.x, g.col); assert_equal(g.y, g.row)
        assert_equal(b[(g.row - 1) * b.w + g.col], g.cell)
      else
        assert_equal(g.source, "piece")
        assert_equal(g.x, p.x); assert_equal(g.y, p.y + g.slot - 1)
        assert_equal(g.cell, p.cells[g.slot])
      end
    end
  end)

  test("pure: no clock or math.random; the same data in any order, with any cache", function()
    local s = played(1200)
    local list = times(timeline.head(s.timeline) + 30, 120)
    local forward, a = {}, frame.new()
    noClocks(function()
      for i, T in ipairs(list) do forward[i] = framecheck.digest(frame.at(a, s.timeline, T)) end
      local b = frame.new()
      for k = #list, 1, -1 do
        local i = (k * 37) % #list + 1
        assert_equal(framecheck.digest(frame.at(b, s.timeline, list[i])), forward[i])
      end
      for i = 1, #list, 23 do assert_equal(framecheck.digest(frame.at(frame.new(), s.timeline, list[i])), forward[i]) end
    end)
  end)

  test("reversal: going back the frames are the ones drawn going forward", function()
    local s = session.new(levels.load(4), { seed = 9, w = 9, h = 21 })
    local seen, Ts = {}, {}
    for _ = 1, 700 do
      session.advance(s, 0.7, nil, HOOKS)
      Ts[#Ts + 1] = s.T
      seen[#seen + 1] = framecheck.digest(session.frame(s))
    end
    assert_true(session.startRewind(s))
    for i = #Ts, 1, -1 do
      s.T = Ts[i] -- (the playhead's path back, exactly through the same times)
      local d = session.frame(s)
      d.indicator = nil
      assert_equal(framecheck.digest(d), seen[i])
    end
  end)

  test("after going back, the same inputs draw the same frames", function()
    local s = played(900, 2)
    local head = timeline.head(s.timeline)
    local list, want = times(head, 80), {}
    for i, T in ipairs(list) do want[i] = framecheck.digest(frame.at(s.frames, s.timeline, T)) end
    session.travel(s, math.floor(head / 3))
    while timeline.head(s.timeline) < head do session.advance(s, 1, nil, HOOKS) end
    for i, T in ipairs(list) do
      if T <= head then assert_equal(framecheck.digest(frame.at(s.frames, s.timeline, T)), want[i]) end
    end
  end)

  test("the ghost: with the piece, where a hard drop would leave it; none without a piece", function()
    local s = session.new(levels.load(1), { seed = 20261218, w = 9, h = 21 })
    local with, without = 0, 0
    for t = 1, 900 do
      session.advance(s, 1, nil, HOOKS)
      local d = session.frame(s)
      local p = s.state.piece
      if d.piece and not d.piece.blink then
        with = with + 1
        assert_not_nil(d.ghost)
        assert_equal(d.ghost.x, d.piece.x)
        local b, y = s.state.board, d.ghost.y
        assert_equal(y, math.floor(y))
        for k = 0, 2 do assert_equal(b[(y + k - 1) * b.w + p.x], cell.HOLE) end
        assert_true(y + 3 > b.h or b[(y + 2) * b.w + p.x] ~= cell.HOLE, "the ghost floats at tick " .. t)
        assert_true(y >= p.y)
      else
        without = without + 1
        assert_nil(d.ghost)
      end
    end
    assert_true(with > 100 and without > 0)
  end)

  test("the shake: x and y within its level; the level in 0 .. 1, rising at a clear, easing out", function()
    local s = session.new(levels.load(1), { seed = 20261218, w = 9, h = 21 })
    local shaken, prev = 0, 0
    for t = 1, 2400 do
      session.advance(s, 1, nil, HOOKS)
      local sh = session.frame(s).shake
      assert_true(sh.level >= 0 and sh.level <= 1)
      assert_true(math.abs(sh.x) <= sh.level + 1e-12 and math.abs(sh.y) <= sh.level + 1e-12)
      -- (it only jumps up, when a clear ends; going down it eases a little each tick)
      if sh.level < prev then assert_true(prev - sh.level < 0.2, "the level dropped at once at tick " .. t) end
      if sh.level > 0 then shaken = shaken + 1 end
      prev = sh.level
    end
    assert_true(shaken > 10)
  end)

  test("sounds: each event's cues once, whatever the frame size", function()
    local s = played(1500)
    local head = timeline.head(s.timeline)
    local function names(cues, into) for _, c in ipairs(cues) do into[#into + 1] = c.name end return into end
    local whole = names(frame.cues(frame.new(), s.timeline, 0, head), {})
    assert_greater_than(#whole, 20)
    local small, c, T = {}, frame.new(), 0
    local k = 0
    while T < head do
      k = k + 1
      local T1 = math.min(head, T + 0.1 + (k % 7) * 0.45)
      names(frame.cues(c, s.timeline, T, T1), small)
      T = T1
    end
    assert_equal(table.concat(small, " "), table.concat(whole, " "))
    assert_equal(#frame.cues(c, s.timeline, 10, 10), 0)
    assert_equal(#frame.cues(c, s.timeline, 10, 5), 0)
  end)

  test("the harness's checks hold for a scripted game with rewinds, taps and rates", function()
    local r = harness.run{ level = levels.load(1), opts = { seed = 20261218, w = 9, h = 21 }, checkSeed = 7,
      input = harness.decode("40 +h-h 30 +l-l 20 +r 30 -r 10 +w 50 -w 30 *0.5 40 *1 +u-u 60 +w 3 -w 20 *3 40 *1 " ..
                             "~0.25 ~0.25 ~0.25 +s 40 -s +w 200 -w 30 *0.25 30 *1 80 +h-h 60") }
    assert_nil(r.failure and r.failure.message)
  end)
end)
