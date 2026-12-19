local pool = require("game.soundPool")

-- a fake love Source: clone, isPlaying, stop, play.
local clones
local function fakeSource(name)
  local s = { name = name, playing = false, stops = 0 }
  function s:clone() clones = clones + 1; return fakeSource(name .. "'") end
  function s:isPlaying() return self.playing end
  function s:stop() self.playing = false; self.stops = self.stops + 1 end
  function s:play() self.playing = true end
  return s
end

context("game.soundPool", function()
  before(function() clones = 0 end)

  test("the first play clones the loaded source", function()
    local src = fakeSource("crash")
    local p = pool.new(src, 4)
    local v = pool.acquire(p)
    assert_not_equal(v, src)
    assert_equal(clones, 1)
    assert_equal(pool.size(p), 1)
  end)

  test("a finished voice is used again instead of a new clone", function()
    local p = pool.new(fakeSource("crash"), 4)
    local v = pool.acquire(p)
    v:play()
    v.playing = false -- it finished
    local w = pool.acquire(p)
    assert_equal(w, v)
    assert_equal(clones, 1)
  end)

  test("overlapping plays get their own voices", function()
    local p = pool.new(fakeSource("drop"), 4)
    local a = pool.acquire(p); a:play()
    local b = pool.acquire(p); b:play()
    local c = pool.acquire(p); c:play()
    assert_not_equal(a, b)
    assert_not_equal(b, c)
    assert_equal(pool.size(p), 3)
  end)

  test("never more than max voices: the oldest is stopped and used", function()
    local p = pool.new(fakeSource("drop"), 2)
    local a = pool.acquire(p); a:play()
    local b = pool.acquire(p); b:play()
    local c = pool.acquire(p)
    assert_equal(c, a)
    assert_false(a:isPlaying())
    c:play()
    local d = pool.acquire(p)
    assert_equal(d, b)
    assert_equal(pool.size(p), 2)
    assert_equal(clones, 2)
  end)

  test("many plays one after another make one voice", function()
    local p = pool.new(fakeSource("menu"))
    for _ = 1, 100 do
      local v = pool.acquire(p)
      v:play()
      v.playing = false
    end
    assert_equal(pool.size(p), 1)
  end)
end)
