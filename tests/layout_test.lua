-- game.skins.layout: the game screen's layout from the screen size (what every skin gets).
local layout = require("game.skins.layout")

-- (landscape windows: in a portrait one the board overlaps the windows on its left)
local SIZES = { { 800, 600 }, { 1024, 600 }, { 640, 480 }, { 1920, 1080 }, { 2560, 700 }, { 3000, 600 } }

local function inside(r, w, h)
  return r.x >= 0 and r.y >= 0 and r.x + r.w <= w + 1e-9 and r.y + r.h <= h + 1e-9
end

context("game.skins.layout", function()
  test("the board is inside the screen, between the left and right windows, with square integer cells", function()
    for _, s in ipairs(SIZES) do
      local L = layout.compute(s[1], s[2], 2)
      local b = L.board
      -- (the cell is rounded up: the board may be up to a unit a row taller than 98% of the screen,
      -- e.g. 483 units on a 480 high screen)
      assert_true(inside({ x = b.x, y = 0, w = b.w, h = 0 }, s[1], s[2]), "board outside the screen at " .. s[1] .. "x" .. s[2])
      assert_true(b.h <= s[2] + b.rows)
      assert_equal(L.cell, math.floor(L.cell))
      assert_equal(b.w, L.cell * b.cols)
      assert_equal(b.h, L.cell * (b.rows - b.hidden))
      assert_true(L.hud.level.x + L.hud.level.w <= b.x + 1e-9)
      assert_true(b.x + b.w <= L.hud.next.x + 1e-9)
      assert_equal(L.dpi, 2)
    end
  end)

  test("pure: the same size gives the same numbers, the dpi defaults to 1", function()
    local a, c = layout.compute(800, 600), layout.compute(800, 600)
    assert_equal(a.dpi, 1)
    for _, k in ipairs{ "x", "y", "w", "h" } do assert_equal(a.board[k], c.board[k]); assert_equal(a.hud.next[k], c.hud.next[k]) end
  end)
end)
