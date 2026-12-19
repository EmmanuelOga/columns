-- tools.levelstats.aggregate: the measurements of tools/levelstats.lua, from game records
-- (tools/levelstats/play.lua) to one table per level and player. Pure functions of their input.
--
--   aggregate.summary(rec)          -> one game as a flat table of numbers (what the workers send)
--   aggregate.combine(summaries)    -> the measurements of one level and player (see FIELDS)
--   aggregate.luck(byPlayer, cap)   -> { player = eta2, seed = eta2, n = seeds }: how much of the
--                                     variation of log(pieces to finish) is explained by who plays
--                                     and how much by the seed (the pieces dealt), over the seeds
--                                     every player played; a game not won counts as cap pieces
--   aggregate.median(list), aggregate.quantile(list, q)

local aggregate = {}

function aggregate.quantile(list, q)
  local t = {}
  for i, v in ipairs(list) do t[i] = v end
  table.sort(t)
  local n = #t
  if n == 0 then return nil end
  local pos = 1 + (n - 1) * q
  local lo = math.floor(pos)
  local frac = pos - lo
  if lo >= n then return t[n] end
  return t[lo] + frac * (t[lo + 1] - t[lo])
end

function aggregate.median(list) return aggregate.quantile(list, 0.5) end

local function firstAt(log, p)
  for i, e in ipairs(log) do
    if e.progress and e.progress >= p - 1e-9 then return i end
  end
  return nil
end

-- one game, flat
function aggregate.summary(rec)
  local s = {
    seed = rec.seed, won = rec.won and 1 or 0, lost = rec.lost and 1 or 0, timeout = rec.timeout and 1 or 0,
    floorLoss = (rec.lost and rec.reason == "floor") and 1 or 0,
    pieces = rec.pieces, ticks = rec.ticks, rewinds = rec.rewinds, rewoundTicks = rec.rewoundTicks,
    floorRises = rec.floorRises, score = rec.score,
    comboScore = rec.comboScore, cellScore = rec.cellScore, multiScore = rec.multiScore,
    finalProgress = rec.finalProgress or -1,
    locks = #rec.log, clearingLocks = 0, cells = 0, casc1 = 0, casc2 = 0, casc3 = 0, maxRounds = 0,
    nearDeath = 0, meaningful = 0, stackSum = 0, longestStall = 0,
    cascadeLocks = rec.cascades or 0, maxChain = rec.maxChain or 0, cascadeScore = rec.cascadeScore or 0,
  }
  local stall, lastProgress = 0, nil
  for _, e in ipairs(rec.log) do
    s.cells = s.cells + e.cells
    if e.rounds > 0 then
      s.clearingLocks = s.clearingLocks + 1
      if e.rounds == 1 then s.casc1 = s.casc1 + 1 elseif e.rounds == 2 then s.casc2 = s.casc2 + 1 else s.casc3 = s.casc3 + 1 end
    end
    if e.rounds > s.maxRounds then s.maxRounds = e.rounds end
    if e.headroom < 6 then s.nearDeath = s.nearDeath + 1 end
    if e.meaningful then s.meaningful = s.meaningful + 1 end
    s.stackSum = s.stackSum + e.stack
    if e.progress then
      if lastProgress and e.progress <= lastProgress + 1e-9 then stall = stall + 1 else stall = 0 end
      if stall > s.longestStall then s.longestStall = stall end
      lastProgress = math.max(lastProgress or 0, e.progress)
    end
  end
  for _, q in ipairs{ 25, 50, 75, 100 } do s["at" .. q] = firstAt(rec.log, q / 100) or -1 end
  for k, v in pairs(rec.special) do s["sp_" .. k] = v end
  return s
end

local function mean(list, f)
  if #list == 0 then return nil end
  local t = 0
  for _, s in ipairs(list) do t = t + f(s) end
  return t / #list
end

