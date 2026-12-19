local tweener = require('tweener.base')
local easing = require('tweener.easing')

local tPulse = tweener("loopforward") do
  tPulse.add({r = 128 / 255}, 0, easing.inSine)
  tPulse.add({r = 1}, 1 / 3, easing.outSine)
end

-- the two alternating dash patterns of "marching" outlines (was 0xf00f / 0x0ff0 line stipples).
-- kept as strings so the tweener switches between them instead of interpolating.
local DASH = 8
local tStipple = tweener('loopforward') do
  tStipple.add({ phase = '4' }, 0.5)
  tStipple.add({ phase = '12' }, 0.5)
end

return {
  red = function() return tPulse.get().r end,
  dash = DASH,
  dashPhase = function() return tonumber(tStipple.get().phase) end,

  update = function(dt)
    tPulse.update(dt)
    tStipple.update(dt)
  end,
}
