-- The rewind key (game.session's playhead, without love): the rate curve, what a release does,
-- the same pieces after it, holding back to the level's start, game over and a win, no input
-- leaking through, MARK while rewinding; then real levels rewound and replayed.
local session  = require("game.session")
local timeline = require("core.timeline")
local sim      = require("core.sim")
local input    = require("game.input")
local frame    = require("game.frame")
local framecheck = require("tests.support.framecheck")
local levels   = require("tests.support.levels")
local U        = require("tests.core.util")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }
local CONFIG = { fallTicks = 10, lockTicks = 2, softLockTicks = 2, clearTicks = 3, settleTicks = 2, countdownStart = 100 }
local R = session.REWIND

-- random pieces from the sim's generator (the default newPiece).
local LEVEL = { mins = ALL3, timer = false }

local function new(lvl, w, h) return session.new(lvl or LEVEL, { seed = 7, w = w or 6, h = h or 21, config = CONFIG }) end

-- plain data deep equality (state tables have no cycles).
local function same(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- the input on tick t (1-based), a pure function of t.
local function scripted(t)
  return {
    hardDrop = t % 41 == 0,
    left = t % 11 == 0 and t % 3 == 0,
    right = t % 13 == 0,
    rotateUp = t % 17 == 0,
    softDrop = t % 5 == 0,
  }
end
local HOOKS = { actions = function(t) return scripted(t) end }

-- plays frames of one tick with the scripted input; returns the spawns seen { [pieces] = snapshot }
local function play(s, frames, marks)
  marks = marks or {}
  for _ = 1, frames do
    for _, st in ipairs(session.advance(s, 1, nil, HOOKS)) do
      for _, e in ipairs(st.events) do
        if e.type == "spawned" then marks[s.state.pieces] = sim.snapshot(s.state) end
      end
    end
  end
  return marks
end

-- holds the rewind key for frames frames of dticks each, releases it; returns the tick
local function hold(s, frames, dticks, keys)
  assert(session.startRewind(s), "the rewind key was refused")
  for _ = 1, frames do session.advance(s, dticks or 1, keys) end
  return session.stopRewind(s, keys)
end

context("rewind: the rate curve", function()
  test("half speed at first, 1x after a second, doubling every second up to the cap", function()
    assert_equal(session.rewindSpeed(0), R.START)
    assert_equal(session.rewindSpeed(60), 1)
    assert_equal(session.rewindSpeed(120), 2)
    assert_equal(session.rewindSpeed(60 * 7), 64)
    assert_equal(session.rewindSpeed(60 * 100), R.MAX)
  end)

  test("the distance is the integral of the speed (cap included)", function()
    for _, span in ipairs{ { 0, 30 }, { 10, 200 }, { 300, 900 } } do
      local sum, h0, h1 = 0, span[1], span[2]
      local steps = 20000
      local dh = (h1 - h0) / steps
      for i = 0, steps - 1 do sum = sum + session.rewindSpeed(h0 + (i + 0.5) * dh) * dh end
      assert_less_than(math.abs(sum - session.rewindDistance(h0, h1)), 1e-3 * math.max(1, sum))
    end
  end)

  test("while held the playhead goes back faster and faster, nothing is stepped or forgotten", function()
    local s = session.new(levels.load(1), { seed = 20261218, w = 9, h = 21 })
    play(s, 3000) -- (820 ticks: game over, the playhead ran on; the rewind starts from the end)
    local head = timeline.head(s.timeline)
    assert_true(session.startRewind(s))
    local T0 = s.T
    local last, lastRate = s.T, 0
    for _ = 1, 240 do
      assert_equal(#session.advance(s, 1), 0)
      assert_less_than(s.T, last)
      assert_less_than(s.rate, 0)
      assert_true(-s.rate >= lastRate)
      last, lastRate = s.T, -s.rate
    end
    assert_equal(-s.rate, 8) -- (4 s: 0.5 doubled 4 times)
    assert_equal(timeline.head(s.timeline), head)
    assert_less_than(math.abs(T0 - s.T - session.rewindDistance(0, 240)), 1e-6)
  end)

  test("a whole level goes back to tick 0 and stops there", function()
    local s = new()
    play(s, 3000)
    hold(s, 60 * 12)
    assert_equal(s.T, 0)
    assert_equal(timeline.head(s.timeline), 0)
  end)
end)

context("rewind: the release", function()
  test("truncates at floor(T), keeps T, resets the keys, ramps the rate back to 1", function()
    local s = new()
    local keys = input.new()
    play(s, 500)
    assert_true(session.startRewind(s))
    for _ = 1, 50 do session.advance(s, 1, keys) end
    assert_false(session.accepts(s, "left")) -- other input is ignored while rewinding
    input.press(keys, "softDrop") -- (pressed anyway: the release forgets it)
    local T = s.T
    local t = session.stopRewind(s, keys)
    assert_equal(t, math.floor(T))
    assert_equal(s.T, T)
    assert_equal(timeline.head(s.timeline), t)
    assert_false(input.held(keys, "softDrop"))
    assert_equal(s.rate, 0)
    local rates = {}
    for i = 1, R.RAMP + 2 do session.advance(s, 1, keys); rates[i] = s.rate end
    for i = 2, #rates do assert_true(rates[i] >= rates[i - 1]) end
    assert_equal(rates[#rates], 1)
    -- the next press starts slow again
    assert_true(session.startRewind(s))
    session.advance(s, 1)
    assert_less_than(-s.rate, 0.6)
  end)

  test("nothing moves on screen at the release", function()
    local s = new()
    play(s, 700)
    assert_true(session.startRewind(s))
    for _ = 1, 70 do session.advance(s, 1) end
    local before = framecheck.serialize(session.frame(s))
    session.stopRewind(s)
    local after = framecheck.serialize(session.frame(s))
    -- the indicator goes (the rate is not the rewind's any more): the rest is the same
    assert_equal((before:gsub("indicator=%b{},", "")), (after:gsub("indicator=%b{},", "")))
  end)

  test("a tap rewinds a little", function()
    local s = new()
    play(s, 400)
    local head = timeline.head(s.timeline)
    local t = hold(s, 4)
    assert_less_than(head - t, 4)
    assert_true(head - t >= 1)
  end)

  test("after the release the same pieces come again, whatever is played", function()
    local s = new()
    local marks = play(s, 2500)
    hold(s, 200)
    local from = s.state.pieces
    local checked = 0
    for _ = 1, 600 do
      for _, st in ipairs(session.advance(s, 1, nil, { actions = function() return { hardDrop = true, right = true } end })) do
        for _, e in ipairs(st.events) do
          local m = marks[s.state.pieces]
          if e.type == "spawned" and m then
            assert_true(same(s.state.piece.cells, m.piece.cells))
            assert_true(same(s.state.next, m.next))
            checked = checked + 1
          end
        end
      end
      if s.state.phase == "over" then break end
    end
    assert_greater_than(checked, 0)
    assert_greater_than(s.state.pieces, from)
  end)

  test("held back to T = 0 it is the level's starting board, and the same input replays the same game", function()
    local s = session.new(levels.load(2), { seed = 20261218, w = 9, h = 21 })
    local start = sim.snapshot(s.state)
    local startFrame = framecheck.serialize(frame.at(frame.new(), s.timeline, 0))
    play(s, 1500)
    local final, head = U.fingerprint(s.state), timeline.head(s.timeline)
    hold(s, 60 * 10)
    assert_equal(s.T, 0)
    assert_true(same(s.state, start))
    assert_equal(framecheck.serialize(session.frame(s)):gsub("indicator=%b{},", ""), startFrame)
    while timeline.head(s.timeline) < head do session.advance(s, 1, nil, HOOKS) end
    assert_equal(U.fingerprint(s.state), final)
  end)
end)

context("rewind: the ends of a level", function()
  test("from game over the game comes back to life", function()
    local s = new(nil, 4, 10)
    local n = 0
    while s.state.phase ~= "over" and n < 5000 do
      session.advance(s, 1, nil, { actions = function() return { hardDrop = true } end })
      n = n + 1
    end
    assert_equal(s.state.phase, "over")
    for _ = 1, 300 do session.advance(s, 1) end -- the playhead runs on past the end
    assert_greater_than(s.T, timeline.head(s.timeline) + 100)
    assert_true(session.canRewind(s))
    assert_true(session.startRewind(s))
    assert_less_than(s.T, timeline.head(s.timeline) + 1) -- (it starts back from the end)
    for _ = 1, 90 do session.advance(s, 1) end
    session.stopRewind(s)
    assert_not_equal(s.state.phase, "over")
    assert_true(session.accepts(s, "left"))
    assert_greater_than(#session.advance(s, 30), 0)
  end)

  test("there is no rewind after a win", function()
    local s = new({ mins = ALL3, timer = false, objective = "never" })
    s.state.phase = "won"
    assert_false(session.canRewind(s))
    assert_false(session.startRewind(s))
    assert_false(session.rewinding(s))
  end)
end)

context("rewind: MARK", function()
  test("marks the playhead's tick, also while rewinding; the recording replays to the same game", function()
    local recording = require("game.recording")
    local s = new()
    play(s, 600)
    assert_true(session.startRewind(s))
    for _ = 1, 60 do session.advance(s, 1) end
    local tick = session.mark(s)
    assert_equal(tick, math.floor(s.T))
    session.stopRewind(s)
    play(s, 200)
    local data = recording.export(s.recording, s.state)
    assert_true(string.find(data.log, "#" .. tick, 1, true) ~= nil)
    local summary = require("tests.support.replayer").run(data, { loadLevel = function() return LEVEL end })
    assert_nil(summary.violation)
    assert_equal(summary.marks, 1)
    assert_true(summary.same)
  end)
end)

context("rewind, end to end", function()
  for _, number in ipairs{ 1, 4 } do
    test("level " .. number .. ": going back to a piece's spawn restores it and replays identically", function()
      local level = levels.load(number)
      local s = session.new(level, { seed = 20261218, w = 9, h = 21 })
      local marks = { sim.snapshot(s.state) }
      play(s, 2400, marks)
      local final = U.fingerprint(s.state)
      local finalState = sim.snapshot(s.state)
      local P = timeline.pieces(s.timeline)
      assert_greater_than(P, 10)
      local want = P - 4
      session.travel(s, marks[want].tick)
      assert_equal(s.state.pieces, want)
      assert_equal(timeline.pieces(s.timeline), want)
      assert_true(same(s.state, marks[want]))
      assert_equal(s.state.level, level)

      -- replaying the same input from there gives the same game.
      local replay = {}
      local head = finalState.tick
      while timeline.head(s.timeline) < head do
        for _, st in ipairs(session.advance(s, 1, nil, HOOKS)) do
          for _, e in ipairs(st.events) do
            if e.type == "spawned" then replay[s.state.pieces] = sim.snapshot(s.state) end
          end
        end
      end
      assert_equal(U.fingerprint(s.state), final)
      assert_true(same(s.state, finalState))
      for p = want + 1, P do assert_true(same(replay[p], marks[p])) end
    end)
  end
end)
