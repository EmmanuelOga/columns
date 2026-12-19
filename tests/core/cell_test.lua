local cell = require("core.cell")

context("core.cell", function()
  test("the hole is zero and cells are integers", function()
    assert_equal(cell.HOLE, 0)
    assert_equal(cell.kind(cell.HOLE), "hole")
    for _, c in ipairs{ cell.wild(), cell.burn(), cell.obstacle(), cell.wall(), cell.normal{color = 3} } do
      assert_type(c, "number")
      assert_equal(c, math.floor(c))
      assert_not_equal(c, cell.HOLE)
    end
  end)

  test("kinds", function()
    assert_equal(cell.kind(cell.normal{color = 1}), "normal")
    assert_equal(cell.kind(cell.wild()), "wild")
    assert_equal(cell.kind(cell.burn()), "burn")
    assert_equal(cell.kind(cell.obstacle()), "obstacle")
    assert_equal(cell.kind(cell.wall()), "wall")
  end)

  test("same attributes, same integer; different attributes, different integer", function()
    assert_equal(cell.normal{color = 2}, cell.normal{color = 2, stays = 1})
    assert_equal(cell.normal{color = 2, bomb = "rl"}, cell.normal{color = 2, bomb = "lr"})
    assert_not_equal(cell.normal{color = 2}, cell.normal{color = 3})
    assert_not_equal(cell.normal{color = 2}, cell.normal{color = 2, stays = 2})
    assert_not_equal(cell.normal{color = 2}, cell.normal{color = 2, pinned = true})
    assert_not_equal(cell.normal{color = 2}, cell.normal{color = 2, selected = true})
    assert_not_equal(cell.normal{color = 2}, cell.normal{color = 2, bomb = "u"})
    assert_not_equal(cell.wild(), cell.burn())
  end)

  test("attributes round trip for every combination", function()
    local seen = {}
    for color = 1, 6 do
      for stays = 1, 5 do
        for _, bomb in ipairs{ "", "u", "lr", "ud", "14", "23", "udlr1234" } do
          for _, pinned in ipairs{ false, true } do
            for _, selected in ipairs{ false, true } do
              local c = cell.normal{ color = color, stays = stays, bomb = bomb, pinned = pinned, selected = selected }
              assert_equal(cell.kind(c), "normal")
              assert_equal(cell.color(c), color)
              assert_equal(cell.stays(c), stays)
              assert_equal(cell.bomb(c), bomb)
              assert_equal(cell.pinned(c), pinned)
              assert_equal(cell.selected(c), selected)
              assert_nil(seen[c])
              seen[c] = true
            end
          end
        end
      end
    end
  end)

  test("accessors are total", function()
    for _, c in ipairs{ cell.HOLE, cell.wild(), cell.burn(), cell.obstacle(), cell.wall() } do
      assert_equal(cell.color(c), 0)
      assert_equal(cell.stays(c), 0)
      assert_equal(cell.bomb(c), "")
      assert_equal(cell.selected(c), false)
    end
  end)

  test("what falls and what matches", function()
    assert_false(cell.falls(cell.HOLE))
    assert_false(cell.falls(cell.wall()))
    assert_false(cell.falls(cell.normal{color = 1, pinned = true}))
    assert_true(cell.falls(cell.normal{color = 1}))
    assert_true(cell.falls(cell.wild()))
    assert_true(cell.falls(cell.burn()))
    assert_true(cell.falls(cell.obstacle()))

    assert_true(cell.pinned(cell.wall()))
    assert_false(cell.pinned(cell.obstacle()))

    assert_true(cell.matchable(cell.normal{color = 1}))
    assert_true(cell.matchable(cell.normal{color = 1, pinned = true}))
    assert_true(cell.matchable(cell.wild()))
    assert_false(cell.matchable(cell.HOLE))
    assert_false(cell.matchable(cell.burn()))
    assert_false(cell.matchable(cell.obstacle()))
    assert_false(cell.matchable(cell.wall()))
  end)

  test("derivations keep the other attributes", function()
    local c = cell.normal{ color = 4, stays = 3, bomb = "u", selected = true }
    assert_equal(cell.withStays(c, 2), cell.normal{ color = 4, stays = 2, bomb = "u", selected = true })
    assert_equal(cell.withBomb(c, "lr"), cell.normal{ color = 4, stays = 3, bomb = "lr", selected = true })
    assert_equal(cell.withBomb(c, ""), cell.normal{ color = 4, stays = 3, selected = true })
  end)

  test("invalid input is an error", function()
    assert_error(function() cell.normal{ color = 0 } end)
    assert_error(function() cell.normal{ color = 7 } end)
    assert_error(function() cell.normal{ color = 1, stays = 0 } end)
    assert_error(function() cell.normal{ color = 1, bomb = "x" } end)
    assert_error(function() cell.normal{} end)
  end)

  test("describe mentions the kind", function()
    assert_match("normal", cell.describe(cell.normal{color = 2}))
    assert_match("wall", cell.describe(cell.wall()))
    assert_match("hole", cell.describe(cell.HOLE))
  end)
end)
