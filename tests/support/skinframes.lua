-- tests.support.skinframes: frames of real games for the skin tests (tests/skins/), played headless
-- through game.app by frontends.headless: a few levels played by the fuzzer's policies with rewinds,
-- other rates and trips back; synthetic levels with every cell kind, fast timers (the floor rises)
-- and an easy goal (a win); a game piled up to game over and rewound out of it. Pure Lua.
--
--   skinframes.collect(o) -> { { data = frame data, info = level info, why = text }, ... }
--     o.scale (1): more games and frames
--   skinframes.features(data) -> { name = true, ... } what a frame shows (cell kinds, sources,
--     phases, the indicator, the osd ...), the names the selection balances

local headless = require("frontends.headless")
local cell     = require("core.cell")
local prop     = require("tests.support.prop")
local policy   = require("tests.support.policy")
local levels   = require("tests.support.levels")
local synth    = require("tests.support.synth")

local skinframes = {}

function skinframes.features(d)
  local f = {}
  f["phase:" .. tostring(d.phase)] = true
  for _, g in ipairs(d.gems) do
    f["src:" .. g.source] = true
    local k = cell.kind(g.cell)
    f["kind:" .. k] = true
    f[g.source .. ":" .. k] = true
    if cell.bomb(g.cell) ~= "" then f["bomb"] = true; f[g.source .. ":bomb"] = true end
    if cell.stays(g.cell) > 1 then f["stays"] = true end
    if cell.pinned(g.cell) and k == "normal" then f["pinned"] = true end
    if cell.selected(g.cell) then f["selected"] = true end
    if g.hidden then f["hidden"] = true end
    if g.blink then f[g.blinkOn and "blink:on" or "blink:off"] = true end
    if g.source == "vanishing" and g.scale < 0.5 then f["vanishing:small"] = true end
  end
  if #d.gems == 0 then f["empty"] = true end
  if d.ghost then f["ghost"] = true end
  if d.piece then f["piece"] = true else f["nopiece"] = true end
  if d.particles.n > 0 then f["particles"] = true end
  if d.particles.n > 200 then f["particles:many"] = true end
  if d.shake.x ~= 0 or d.shake.y ~= 0 then f["shake"] = true end
  if d.thunder > 0 then f["thunder"] = true end
  if d.osd then f["osd"] = true; f["osd:" .. (d.osd.pos < 0 and "in" or d.osd.pos > 0 and "out" or "mid")] = true end
  if d.indicator then f[d.indicator.rewinding and "rewinding" or "rate"] = true end
  if d.stripes then f["stripes"] = true end
  if d.danger then f["danger"] = true end
  if d.timer then f["timer"] = true; if d.timer < 20 then f["timer:low"] = true end end
  if d.score.rolling then f["score:rolling"] = true end
  if #d.info.lines == 0 then f["info:empty"] = true end
  return f
end

-- keeps a frame when it shows something seen fewer than KEEP times, and one in every EVERY
local KEEP, EVERY = 2, 157

local function selector(out, seen)
  local n = 0
  return function(d, info, why)
    n = n + 1
    local keep = n % EVERY == 0
    for name in pairs(skinframes.features(d)) do
      if (seen[name] or 0) < KEEP then keep = true end
    end
    if keep then
      for name in pairs(skinframes.features(d)) do seen[name] = (seen[name] or 0) + 1 end
      out[#out + 1] = { data = d, info = info, why = why }
    end
  end
end

local function play(level, o, keep)
  local h = headless.new(level, { seed = o.seed, w = o.w or 9, h = o.h or 21, config = o.config, number = o.number })
  local info = h.game.info
  local drv = o.driver or policy.driver(prop.gen(o.seed), o.style or "player", { timeTravel = o.timeTravel ~= false })
  for n = 1, o.updates do
    local evs = drv(n, h.game.session)
    if evs == false then break end
    headless.frame(h, evs or {})
    keep(h.last, info, o.label .. " update " .. n)
  end
  return h
end

function skinframes.collect(o)
  o = o or {}
  local scale = o.scale or 1
  local out, seen = {}, {}
  local keep = selector(out, seen)

  -- real levels: plain ones, bombs and selected gems, stays counters, obstacles and walls, timers
  local games = {
    { number = 1, seed = 20261218, style = "player" },
    { number = 5, seed = 3, style = "mixed" },
    { number = 7, seed = 4, style = "player" },
    { number = 12, seed = 5, style = "rewinder" },
    { number = 9, seed = 6, style = "player" },
    { number = 15, seed = 7, style = "chaos" },
  }
  for k = 1, scale do
    for _, g in ipairs(games) do
      play(levels.load(g.number), { seed = g.seed + 1000 * (k - 1), style = g.style, number = g.number, updates = 900,
                                    label = "level " .. g.number }, keep)
    end
  end

  -- synthetic levels: every cell kind on the map and in the pieces, a fast timer (the floor
  -- rises), an easy goal (a win)
  for i = 1, 4 * scale do
    local g = prop.gen(prop.caseSeed(77, i))
    local spec = synth.spec(g)
    spec.w, spec.h = 9, 21
    spec.timer, spec.countDownSpeed = true, 15
    spec.config.countdownStart = 300
    spec.odds = { wild = 6, burn = 8, obstacle = 12, bomb = 5, stays = 6, colors = 4 }
    spec.objective, spec.matchesNeeded = "matches", 9
    spec.map, spec.legendSource, spec.legend = nil, nil, nil
    if i % 2 == 0 then
      local v = synth.variant(prop.gen(i), levels.load(12), 12)
      spec.map, spec.legendSource, spec.legend = v.map, v.legendSource, v.legend
      spec.objective = "matches"
    end
    play(synth.build(spec), { seed = i, style = "player", config = spec.config, number = "synthetic", updates = 1500,
                              label = "synthetic " .. i }, keep)
  end

  -- game over: hard drops in the middle until the pile reaches the top, the end, then the rewind
  -- key held out of it
  local overAt
  local function pile(n, s)
    if not overAt and s.state.phase == "over" then overAt = n end
    if overAt and n > overAt + 200 and n <= overAt + 260 then return n == overAt + 201 and { "+w" } or {} end
    if overAt and n == overAt + 261 then return { "-w" } end
    if overAt then return {} end
    if n % 6 == 0 then return { "+h", "-h" } end
    return {}
  end
  play(levels.load(1), { seed = 9, number = 1, updates = 900, driver = pile, label = "game over" }, function(d, info, why)
    if overAt then keep(d, info, why) end
  end)

  return out
end

return skinframes
