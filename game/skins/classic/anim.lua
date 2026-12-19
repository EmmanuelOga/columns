 -- every ambient animation of the Classic look as a function of the playhead (seconds = T / 60):
 -- the gems' brightness and glitter, the wildcard's colour, the red pulse (danger zone, a
 -- blinking piece, the timer's window), the marching dashes, the bomb arrows' bounce and the burn
 -- gem's flames. They were tweens updated with the wall clock's dt; these are the same loops
 -- with the same starting phases (game.skins.kit.cycle), so a rewind runs them backwards.

local tweener = require("tweener.base")
local easing = require("tweener.easing")
local cycle = require("game.skins.kit.cycle")
local floor = math.floor

local NUM_GEMS = 6
local unit = 16

local light, glitter = {}, {}
for i = 1, NUM_GEMS do
  -- selected gem brightness
  local tl = tweener("loopforward")
  tl.add(1.25,  easing.outInCircle, {bright = 1})
  tl.add(0.75, easing.inOutBounce, {bright = 10})
  tl.add(0.50, easing.inOutCircle, {bright = 5})
  for n = 1, (25 / NUM_GEMS * i) do tl.update(n / 10) end
  light[i] = cycle.of(tl)

  -- glitter (the destroy highlight)
  local tg = tweener("loopforward")
  tg.add(1.25, easing.inOutBounce, { angle = math.pi, scale = 5 })
  tg.add(0.5, easing.inOutBounce, { angle = 0, scale = 2.5 })
  for n = 1, (17.5 / NUM_GEMS * i) do tg.update(n / 10) end
  glitter[i] = cycle.of(tg)
end

local wild do
  local t = tweener('loopforward')
  for i = 1, NUM_GEMS do t.add({ gem = {color=i} }, 1/15) end
  wild = cycle.of(t)
end

local pulse do
  local t = tweener("loopforward")
  t.add({r = 128 / 255}, 0, easing.inSine)
  t.add({r = 1}, 1 / 3, easing.outSine)
  pulse = cycle.of(t)
end

-- the two alternating dash patterns of "marching" outlines (was 0xf00f / 0x0ff0 line stipples).
-- kept as strings so they switch instead of interpolating.
local stipple do
  local t = tweener('loopforward')
  t.add({ phase = '4' }, 0.5)
  t.add({ phase = '12' }, 0.5)
  stipple = cycle.of(t)
end

local arrows do
  local t = tweener("loopforward")
  t.add(0.8, { offset = unit / 4 }, easing.outBounce)
  t.add(0.1, { offset = unit / 7 }, easing.outQuad)
  arrows = cycle.of(t)
end

-- the burn gem's three flames, in gem sizes (they were tweens of units made for the gem size)
local burn = {}
for i = 1, 3 do
  local t = tweener("loopforward")
  t.add({offset = -1 / 2}, 1, easing.inBack)
  t.add({offset = 1 / 4}, 1, easing.outBounce)
  t.update(i * 1 / 3)
  burn[i] = cycle.of(t)
end

local anim = {}

anim.DASH = 8

-- colour 1 .. 6 (0: the last one)
function anim.bright(color, s) return light[color > 0 and color or NUM_GEMS](s).bright end
function anim.lightIndex(color, s) return floor(anim.bright(color, s) + 0.5) end
function anim.glitter(color, s) local p = glitter[color](s); return p.angle, p.scale end
function anim.wildColor(s) return wild(s).gem.color end
function anim.red(s) return pulse(s).r end
function anim.dashPhase(s) return tonumber(stipple(s).phase) end
function anim.arrowOffset(s) return arrows(s).offset end
function anim.burnOffset(i, s) return burn[i](s).offset end

return anim
