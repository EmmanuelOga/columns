local cell    = require("core.cell")
local gravity = require("core.gravity")
local U       = require("tests.core.util")

local EXTRA = { P = cell.normal{ color = 1, pinned = true } }

local check = U.helper(function(before, after, moves) -- NOTE(impl): see U.helper
  local b = U.parse(before, EXTRA)
  local m = gravity.apply(b)
  assert_nil(U.diff(b, U.parse(after, EXTRA)))
  if moves then assert_equal(#m, moves) end
  return m, b
end)

context("core.gravity", function()
  test("cells fall to the floor", function()
    local m = check([[
      | 1 . . |
      | . . 2 |
      | . 3 . |
    ]], [[
      | . . . |
      | . . . |
      | 1 3 2 |
    ]], 2)
    for _, move in ipairs(m) do
      assert_true(move.to > move.from)
      if move.x == 1 then
        assert_equal(move.from, 1); assert_equal(move.to, 3); assert_equal(move.cell, U.n(1))
      else
        assert_equal(move.x, 3); assert_equal(move.from, 2); assert_equal(move.to, 3)
      end
    end
  end)

  test("a stack keeps its order", function()
    check([[
      | 1 |
      | 2 |
      | . |
      | 3 |
      | . |
    ]], [[
      | . |
      | . |
      | 1 |
      | 2 |
      | 3 |
    ]], 3)
  end)

  test("nothing to do returns no moves", function()
    check([[
      | . . |
      | 1 . |
      | 2 3 |
    ]], [[
      | . . |
      | 1 . |
      | 2 3 |
    ]], 0)
  end)

  test("wilds, burn gems and obstacles fall too", function()
    check([[
      | W B O |
      | . . . |
    ]], [[
      | . . . |
      | W B O |
    ]], 3)
  end)

  test("walls do not fall and hold what is above them", function()
    check([[
      | 1 |
      | . |
      | F |
      | 2 |
      | . |
    ]], [[
      | . |
      | 1 |
      | F |
      | . |
      | 2 |
    ]], 2)
  end)

  test("pinned gems do not fall and hold what is above them", function()
    check([[
      | 2 . |
      | P 3 |
      | 3 . |
      | . . |
    ]], [[
      | 2 . |
      | P . |
      | . . |
      | 3 3 |
    ]], 2)
  end)

  test("several pinned cells make several independent segments", function()
    check([[
      | 1 |
      | . |
      | P |
      | 2 |
      | . |
      | F |
      | . |
      | 3 |
    ]], [[
      | . |
      | 1 |
      | P |
      | . |
      | 2 |
      | F |
      | . |
      | 3 |
    ]], 2)
  end)

  test("segments are recomputed: once the pinned cell is gone the column packs down", function()
    local b = U.parse([[
      | 1 |
      | P |
      | . |
      | 2 |
    ]], EXTRA)
    assert_equal(#gravity.apply(b), 0)
    require("core.board").set(b, 1, 2, cell.HOLE)
    gravity.apply(b)
    assert_nil(U.diff(b, U.parse([[
      | . |
      | . |
      | 1 |
      | 2 |
    ]])))
  end)
end)