local function values(list, f, keep)
  local out = {}
  for _, s in ipairs(list) do
    if not keep or keep(s) then local v = f(s); if v ~= nil and v >= 0 then out[#out + 1] = v end end
  end
  return out
end

function aggregate.combine(list)
  local m = { n = #list }
  if #list == 0 then return m end
  local Q = aggregate.quantile
  m.win = mean(list, function(s) return s.won end)
  m.loss = mean(list, function(s) return s.lost end)
  m.timeout = mean(list, function(s) return s.timeout end)
  m.floorLoss = mean(list, function(s) return s.floorLoss end)
  local won = function(s) return s.won == 1 end
  local wp = values(list, function(s) return s.pieces end, won)
  local wt = values(list, function(s) return s.ticks / 60 end, won)
  m.piecesMed, m.piecesP25, m.piecesP75 = Q(wp, .5), Q(wp, .25), Q(wp, .75)
  m.timeMed, m.timeP25, m.timeP75 = Q(wt, .5), Q(wt, .25), Q(wt, .75)
  m.piecesAll = Q(values(list, function(s) return s.pieces end), .5)
  for _, q in ipairs{ 25, 50, 75 } do
    m["at" .. q] = Q(values(list, function(s) return s["at" .. q] end), .5)
  end
  m.stall = Q(values(list, function(s) return s.longestStall end), .5)
  m.progress = Q(values(list, function(s) return s.finalProgress end), .5)
  local locks = 0
  local tot = { cells = 0, clearing = 0, c1 = 0, c2 = 0, c3 = 0, near = 0, meaningful = 0, stack = 0,
                combo = 0, cellScore = 0, multi = 0, cascade = 0 }
  for _, s in ipairs(list) do
    locks = locks + s.locks
    tot.cells = tot.cells + s.cells; tot.clearing = tot.clearing + s.clearingLocks
    tot.c1 = tot.c1 + s.casc1; tot.c2 = tot.c2 + s.casc2; tot.c3 = tot.c3 + s.casc3
    tot.near = tot.near + s.nearDeath; tot.meaningful = tot.meaningful + s.meaningful
    tot.stack = tot.stack + s.stackSum
    tot.cascade = tot.cascade + s.cascadeScore
    tot.combo = tot.combo + s.comboScore; tot.cellScore = tot.cellScore + s.cellScore; tot.multi = tot.multi + s.multiScore
  end
  if locks > 0 then
    m.cellsPerPiece = tot.cells / locks
    m.clearShare = tot.clearing / locks
    m.nearDeath = tot.near / locks
    m.meaningful = tot.meaningful / locks
    m.stack = tot.stack / locks
  end
  if tot.clearing > 0 then
    m.casc1, m.casc2, m.casc3 = tot.c1 / tot.clearing, tot.c2 / tot.clearing, tot.c3 / tot.clearing
  end
  local scoreAll = tot.combo + tot.cellScore + tot.multi
  if scoreAll > 0 then m.comboShare = tot.combo / scoreAll; m.cascadeShare = tot.cascade / scoreAll end
  m.maxRounds = 0
  for _, s in ipairs(list) do if s.maxRounds > m.maxRounds then m.maxRounds = s.maxRounds end end
  m.floorRises = mean(list, function(s) return s.floorRises end)
  m.cascadesPerGame = mean(list, function(s) return s.cascadeLocks end)
  m.cascadesPer100 = nil
  local pieces = 0
  for _, s in ipairs(list) do pieces = pieces + s.locks end
  if pieces > 0 then m.cascadesPer100 = 100 * mean(list, function(s) return s.cascadeLocks end) * #list / pieces end
  m.rewinds = mean(list, function(s) return s.rewinds end)
  -- special elements: per game, seen against used
  m.special = {}
  for k in pairs(list[1]) do
    if string.sub(k, 1, 3) == "sp_" then
      m.special[string.sub(k, 4)] = mean(list, function(s) return s[k] end)
    end
  end
  return m
end

-- two-way decomposition without interaction over the seeds every player has
function aggregate.luck(byPlayer, cap)
  local seeds, players = nil, {}
  local y = {}
  for name, list in pairs(byPlayer) do
    players[#players + 1] = name
    y[name] = {}
    local here = {}
    for _, s in ipairs(list) do
      y[name][s.seed] = math.log(s.won == 1 and s.pieces or cap)
      here[s.seed] = true
    end
    if not seeds then seeds = here else
      for k in pairs(seeds) do if not here[k] then seeds[k] = nil end end
    end
  end
  table.sort(players)
  local seedList = {}
  for k in pairs(seeds or {}) do seedList[#seedList + 1] = k end
  table.sort(seedList)
  local P, S = #players, #seedList
  if P < 2 or S < 2 then return { n = S } end
  local grand, pm, sm = 0, {}, {}
  for _, p in ipairs(players) do pm[p] = 0 end
  for _, k in ipairs(seedList) do sm[k] = 0 end
  for _, p in ipairs(players) do
    for _, k in ipairs(seedList) do
      local v = y[p][k]
      grand = grand + v; pm[p] = pm[p] + v; sm[k] = sm[k] + v
    end
  end
  grand = grand / (P * S)
  local ssT, ssP, ssS = 0, 0, 0
  for _, p in ipairs(players) do pm[p] = pm[p] / S; ssP = ssP + S * (pm[p] - grand) ^ 2 end
  for _, k in ipairs(seedList) do sm[k] = sm[k] / P; ssS = ssS + P * (sm[k] - grand) ^ 2 end
  for _, p in ipairs(players) do
    for _, k in ipairs(seedList) do ssT = ssT + (y[p][k] - grand) ^ 2 end
  end
  if ssT < 1e-9 then return { n = S } end -- every game alike (all at the cap): nothing to split
  return { n = S, player = ssP / ssT, seed = ssS / ssT }
end

return aggregate
