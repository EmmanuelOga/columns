-- The sub-steps of core.sim (sim.steps) one at a time: a state in, the state and the events
-- out, against the contract of each in the header of core/sim.lua. The sequence as a whole is
-- tested in sim_test.lua and checked at every tick by tests/support/invariants.lua.
local cell  = require("core.cell")
local board = require("core.board")
local sim   = require("core.sim")
local U     = require("tests.core.util")

local n = U.n
local steps = sim.steps
local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }
local CONFIG = { fallTicks = 10, lockTicks = 5, softLockTicks = 2, clearTicks = 4, settleTicks = 2, countdownStart = 100 }

local function level(more)
  local l = { mins = ALL3, timer = false, newPiece = function() return { n(1), n(2), n(3) } end }
  for k, v in pairs(more or {}) do l[k] = v end
  return l
end

-- a 5 x 8 state with the given board map (all 8 rows, or the bottom rows) and the piece at
-- (x, y) with cells 4, 5, 6 top to bottom.
local function state(map, x, y, more)
  local s = sim.new(level(more), { seed = 1, w = 5, h = 8, config = CONFIG })
  if map then s.board = U.parse(map, nil, 8) end
  s.piece = { x = x or 3, y = y or 1, cells = { n(4), n(5), n(6) } }
  return s
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do if k == "level" then out[k] = v else out[k] = copy(v) end end
  return out
end

