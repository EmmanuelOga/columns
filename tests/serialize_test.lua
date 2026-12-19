local serialize = require "utils.serialize"
local sandbox = require "utils.sandbox"

-- what utils/loader.lua does, minus the file.
local function roundTrip(t)
  return sandbox("return " .. serialize(t))
end

context("serialize", function()
  test("round-trips settings-like tables", function()
    local t = roundTrip{
      SFX_VOLUME = 0.5, SHOW_FPS = false, BACKGROUND_CELL_SIZE = 4,
      KEYS_SINGLE = { left = "left", rotate = "up", drop = "space" },
    }
    assert_equal(0.5, t.SFX_VOLUME)
    assert_equal(false, t.SHOW_FPS)
    assert_equal(4, t.BACKGROUND_CELL_SIZE)
    assert_equal("up", t.KEYS_SINGLE.rotate)
    assert_equal("space", t.KEYS_SINGLE.drop)
  end)

  test("writes number keys, non-identifier keys and keywords safely", function()
    local t = roundTrip{ [1] = "a", [2.5] = "b", ["two words"] = 1, ["end"] = 2, ['q"uote\n'] = 3 }
    assert_equal("a", t[1])
    assert_equal("b", t[2.5])
    assert_equal(1, t["two words"])
    assert_equal(2, t["end"])
    assert_equal(3, t['q"uote\n'])
  end)

  test("files written by the old serializer still load", function()
    local t = sandbox('return {\n KEYS_SINGLE = {\n left = "left",\n},\n SHOW_FPS = true,\n}\n')
    assert_equal("left", t.KEYS_SINGLE.left)
    assert_equal(true, t.SHOW_FPS)
  end)

  test("the sandbox rejects bytecode", function()
    local fn, message = sandbox(string.dump(function() return 1 end))
    assert_nil(fn)
    assert_not_nil(message)
  end)
end)
