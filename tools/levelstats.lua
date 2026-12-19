-- The level audit's instrument: plays levels many times headless (plain Lua, straight through
-- core.sim, no love) with scripted players of different skill and prints what happened.
-- See docs/level-audit.md for what the numbers mean and what they showed.
--
--   mise run levelstats -- [--level N[,N...]] [--games G] [--seed S] [--player NAME[,NAME]]
--   lua tools/levelstats.lua --level 5 --games 100 --jobs 8 --markdown
--   lua tools/levelstats.lua --checks                 the soundness checks only (fast)
--   lua tools/levelstats.lua --dir levels-proposed --level 5      a proposed version
--
-- Options:
--   --level L       levels to play: numbers, "endless", or a comma list (default: every level
--                   file of --dir and endless)
--   --dir DIR       where the level files are (default levels); levels load in the game's sandbox
--   --games G       games per level and player (default 40); game i uses seed S * 100003 + i, the
--                   same seeds (so the same pieces) for every player
--   --seed S        (default 1)
--   --player P      random, greedy, planner, rewinder or a comma list (default all four)
--   --pace T        ticks of "thinking" per piece, while it falls (default 40)
--   --max-pieces N  a game not won after N pieces or --max-minutes of game time is a timeout
--                   (defaults 800 and 20)
--   --rewinds R     rewinds the rewinder may use per game (default 20)
--   --jobs J        worker processes (default 1)
--   --markdown      Markdown tables (as in docs/level-audit.md) instead of plain text
--   --checks        only the soundness checks (goal, message, legend, map, pieces dealt)
--   --no-checks     only the play statistics
--   --goal K:N      an extra objective the level files cannot state, for experiments: the game is
--                   won when it is met (cascades:N  N pieces that set off two rounds or more;
--                   chain:N  one piece that sets off N rounds; gems:N)
--   --cascade W     what the planner adds for each resolve round after the first (default 25)
--   --solve         instead of playing: is the objective reachable? A beam search over the pieces
--                   of each of --games seeds (tools/levelstats/search.lua), every line it finds
--                   played again through core.sim to confirm it; --beam W (default 40) and
--                   --max-pieces (default 150 here)
--
-- Players and what is measured: tools/levelstats/players.lua, play.lua and aggregate.lua.

package.path = "./?.lua;" .. package.path

local play      = require("tools.levelstats.play")
local aggregate = require("tools.levelstats.aggregate")
local checks    = require("tools.levelstats.checks")
local source    = require("tools.levelstats.source")

local args = { games = 40, seed = 1, pace = 40, maxPieces = 800, maxMinutes = 20, rewinds = 20, jobs = 1, dir = "levels" }
do
  local i = 1
  while arg[i] do
    local a = arg[i]
    local function value() i = i + 1; return arg[i] end
    if a == "--level" then args.level = value()
    elseif a == "--dir" then args.dir = value()
    elseif a == "--games" then args.games = tonumber(value())
    elseif a == "--seed" then args.seed = tonumber(value())
    elseif a == "--player" then args.player = value()
    elseif a == "--pace" then args.pace = tonumber(value())
    elseif a == "--max-pieces" then args.maxPieces = tonumber(value()); args.maxPiecesGiven = true
    elseif a == "--max-minutes" then args.maxMinutes = tonumber(value())
    elseif a == "--rewinds" then args.rewinds = tonumber(value())
    elseif a == "--jobs" then args.jobs = tonumber(value())
    elseif a == "--markdown" then args.markdown = true
    elseif a == "--checks" then args.checksOnly = true
    elseif a == "--no-checks" then args.noChecks = true
    elseif a == "--worker" then args.worker = value()
    elseif a == "--solve" then args.solve = true
    elseif a == "--goal" then args.goal = value()
    elseif a == "--cascade" then args.cascade = tonumber(value())
    elseif a == "--beam" then args.beam = tonumber(value())
    else io.stderr:write("levelstats: unknown option " .. a .. "\n"); os.exit(2) end
    i = i + 1
  end
end

