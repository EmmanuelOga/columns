-- Chill (game/skins/chill/): its own layout fits every window, and the skin also draws by the
-- rules with its shader off (the plain path a failing shader falls back to). The rules with the
-- shader on are checked with every other skin (skins_test.lua).
local fakelove = require("tests.support.fakelove")
local F = fakelove.install{ w = 800, h = 600, dpi = 1 }

local layoutM    = require("game.skins.layout")
local chillL     = require("game.skins.chill.layout")
local skincheck  = require("tests.support.skincheck")
local skinframes = require("tests.support.skinframes")

local function inside(r, L, what)
  local eps = 1e-6
  if not (r.x >= -eps and r.y >= -eps and r.x + r.w <= L.w + eps and r.y + r.h <= L.h + eps) then error(
    string.format("%s (%.1f, %.1f, %.1f x %.1f) is off a %d x %d screen", what, r.x, r.y, r.w, r.h, L.w, L.h), 2) end
end

context("the Chill skin", function()
  test("its layout keeps the board and both HUD columns on screen, from tiny to very wide windows", function()
    for _, s in ipairs{ { 480, 360 }, { 640, 480 }, { 800, 600 }, { 1024, 600 }, { 1400, 560 }, { 1600, 450 },
                        { 3000, 500 }, { 5000, 400 }, { 2560, 1440 }, { 600, 900 }, { 1440, 900 } } do
      for _, dpi in ipairs{ 1, 2 } do
        local L = chillL.compute(layoutM.compute(s[1], s[2], dpi))
        local b = L.board
        assert_equal(b.cols, 9)
        assert_equal(b.rows, 21)
        assert_equal(b.w, L.cell * 9)
        assert_equal(b.h, L.cell * (b.rows - b.hidden))
        assert_equal(L.cell, math.floor(L.cell))
        inside(b, L, "the board")
        for name, r in pairs(L.hud) do
          if r.w then
            inside(r, L, name)
            assert_true(r.x + r.w <= b.x or r.x >= b.x + b.w, name .. " overlaps the board")
          end
        end
        -- (centred: the same room either side of the board)
        assert_true(math.abs(b.x - (L.w - b.x - b.w)) <= 1, "the board is not centred")
      end
    end
  end)

  test("draws every frame by the rules with its shader off", function()
    local frames = skinframes.collect{ scale = 1 }
    local chill = require("game.skins.chill")
    local was = chill.useShaders
    chill.useShaders = false
    local drawn = 0
    local ok, err = pcall(function()
      local run = skincheck.new(F, "chill")
      for li, spec in ipairs(skincheck.layouts) do
        run:load(spec)
        for i = 1, #frames, li == 1 and 1 or 7 do
          local problem = run:frame(frames[i].data, frames[i].info)
          if problem then error(string.format("%dx%d dpi %d, %s: %s", spec[1], spec[2], spec[3], frames[i].why, problem), 0) end
          drawn = drawn + 1
        end
        run:unload()
      end
    end)
    chill.useShaders = was
    if not ok then error(err, 0) end
    assert_true(drawn > 100)
  end)
end)
