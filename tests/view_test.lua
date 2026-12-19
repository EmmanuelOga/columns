local view  = require("game.view")
local sim   = require("core.sim")
local cell  = require("core.cell")
local board = require("core.board")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }
local function n(color) return cell.normal{ color = color } end
local function level(more)
  local l = { mins = ALL3, timer = false, newPiece = function() return { n(1), n(2), n(3) } end }
  for k, v in pairs(more or {}) do l[k] = v end
  return l
end

context("game.view", function()
  test("maps the sim countdown onto the old timer display", function()
    assert_equal(view.countdownDisplay(6600, 6600, 110), 110)
    assert_equal(view.countdownDisplay(3300, 6600, 110), 55)
    assert_equal(view.countdownDisplay(-5, 6600, 110), 0)
    assert_nil(view.countdownDisplay(nil, 6600, 110))
  end)

  test("the timer empties in the same time as the old countdown", function()
    -- old: 110 display seconds at countDownSpeed per second; sim: 6600 at countDownSpeed per tick.
    local state = sim.new(level{ timer = true, countDownSpeed = 15 }, { w = 5, h = 8 })
    for _ = 1, 60 do sim.step(state) end
    local shown = view.countdownDisplay(state.countdown, state.config.countdownStart, 110)
    assert_less_than(math.abs(shown - (110 - 15)), 0.001)
  end)

  test("danger when the top rows hold anything", function()
    local b = board.new(5, 8)
    assert_false(view.danger(b, 3))
    board.set(b, 2, 4, n(1))
    assert_false(view.danger(b, 3))
    board.set(b, 2, 3, n(1))
    assert_true(view.danger(b, 3))
  end)

  test("colour percentages of the normal gems", function()
    local b = board.parse("| 1 1 2 F W |", { W = cell.wild() })
    local stats = view.colorStats(b, 6)
    assert_less_than(math.abs(stats[1] - 200 / 3), 0.001)
    assert_less_than(math.abs(stats[2] - 100 / 3), 0.001)
    assert_equal(stats[3], 0)
  end)

  test("pieceFits", function()
    local state = sim.new(level(), { w = 5, h = 8 })
    assert_true(view.pieceFits(state))
  end)
end)
