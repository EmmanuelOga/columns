local cell  = require("core.cell")
local match = require("core.match")
local U     = require("tests.core.util")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }

-- find the matches of a map and compare the matched cells with a mask of "x".
local check = U.helper(function(map, mask, runs, mins, extra) -- NOTE(impl): see U.helper
  local b = U.parse(map, extra)
  local r = match.find(b, mins or ALL3)
  assert_nil(U.maskDiff(r.matched, mask))
  assert_equal(#r.runs, runs)
  local count = 0
  for _ in pairs(r.matched) do count = count + 1 end
  assert_equal(r.count, count)
  return r, b
end)

context("core.match", function()
  context("directions", function()
    test("horizontal", function()
      local r = check([[
        | . . . . . |
        | 1 1 1 2 . |
      ]], [[
        | . . . . . |
        | x x x . . |
      ]], 1)
      assert_equal(r.runs[1].dir, "horz")
      assert_equal(r.runs[1].len, 3)
      assert_equal(r.runs[1].color, 1)
      assert_equal(#r.runs[1].cells, 3)
    end)

    test("vertical", function()
      local r = check([[
        | 2 . |
        | 2 . |
        | 2 3 |
      ]], [[
        | x . |
        | x . |
        | x . |
      ]], 1)
      assert_equal(r.runs[1].dir, "vert")
    end)

    test("down diagonal", function()
      local r = check([[
        | 4 . . |
        | 1 4 . |
        | 2 3 4 |
      ]], [[
        | x . . |
        | . x . |
        | . . x |
      ]], 1)
      assert_equal(r.runs[1].dir, "downDiag")
    end)

    test("up diagonal", function()
      local r = check([[
        | . . 5 |
        | . 5 1 |
        | 5 2 3 |
      ]], [[
        | . . x |
        | . x . |
        | x . . |
      ]], 1)
      assert_equal(r.runs[1].dir, "upDiag")
    end)

    test("a disabled direction finds nothing", function()
      check("| 1 1 1 |", "| . . . |", 0, { vert = 3, horz = false, upDiag = 3, downDiag = 3 })
      check("| 1 1 1 |", "| . . . |", 0, { vert = 3 })
    end)
  end)

  context("lengths", function()
    test("two in a row is not a match", function()
      check("| 1 1 . 1 |", "| . . . . |", 0)
    end)

    test("a longer run is one run", function()
      local r = check("| 3 3 3 3 3 |", "| x x x x x |", 1)
      assert_equal(r.runs[1].len, 5)
    end)

    test("the minimum length is per direction", function()
      local mins = { vert = 3, horz = 4, upDiag = 3, downDiag = 3 }
      check("| 1 1 1 . |", "| . . . . |", 0, mins)
      check("| 1 1 1 1 |", "| x x x x |", 1, mins)
      check([[
        | 2 1 1 1 |
        | 2 . . . |
        | 2 . . . |
      ]], [[
        | x . . . |
        | x . . . |
        | x . . . |
      ]], 1, mins)
    end)

    test("a cell shared by two runs is matched once", function()
      local r = check([[
        | . 1 . |
        | 1 1 1 |
        | . 1 . |
      ]], [[
        | . x . |
        | x x x |
        | . x . |
      ]], 2)
      assert_equal(r.count, 5)
    end)

    test("two runs on the same line", function()
      check("| 1 1 1 2 2 2 |", "| x x x x x x |", 2)
    end)
  end)

  context("what breaks a run", function()
    test("holes, obstacles, walls and burn gems", function()
      check("| 1 . 1 1 |", "| . . . . |", 0)
      check("| 1 O 1 1 |", "| . . . . |", 0)
      check("| 1 F 1 1 |", "| . . . . |", 0)
      check("| 1 B 1 1 |", "| . . . . |", 0)
      check("| O O O |", "| . . . |", 0)
      check("| F F F |", "| . . . |", 0)
      check("| B B B |", "| . . . |", 0)
    end)

    test("a different colour", function()
      check("| 1 1 2 1 1 |", "| . . . . . |", 0)
    end)

    test("pinned, selected, persistent and bomb gems match like any other", function()
      local extra = {
        P = cell.normal{ color = 1, pinned = true },
        S = cell.normal{ color = 1, selected = true },
        T = cell.normal{ color = 1, stays = 3 },
        L = cell.normal{ color = 1, bomb = "l" },
      }
      check("| 1 P 1 |", "| x x x |", 1, nil, extra)
      check("| S T L |", "| x x x |", 1, nil, extra)
    end)
  end)

  context("wildcards", function()
    test("a wild completes a run from any position", function()
      check("| W 1 1 . |", "| x x x . |", 1)
      check("| 1 W 1 . |", "| x x x . |", 1)
      check("| 1 1 W . |", "| x x x . |", 1)
      check("| 1 W W . |", "| x x x . |", 1)
    end)

    test("the run keeps the colour and counts the wilds", function()
      local r = check("| 1 W 1 1 |", "| x x x x |", 1)
      assert_equal(r.runs[1].len, 4)
      assert_equal(r.runs[1].color, 1)
    end)

    test("a wild does not join two different colours", function()
      check("| 1 W 2 |", "| . . . |", 0)
      check("| 1 1 2 W |", "| . . . . |", 0)
    end)

    test("a wild can belong to a run on each side", function()
      check("| 1 1 W 2 2 |", "| x x x x x |", 2)
      check("| 1 1 W W 2 2 |", "| x x x x x x |", 2)
    end)

    test("one side long enough, the other not", function()
      check("| 1 1 W 2 . |", "| x x x . . |", 1)
    end)

    test("only wilds is one run of colour 0", function()
      local r = check("| . W W W . |", "| . x x x . |", 1)
      assert_equal(r.runs[1].color, 0)
      check("| W W . |", "| . . . |", 0)
    end)

    test("wilds between two colours are not a third run", function()
      check("| 1 W W W 2 |", "| x x x x x |", 2)
    end)

    test("wilds work in every direction at once", function()
      check([[
        | 1 . 2 |
        | . W . |
        | 2 . 1 |
      ]], [[
        | x . x |
        | . x . |
        | x . x |
      ]], 2)
    end)
  end)

  test("an empty board has no matches", function()
    local r = match.find(U.parse("| . . . |"), ALL3)
    assert_equal(#r.runs, 0)
    assert_equal(r.count, 0)
    assert_nil(next(r.matched))
  end)

  test("find does not change the board", function()
    local b = U.parse("| 1 1 1 |")
    local before = require("core.board").copy(b)
    match.find(b, ALL3)
    assert_nil(U.diff(b, before))
  end)
end)
