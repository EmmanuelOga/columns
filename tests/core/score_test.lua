local score   = require("core.score")
local resolve = require("core.resolve")
local U       = require("tests.core.util")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }

local roundOf = U.helper(function(map, extra) -- NOTE(impl): see U.helper
  local r = resolve.round(U.parse(map, extra), ALL3)
  assert_not_nil(r)
  return r
end)

context("core.score", function()
  test("starts at zero", function()
    local s = score.new()
    assert_equal(s.score, 0)
    assert_equal(s.matches, 0)
    assert_equal(s.levelMatches, 0)
    assert_equal(s.combo, 0)
  end)

  test("a plain run of three: 3 * 13 for the gems plus 39 for the first streak", function()
    local s = score.new()
    score.round(s, roundOf("| 1 1 1 |"), ALL3)
    assert_equal(s.score, 78)
    assert_equal(s.matches, 3)
    assert_equal(s.levelMatches, 3)
    assert_equal(s.combo, 1)
    assert_equal(s.longMatches, 0)
    assert_equal(s.multiple, 0)
  end)

  test("the combo grows over the rounds of one piece and is filed at the next lock", function()
    local s = score.new()
    score.round(s, roundOf("| 1 1 1 |"), ALL3)   -- 39 + 1 * 39
    score.round(s, roundOf("| 2 2 2 |"), ALL3)   -- 39 + 2 * 39
    assert_equal(s.score, 78 + 117)
    assert_equal(s.combo, 2)
    score.lock(s, false, 21)
    assert_equal(s.combo, 0)
    assert_equal(s.combos[2], 1)
    assert_equal(s.score, 78 + 117)
    score.lock(s, false, 21)                      -- nothing to file
    assert_nil(s.combos[0])
  end)

  test("a long run", function()
    local s = score.new()
    score.round(s, roundOf("| 1 1 1 1 |"), ALL3)  -- 4 * 13 + 39
    assert_equal(s.score, 91)
    assert_equal(s.longMatches, 1)
  end)

  test("two directions at once", function()
    local s = score.new()
    score.round(s, roundOf([[
      | . 1 . |
      | 1 1 1 |
      | . 1 . |
    ]]), ALL3)
    -- 5 gems * 13 = 65; 2 streaks -> combo 2 -> 78; 2 directions -> 52
    assert_equal(s.score, 65 + 78 + 52)
    assert_equal(s.multiple, 2)
    assert_equal(s.combo, 2)
  end)

  test("burn gems score the gems they clear, not themselves, and are not a streak", function()
    local s = score.new()
    score.round(s, roundOf([[
      | B . . |
      | 2 . 2 |
    ]]), ALL3)
    assert_equal(s.score, 26)
    assert_equal(s.matches, 2)
    assert_equal(s.combo, 0)
  end)

  test("each bomb chain is a streak", function()
    local s = score.new()
    local L = require("core.cell").normal{ color = 1, bomb = "l" }
    score.round(s, roundOf("| 2 3 1 1 L |", { L = L }), ALL3)
    -- 5 gems * 13 = 65; streaks = 1 run + 1 chain -> combo 2 -> 78
    assert_equal(s.score, 65 + 78)
    assert_equal(s.combo, 2)
  end)

  test("drops", function()
    local s = score.new()
    score.softDrop(s); score.softDrop(s)
    assert_equal(s.score, 2)
    score.lock(s, true, 21)
    assert_equal(s.score, 23)
    score.lock(s, false, 21)
    assert_equal(s.score, 23)
  end)
end)
