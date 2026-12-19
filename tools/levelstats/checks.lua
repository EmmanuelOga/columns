-- tools.levelstats.checks: soundness checks of a level file, without playing it.
--
--   checks.run(level, number) -> report      checks.print(number, report, markdown)
--
-- report = {
--   goal       what checkObjectives asks for (tools.levelstats.play.goal: matches, selected)
--   message    { numbers in the message, whether it names selected gems, problems = { ... } }
--   legend     unused legend characters
--   runs       runs already on the map at the start (they clear on the first lock)
--   selected   { count, stays, touchable = selected gems a piece can reach a neighbour of now }
--   bombs      { { x, y, dir, targets = matchable cells on that line now } } for map bombs
--   pieces     shares of pieces dealt with each special (20000 pieces drawn as core.sim does)
--   timer      seconds without a clear before the floor rises
--   spawn      resting places for the first piece
-- }

local cell    = require("core.cell")
local board   = require("core.board")
local match   = require("core.match")
local rng     = require("core.rng")
local sim     = require("core.sim")
local play    = require("tools.levelstats.play")
local players = require("tools.levelstats.players")

local checks = {}

-- the pieces of a level as core.sim draws them (same generator, same ctx), n of them
function checks.deal(level, seed, n)
  local s = rng.seed(seed)
  local out = {}
  for index = 1, n do
    local cells = {}
    for i = 1, 3 do
      local color
      s, color = rng.int(s, 6)
      cells[i] = cell.normal{ color = color }
    end
    local ctx = { index = index, cells = cells, random = function(m) local v; s, v = rng.int(s, m); return v end }
    local piece = level.newPiece and level.newPiece(ctx) or ctx.cells
    out[index] = { piece[1], piece[2], piece[3] }
  end
  return out
end

local BOMB_STEPS = { u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 },
  ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 } }

