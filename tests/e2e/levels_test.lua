-- End to end: every real level played through game.app (the loop of every front end) by the
-- headless front end, with rewinds, until it is won or lost (tests/support/e2e.lua lists the
-- checks). E2E_SCALE=n plays n games per level (default 1; mise run test-full plays more);
-- E2E_PART=i/n plays the i-th of n parts of the levels (mise run test runs the parts in
-- parallel).

local e2e    = require("tests.support.e2e")
local levels = require("tests.support.levels")

local SCALE = tonumber(os.getenv("E2E_SCALE") or "") or 1
local part, parts = string.match(os.getenv("E2E_PART") or "1/1", "^(%d+)/(%d+)$")
part, parts = tonumber(part) or 1, tonumber(parts) or 1
local STYLES = { "player", "rewinder", "mixed", "chaos" }

context("the whole game loop, headless, on every level", function()
  for i, number in ipairs(levels.NUMBERS) do
    if (i - 1) % parts == part - 1 then
      for k = 1, SCALE do
        local seed = 1000 + 37 * k + i
        local style = STYLES[(i + k - 2) % #STYLES + 1]
        test(string.format("level %s, seed %d, %s: played to the end", tostring(number), seed, style), function()
          local r = e2e.play(levels.load(number), { seed = seed, style = style, number = number })
          if r.failure then error(r.failure, 0) end
          assert_true(r.ended.over + r.ended.won > 0)
          assert_true(r.ticks > 0)
        end)
      end
    end
  end
end)
