local cell    = require("core.cell")
local board   = require("core.board")
local resolve = require("core.resolve")
local U       = require("tests.core.util")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }

local function causes(result)
  local c = { run = 0, burn = 0, bomb = 0 }
  for _, entry in ipairs(result.cleared) do c[entry.cause] = c[entry.cause] + 1 end
  return c
end

-- one round on a map; compares the board afterwards.
local round = U.helper(function(before, after, extra) -- NOTE(impl): see U.helper
  local b = U.parse(before, extra)
  local r = resolve.round(b, ALL3)
  assert_nil(U.diff(b, U.parse(after, extra)))
  return r, b
end)

context("core.resolve", function()
  test("nothing to clear returns nil and leaves the board alone", function()
    local r = round("| 1 1 2 2 |", "| 1 1 2 2 |")
    assert_nil(r)
  end)

  test("a run is cleared; gravity is not applied", function()
    local r = round([[
      | 4 . . . |
      | 1 1 1 2 |
    ]], [[
      | 4 . . . |
      | . . . 2 |
    ]])
    assert_equal(#r.runs, 1)
    assert_equal(#r.cleared, 3)
    assert_equal(r.burns, 0)
    assert_equal(r.chains, 0)
    assert_equal(causes(r).run, 3)
    local entry = r.cleared[1]
    assert_equal(entry.y, 2)
    assert_equal(entry.before, U.n(1))
    assert_equal(entry.after, cell.HOLE)
  end)

  context("persistent gems", function()
    test("a gem with stays > 1 loses one stay and remains", function()
      local S = cell.normal{ color = 1, stays = 3, selected = true }
      local T = cell.normal{ color = 1, stays = 2, selected = true }
      local r, b = round("| 1 S 1 |", "| . T . |", { S = S, T = T })
      assert_equal(#r.cleared, 3)
      assert_equal(board.selectedCount(b), 1)
    end)

    test("the last stay clears it", function()
      local S = cell.normal{ color = 1, stays = 2 }
      local b = U.parse("| 1 S 1 |", { S = S })
      resolve.round(b, ALL3)
      assert_equal(board.get(b, 2, 1), U.n(1))
      board.set(b, 1, 1, U.n(1)); board.set(b, 3, 1, U.n(1))
      resolve.round(b, ALL3)
      assert_nil(U.diff(b, U.parse("| . . . |")))
    end)
  end)

  context("burn gems", function()
    test("clear every gem of the colour below them, and themselves", function()
      local r = round([[
        | B . . . |
        | 2 . 2 . |
        | 1 2 1 3 |
      ]], [[
        | . . . . |
        | . . . . |
        | 1 . 1 3 |
      ]])
      assert_equal(#r.runs, 0)
      assert_equal(r.burns, 1)
      assert_equal(#r.cleared, 4)
      assert_equal(causes(r).burn, 4)
    end)

    test("skip selected gems", function()
      local s = cell.normal{ color = 2, selected = true }
      -- NOTE(impl): was "| 2 s 2 |", which is a run of three (selected gems match), so the
      -- run cleared s; a hole now breaks the run so only the burn gem acts.
      round([[
        | B . . . |
        | 2 s . 2 |
      ]], [[
        | . . . . |
        | . s . . |
      ]], { s = s })
    end)

    test("over a wild clear every wild; over an obstacle every obstacle", function()
      round([[
        | B . . . |
        | W 1 . W |
      ]], [[
        | . . . . |
        | . 1 . . |
      ]])
      round([[
        | B . . |
        | O 1 O |
      ]], [[
        | . . . |
        | . 1 . |
      ]])
    end)

    test("with nothing burnable below just disappear", function()
      local r = round("| 1 B 2 |", "| 1 . 2 |")
      assert_equal(r.burns, 1)
      assert_equal(#r.cleared, 1)
      round([[
        | B |
        | F |
      ]], [[
        | . |
        | F |
      ]])
    end)

    test("a gem that is both in a run and burned is cleared once, as a run", function()
      local r = round([[
        | B . . . |
        | 1 1 1 . |
        | 2 3 4 1 |
      ]], [[
        | . . . . |
        | . . . . |
        | 2 3 4 . |
      ]])
      assert_equal(#r.cleared, 5)
      local c = causes(r)
      assert_equal(c.run, 3)
      assert_equal(c.burn, 2) -- the burn gem and the lone 1 on the floor
    end)
  end)

  context("bombs", function()
    test("a matched bomb clears its line, through obstacles", function()
      local L = cell.normal{ color = 1, bomb = "l" }
      local r = round("| 2 3 W O 1 1 L |", "| . . . O . . . |", { L = L })
      assert_equal(#r.cleared, 6)
      local c = causes(r)
      assert_equal(c.run, 3)
      assert_equal(c.bomb, 3)
      assert_equal(r.chains, 1)
    end)

    test("a bomb that is not matched does nothing", function()
      local L = cell.normal{ color = 1, bomb = "l" }
      assert_nil(round("| 2 3 L 1 . |", "| 2 3 L 1 . |", { L = L }))
    end)

    test("a bomb with nothing on its lines adds no chain", function()
      local R = cell.normal{ color = 1, bomb = "r" }
      local r = round("| 1 1 R |", "| . . . |", { R = R })
      assert_equal(r.chains, 0)
    end)

    test("bombs set off other bombs", function()
      local U2 = cell.normal{ color = 2, bomb = "u" }
      local L  = cell.normal{ color = 1, bomb = "l" }
      local r = round([[
        | 4 . . . . |
        | 5 . . . . |
        | U 6 1 1 L |
      ]], [[
        | . . . . . |
        | . . . . . |
        | . . . . . |
      ]], { U = U2, L = L })
      assert_equal(#r.cleared, 7)
      assert_equal(r.chains, 2)
      assert_equal(causes(r).bomb, 4)
    end)

    test("diagonal bombs", function()
      local D = cell.normal{ color = 1, bomb = "14" }
      local r = round([[
        | 2 1 3 |
        | 4 D 5 |
        | 6 1 2 |
      ]], [[
        | . . 3 |
        | 4 . 5 |
        | 6 . . |
      ]], { D = D })
      assert_equal(#r.cleared, 5)
      assert_equal(r.chains, 1)
    end)

    test("bombs clear selected gems and take one stay from persistent ones", function()
      local R = cell.normal{ color = 1, bomb = "r" }
      local s = cell.normal{ color = 5, selected = true }
      local T = cell.normal{ color = 6, stays = 2 }
      round("| 1 1 R s T |", "| . . . . 6 |", { R = R, s = s, T = T })
    end)

    test("a burned bomb goes off", function()
      local D = cell.normal{ color = 2, bomb = "d" }
      round([[
        | B . |
        | 2 D |
        | 1 3 |
      ]], [[
        | . . |
        | . . |
        | 1 . |
      ]], { D = D })
    end)
  end)
end)