-- the keys of the state whose values differ between a and b (sorted).
local function changed(a, b)
  local keys = {}
  local function same(x, y)
    if type(x) ~= type(y) then return false end
    if type(x) ~= "table" then return x == y end
    for k, v in pairs(x) do if not same(v, y[k]) then return false end end
    for k in pairs(y) do if x[k] == nil then return false end end
    return true
  end
  local seen = {}
  for k, v in pairs(a) do seen[k] = true; if k ~= "level" and not same(v, b[k]) then keys[#keys + 1] = k end end
  for k in pairs(b) do if not seen[k] then keys[#keys + 1] = k end end
  table.sort(keys)
  return table.concat(keys, " ")
end

context("core.sim sub-steps", function()
  context("rotate", function()
    test("up, down, both in that order, nothing without input", function()
      local s = state()
      local ev = {}
      steps.rotate(s, { rotateUp = true }, ev)
      assert_equal(s.piece.cells[1], n(5)); assert_equal(s.piece.cells[2], n(6)); assert_equal(s.piece.cells[3], n(4))
      assert_equal(#ev, 1); assert_equal(ev[1].type, "rotated"); assert_equal(ev[1].dir, "up")
      steps.rotate(s, { rotateDown = true }, ev)
      assert_equal(s.piece.cells[1], n(4))
      assert_equal(ev[2].dir, "down")
      local before = copy(s)
      ev = {}
      steps.rotate(s, { rotateUp = true, rotateDown = true }, ev)
      assert_equal(#ev, 2); assert_equal(ev[1].dir, "up"); assert_equal(ev[2].dir, "down")
      assert_equal(changed(before, s), "") -- up then down: back where it was
      steps.rotate(s, {}, ev)
      assert_equal(#ev, 2)
    end)
  end)

  context("shift", function()
    test("one column per direction, not through the walls of the board", function()
      local s, ev = state(nil, 1, 4), {}
      steps.shift(s, { left = true }, ev)
      assert_equal(s.piece.x, 1); assert_equal(#ev, 0)
      steps.shift(s, { right = true }, ev)
      assert_equal(s.piece.x, 2)
      assert_equal(ev[1].type, "moved"); assert_equal(ev[1].dx, 1); assert_equal(ev[1].dy, 0); assert_equal(ev[1].cause, "input")
      s.piece.x = 5
      ev = {}
      steps.shift(s, { right = true }, ev)
      assert_equal(s.piece.x, 5); assert_equal(#ev, 0)
    end)

    test("left and right on the same tick: left first, then right", function()
      local s, ev = state(nil, 3, 4), {}
      local before = copy(s)
      steps.shift(s, { left = true, right = true }, ev)
      assert_equal(#ev, 2); assert_equal(ev[1].dx, -1); assert_equal(ev[2].dx, 1)
      assert_equal(changed(before, s), "")
    end)

    test("gems block it below the top row; on the top row it slides over them", function()
      local map = [[
        | . . . . . |
        | . . 1 . . |
        | . . 1 . . |
        | . . 1 . . |
        | . . . . . |
        | . . . . . |
        | . . . . . |
        | . . . . . |
      ]]
      local s, ev = state(map, 2, 2), {}
      steps.shift(s, { right = true }, ev)
      assert_equal(s.piece.x, 2); assert_equal(#ev, 0)
      s.piece.y = 1
      steps.shift(s, { right = true }, ev)
      assert_equal(s.piece.x, 3); assert_equal(#ev, 1)
      steps.shift(s, { right = true }, ev)
      assert_equal(s.piece.x, 4)
    end)
  end)

  context("hardDrop", function()
    test("without the input: false and nothing changes", function()
      local s, ev = state(), {}
      local before = copy(s)
      assert_false(steps.hardDrop(s, {}, ev))
      assert_equal(#ev, 0); assert_equal(changed(before, s), "")
    end)

    test("drops to the pile with one event carrying the distance", function()
      local s, ev = state(nil, 3, 1), {}
      assert_true(steps.hardDrop(s, { hardDrop = true }, ev))
      assert_equal(s.piece.y, 6)
      assert_equal(#ev, 1); assert_equal(ev[1].cause, "hard"); assert_equal(ev[1].dy, 5)
    end)

    test("a drop of zero rows emits nothing but still asks for the lock", function()
      local s, ev = state(nil, 3, 6), {}
      local before = copy(s)
      assert_true(steps.hardDrop(s, { hardDrop = true }, ev))
      assert_equal(#ev, 0); assert_equal(changed(before, s), "")
    end)
  end)

  context("softDrop", function()
    test("moves one row, scores one, resets the fall counter", function()
      local s, ev = state(nil, 3, 2), {}
      s.fallCount = 7
      steps.softDrop(s, { softDrop = true }, ev)
      assert_equal(s.piece.y, 3); assert_equal(s.fallCount, 0)
      assert_equal(s.score.score, 1); assert_equal(s.score.softDrops, 1)
      assert_equal(#ev, 1); assert_equal(ev[1].cause, "soft"); assert_equal(ev[1].dy, 1)
    end)

    test("on a resting piece it adds softLockTicks to the rest counter and emits nothing", function()
      local s, ev = state(nil, 3, 6), {}
      s.restCount, s.fallCount = 1, 7
      local before = copy(s)
      steps.softDrop(s, { softDrop = true }, ev)
      assert_equal(s.restCount, 1 + CONFIG.softLockTicks)
      assert_equal(#ev, 0)
      assert_equal(changed(before, s), "restCount")
    end)

    test("without the input nothing changes", function()
      local s, ev = state(), {}
      local before = copy(s)
      steps.softDrop(s, {}, ev)
      assert_equal(changed(before, s), ""); assert_equal(#ev, 0)
    end)
  end)

  context("countdown", function()
    local TIMER = { timer = true, countDownSpeed = 30 }

    test("does nothing on a level without timer", function()
      local s, ev = state(), {}
      local before = copy(s)
      assert_false(steps.countdown(s, ev))
      assert_equal(changed(before, s), ""); assert_equal(#ev, 0)
    end)

    test("counts down, and at zero the floor rises and pushes the piece up", function()
      local s, ev = state("| 1 2 . . . |", 3, 4, TIMER), {}
      assert_false(steps.countdown(s, ev))
      assert_equal(s.countdown, 70); assert_equal(#ev, 0)
      s.countdown = 30
      assert_false(steps.countdown(s, ev))
      assert_equal(s.countdown, CONFIG.countdownStart)
      assert_equal(board.get(s.board, 1, 7), n(1)); assert_equal(board.get(s.board, 2, 7), n(2))
      for x = 1, 5 do assert_equal(board.get(s.board, x, 8), cell.wall()) end
      assert_equal(s.piece.y, 3)
      assert_equal(#ev, 2); assert_equal(ev[1].type, "floorRose")
      assert_equal(ev[2].type, "moved"); assert_equal(ev[2].cause, "floor"); assert_equal(ev[2].dy, -1)
    end)

    test("a piece at row 1 stays there when the floor rises", function()
      local s, ev = state(nil, 3, 1, TIMER), {}
      s.countdown = 1
      assert_false(steps.countdown(s, ev))
      assert_equal(s.piece.y, 1)
      assert_equal(#ev, 1); assert_equal(ev[1].type, "floorRose")
    end)

    test("the floor rising into an occupied row 1 ends the game", function()
      local map = "| . . . . 2 |\n" .. string.rep("| . . . . . |\n", 7)
      local s, ev = state(map, 3, 2, TIMER), {}
      s.countdown = 30
      assert_true(steps.countdown(s, ev))
      assert_equal(s.phase, "over"); assert_nil(s.piece)
      assert_equal(#ev, 1); assert_equal(ev[1].type, "over"); assert_equal(ev[1].reason, "floor")
      assert_equal(board.get(s.board, 5, 1), n(2)) -- the board did not move
    end)
  end)

  context("fall", function()
    test("one row when the counter reaches fallTicks; the counter restarts either way", function()
      local s, ev = state(nil, 3, 2), {}
      s.fallCount = CONFIG.fallTicks - 2
      steps.fall(s, ev)
      assert_equal(s.fallCount, CONFIG.fallTicks - 1); assert_equal(s.piece.y, 2); assert_equal(#ev, 0)
      steps.fall(s, ev)
      assert_equal(s.fallCount, 0); assert_equal(s.piece.y, 3)
      assert_equal(#ev, 1); assert_equal(ev[1].cause, "fall")
      s.piece.y = 6 -- resting on the floor
      s.fallCount = CONFIG.fallTicks - 1
      ev = {}
      steps.fall(s, ev)
      assert_equal(s.fallCount, 0); assert_equal(s.piece.y, 6); assert_equal(#ev, 0)
    end)
  end)

  context("rest", function()
    test("counts while the piece cannot move down and asks for the lock past lockTicks", function()
      local s, ev = state(nil, 3, 6), {}
      for i = 1, CONFIG.lockTicks do
        assert_false(steps.rest(s, ev))
        assert_equal(s.restCount, i)
      end
      assert_true(steps.rest(s, ev))
      assert_equal(#ev, 0)
    end)

    test("goes back to zero when the piece can move down again", function()
      local s, ev = state(nil, 3, 6), {}
      steps.rest(s, ev); steps.rest(s, ev)
      assert_equal(s.restCount, 2)
      s.piece.x, s.piece.y = 3, 2 -- e.g. slid off the pile
      assert_false(steps.rest(s, ev))
      assert_equal(s.restCount, 0)
    end)
  end)

  context("lock", function()
    test("writes the piece, scores the lock, remembers its column", function()
      local s, ev = state(nil, 2, 6), {}
      s.round = 3
      assert_true(steps.lock(s, ev, true))
      assert_equal(board.get(s.board, 2, 6), n(4)); assert_equal(board.get(s.board, 2, 8), n(6))
      assert_nil(s.piece); assert_equal(s.spawnX, 2); assert_equal(s.round, 0)
      assert_equal(s.score.hardDrops, 1); assert_equal(s.score.score, 8)
      assert_equal(#ev, 1); assert_equal(ev[1].type, "locked"); assert_true(ev[1].hard)
      assert_equal(ev[1].x, 2); assert_equal(ev[1].y, 6); assert_equal(ev[1].cells[3], n(6))
      assert_equal(s.phase, "falling") -- the sequencer's Resolve decides the next phase
    end)

    test("over gems: game over, no locked event, no score", function()
      local s, ev = state("| . . 1 . . |", 3, 6), {}
      local score0 = copy(s.score)
      assert_false(steps.lock(s, ev, false))
      assert_equal(s.phase, "over"); assert_nil(s.piece)
      assert_equal(#ev, 1); assert_equal(ev[1].type, "over"); assert_equal(ev[1].reason, "lock")
      assert_equal(changed(score0, s.score), "")
      assert_equal(board.get(s.board, 3, 6), cell.HOLE)
    end)
  end)

  context("resolve", function()
    test("nothing to clear: false and nothing changes", function()
      local s, ev = state("| 1 2 1 2 1 |", 3, 1), {}
      local before = copy(s)
      assert_false(steps.resolve(s, ev))
      assert_equal(changed(before, s), ""); assert_equal(#ev, 0)
    end)

    test("a run: clearing phase, the next round, the score, the cells already holes", function()
      local s, ev = state("| 1 1 1 . . |", 3, 1, { timer = true, countDownSpeed = 1 }), {}
      s.piece = nil
      s.countdown = 5
      assert_true(steps.resolve(s, ev))
      assert_equal(s.phase, "clearing"); assert_equal(s.phaseCount, 0); assert_equal(s.round, 1)
      assert_equal(s.countdown, CONFIG.countdownStart)
      assert_equal(s.score.matches, 3)
      for x = 1, 3 do assert_equal(board.get(s.board, x, 8), cell.HOLE) end
      assert_equal(#ev, 1); assert_equal(ev[1].type, "cleared"); assert_equal(ev[1].round, 1)
      assert_equal(#ev[1].result.cleared, 3)
    end)
  end)

  context("objectives", function()
    test("false without checkObjectives or when it says no; won when it says yes", function()
      local s, ev = state(), {}
      assert_false(steps.objectives(s, ev))
      local seen
      s = state(nil, 3, 1, { checkObjectives = function(view) seen = view; return view.pieces == 1 end })
      assert_true(steps.objectives(s, ev))
      assert_equal(s.phase, "won"); assert_nil(s.piece)
      assert_equal(#ev, 1); assert_equal(ev[1].type, "won")
      assert_true(seen.board ~= s.board) -- a copy
      s.phase, s.pieces = "falling", 2
      ev = {}
      assert_false(steps.objectives(s, ev)); assert_equal(#ev, 0)
    end)
  end)

  context("spawn", function()
    test("next becomes the piece at the column of the last lock, a new next is drawn", function()
      local s = state()
      s.piece, s.phase, s.spawnX = nil, "clearing", 4
      s.fallCount, s.restCount = 9, 9
      local nextCells, seed = copy(s.next), s.seed
      local ev = {}
      steps.spawn(s, ev)
      assert_equal(s.phase, "falling"); assert_equal(s.pieces, 2)
      assert_equal(s.piece.x, 4); assert_equal(s.piece.y, 1)
      assert_equal(changed(nextCells, s.piece.cells), "")
      assert_true(s.seed ~= seed)
      assert_equal(s.fallCount, 0); assert_equal(s.restCount, 0)
      assert_equal(#ev, 1); assert_equal(ev[1].type, "spawned")
      assert_equal(ev[1].piece.x, 4); assert_equal(ev[1].piece.cells[1], s.piece.cells[1])
      assert_true(ev[1].piece.cells ~= s.piece.cells) -- the event has its own copy
    end)
  end)

  context("the phase timers", function()
    test("clearing and settling end on the tick their counter reaches the limit", function()
      local s, ev = state(), {}
      s.phaseCount = 0
      for _ = 1, CONFIG.clearTicks - 1 do assert_false(steps.clearing(s, ev)) end
      assert_true(steps.clearing(s, ev))
      s.phaseCount = 0
      for _ = 1, CONFIG.settleTicks - 1 do assert_false(steps.settling(s, ev)) end
      assert_true(steps.settling(s, ev))
      assert_equal(#ev, 0)
    end)
  end)

  context("settle", function()
    test("nothing to fall: false, no event; gems in the air: settling and a fell event", function()
      local s, ev = state("| 1 2 . . . |"), {}
      s.piece, s.phase = nil, "clearing"
      assert_false(steps.settle(s, ev))
      assert_equal(s.phase, "clearing"); assert_equal(#ev, 0)
      s = state("| 1 . . . . |\n| . . . . . |")
      s.piece, s.phase, s.round, s.phaseCount = nil, "clearing", 2, 4
      assert_true(steps.settle(s, ev))
      assert_equal(s.phase, "settling"); assert_equal(s.phaseCount, 0)
      assert_equal(board.get(s.board, 1, 8), n(1))
      assert_equal(#ev, 1); assert_equal(ev[1].type, "fell"); assert_equal(ev[1].round, 2)
      assert_equal(ev[1].moves[1].from, 7); assert_equal(ev[1].moves[1].to, 8)
    end)
  end)

  context("the sequence", function()
    test("a clear with nothing to fall goes to the next piece on the tick the clearing ends", function()
      local s = state("| 2 . . . . |", 3, 6)
      s.piece.cells = { n(1), n(1), n(1) } -- the whole piece clears; nothing above it
      local ev = sim.step(s, { hardDrop = true })
      assert_equal(ev[1].type, "locked"); assert_equal(ev[2].type, "cleared")
      assert_equal(s.phase, "clearing")
      for _ = 1, CONFIG.clearTicks - 1 do assert_equal(#sim.step(s), 0) end
      ev = sim.step(s)
      assert_equal(#ev, 1); assert_equal(ev[1].type, "spawned")
      assert_equal(s.phase, "falling")
    end)

    test("a piece that spawned over gems locks into game over", function()
      local map = "| . . 1 . . |\n" .. string.rep("| . . 2 . . |\n", 7)
      local s = state(map, 3, 1)
      local ev
      for _ = 1, CONFIG.lockTicks + 1 do ev = sim.step(s) end
      assert_equal(s.phase, "over")
      assert_equal(#ev, 1); assert_equal(ev[1].type, "over"); assert_equal(ev[1].reason, "lock")
    end)

    test("a hard drop skips the soft drop, the countdown, the fall and the rest", function()
      local s = state(nil, 3, 1, { timer = true, countDownSpeed = 7 })
      s.countdown = 50
      local ev = sim.step(s, { hardDrop = true, softDrop = true })
      assert_equal(s.countdown, 50)
      assert_equal(ev[1].cause, "hard"); assert_equal(ev[2].type, "locked"); assert_equal(ev[3].type, "spawned")
      assert_equal(s.score.softDrops, 0)
    end)

    test("the floor ending the game stops the tick before the fall and the rest", function()
      local map = "| 1 . . . . |\n" .. string.rep("| . . . . . |\n", 7)
      local s = state(map, 3, 2, { timer = true, countDownSpeed = 7 })
      s.countdown, s.fallCount = 7, CONFIG.fallTicks - 1
      local ev = sim.step(s)
      assert_equal(#ev, 1); assert_equal(ev[1].reason, "floor")
      assert_equal(s.fallCount, CONFIG.fallTicks - 1)
    end)
  end)
end)
