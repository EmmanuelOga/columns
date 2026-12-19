local cell  = require("core.cell")
local board = require("core.board")
local U     = require("tests.core.util")

context("core.board", function()
  test("a new board is all holes and holds nothing but cells", function()
    local b = board.new(4, 3)
    assert_equal(b.w, 4)
    assert_equal(b.h, 3)
    assert_equal(#b, 12)
    for i = 1, 12 do assert_equal(b[i], cell.HOLE) end
    local keys = 0
    for _ in pairs(b) do keys = keys + 1 end
    assert_equal(keys, 14) -- 12 cells, w and h
  end)

  test("x grows to the right, y grows downwards, row by row", function()
    local b = board.new(4, 3)
    assert_equal(board.index(b, 1, 1), 1)
    assert_equal(board.index(b, 4, 1), 4)
    assert_equal(board.index(b, 1, 2), 5)
    assert_equal(board.index(b, 4, 3), 12)
    board.set(b, 2, 3, cell.wild())
    assert_equal(b[10], cell.wild())
    assert_equal(board.get(b, 2, 3), cell.wild())
  end)

  test("out of range reads are nil and create nothing; writes are errors", function()
    local b = board.new(4, 3)
    assert_nil(board.index(b, 0, 1))
    assert_nil(board.get(b, 0, 1))
    assert_nil(board.get(b, 5, 1))
    assert_nil(board.get(b, 1, 0))
    assert_nil(board.get(b, 1, 4))
    assert_equal(#b, 12)
    assert_false(board.isFree(b, 0, 1))
    assert_false(board.isFree(b, 1, 4))
    assert_true(board.isFree(b, 1, 1))
    assert_error(function() board.set(b, 5, 1, cell.wild()) end)
  end)

  test("copies are independent and comparable", function()
    local a = board.new(3, 3)
    board.set(a, 1, 1, U.n(1))
    local b = board.copy(a)
    assert_true(board.equals(a, b))
    board.set(b, 2, 2, U.n(2))
    assert_false(board.equals(a, b))
    assert_equal(board.get(a, 2, 2), cell.HOLE)
    assert_false(board.equals(board.new(3, 3), board.new(3, 4)))
  end)

  test("parses the level map format", function()
    local b = board.parse([[
      | . 1 f |
      | O 6 F |
    ]])
    assert_equal(b.w, 3)
    assert_equal(b.h, 2)
    assert_equal(board.get(b, 1, 1), cell.HOLE)
    assert_equal(board.get(b, 2, 1), U.n(1))
    assert_equal(board.get(b, 3, 1), cell.wall())
    assert_equal(board.get(b, 1, 2), cell.obstacle())
    assert_equal(board.get(b, 2, 2), U.n(6))
    assert_equal(board.get(b, 3, 2), cell.wall())
  end)

  test("a legend adds characters and wins over the built-in ones", function()
    local A = cell.normal{ color = 1, selected = true, bomb = "l" }
    local b = board.parse("| A . F |", { A = A, F = cell.wild() })
    assert_equal(board.get(b, 1, 1), A)
    assert_equal(board.get(b, 3, 1), cell.wild())
  end)

  test("with a height, the rows sit on the floor", function()
    local b = board.parse([[
      | 1 . |
      | 2 3 |
    ]], nil, 5)
    assert_equal(b.h, 5)
    for y = 1, 3 do for x = 1, 2 do assert_equal(board.get(b, x, y), cell.HOLE) end end
    assert_equal(board.get(b, 1, 4), U.n(1))
    assert_equal(board.get(b, 1, 5), U.n(2))
    assert_equal(board.get(b, 2, 5), U.n(3))
  end)

  test("bad maps are errors", function()
    assert_error(function() board.parse("| 1 2 | 1 |") end)        -- ragged rows
    assert_error(function() board.parse("| 1 Z |") end)            -- unknown character
    assert_error(function() board.parse("| 1 |", nil, 0) end)      -- more rows than height
    assert_error(function() board.parse("no rows here") end)
  end)

  test("counts selected cells", function()
    local b = board.parse("| A 1 A . |", { A = cell.normal{ color = 1, selected = true } })
    assert_equal(board.selectedCount(b), 2)
  end)

  test("format gives one row per line", function()
    local text = board.format(board.parse([[
      | . 1 |
      | F O |
    ]]))
    local rows = U.rows(text)
    assert_equal(#rows, 2)
    assert_equal(rows[1], ".1")
    assert_equal(rows[2], "FO")
  end)
end)
