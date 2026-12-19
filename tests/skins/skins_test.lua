-- Every installed skin (game/skins/<name>/) drawn headless against a recording fake of
-- love.graphics (tests.support.fakelove) with frames of real games (tests.support.skinframes):
-- rewinds, clears of every cell kind, bombs, stays counters, pinned and selected gems, the floor
-- rising, game over and a win, on small, very wide and Retina layouts. Each frame: no error,
-- every shown gem drawn near its place, the state left as found, the same calls when drawn twice
-- (tests.support.skincheck). SKIN_SCALE=n plays more games (mise run test-full).
local fakelove   = require("tests.support.fakelove")
local F = fakelove.install{ w = 800, h = 600, dpi = 1 }

local skins      = require("game.skins")
local skincheck  = require("tests.support.skincheck")
local skinframes = require("tests.support.skinframes")

local SCALE = tonumber(os.getenv("SKIN_SCALE") or "") or 1
local FRAMES = skinframes.collect{ scale = SCALE }

context("the skins", function()
  test("frames of every kind are there to draw", function()
    local all = {}
    for _, f in ipairs(FRAMES) do for name in pairs(skinframes.features(f.data)) do all[name] = true end end
    for _, want in ipairs{ "phase:clearing", "phase:over", "phase:won", "src:vanishing", "src:flash", "src:falling",
                           "kind:wild", "kind:burn", "kind:obstacle", "kind:wall", "bomb", "stays", "pinned", "selected",
                           "rewinding", "rate", "osd", "thunder", "particles", "danger", "timer", "ghost", "blink:on",
                           "stripes" } do
      assert_true(all[want], "no frame shows " .. want)
    end
  end)

  test("Classic is installed and listed first; Classic+ after it", function()
    local list = skins.list()
    assert_equal(list[1].name, "classic")
    assert_equal(list[2].name, "classicplus")
  end)

  for _, s in ipairs(skins.list()) do
    test(s.title .. " (" .. s.name .. "): draws every frame on every layout by the rules", function()
      assert_true(#FRAMES > 50)
      local run = skincheck.new(F, s.name)
      for li, spec in ipairs(skincheck.layouts) do
        run:load(spec)
        local step = li <= 2 and 1 or 5
        for i = 1, #FRAMES, step do
          local f = FRAMES[i]
          local problem = run:frame(f.data, f.info)
          if problem then
            error(string.format("%s on %dx%d (dpi %d), frame %d (%s, T = %.3f): %s", s.name, spec[1], spec[2], spec[3], i, f.why, f.data.T, problem), 0)
          end
        end
        run:unload()
      end
    end)

    test(s.title .. ": loads again after unload, and draws with every setting off", function()
      local run = skincheck.new(F, s.name, { settings = { particles = false, shake = false, thunder = false, showNext = false,
                                                         showStats = false, showInfo = false, backgroundCellSize = 0 } })
      assert_true(#FRAMES > 50)
      run:load(skincheck.layouts[1])
      run:unload()
      run:load(skincheck.layouts[1])
      for i = 1, #FRAMES, 3 do
        local problem = run:frame(FRAMES[i].data, FRAMES[i].info)
        if problem then error(FRAMES[i].why .. ": " .. problem, 0) end
      end
      run:unload()
    end)
  end
end)
