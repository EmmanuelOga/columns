-- The golden run: a fixed list of games played straight through core.sim (no game.session, no
-- rewinds), printing a fingerprint of the state every 50 ticks and at the end of each game and a
-- hash of the whole event stream. A change to core/ that must not change behaviour (a refactor)
-- must leave this output byte-identical:
--
--   lua tools/golden.lua > before.txt      (on the commit before the change)
--   lua tools/golden.lua > after.txt       (after it)
--   cmp before.txt after.txt
--
--   lua tools/golden.lua [--games N] [--max-ticks N]     (defaults: 320 games, 4000 ticks each)
--
-- Games: every real level (tests.support.levels: 15 numbered levels and endless) with 16 seeds
-- each, then synthetic levels and variants of the real ones (tests.support.synth) for the rest.
-- Inputs: the fuzzer's play-like policies (tests.support.policy) through game.input, with the
-- rewind key taken out, all from fixed seeds. Deterministic, plain Lua, no love.

package.path = "./?.lua;" .. package.path

local sim    = require("core.sim")
local input  = require("game.input")
local prop   = require("tests.support.prop")
local levels = require("tests.support.levels")
local synth  = require("tests.support.synth")
local policy = require("tests.support.policy")

local args = { games = 320, maxTicks = 4000 }
do
  local i = 1
  while arg[i] do
    if arg[i] == "--games" then i = i + 1; args.games = tonumber(arg[i])
    elseif arg[i] == "--max-ticks" then i = i + 1; args.maxTicks = tonumber(arg[i])
    else io.stderr:write("golden: unknown option " .. arg[i] .. "\n"); os.exit(2) end
    i = i + 1
  end
end

local ACTION = { l = "left", r = "right", u = "rotateUp", d = "rotateDown", s = "softDrop", h = "hardDrop", w = "rewind" }

-- a canonical dump (sorted keys, the level left out) and a polynomial hash of it.
local function dump(v, out)
  if type(v) == "table" then
    local keys = {}
    for k in pairs(v) do if k ~= "level" then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b)
      if type(a) == type(b) then return a < b end
      return type(a) == "number"
    end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do
      out[#out + 1] = tostring(k); out[#out + 1] = "="; dump(v[k], out); out[#out + 1] = ","
    end
    out[#out + 1] = "}"
  else
    out[#out + 1] = tostring(v)
  end
end

local function hash(text, h)
  h = h or 7
  for i = 1, #text do h = (h * 31 + string.byte(text, i)) % 2147483647 end
  return h
end

local function fingerprint(state)
  local out = {}
  dump(state, out)
  return string.format("t%d %s p%d s%d %08x", state.tick, state.phase, state.pieces, state.score.score, hash(table.concat(out)))
end

local REAL = #levels.NUMBERS * 16

local function setup(i)
  local g = prop.gen(prop.caseSeed(20261219, i))
  local game = { seed = g:seed() }
  if i <= REAL then
    game.label = tostring(levels.NUMBERS[(i - 1) % #levels.NUMBERS + 1])
    game.level = levels.load(levels.NUMBERS[(i - 1) % #levels.NUMBERS + 1])
    game.opts = { seed = game.seed, w = 9, h = 21 }
  elseif g:bool() then
    local base = g:pick(levels.NUMBERS)
    local spec = synth.variant(g, levels.load(base), base)
    game.label, game.level, game.opts = "v" .. tostring(base), synth.build(spec), synth.opts(spec, game.seed)
  else
    local spec = synth.spec(g)
    game.label, game.level, game.opts = "synth", synth.build(spec), synth.opts(spec, game.seed)
  end
  game.style = g:pick(policy.STYLES)
  game.g = prop.gen(g:seed())
  return game
end

local out = io.stdout
local totalTicks = 0
for i = 1, args.games do
  local game = setup(i)
  local s = { state = sim.new(game.level, game.opts) }
  local keys = input.new()
  local driver = policy.driver(game.g, game.style)
  local evHash = 7
  out:write(string.format("game %d level %s style %s seed %d\n", i, game.label, game.style, game.seed))
  for t = 1, args.maxTicks do
    local evs = driver(t, s)
    if not evs then break end
    for _, ev in ipairs(evs) do
      local action = ACTION[string.sub(ev, 2, 2)]
      if action ~= "rewind" then
        if string.sub(ev, 1, 1) == "+" then input.press(keys, action) else input.release(keys, action) end
      end
    end
    local actions = input.tick(keys)
    actions.rewind = nil
    local events = sim.step(s.state, actions)
    local d = {}
    dump(events, d)
    evHash = hash(table.concat(d), evHash)
    totalTicks = totalTicks + 1
    if t % 50 == 0 then out:write(string.format("  %d %s\n", t, fingerprint(s.state))) end
  end
  out:write(string.format("  end %s events %08x\n", fingerprint(s.state), evHash))
end
out:write(string.format("%d games, %d ticks\n", args.games, totalTicks))