function checks.run(level, number)
  local r = {}
  local state = sim.new(level, { seed = 1 })
  local b = state.board
  r.goal = play.goal(level, b.w, b.h)

  -- message
  local msg = level.message or ""
  r.message = { numbers = {}, problems = {} }
  for n in string.gmatch(msg, "%d+") do r.message.numbers[#r.message.numbers + 1] = tonumber(n) end
  local mentionsSelected = string.find(string.lower(msg), "selected", 1, true) ~= nil
  if r.goal.matches then
    local found = false
    for _, n in ipairs(r.message.numbers) do if n == r.goal.matches then found = true end end
    if not found then table.insert(r.message.problems, "the goal of " .. r.goal.matches .. " gems is not in the message") end
    if string.find(string.lower(msg), "match", 1, true) and string.find(msg, tostring(r.goal.matches) .. " match", 1, true) then
      table.insert(r.message.problems, "the message counts \"" .. r.goal.matches .. " matches\"; the goal counts gems cleared (levelMatches)")
    end
  end
  if r.goal.selected and not mentionsSelected then table.insert(r.message.problems, "selected gems are required but the message does not say so") end
  if mentionsSelected and not r.goal.selected then table.insert(r.message.problems, "the message names selected gems but checkObjectives ignores them") end

  -- legend
  r.legend = {}
  if level.legend and level.map then
    for ch in pairs(level.legend) do
      if not string.find(level.map, ch, 1, true) then r.legend[#r.legend + 1] = ch end
    end
    table.sort(r.legend)
  end

  -- runs on the map
  r.runs = match.find(b, level.mins).count

  -- selected gems
  local occupiable = {}
  do
    local _, parent = players.reachable(b, state.piece.x, 1)
    for k in pairs(parent) do
      local x = (k - 1) % b.w + 1
      local y = (k - x) / b.w + 1
      if players.fits(b, x, y) then
        for i = 0, 2 do occupiable[(y + i - 1) * b.w + x] = true end
      end
    end
  end
  r.selected = { count = 0, stays = 0, touchable = 0 }
  r.bombs = {}
  for y = 1, b.h do
    for x = 1, b.w do
      local c = board.get(b, x, y)
      if cell.selected(c) then
        r.selected.count = r.selected.count + 1
        r.selected.stays = r.selected.stays + cell.stays(c)
        local touch = false
        for dy = -1, 1 do for dx = -1, 1 do
          local i = board.index(b, x + dx, y + dy)
          if i and occupiable[i] then touch = true end
        end end
        if touch then r.selected.touchable = r.selected.touchable + 1 end
      end
      local bomb = cell.bomb(c)
      for k = 1, #bomb do
        local d = string.sub(bomb, k, k)
        local st = BOMB_STEPS[d]
        local n, cx, cy = 0, x + st[1], y + st[2]
        while board.index(b, cx, cy) do
          if cell.matchable(board.get(b, cx, cy)) then n = n + 1 end
          cx, cy = cx + st[1], cy + st[2]
        end
        r.bombs[#r.bombs + 1] = { x = x, y = y, dir = d, targets = n }
      end
    end
  end

  -- pieces dealt
  local N = 20000
  local dealt = checks.deal(level, 12345, N)
  local share = { wild = 0, burn = 0, bomb = 0, obstacle = 0, stays = 0, any = 0 }
  for _, p in ipairs(dealt) do
    local has = {}
    for i = 1, 3 do
      local c = p[i]
      local k = cell.kind(c)
      if k == "wild" or k == "burn" or k == "obstacle" then has[k] = true end
      if k == "normal" and cell.bomb(c) ~= "" then has.bomb = true end
      if k == "normal" and cell.stays(c) > 1 then has.stays = true end
    end
    local any = false
    for k in pairs(has) do share[k] = share[k] + 1; any = true end
    if any then share.any = share.any + 1 end
  end
  for k, v in pairs(share) do share[k] = v / N end
  r.pieces = share
  local first = {}
  for i = 1, 3 do first[i] = cell.describe(state.piece.cells[i]) end
  r.firstPiece = table.concat(first, ", ")

  if level.timer then r.timer = state.config.countdownStart / level.countDownSpeed / 60 end
  r.spawn = #players.reachable(b, state.piece.x, 1)
  return r
end

function checks.print(number, r, markdown)
  local lines = {}
  local function add(s) lines[#lines + 1] = (markdown and "- " or "  ") .. s end
  local g = r.goal
  local goal = {}
  if g.never then goal[#goal + 1] = "never won (endless)" end
  if g.matches then goal[#goal + 1] = g.matches .. " gems cleared" end
  if g.selected then goal[#goal + 1] = "every selected gem cleared" end
  add("goal (from checkObjectives): " .. (#goal > 0 and table.concat(goal, " and ") or "none"))
  for _, p in ipairs(r.message.problems) do add("message: " .. p) end
  if #r.legend > 0 then add("legend characters not on the map: " .. table.concat(r.legend, " ")) end
  if r.runs > 0 then add("runs already on the map: " .. r.runs .. " gems clear on the first lock") end
  if r.selected.count > 0 then
    add(string.format("selected gems: %d (%d clears in all, counters included); %d with a neighbour a piece can reach at the start",
      r.selected.count, r.selected.stays, r.selected.touchable))
  end
  for _, bomb in ipairs(r.bombs) do
    add(string.format("map bomb at (%d, %d) pointing %s: %d matchable cells on its line at the start", bomb.x, bomb.y, bomb.dir, bomb.targets))
  end
  local p = r.pieces
  add(string.format("pieces with: a wildcard %.1f%%, a burn gem %.1f%%, a bomb %.1f%%, an obstacle %.1f%%, a counter %.1f%% (any special %.1f%%)",
    100 * p.wild, 100 * p.burn, 100 * p.bomb, 100 * p.obstacle, 100 * p.stays, 100 * p.any))
  add("first piece: " .. r.firstPiece .. "; " .. r.spawn .. " places it can rest")
  if r.timer then add(string.format("timer: the floor rises after %.1f s without a clear", r.timer)) end
  print("")
  if markdown then print("#### level " .. tostring(number) .. ": checks") else print("== level " .. tostring(number) .. ": checks") end
  print("")
  for _, l in ipairs(lines) do print(l) end
end

return checks