local PLAYERS = { "random", "greedy", "planner", "rewinder" }
local players = PLAYERS
if args.player then
  players = {}
  for p in string.gmatch(args.player, "[^,]+") do players[#players + 1] = p end
end

local function levelList()
  if args.level then
    local out = {}
    for l in string.gmatch(args.level, "[^,]+") do out[#out + 1] = tonumber(l) or l end
    return out
  end
  local out = source.list(args.dir)
  if source.exists(args.dir, "endless") then out[#out + 1] = "endless" end
  return out
end

local function gameSeed(i) return args.seed * 100003 + i end

-- --solve: one line per seed (in --jobs workers when asked)
local function solveOne(levelNumber, i)
  local search = require("tools.levelstats.search")
  local level = source.load(args.dir, levelNumber)
  local seed = gameSeed(i)
  local maxPieces = args.maxPiecesGiven and args.maxPieces or 150
  local t = os.clock()
  local r = search.solve(level, { seed = seed, beam = args.beam or 40, maxPieces = maxPieces })
  local out = { seed = seed, won = r.won and 1 or 0, pieces = r.pieces, explored = r.explored,
                seconds = os.clock() - t, best = r.best and r.best.progress or 1, bestAt = r.best and r.best.pieces or r.pieces }
  if r.won then
    local v = search.verify(level, seed, r.line, args.pace)
    out.verified = v.won and 1 or 0
  end
  return out
end

local function playOne(levelNumber, player, i)
  local level = source.load(args.dir, levelNumber)
  local goal
  if args.goal then
    local k, n = string.match(args.goal, "^(%a+):(%d+)$")
    goal = { kind = k, n = tonumber(n) }
  end
  local rec = play.game(level, { seed = gameSeed(i), player = player, pace = args.pace,
    maxPieces = args.maxPieces, maxTicks = args.maxMinutes * 3600, rewinds = args.rewinds,
    goal = goal, cascade = args.cascade })
  return aggregate.summary(rec)
end

-- a flat table of numbers and strings as a Lua expression
local function encode(t)
  local parts = {}
  for k, v in pairs(t) do
    local val = type(v) == "string" and string.format("%q", v) or tostring(v)
    if type(v) == "number" and v ~= v then val = "0/0" end
    parts[#parts + 1] = k .. "=" .. val
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

if args.worker then
  -- "level:player:i;level:player:i;..."
  io.stdout:write("return {\n")
  for task in string.gmatch(args.worker, "[^;]+") do
    local l, p, i = string.match(task, "^([^:]+):([^:]+):(%d+)$")
    local s
    if p == "solve" then s = solveOne(tonumber(l) or l, tonumber(i)) else s = playOne(tonumber(l) or l, p, tonumber(i)) end
    if os.getenv("LEVELSTATS_PROGRESS") then io.stderr:write(string.format("  %s %s game %s: %d pieces\n", l, p, i, s.pieces or 0)) end
    s.level, s.player = tostring(l), p
    io.stdout:write(encode(s), ",\n")
  end
  io.stdout:write("}\n")
  os.exit(0)
end

-- every (level, player, game), played here or by --jobs workers
local function playAll(levelsToPlay, who)
  local tasks = {}
  for _, l in ipairs(levelsToPlay) do
    for _, p in ipairs(who or players) do
      for i = 1, args.games do tasks[#tasks + 1] = { l = l, p = p, i = i } end
    end
  end
  local results = {}
  if args.jobs <= 1 then
    for _, t in ipairs(tasks) do
      local s = t.p == "solve" and solveOne(t.l, t.i) or playOne(t.l, t.p, t.i)
      s.level, s.player = tostring(t.l), t.p
      results[#results + 1] = s
    end
  else
    local interp = arg[-1] or "lua"
    local handles = {}
    for j = 1, args.jobs do
      local specs = {}
      for k = j, #tasks, args.jobs do
        local t = tasks[k]
        specs[#specs + 1] = tostring(t.l) .. ":" .. t.p .. ":" .. t.i
      end
      if #specs > 0 then
        local cmd = string.format("%s tools/levelstats.lua --dir %q --seed %d --pace %d --max-minutes %s --rewinds %d --beam %d%s --worker %q",
          interp, args.dir, args.seed, args.pace, tostring(args.maxMinutes), args.rewinds, args.beam or 40,
          (args.maxPiecesGiven and (" --max-pieces " .. args.maxPieces) or "")
          .. (args.goal and (" --goal " .. args.goal) or "") .. (args.cascade and (" --cascade " .. args.cascade) or ""),
          table.concat(specs, ";"))
        handles[#handles + 1] = io.popen(cmd, "r")
      end
    end
    for _, h in ipairs(handles) do
      local text = h:read("*a")
      h:close()
      local chunk, err = loadstring(text)
      if not chunk then io.stderr:write("levelstats: a worker failed:\n" .. text .. "\n" .. tostring(err) .. "\n"); os.exit(1) end
      for _, s in ipairs(chunk()) do results[#results + 1] = s end
    end
  end
  return results
end

local function fmt(v, kind)
  if v == nil then return "-" end
  if kind == "%" then return string.format("%d%%", math.floor(v * 100 + 0.5)) end
  if kind == "1" then return string.format("%.1f", v) end
  if kind == "2" then return string.format("%.2f", v) end
  return string.format("%d", math.floor(v + 0.5))
end

local function range(m, a, lo, hi, kind)
  if m[a] == nil then return "-" end
  return fmt(m[a], kind) .. " [" .. fmt(m[lo], kind) .. "-" .. fmt(m[hi], kind) .. "]"
end

local function printTable(header, rows)
  if args.markdown then
    print("| " .. table.concat(header, " | ") .. " |")
    local sep = {}
    for i = 1, #header do sep[i] = i == 1 and "---" or "--:" end
    print("| " .. table.concat(sep, " | ") .. " |")
    for _, r in ipairs(rows) do print("| " .. table.concat(r, " | ") .. " |") end
  else
    local widths = {}
    for i, h in ipairs(header) do widths[i] = #h end
    for _, r in ipairs(rows) do for i, c in ipairs(r) do if #c > widths[i] then widths[i] = #c end end end
    local function line(r)
      local out = {}
      for i, c in ipairs(r) do out[i] = string.rep(" ", widths[i] - #c) .. c end
      return table.concat(out, "  ")
    end
    print(line(header))
    for _, r in ipairs(rows) do print(line(r)) end
  end
end

local function heading(text)
  print("")
  if args.markdown then print("#### " .. text) else print("== " .. text) end
  print("")
end

local function report(levelNumber, results)
  local byPlayer = {}
  for _, s in ipairs(results) do
    if s.level == tostring(levelNumber) then
      byPlayer[s.player] = byPlayer[s.player] or {}
      table.insert(byPlayer[s.player], s)
    end
  end
  heading(string.format("level %s, %d games per player, seed %d, pace %d", tostring(levelNumber), args.games, args.seed, args.pace))
  local header = { "player", "win", "lost (floor)", "timeout", "pieces to win [IQR]", "time to win s [IQR]",
                   "pieces played", "25/50/75% at piece", "longest stall", "gems/piece", "clearing pieces", "cascades 2/3+", "cascades /100 pieces",
                   "combo share", "cascade share", "stack", "near death", "meaningful", "floor rises", "rewinds" }
  local rows, ms = {}, {}
  for _, p in ipairs(players) do
    local list = byPlayer[p] or {}
    local m = aggregate.combine(list)
    ms[p] = m
    if m.n > 0 then
      rows[#rows + 1] = {
        p, fmt(m.win, "%"), fmt(m.loss, "%") .. " (" .. fmt(m.floorLoss, "%") .. ")", fmt(m.timeout, "%"),
        range(m, "piecesMed", "piecesP25", "piecesP75"), range(m, "timeMed", "timeP25", "timeP75"),
        fmt(m.piecesAll), fmt(m.at25) .. "/" .. fmt(m.at50) .. "/" .. fmt(m.at75), fmt(m.stall),
        fmt(m.cellsPerPiece, "2"), fmt(m.clearShare, "%"),
        fmt(m.casc2, "%") .. "/" .. fmt(m.casc3, "%"), fmt(m.cascadesPer100, "1"), fmt(m.comboShare, "%"), fmt(m.cascadeShare, "%"), fmt(m.stack, "1"),
        fmt(m.nearDeath, "%"), fmt(m.meaningful, "%"), fmt(m.floorRises, "1"), fmt(m.rewinds, "1"),
      }
    end
  end
  printTable(header, rows)

  -- special elements: seen (in pieces dealt, or on the map) against used, per game
  local spRows = {}
  local keys = {
    { "wildcards", "wildSeen", "wildRun", "in runs" },
    { "burn gems", "burnSeen", "burnUsed", "destroyed something" },
    { "bombs (pieces)", "bombSeen", nil, nil },
    { "bombs fired / gems hit", nil, "bombFired", "bombCells" },
    { "counters (pieces)", "staysSeen", nil, nil },
    { "stays taken off", nil, "stayHits", nil },
    { "obstacles (pieces)", "obstacleSeen", "obstacleCleared", "cleared" },
    { "map: selected / bombs / counters / pinned", nil, nil, nil },
    { "selected hits / pinned cleared", nil, "selectedHits", "pinnedCleared" },
  }
  local hdr = { "per game" }
  for _, p in ipairs(players) do hdr[#hdr + 1] = p end
  for _, k in ipairs(keys) do
    local row = { k[1] }
    local any = false
    for _, p in ipairs(players) do
      local sp = ms[p] and ms[p].special
      if not sp then row[#row + 1] = "-" else
        local a = k[2] and sp[k[2]]
        local b = k[3] and sp[k[3]]
        local text
        if k[1] == "map: selected / bombs / counters / pinned" then
          text = fmt(sp.mapSelected) .. "/" .. fmt(sp.mapBombs) .. "/" .. fmt(sp.mapStays) .. "/" .. fmt(sp.mapPinned)
          any = any or (sp.mapSelected + sp.mapBombs + sp.mapStays + sp.mapPinned) > 0
        elseif k[4] == "bombCells" then
          text = fmt(b, "1") .. " / " .. fmt(sp.bombCells, "1")
          any = any or (b or 0) > 0
        elseif k[1] == "selected hits / pinned cleared" then
          text = fmt(b, "1") .. " / " .. fmt(sp.pinnedCleared, "1")
          any = any or (b or 0) > 0 or sp.pinnedCleared > 0
        elseif a and b then
          text = fmt(a, "1") .. " seen, " .. fmt(b, "1") .. " " .. k[4]
          any = any or a > 0 or b > 0
        else
          text = fmt(a or b, "1")
          any = any or (a or b or 0) > 0
        end
        row[#row + 1] = text
      end
    end
    if any then spRows[#spRows + 1] = row end
  end
  if #spRows > 0 then
    print("")
    printTable(hdr, spRows)
  end

  local luck = aggregate.luck(byPlayer, args.maxPieces)
  if luck.player then
    print("")
    local p = ms.planner
    local spread = p and p.piecesMed and p.piecesP75 and (p.piecesP75 - p.piecesP25) / p.piecesMed
    print(string.format("skill against luck: the player explains %d%% of the variation of log(pieces to win), the seed %d%% (%d seeds); planner IQR / median of pieces to win: %s",
      math.floor(luck.player * 100 + 0.5), math.floor(luck.seed * 100 + 0.5), luck.n, spread and string.format("%.2f", spread) or "-"))
  end
end

local levelsToPlay = levelList()
if not args.noChecks then
  for _, l in ipairs(levelsToPlay) do
    checks.print(l, checks.run(source.load(args.dir, l), l), args.markdown)
  end
end
if args.checksOnly then os.exit(0) end
local t0 = os.time()
if args.solve then
  local results = playAll(levelsToPlay, { "solve" })
  for _, l in ipairs(levelsToPlay) do
    heading(string.format("level %s: search for a winning line, beam %d, %d seeds", tostring(l), args.beam or 40, args.games))
    local rows, wins, pieces = {}, 0, {}
    for _, s in ipairs(results) do
      if s.level == tostring(l) then
        rows[#rows + 1] = { tostring(s.seed), s.won == 1 and "yes" or "no", s.won == 1 and tostring(s.pieces) or "-",
          s.won == 1 and (s.verified == 1 and "yes" or "NO") or "-",
          s.won == 1 and "-" or string.format("%d%% at piece %d", math.floor(100 * s.best + 0.5), s.bestAt),
          string.format("%.1f", s.seconds) }
        if s.won == 1 then wins = wins + 1; pieces[#pieces + 1] = s.pieces end
      end
    end
    printTable({ "seed", "line found", "pieces", "confirmed in core.sim", "best progress (no line)", "cpu s" }, rows)
    print("")
    print(string.format("lines found for %d of %d seeds; median pieces %s", wins, #rows, fmt(aggregate.median(pieces))))
  end
  io.stderr:write(string.format("levelstats: searched %d seeds in %d s\n", #results, os.time() - t0))
  os.exit(0)
end
local results = playAll(levelsToPlay)
for _, l in ipairs(levelsToPlay) do report(l, results) end
io.stderr:write(string.format("levelstats: %d games in %d s\n", #results, os.time() - t0))
