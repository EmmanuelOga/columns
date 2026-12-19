-- tools.levelstats.play: one game of a level played straight through core.sim by a scripted
-- player (tools/levelstats/players.lua), with the measurements of the level audit.
--
--   play.game(level, o) -> record
--     o = { seed = n, player = name, pace = ticks, maxTicks = n, maxPieces = n,
--           rewinds = n (rewinder: uses allowed), w, h, cascade = the planner's value of a
--           cascade round, goal = an objective the level file cannot state (the experiments
--           of the audit): { kind = "cascades", n } n locks that set off two rounds or more,
--           { kind = "chain", n } one lock that sets off n rounds, { kind = "gems", n };
--           the game is won when it is met (the level's own checkObjectives still applies) }
--
-- How a piece is played. When a piece spawns the player chooses a resting place and a rotation
-- (it sees the board, the piece and the next piece, as a person does). The inputs are then
-- pressed one tick at a time like a person would: the rotation, the moves along the top row,
-- and on the way down the piece is left to fall by itself for o.pace ticks of "thinking" (the
-- natural fall: one row every 45 ticks) before soft drops take it the rest of the way, and a
-- hard drop locks it where it rests. If the piece leaves the planned path (a fall at the moment
-- of a slide), the route is planned again from where it is. So game time includes the clears
-- (42 ticks each round) and a human-like pace; pieces are the measure that does not depend on
-- the pace.
--
-- Rewind (player "rewinder"): the game state before every decision is kept; when the game is
-- lost and uses remain, play goes back 3 pieces (6, then 12 when it is lost again near the
-- same place) and the planner continues with noise so it tries another line. That is what the
-- rewind key does in the game (core.sim snapshots are exact). Rewound ticks are counted.
--
-- record = { won, lost, timeout, reason ("lock" | "floor" | "cap"), ticks, pieces, rewinds,
--   rewoundTicks, score, matches, log = { per piece: { tick, rounds, cells, stack, headroom,
--   progress, meaningful } }, special = { appear and use counts }, floorRises, comboScore,
--   cellScore, multiScore, goal = { matches = n or nil, selected = n } }

local sim     = require("core.sim")
local cell    = require("core.cell")
local rng     = require("core.rng")
local players = require("tools.levelstats.players")

local play = {}

local HOLE = 0

-- what the level asks for, read from checkObjectives: matches needed, selected gems
function play.goal(level, w, h)
  local check = level.checkObjectives
  local g = {}
  if not check then return g end
  local board = { w = w or 9, h = h or 21 }
  local function won(m, sel)
    return check{ levelMatches = m, matches = m, score = 1e9, pieces = 1e6, selectedCount = sel, board = board } == true
  end
  if not won(1e7, 0) then g.never = true; return g end
  if not won(1e7, 1) then g.selected = true end
  if not won(0, 0) then
    local lo, hi = 0, 1e7
    while hi - lo > 1 do
      local mid = math.floor((lo + hi) / 2)
      if won(mid, 0) then hi = mid else lo = mid end
    end
    g.matches = hi
  end
  return g
end

local function selectedStays(b)
  local n = 0
  for i = 1, b.w * b.h do
    local c = b[i]
    if c % 8 == 1 and cell.selected(c) then n = n + cell.stays(c) end
  end
  return n
end
play.selectedStays = selectedStays

local function stack(b)
  local w, h = b.w, b.h
  local depths = {}
  local maxDepth = 0
  for x = 1, w do
    local d = 0
    while d < h and b[d * w + x] == HOLE do d = d + 1 end
    depths[x] = d
    if d > maxDepth then maxDepth = d end
  end
  table.sort(depths)
  return h - depths[math.floor((w + 1) / 2)], maxDepth
end
play.stack = stack

local function countPiece(sp, cells)
  for i = 1, 3 do
    local c = cells[i]
    local k = c % 8
    if k == 2 then sp.wildSeen = sp.wildSeen + 1
    elseif k == 3 then sp.burnSeen = sp.burnSeen + 1
    elseif k == 4 then sp.obstacleSeen = sp.obstacleSeen + 1
    elseif k == 1 then
      if cell.bomb(c) ~= "" then sp.bombSeen = sp.bombSeen + 1 end
      if cell.stays(c) > 1 then sp.staysSeen = sp.staysSeen + 1 end
    end
  end
end

local function newSpecial(b)
  local sp = { wildSeen = 0, burnSeen = 0, bombSeen = 0, staysSeen = 0, obstacleSeen = 0,
               wildRun = 0, burnUsed = 0, burnWasted = 0, bombFired = 0, bombCells = 0,
               stayHits = 0, pinnedCleared = 0, selectedHits = 0, obstacleCleared = 0,
               mapBombs = 0, mapStays = 0, mapPinned = 0, mapSelected = 0, mapObstacles = 0 }
  for i = 1, b.w * b.h do
    local c = b[i]
    local k = c % 8
    if k == 1 then
      if cell.bomb(c) ~= "" then sp.mapBombs = sp.mapBombs + 1 end
      if cell.stays(c) > 1 then sp.mapStays = sp.mapStays + 1 end
      if cell.pinned(c) then sp.mapPinned = sp.mapPinned + 1 end
      if cell.selected(c) then sp.mapSelected = sp.mapSelected + 1 end
    elseif k == 4 then sp.mapObstacles = sp.mapObstacles + 1 end
  end
  return sp
end

local function copyTable(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

function play.game(level, o)
  local w, h = o.w or 9, o.h or 21
  local name = o.player or "planner"
  local pace = o.pace or 40
  local maxTicks = o.maxTicks or 60 * 60 * 30
  local maxPieces = o.maxPieces or 1200
  local rewindBudget = name == "rewinder" and (o.rewinds or 20) or 0
  local chooser = (name == "rewinder" or name == "combo") and "planner" or name
  local cascadeValue = o.cascade or (name == "combo" and 400 or nil)

  local state = sim.new(level, { seed = o.seed, w = w, h = h, config = o.config })
  local goal = play.goal(level, w, h)
  local sel0 = selectedStays(state.board)
  goal.selectedStays = sel0

  local rec = { won = false, lost = false, timeout = false, rewinds = 0, rewoundTicks = 0,
                floorRises = 0, cascades = 0, maxChain = 0, cascadeScore = 0, comboScore = 0, cellScore = 0, multiScore = 0, goal = goal,
                log = {}, player = name, seed = o.seed }
  local sp = newSpecial(state.board)
  countPiece(sp, state.piece.cells)
  rec.special = sp
  local prng = { s = rng.seed(o.seed * 7919 + #name * 104729 + 17) }

  -- per piece in flight
  local cur = nil      -- { cells, rounds, meaningful, combo }
  local plan = nil     -- { target, path, idx, rot, think, pieces }
  local noise = 0
  local history = {}   -- decision snapshots for rewind
  local lastLossPiece, backBy = nil, 3

  local function progress()
    local parts, n = 0, 0
    if goal.matches then parts = parts + math.min(1, state.score.levelMatches / goal.matches); n = n + 1 end
    if goal.selected and sel0 > 0 then parts = parts + (sel0 - selectedStays(state.board)) / sel0; n = n + 1 end
    if n == 0 then return nil end
    return parts / n
  end

  local function decide(px, py, cells)
    if chooser == "script" then
      local step = o.script[state.pieces]
      if not step then return nil, { meaningful = false } end
      local rot = { cells[1], cells[2], cells[3] }
      for _ = 1, step.r do rot = { rot[2], rot[3], rot[1] } end
      return { x = step.x, y = step.y, r = step.r, cells = rot }, { meaningful = false }
    end
    local choice, info = players.choose(chooser, {
      board = state.board, level = level, piece = { x = px, y = py, cells = cells },
      next = state.next, rng = prng, countdown = state.countdown, noise = noise, cascade = cascadeValue,
      always = state.pieces == 1 })
    return choice, info
  end

  local function route(choice)
    local _, parent = players.reachable(state.board, state.piece.x, state.piece.y)
    local path = players.path(parent, w, choice.x, choice.y)
    return path
  end

  local function newPlan()
    local p = state.piece
    local choice, info = decide(p.x, p.y, p.cells)
    cur = { rounds = 0, cells = 0, meaningful = info.meaningful, pieceIndex = state.pieces }
    if not choice then
      plan = { pieces = state.pieces, dead = true, rot = 0 }
      return
    end
    plan = { pieces = state.pieces, target = choice, rot = choice.r, think = pace, path = route(choice), idx = 1 }
  end

  local function replan()
    local p = state.piece
    local _, parent = players.reachable(state.board, p.x, p.y)
    local path = players.path(parent, w, plan.target.x, plan.target.y)
    if parent[(plan.target.y - 1) * w + plan.target.x] and plan.rot == 0 then
      plan.path, plan.idx = path, 1
      return
    end
    -- the target is gone: choose again from here (with the cells as they are now)
    local choice = decide(p.x, p.y, p.cells)
    if not choice then plan.dead = true; return end
    plan.target, plan.rot = choice, choice.r
    local _, parent2 = players.reachable(state.board, p.x, p.y)
    plan.path, plan.idx = players.path(parent2, w, choice.x, choice.y), 1
  end

  local function input()
    local inp = {}
    local p = state.piece
    if plan.dead then inp.hardDrop = true; return inp end
    if plan.rot > 0 then
      if plan.rot == 2 then inp.rotateDown = true; plan.rot = 0 else inp.rotateUp = true; plan.rot = plan.rot - 1 end
    end
    local nxt = plan.path[plan.idx + 1]
    if not nxt then
      if plan.rot == 0 then inp.hardDrop = true end
    elseif nxt.y == p.y then
      if nxt.x < p.x then inp.left = true else inp.right = true end
    else
      if plan.think > 0 then plan.think = plan.think - 1 else inp.softDrop = true end
    end
    return inp
  end

  local function sync()
    local p = state.piece
    for i = plan.idx, #plan.path do
      local n = plan.path[i]
      if n.x == p.x and n.y == p.y then plan.idx = i; return end
    end
    replan()
  end

  local function finishPiece()
    if not cur then return end
    if cur.rounds >= 2 then rec.cascades = rec.cascades + 1 end
    if cur.rounds > rec.maxChain then rec.maxChain = cur.rounds end
    local s, head = stack(state.board)
    local log = rec.log
    log[#log + 1] = { tick = state.tick, rounds = cur.rounds, cells = cur.cells, stack = s, headroom = head,
                      progress = progress(), meaningful = cur.meaningful }
    cur = nil
  end

  -- rewind bookkeeping: what to restore
  local function snapshot()
    return { state = sim.snapshot(state), rec = { comboScore = rec.comboScore, cellScore = rec.cellScore,
      multiScore = rec.multiScore, floorRises = rec.floorRises, cascades = rec.cascades, maxChain = rec.maxChain, cascadeScore = rec.cascadeScore, logN = #rec.log },
      sp = copyTable(sp), prng = prng.s }
  end
  local function restore(snap)
    rec.rewoundTicks = rec.rewoundTicks + (state.tick - snap.state.tick)
    state = sim.restore(snap.state)
    for k, v in pairs(snap.rec) do if k ~= "logN" then rec[k] = v end end
    for i = #rec.log, snap.rec.logN + 1, -1 do rec.log[i] = nil end
    for k, v in pairs(snap.sp) do sp[k] = v end
    rec.special = sp
    cur, plan = nil, nil
  end

  local function extraGoal()
    local g = o.goal
    if g.kind == "cascades" then return rec.cascades >= g.n end
    if g.kind == "chain" then return rec.maxChain >= g.n end
    if g.kind == "gems" then return state.score.levelMatches >= g.n end
    error("levelstats: unknown goal " .. tostring(g.kind))
  end

  local combo = 0
  while true do
    if state.phase == "falling" and (not plan or plan.pieces ~= state.pieces) then
      if rewindBudget > 0 then
        history[#history + 1] = snapshot()
        if #history > 16 then table.remove(history, 1) end
      end
      newPlan()
      if noise > 0 then noise = noise - 1 end
    end
    local inp = state.phase == "falling" and input() or nil
    local events = sim.step(state, inp)
    for _, e in ipairs(events) do
      local t = e.type
      if t == "spawned" then
        finishPiece()
        countPiece(sp, e.piece.cells)
      elseif t == "locked" then
        combo = 0
      elseif t == "cleared" then
        local r = e.result
        cur.rounds = cur.rounds + 1
        local cells = #r.cleared - r.burns
        cur.cells = cur.cells + cells
        rec.cellScore = rec.cellScore + 13 * cells
        local streaks = #r.runs + r.chains
        combo = combo + streaks
        local points = 13 * cells
        if streaks > 0 then rec.comboScore = rec.comboScore + 39 * combo; points = points + 39 * combo end
        local dirs, seen = 0, {}
        for _, run in ipairs(r.runs) do if not seen[run.dir] then seen[run.dir] = true; dirs = dirs + 1 end end
        if dirs > 1 then rec.multiScore = rec.multiScore + 26 * dirs; points = points + 26 * dirs end
        if cur.rounds >= 2 then rec.cascadeScore = rec.cascadeScore + points end
        local burnHits = 0
        for _, c in ipairs(r.cleared) do
          local b4 = c.before
          local k = b4 % 8
          if k == 1 then
            if cell.selected(b4) then sp.selectedHits = sp.selectedHits + 1 end
            if cell.stays(b4) > 1 then sp.stayHits = sp.stayHits + 1 end
            if cell.bomb(b4) ~= "" then sp.bombFired = sp.bombFired + 1 end
            if cell.pinned(b4) and c.after == HOLE then sp.pinnedCleared = sp.pinnedCleared + 1 end
          elseif k == 2 and c.cause == "run" then sp.wildRun = sp.wildRun + 1
          elseif k == 4 then sp.obstacleCleared = sp.obstacleCleared + 1 end
          if c.cause == "bomb" then sp.bombCells = sp.bombCells + 1 end
          if c.cause == "burn" and k ~= 3 then burnHits = burnHits + 1 end
        end
        if r.burns > 0 then
          if burnHits > 0 then sp.burnUsed = sp.burnUsed + r.burns else sp.burnWasted = sp.burnWasted + r.burns end
        end
      elseif t == "floorRose" then
        rec.floorRises = rec.floorRises + 1
      elseif t == "won" then
        finishPiece()
      elseif t == "over" then
        rec.reason = e.reason
      end
    end
    if state.phase == "falling" and state.piece and plan and plan.pieces == state.pieces and not plan.dead then sync() end

    if state.phase == "over" then
      if rec.rewinds < rewindBudget and #history > 0 then
        local at = state.pieces
        if lastLossPiece and math.abs(at - lastLossPiece) <= backBy then backBy = math.min(backBy * 2, 12) else backBy = 3 end
        lastLossPiece = at
        local k = math.max(1, #history - backBy + 1)
        local snap = history[k]
        for i = #history, k + 1, -1 do history[i] = nil end
        history[k] = nil
        rec.rewinds = rec.rewinds + 1
        restore(snap)
        noise = 4 * backBy
        rec.reason = nil
      else
        finishPiece()
        rec.lost = true
        break
      end
    elseif state.phase == "won" then
      rec.won = true
      break
    elseif o.goal and state.phase == "falling" and plan and plan.pieces ~= state.pieces and extraGoal() then
      rec.won = true
      break
    elseif state.tick >= maxTicks or state.pieces > maxPieces then
      rec.timeout, rec.reason = true, "cap"
      break
    end
  end
  rec.ticks, rec.pieces = state.tick, state.pieces
  rec.score, rec.matches = state.score.score, state.score.matches
  rec.combos = state.score.combos
  rec.finalProgress = progress()
  rec.board = state.board
  return rec
end

return play
