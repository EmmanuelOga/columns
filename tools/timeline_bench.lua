-- Measures core.timeline on long games: the cost of scrubbing backwards tick by tick, of random
-- access, of stepping, and the memory per minute of play (collectgarbage("count")).
--
--   lua tools/timeline_bench.lua [--ticks N] [--keyframe K] [--seed S]
--
-- The game: the endless level played by the fuzzer's "player" policy (tests.support.policy)
-- through game.input (no rewinds): the longest of up to 40 seeds, cut at N ticks (default 20000).

package.path = "./?.lua;" .. package.path

local timeline = require("core.timeline")
local input    = require("game.input")
local prop     = require("tests.support.prop")
local levels   = require("tests.support.levels")
local policy   = require("tests.support.policy")

local args = { ticks = 20000, keyframe = 60, seed = 1 }
do
  local i = 1
  while arg[i] do
    local a = arg[i]; i = i + 1
    if a == "--ticks" then args.ticks = tonumber(arg[i])
    elseif a == "--keyframe" then args.keyframe = tonumber(arg[i])
    elseif a == "--seed" then args.seed = tonumber(arg[i])
    else io.stderr:write("timeline_bench: unknown option " .. a .. "\n"); os.exit(2) end
    i = i + 1
  end
end

local ACTION = { l = "left", r = "right", u = "rotateUp", d = "rotateDown", s = "softDrop", h = "hardDrop" }

-- one game of up to n ticks; returns the timeline.
local function play(level, opts, g, n)
  local tl = timeline.new(level, opts)
  local s = { state = timeline.state(tl) }
  local keys = input.new()
  local driver = policy.driver(g, "player")
  for t = 1, n do
    local evs = driver(t, s)
    if not evs or timeline.final(tl) then break end
    for _, ev in ipairs(evs) do
      local action = ACTION[string.sub(ev, 2, 2)]
      if action then
        if string.sub(ev, 1, 1) == "+" then input.press(keys, action) else input.release(keys, action) end
      end
    end
    local actions = input.tick(keys)
    actions.rewind = nil
    timeline.step(tl, actions)
    s.state = timeline.state(tl)
  end
  return tl
end

local function say(...) io.stdout:write(string.format(...), "\n") end

-- the endless level: the policy keeps the pile low, so its games last. The longest of up to 40
-- games is played again for the measurements.
local function gameOf(i)
  local g = prop.gen(prop.caseSeed(args.seed, i))
  return function() return play(levels.load("endless"), { seed = g:seed(), w = 9, h = 21, keyframeTicks = args.keyframe }, g, args.ticks) end
end
local bestI, bestHead = 1, -1
for i = 1, 40 do
  local h = timeline.head(gameOf(i)())
  if h > bestHead then bestI, bestHead = i, h end
  if h >= args.ticks then break end
end
levels.load("endless")
collectgarbage(); collectgarbage()
local baseline = collectgarbage("count")
local tl = gameOf(bestI)()
tl.blocks = {}
collectgarbage(); collectgarbage()
local bytes = (collectgarbage("count") - baseline) * 1024
local head = timeline.head(tl)
say("game: endless level, %d ticks (%.1f minutes of play), %d pieces, phase %s, keyframes every %d ticks",
  head, head / 3600, timeline.pieces(tl), timeline.state(tl).phase, args.keyframe)

say("memory: %.0f KB for the timeline (live state, inputs, keyframes, spawns, phases), %.1f KB per minute, %.2f MB per hour",
  bytes / 1024, bytes / 1024 / (head / 3600), bytes / 1024 / 1024 / (head / 216000))

local function timed(label, count, fn)
  collectgarbage()
  local t0 = os.clock()
  fn()
  local dt = os.clock() - t0
  say("%s: %.1f us per call (%d calls, %.2f s)", label, dt / count * 1e6, count, dt)
end

tl.blocks = {}
timed("backwards scrub, at(t) for t = head .. 0", head + 1, function()
  for t = head, 0, -1 do timeline.at(tl, t) end
end)
tl.blocks = {}
timed("backwards scrub, 8 ticks per frame", math.floor(head / 8) + 1, function()
  for t = head, 0, -8 do timeline.at(tl, t) end
end)
tl.blocks = {}
timed("backwards scrub, events(t) for t = head .. 1", head, function()
  for t = head, 1, -1 do timeline.events(tl, t) end
end)
tl.blocks = {}
timed("forwards scrub, at(t) for t = 0 .. head", head + 1, function()
  for t = 0, head do timeline.at(tl, t) end
end)
local r, n = 12345, 500
timed("random access, at(t) for random t (cold blocks)", n, function()
  for _ = 1, n do
    r = (r * 16807) % 2147483647
    tl.blocks = {}
    timeline.at(tl, r % (head + 1))
  end
end)
