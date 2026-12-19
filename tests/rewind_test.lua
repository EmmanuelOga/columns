-- Rewind (game.session.rewind on its core.timeline), without love: the rule of the header of
-- game/session.lua piece by piece, then real levels played with a scripted input, rewound and
-- replayed.
local session  = require("game.session")
local timeline = require("core.timeline")
local sim      = require("core.sim")
local board    = require("core.board")
local cell     = require("core.cell")
local levels   = require("tests.support.levels")
local U        = require("tests.core.util")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }
local CONFIG = { fallTicks = 10, lockTicks = 2, softLockTicks = 2, clearTicks = 3, settleTicks = 2, countdownStart = 100 }
local GRACE = session.GRACE_TICKS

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

-- steps with input until a piece spawns (or the game ends); returns a snapshot of that moment.
local function nextPiece(s, input)
  for _ = 1, 1000 do
    for _, e in ipairs(session.step(s, input)) do
      if e.type == "spawned" then return sim.snapshot(s.state) end
    end
    if s.state.phase == "over" then return nil end
  end
  error("no piece spawned")
end

local function idle(s, ticks) for _ = 1, ticks do session.step(s) end end

context("rewind: the rule", function()
  test("a piece in play for a while goes back to its own spawn", function()
    local s = new()
    nextPiece(s, { hardDrop = true })
    local mark = nextPiece(s, { hardDrop = true })
    session.step(s, { left = true })
    idle(s, GRACE + 1)
    assert_true(session.rewind(s))
    assert_equal(s.state.pieces, 3)
    assert_equal(timeline.pieces(s.timeline), 3)
    assert_equal(s.state.tick, mark.tick)
    assert_equal(timeline.head(s.timeline), mark.tick)
    assert_true(same(s.state, mark))
  end)

  test("within the grace period it goes to the piece before; again right after, one more", function()
    local s = new()
    nextPiece(s, { hardDrop = true })
    local second = sim.snapshot(s.state)
    nextPiece(s, { hardDrop = true })
    idle(s, GRACE) -- still within the grace period
    session.rewind(s)
    assert_equal(s.state.pieces, 2)
    assert_true(same(s.state, second))
    session.rewind(s)
    assert_equal(s.state.pieces, 1)
    assert_equal(s.state.tick, 0)
    assert_equal(timeline.pieces(s.timeline), 1)
  end)

  test("clearing and settling go back to the spawn of the latest piece", function()
    local lvl = { mins = ALL3, timer = false, newPiece = function() return { cell.normal{ color = 1 }, cell.normal{ color = 1 }, cell.normal{ color = 1 } } end }
    local s = new(lvl, 5, 8)
    session.step(s, { hardDrop = true }) -- three of a kind: clears at once
    assert_equal(s.state.phase, "clearing")
    session.rewind(s)
    assert_equal(s.state.phase, "falling")
    assert_equal(s.state.tick, 0)
  end)

  test("at the first piece it restarts the first piece", function()
    local s = new()
    session.step(s, { right = true })
    for _ = 1, 3 do
      assert_true(session.rewind(s))
      assert_equal(s.state.tick, 0)
      assert_equal(s.state.pieces, 1)
      assert_equal(timeline.head(s.timeline), 0)
    end
  end)

  test("the future is forgotten: new spawns follow the restored one", function()
    local s = new()
    for _ = 1, 5 do nextPiece(s, { hardDrop = true }) end
    assert_equal(timeline.pieces(s.timeline), 6)
    session.rewind(s) -- within grace: back to piece 5
    session.rewind(s) -- piece 4
    assert_equal(timeline.pieces(s.timeline), 4)
    local mark = nextPiece(s, { hardDrop = true })
    assert_equal(timeline.pieces(s.timeline), 5)
    assert_equal(timeline.spawnTick(s.timeline, 5), mark.tick)
    assert_equal(timeline.head(s.timeline), mark.tick)
  end)

  test("what the timeline keeps is not affected by the live state", function()
    local s = new()
    local first = sim.snapshot(s.state)
    nextPiece(s, { hardDrop = true }) -- writes the piece to the live board
    session.rewind(s)
    session.rewind(s) -- back at the first piece
    assert_equal(s.state.tick, 0)
    local live = s.state
    nextPiece(s, { hardDrop = true })
    assert_true(live == s.state) -- the live state is stepped in place ...
    assert_true(same(timeline.at(s.timeline, 0), first)) -- ... and tick 0 is kept apart
  end)

  test("nothing happens in a won game", function()
    local lvl = { mins = ALL3, timer = false, checkObjectives = function() return true end }
    local s = new(lvl, 5, 8)
    session.step(s, { hardDrop = true })
    assert_equal(s.state.phase, "won")
    assert_false(session.rewind(s))
    assert_nil(session.rewindTarget(s))
    assert_equal(timeline.head(s.timeline), 1)
  end)

  test("from game over it skips a piece that appeared on top of the pile", function()
    local s = new()
    -- pile every piece in the spawn column until the game ends.
    local marks = { sim.snapshot(s.state) }
    for _ = 1, 200 do
      local m = nextPiece(s, { hardDrop = true })
      if not m then break end
      marks[m.pieces] = m
    end
    assert_equal(s.state.phase, "over")
    local fatal = marks[#marks]
    assert_false(board.isFree(fatal.board, fatal.piece.x, fatal.piece.y + 2))
    session.rewind(s)
    assert_equal(s.state.phase, "falling")
    assert_equal(s.state.pieces, fatal.pieces - 1)
    assert_true(same(s.state, marks[fatal.pieces - 1]))
    for i = 0, 2 do assert_true(board.isFree(s.state.board, s.state.piece.x, s.state.piece.y + i)) end
  end)

  test("the recording logs the trip back as the tick it went to", function()
    local s = new()
    idle(s, 3)
    session.rewind(s)
    session.travel(s, 0)
    idle(s, 2)
    local recording = require("game.recording")
    assert_equal(recording.export(s.recording).log, "3 ^0 ^0 2")
  end)
end)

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

-- runs ticks from+1 .. to with the scripted input; marks[pieces] = snapshot at each spawn.
local function run(s, from, to, marks)
  for t = from + 1, to do
    for _, e in ipairs(session.step(s, scripted(t))) do
      if e.type == "spawned" then marks[s.state.pieces] = sim.snapshot(s.state) end
    end
  end
end

context("rewind, end to end", function()
  for _, number in ipairs{ 1, 4 } do
    test("level " .. number .. ": rewinding N pieces restores that piece's spawn and replays identically", function()
      local level = levels.load(number)
      local s = session.new(level, { seed = 20261218, w = 9, h = 21 })
      local marks = { sim.snapshot(s.state) }
      local T = 2400
      run(s, 0, T, marks)
      local final = U.fingerprint(s.state)
      local finalState = sim.snapshot(s.state)
      local P = timeline.pieces(s.timeline)
      assert_greater_than(P, 10)

      local state = s.state
      local fresh = state.phase == "falling" and state.tick - marks[P].tick <= GRACE
      local last, buried = marks[P], false
      for i = 0, 2 do buried = buried or not board.isFree(last.board, last.piece.x, last.piece.y + i) end
      local skipped = state.phase == "over" and buried
      local N = 4
      for _ = 1, N do session.rewind(s) end
      local want = P - (N - 1) - (fresh and 1 or 0) - (skipped and 1 or 0)
      assert_equal(s.state.pieces, want)
      assert_equal(timeline.pieces(s.timeline), want)
      assert_true(same(s.state, marks[want]))
      assert_equal(U.fingerprint(s.state), U.fingerprint(marks[want]))
      assert_equal(s.state.level, level)

      -- replaying the same input from there gives the same game.
      local replay = {}
      run(s, s.state.tick, T, replay)
      assert_equal(U.fingerprint(s.state), final)
      assert_true(same(s.state, finalState))
      for p = want + 1, P do assert_true(same(replay[p], marks[p])) end
      assert_equal(timeline.pieces(s.timeline), P)
    end)
  end

  test("a different future after a rewind still gets the same pieces", function()
    local s = session.new(levels.load(1), { seed = 5, w = 9, h = 21 })
    local marks = {}
    run(s, 0, 1500, marks)
    for _ = 1, 3 do session.rewind(s) end
    local from = s.state.pieces
    -- now play differently: hard drop at once on every tick.
    local checked = 0
    for _ = 1, 200 do
      for _, e in ipairs(session.step(s, { hardDrop = true, right = true })) do
        local m = marks[s.state.pieces]
        if e.type == "spawned" and m then
          assert_true(same(s.state.piece.cells, m.piece.cells))
          assert_true(same(s.state.next, m.next))
          checked = checked + 1
        end
      end
      if s.state.phase == "over" then break end
    end
    assert_greater_than(checked, 0)
    assert_greater_than(s.state.pieces, from)
  end)
end)
