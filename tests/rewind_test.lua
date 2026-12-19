-- Rewind end to end, without love: a real level played by the sim with a scripted input,
-- checkpoints recorded the way game/single.lua records them (history.observe after every
-- sim.step), rewound with history.rewind (what the screen calls), then replayed.
local loader  = require("game.levelLoader")
local history = require("game.history")
local sim     = require("core.sim")
local board   = require("core.board")
local U       = require("tests.core.util")

local function load(number)
  local path = loader.path(number)
  local f = assert(io.open(path, "r"))
  local source = f:read("*a")
  f:close()
  return loader.compile(assert(loadstring(source, "@" .. path)))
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

-- plain data deep equality (state tables have no cycles).
local function same(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- what must be the same between a checkpoint and the state restored from it.
local function sameAt(state, mark)
  return board.equals(state.board, mark.board) and same(state.score, mark.score)
     and state.seed == mark.seed and same(state.piece, mark.piece) and same(state.next, mark.next)
     and state.tick == mark.tick and state.pieces == mark.pieces and state.phase == mark.phase
end

-- runs ticks from+1 .. to with the scripted input; marks[pieces] = snapshot at each spawn.
local function run(h, state, from, to, marks)
  for t = from + 1, to do
    if history.observe(h, state, sim.step(state, scripted(t))) then
      marks[state.pieces] = sim.snapshot(state)
    end
  end
end

context("rewind, end to end", function()
  for _, number in ipairs{ 1, 4 } do
    test("level " .. number .. ": rewinding N pieces restores the checkpoint and replays identically", function()
      local level = load(number)
      local state = sim.new(level, { seed = 20261218, w = 9, h = 21 })
      local h, marks = history.new(), {}
      history.record(h, state)
      marks[1] = sim.snapshot(state)
      local T = 2400
      run(h, state, 0, T, marks)
      local final = U.fingerprint(state)
      local P = history.latest(h).pieces
      assert_greater_than(P, 10)

      -- the first rewind goes to the latest checkpoint unless the piece is fresh.
      local fresh = state.phase == "falling" and state.tick - history.latest(h).tick <= history.GRACE_TICKS
      -- from game over a checkpoint whose piece appeared on top of the pile is skipped.
      local last, buried = history.latest(h), false
      for i = 0, 2 do buried = buried or not board.isFree(last.board, last.piece.x, last.piece.y + i) end
      local skipped = state.phase == "over" and buried
      local N = 4
      local restored = state
      for _ = 1, N do restored = history.rewind(h, restored) end
      local want = P - (N - 1) - (fresh and 1 or 0) - (skipped and 1 or 0)
      assert_equal(restored.pieces, want)
      assert_equal(history.count(h), want) -- one checkpoint per piece, from piece 1
      assert_true(sameAt(restored, marks[want]))
      assert_equal(U.fingerprint(restored), U.fingerprint(marks[want]))
      assert_equal(restored.level, level)

      -- replaying the same input from there gives the same game.
      local replay = {}
      run(h, restored, restored.tick, T, replay)
      assert_equal(U.fingerprint(restored), final)
      assert_true(same(restored.score, state.score))
      for p = want + 1, P do
        assert_true(sameAt(replay[p], marks[p]))
      end
      assert_equal(history.count(h), P)
    end)
  end

  test("a different future after a rewind still gets the same pieces", function()
    local level = load(1)
    local state = sim.new(level, { seed = 5, w = 9, h = 21 })
    local h, marks = history.new(), {}
    history.record(h, state)
    run(h, state, 0, 1500, marks)
    for _ = 1, 3 do state = history.rewind(h, state) end
    local from = state.pieces
    -- now play differently: hard drop at once on every tick.
    local seen = {}
    for _ = 1, 200 do
      if history.observe(h, state, sim.step(state, { hardDrop = true, right = true })) then
        seen[state.pieces] = { state.piece.cells, state.next }
      end
      if state.phase == "over" then break end
    end
    local checked = 0
    for p, cells in pairs(seen) do
      if marks[p] then
        assert_true(same(cells[1], marks[p].piece.cells))
        assert_true(same(cells[2], marks[p].next))
        checked = checked + 1
      end
    end
    assert_greater_than(checked, 0)
    assert_greater_than(state.pieces, from)
  end)
end)
