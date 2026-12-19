local layout = require("game.menuLayout")

context("game.menuLayout", function()
  -- rows 20 tall, 1.1 apart: row 1 is 100..120, row 2 122..142, row 3 144..164.
  local Y0, H, SEP = 100, 20, 1.1

  test("row tops", function()
    assert_equal(layout.rowTop(1, Y0, H, SEP), 100)
    assert_equal(layout.rowTop(3, Y0, H, SEP), 144)
    assert_equal(layout.rowTop(0, Y0, H, SEP), 78) -- the ..more.. row above
  end)

  test("a pointer on a row finds it, edges included", function()
    assert_equal(layout.rowAt(100, Y0, H, SEP, 1, 3), 1)
    assert_equal(layout.rowAt(110, Y0, H, SEP, 1, 3), 1)
    assert_equal(layout.rowAt(120, Y0, H, SEP, 1, 3), 1)
    assert_equal(layout.rowAt(130, Y0, H, SEP, 1, 3), 2)
    assert_equal(layout.rowAt(164, Y0, H, SEP, 1, 3), 3)
  end)

  test("the gap between rows, above the first and below the last is no row", function()
    assert_nil(layout.rowAt(121, Y0, H, SEP, 1, 3))
    assert_nil(layout.rowAt(99, Y0, H, SEP, 1, 3))
    assert_nil(layout.rowAt(165, Y0, H, SEP, 1, 3))
  end)

  test("only the rows asked for are tested", function()
    assert_nil(layout.rowAt(150, Y0, H, SEP, 1, 2))
    assert_true(layout.onRow(150, 3, Y0, H, SEP))
    assert_true(layout.onRow(90, 0, Y0, H, SEP))
  end)

  test("visible rows of a short list", function()
    local offset, count = layout.visible(5, 7, 1)
    assert_equal(offset, 0)
    assert_equal(count, 5)
  end)

  test("visible rows of a long list, scrolled", function()
    local offset, count = layout.visible(9, 7, 3)
    assert_equal(offset, 2) -- row 1 is item 3
    assert_equal(count, 7)
    offset, count = layout.visible(12, 7, 1)
    assert_equal(offset, 0)
    assert_equal(count, 7)
  end)
end)
