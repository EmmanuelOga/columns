-- game.skins.kit.cycle: a tweener's loop as a pure function of time.
local tweener = require("tweener.base")
local easing  = require("tweener.easing")
local cycle   = require("game.skins.kit.cycle")

local function make()
  local t = tweener("loopforward")
  t.add(1.25, easing.outInCircle, { bright = 1 })
  t.add(0.75, easing.inOutBounce, { bright = 10 })
  t.add(0.50, easing.inOutCircle, { bright = 5, name = "x" })
  return t
end

context("game.skins.kit.cycle", function()
  test("follows the tweener it was made from (which lags a frame at each change of tween)", function()
    for start = 0, 7 do
      local tw = tweener("loopforward")
      tw.add(1.25, easing.outInCircle, { bright = 1, seg = "a" })
      tw.add(0.75, easing.inOutBounce, { bright = 10, seg = "b" })
      tw.add(0.50, easing.inOutCircle, { bright = 5, seg = "c" })
      for n = 1, start do tw.update(n / 10) end
      local at = cycle.of(tw)
      local dt, t, same, steps = 0.001, 0, 0, 3000
      for _ = 1, steps do
        tw.update(dt)
        t = t + dt
        if at(t).seg == tw.get().seg then same = same + 1 end
      end
      -- (the tweener drops up to a frame at each change: some 7 changes in 3 s, a few ms)
      assert_true(same > steps * 0.98, "segments agree " .. same .. " of " .. steps)
      assert_equal(at(0).seg, (function() local tw2 = tweener("loopforward")
        tw2.add(1.25, easing.outInCircle, { seg = "a" }); tw2.add(0.75, easing.inOutBounce, { seg = "b" })
        tw2.add(0.50, easing.inOutCircle, { seg = "c" }); for n = 1, start do tw2.update(n / 10) end
        return tw2.get().seg end)())
    end
  end)

  test("pure and periodic: the same t gives the same value, t and t + period too, negative t works", function()
    local tw = make()
    for n = 1, 3 do tw.update(n / 10) end
    local at = cycle.of(tw)
    local period = 1.25 + 0.75 + 0.5
    for _, t in ipairs{ 0, 0.1, 0.3, 1.7, 2.2, 5.05, -0.4 } do
      local v = at(t).bright
      assert_true(math.abs(at(t + period).bright - v) < 1e-9)
      assert_true(math.abs(at(t + 3 * period).bright - v) < 1e-9)
      assert_true(math.abs(at(t).bright - v) < 1e-12)
    end
  end)

  test("a tween of zero length and props that are not numbers", function()
    local tw = tweener("loopforward")
    tw.add({ r = 0.5 }, 0, easing.inSine)
    tw.add({ r = 1, phase = "12" }, 1 / 3, easing.outSine)
    local at = cycle.of(tw)
    assert_equal(at(0).r, 0.5)
    assert_true(at(0.2).r > 0.5 and at(0.2).r < 1)
    assert_true(at(1 / 3 + 1e-9).r >= 0.5)
  end)
end)
