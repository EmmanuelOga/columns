-- Regression tests for defects the fuzzer (tools/fuzz.lua) found. Each one is the shrunk
-- reproduction it wrote, plus a hand-made case where that is clearer.
local cell    = require("core.cell")
local harness = require("tests.support.harness")
local synth   = require("tests.support.synth")
local session = require("game.session")
local frame   = require("game.frame")

local function n(color, o)
  local t = { color = color }
  for k, v in pairs(o or {}) do t[k] = v end
  return cell.normal(t)
end

-- the ticks k whose (k - 1, k] has the end of a clearing phase (the "destroy" sound)
local function destroyTicks(s, last)
  local cache, out = frame.new(), {}
  for k = 1, last do
    for _, c in ipairs(frame.cues(cache, s.timeline, k - 1, k)) do
      if c.name == "destroy" then out[#out + 1] = k end
    end
  end
  return out
end

context("fuzzer regressions", function()
  -- Symptom: when a clear only takes a stay from gems with numbers and nothing falls, the next
  -- clear starts on the same tick and the first clear's crash sound and screen shake never came.
  test("clear end: a clear that ends into another clear on the same tick still gets its end effect", function()
    local level = { mins = { horz = 3 }, timer = false, map = "| a a a . . |", legend = { a = n(1, { stays = 2 }) },
                    newPiece = function() return { n(4), n(5), n(6) } end }
    local s = session.new(level, { seed = 1, w = 5, h = 8 })
    local events = session.step(s, { hardDrop = true })
    assert_equal(events[#events].type, "cleared")
    for _ = 1, 70 do session.step(s, {}) end
    local fired = destroyTicks(s, 70)
    assert_equal(#fired, 2)
    assert_equal(fired[1], 31)
    assert_equal(fired[2], 61)
  end)

  test("clear end: the fuzzer's shrunk reproduction (seed 3, game 26)", function()
    local spec
    spec = {
      config = {
        clearTicks = 2,
        countdownStart = 1000,
        fallTicks = 1,
        lockTicks = 2,
        settleTicks = 1,
        softLockTicks = 1
      },
      countDownSpeed = 1,
      h = 20,
      matchesNeeded = 10,
      mins = { downDiag = 3, horz = 3, upDiag = 2, vert = 2 },
      objective = "never",
      odds = { bomb = 12, burn = 15, colors = 3, obstacle = 30, stays = 6, wild = 4 },
      timer = true,
      w = 5
    }
    spec.map = [[
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | . . . . . |
    | a . 2 . . |
    | F . F . . |
    | c . . . . |
    | . . . . O |
    | . . . O O |
    | O 3 . O O |
    | O d e O O |
    | O O O O O |
    | O O O O 1 |
    ]]
    spec.legendSource = "{ W = cell.wild(), B = cell.burn(), a = cell.normal{ color = 1, stays = 4 }, c = cell.normal{ color = 3, pinned = true }, d = cell.normal{ color = 6, stays = 4 }, e = cell.normal{ color = 2, bomb = \"d4\" } }"
    local result = harness.run{ level = synth.build(spec), opts = synth.opts(spec, 376728524), checkSeed = 376728524,
      input = harness.decode("+u-u +s 63 -s 2 +r-r +r-r 1 +s 68 +u-u 2 +h-h 1 +u-u +u-u +u-u +u-u +d-d 3 +u-u +u-u 4 +u-u 1 +l-l 1 +h-h 4 +d-d +d-d +d-d +d-d 2 +d-d 10 +r-r 1 +h-h 4 +u-u +h-h 9 +u-u +u-u 1 +l-l +h-h 3 +u-u 23") }
    assert_nil(result.failure and result.failure.message)
  end)
end)

-- game.frame: the drawing of the rewind branch (defects the fuzzer found in what is drawn).
context("fuzzer regressions: game.frame", function()
  local levels = require("tests.support.levels")

  -- Symptom: a piece moved sideways and hard dropped at once, and the next piece dropped right
  -- after it: the second piece's gems fell through the corner of the first one's while those
  -- were still sliding sideways. The later drop now waits for the sideways slide next to it.
  test("a drop waits for the sideways slide of the lock next to it (seed 37, game 3)", function()
    local result = harness.run{ level = levels.load(7), opts = { h = 21, seed = 1716328641, w = 9 }, checkSeed = 1716328641,
      input = harness.decode("+w 2 -w +s 21 +w -w +h 3 +r 1 +h") }
    assert_nil(result.failure and result.failure.message)
  end)

  -- Symptom: two floor rises less than FLOOR ticks apart lift the board by up to two rows at
  -- once; the drawing check allowed one.
  test("two floor rises in a row (seed 53, game 5)", function()
    local spec = { config = { clearTicks = 30, countdownStart = 60, fallTicks = 45, lockTicks = 42, settleTicks = 12, softLockTicks = 1 },
      countDownSpeed = 15, h = 3, matchesNeeded = 100, mins = { downDiag = 4, horz = 2, upDiag = 3, vert = 3 },
      objective = "matches", odds = { bomb = 5, burn = 15, colors = 6, obstacle = 30, stays = 15, wild = 4 }, timer = true, w = 2 }
    local result = harness.run{ level = synth.build(spec), opts = synth.opts(spec, 1297255534), checkSeed = 1297255534,
      input = harness.decode("8") }
    assert_nil(result.failure and result.failure.message)
  end)

  -- Symptom: a piece pushed up by the floor locked while the rise still slid: its gems finished
  -- the push as a hand-off (faster) and were drawn into the wall below. They now rise with the
  -- board.
  test("a piece locked while the floor still rises goes on rising with the board (seed 11, game 1)", function()
    local spec = { config = { clearTicks = 7, countdownStart = 300, fallTicks = 10, lockTicks = 42, settleTicks = 12, softLockTicks = 1 },
      countDownSpeed = 5, h = 6, matchesNeeded = 10, mins = { downDiag = 3, horz = 3, upDiag = 4, vert = 4 },
      objective = "matches", odds = { bomb = 12, burn = 0, colors = 6, obstacle = 0, stays = 15, wild = 0 }, timer = true, w = 7 }
    spec.map = "| . . . . . . . |\n| . . . . . . . |\n| . . . . . . . |\n| . . . . . . . |\n| . . . . . . . |\n| 2 . . W F W W |"
    spec.legendSource = "{ W = cell.wild(), B = cell.burn() }"
    local result = harness.run{ level = synth.build(spec), opts = synth.opts(spec, 925803771), checkSeed = 925803771,
      input = harness.decode("23 +l 54") }
    assert_nil(result.failure and result.failure.message)
  end)

  -- Symptom: hard drops on consecutive ticks in one column: the second piece's gems caught up
  -- with the first one's in their streak, or sat where the first ones slid. A drop now waits
  -- for the lock in its column to land.
  test("hard drops in a row in one column (seed 111, game 10)", function()
    local result = harness.run{ level = levels.load(10), opts = { h = 21, seed = 1418605320, w = 9 }, checkSeed = 1418605320,
      input = harness.decode("2 +r 49 +l 2 +h 3 +l +h +h +h") }
    assert_nil(result.failure and result.failure.message)
  end)

  -- Symptom: the board rose under a piece it did not push, which then rested with a long fall
  -- slide still running: drawn two thirds of a row above its cells. The rise lands it as a
  -- move would.
  test("the floor rising under a piece lands it (seed 137, game 6)", function()
    local spec = { config = { clearTicks = 2, countdownStart = 300, fallTicks = 45, lockTicks = 42, settleTicks = 12, softLockTicks = 1 },
      countDownSpeed = 15, h = 21, matchesNeeded = 100, mins = { downDiag = 3, horz = 3, upDiag = 3, vert = 3 },
      objective = "never", odds = { bomb = 0, burn = 0, colors = 6, obstacle = 0, stays = 6, wild = 4 }, timer = true, w = 3 }
    spec.map = string.rep("| . . . |\n", 18) .. "| W . . |\n| a c 1 |\n| 1 5 5 |"
    spec.legendSource = "{ W = cell.wild(), B = cell.burn(), a = cell.normal{ color = 3, selected = true }, c = cell.normal{ color = 2, selected = true } }"
    local result = harness.run{ level = synth.build(spec), opts = synth.opts(spec, 352110819), checkSeed = 352110819,
      input = harness.decode("8 -w +l 94 -l +l 104 -l +u-u 99") }
    assert_nil(result.failure and result.failure.message)
  end)

  -- Symptom (a false alarm of the check): a piece locked while the floor rose and cleared at
  -- once: its gems going away rise with the board, and the check took one for the cell below.
  test("a lock cleared while the floor rises (seed 337, game 4)", function()
    local spec = { config = { clearTicks = 30, countdownStart = 1000, fallTicks = 10, lockTicks = 10, settleTicks = 1, softLockTicks = 6 },
      countDownSpeed = 15, h = 10, matchesNeeded = 100, mins = { downDiag = 4, horz = 3, upDiag = 3, vert = 3 },
      objective = "never", odds = { bomb = 0, burn = 0, colors = 3, obstacle = 30, stays = 6, wild = 10 }, timer = true, w = 8 }
    spec.map = string.rep("| . . . . . . . . |\n", 9) .. "| F a 3 c F 3 . W |"
    spec.legendSource = "{ W = cell.wild(), B = cell.burn(), a = cell.normal{ color = 1, stays = 4 }, c = cell.normal{ color = 3, selected = true } }"
    local result = harness.run{ level = synth.build(spec), opts = synth.opts(spec, 1106528271), checkSeed = 1106528271,
      input = harness.decode("+w -w 4 +h 9 +u 2 +r 60") }
    assert_nil(result.failure and result.failure.message)
  end)
end)
