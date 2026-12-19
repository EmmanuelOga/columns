-- game.skins.host (the LÖVE side of the skins) on the recording fake of love.graphics: a skin that
-- raises an error is replaced by Classic, the frame is drawn anyway, the game goes on.
local fakelove = require("tests.support.fakelove")
local F = fakelove.install{ w = 800, h = 600, dpi = 1 }

local headless = require("frontends.headless")
local levels   = require("tests.support.levels")

context("game.skins.host", function()
  local K, skins, host
  local data, info
  before(function()
    -- (LÖVE's window and its modules, faked: what main.lua sets up)
    love.window = love.window or {}
    love.window.getFullscreen = love.window.getFullscreen or function() return false end
    love.window.getMode = love.window.getMode or function() return 800, 600, {} end
    love.filesystem.read = love.filesystem.read or function() return nil end
    K = require("game.constants")
    skins = require("game.skins")
    host = require("game.skins.host")
    local h = headless.new(levels.load(1), { seed = 3, w = 9, h = 21 })
    for _ = 1, 30 do headless.frame(h, {}) end
    data, info = h.last, h.game.info
  end)
  after(function()
    skins.register("broken", nil)
    K.SKIN = "classic"
  end)

  test("draws Classic by default, leaving the graphics state as it found it", function()
    K.SKIN = "classic"
    F.reset()
    host.update(1 / 60, data.T)
    host.draw(data, info)
    assert_equal(host.active(), "classic")
    assert_equal(F.state().depth, 0)
    assert_nil(F.state().canvas)
  end)

  test("a skin that breaks in draw: Classic takes over at once, a note is shown, no error", function()
    skins.register("broken", "tests.skins.broken")
    local broken = require("tests.skins.broken")
    local failures = host.failures()
    K.SKIN = "broken"
    F.reset()
    F.clear()
    host.update(1 / 60, data.T)
    assert_equal(host.active(), "broken")
    host.draw(data, info)
    assert_equal(broken.drawn, 1)
    assert_equal(host.active(), "classic")
    assert_equal(K.SKIN, "classic")
    assert_equal(host.failures(), failures + 1)
    assert_not_nil(host.note())
    -- (its push and its canvas undone; the frame drawn by Classic: the board's sprite batch)
    assert_equal(F.state().depth, 0)
    assert_nil(F.state().canvas)
    local sprites = 0
    for _, d in ipairs(F.draws) do if d.op == "sprite" then sprites = sprites + 1 end end
    local ops = {}
    for _, d in ipairs(F.draws) do ops[#ops + 1] = d.op .. "@" .. d.target end
    assert_true(sprites > 0, "no sprites drawn: " .. table.concat(ops, " "))
    -- and Classic goes on
    host.update(1 / 60, data.T)
    host.draw(data, info)
    assert_equal(host.active(), "classic")
  end)

  test("an unknown skin name (a skin removed since the settings were saved) gives Classic", function()
    K.SKIN = "no-such-skin"
    host.update(1 / 60, data.T)
    host.draw(data, info)
    assert_equal(host.active(), "classic")
    assert_equal(K.SKIN, "classic")
  end)
end)
