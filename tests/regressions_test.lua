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
