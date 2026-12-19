local K = require("game.constants")

context("game.constants settings", function()
  local saved, sfx
  before(function()
    saved, sfx = {}, K.SFX_VOLUME
    for k, v in pairs(K.KEYS_SINGLE) do saved[k] = v end
  end)
  after(function() K.KEYS_SINGLE, K.SFX_VOLUME = saved, sfx end)

  test("rewind has a default key", function()
    assert_equal(K.KEYS_SINGLE.REWIND, "backspace")
  end)

  test("settings saved before REWIND existed get its default", function()
    K.applySettings{
      KEYS_SINGLE = { RUP = "w", DOWN = "s", LEFT = "a", RIGHT = "d", DROP = "space", RDOWN = "q" },
      SFX_VOLUME = 0.25,
    }
    assert_equal(K.KEYS_SINGLE.LEFT, "a")
    assert_equal(K.KEYS_SINGLE.RDOWN, "q")
    assert_equal(K.KEYS_SINGLE.REWIND, "backspace")
    assert_equal(K.SFX_VOLUME, 0.25)
  end)

  test("MARK (that looked wrong) has a default key, also for settings saved before it existed", function()
    assert_equal(K.KEYS_SINGLE.MARK, "f2")
    K.applySettings{ KEYS_SINGLE = { RUP = "w", DOWN = "s", LEFT = "a", RIGHT = "d", DROP = "space", RDOWN = "q", REWIND = "r" } }
    assert_equal(K.KEYS_SINGLE.MARK, "f2")
    assert_equal(K.KEYS_SINGLE.REWIND, "r")
  end)

  test("a saved REWIND key wins over the default", function()
    K.applySettings{ KEYS_SINGLE = { REWIND = "r" } }
    assert_equal(K.KEYS_SINGLE.REWIND, "r")
    assert_equal(K.KEYS_SINGLE.LEFT, saved.LEFT)
  end)

  test("missing settings keep their current values", function()
    local volume = K.BGM_VOLUME
    K.applySettings{}
    assert_equal(K.BGM_VOLUME, volume)
    assert_equal(K.KEYS_SINGLE.REWIND, "backspace")
  end)
end)
