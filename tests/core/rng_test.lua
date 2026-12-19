local rng = require("core.rng")

context("core.rng", function()
  test("is the Park-Miller minimal standard generator", function()
    assert_equal(rng.next(1), 48271)
    assert_equal(rng.next(48271), 182605794)
    local s = 1
    for _ = 1, 10000 do s = rng.next(s) end
    assert_equal(s, 399268537) -- the published check value for multiplier 48271
  end)

  test("seeds are always valid", function()
    assert_equal(rng.seed(1), 1)
    for _, n in ipairs{ 0, -5, 2147483647, 2147483647 * 2, 123456789012 } do
      local s = rng.seed(n)
      assert_gte(s, 1)
      assert_lte(s, 2147483646)
      assert_equal(s, math.floor(s))
    end
  end)

  test("floats are in [0, 1) and ints in 1..n", function()
    local s, x, k = rng.seed(42), nil, nil
    local seen = {}
    for _ = 1, 2000 do
      s, x = rng.float(s)
      assert_gte(x, 0)
      assert_less_than(x, 1)
      s, k = rng.int(s, 6)
      assert_equal(k, math.floor(k))
      assert_gte(k, 1)
      assert_lte(k, 6)
      seen[k] = true
    end
    for k2 = 1, 6 do assert_true(seen[k2]) end
  end)

  test("the same seed gives the same sequence", function()
    local a, b = rng.seed(7), rng.seed(7)
    for _ = 1, 100 do
      local ka, kb
      a, ka = rng.int(a, 1000)
      b, kb = rng.int(b, 1000)
      assert_equal(ka, kb)
    end
    assert_equal(a, b)
  end)
end)
