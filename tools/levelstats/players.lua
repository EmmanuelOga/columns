-- tools.levelstats.players: scripted players for the level audit (tools/levelstats.lua). They
-- act at piece level: when a piece spawns they choose where it should rest (a column, a row
-- and a rotation; any resting place the piece can reach, including sliding under an overhang
-- while it falls) and tools/levelstats/play.lua turns that into the per-tick inputs a person
-- would press. Every player is deterministic for a given generator state.
--
--   players.NAMES                      { "random", "greedy", "planner", "rewinder" }
--   players.reachable(b, px, py)       -> rests, parent    the resting places of a piece at
--                                         (px, py): { { x, y }, ... } and the BFS parents
--   players.path(parent, w, x, y)      -> { { x, y }, ... } from the start to (x, y)
--   players.place(b, mins, x, y, cells) -> board, outcome  the board after the piece rested
--                                         there and every round resolved (outcome below)
--   players.choose(name, ctx)          -> choice, info   ctx = { board, level, piece = { x, y,
--                                         cells }, next = cells, rng = { s = seed },
--                                         countdown, noise = n, cascade = value of each resolve
--                                         round after the first (planner; default 25) }
--     choice = { x, y, cells, r = rotations up (0..2) }; info = { meaningful = bool,
--     options = n } (meaningful: the best immediate outcome among the placements is better
--     than the median one, see outcome.value)
--
-- outcome = { cells = gems cleared (consumed burn gems excluded; a counter that only lost a
--   stay counts), rounds = resolve rounds, selHits = stays taken off selected gems, bombs,
--   burnsUsed, pinned, wild = wildcards in runs, stayHits = stays taken off any gem }
--
-- The players, weakest first:
--   random    a uniformly random resting place and rotation
--   greedy    the best immediate outcome (gems cleared, selected gems hit), ties to the
--             lowest resting place
--   planner   two plies: every placement of this piece, then (for the best few) every placement
--             of the known next piece, valued by what they clear (cascades and selected gems
--             above all) and the board they leave (room at the top, pairs that can become
--             runs, selected gems uncovered, the special gems placed where they matter)
--   combo     (experiments only, not in NAMES) the planner valuing each cascade round at 400
--             instead of 25: it plays for cascades
--   rewinder  the planner, plus rewind: play.lua takes it back a few pieces when it loses
--             (a bounded number of times) and it then plays with some noise to try another line

local cell    = require("core.cell")
local resolve = require("core.resolve")
local gravity = require("core.gravity")
local rng     = require("core.rng")

local players = {}

players.NAMES = { "random", "greedy", "planner", "rewinder" }

local HOLE = 0
local floor = math.floor

local function fits(b, x, y)
  local w, h = b.w, b.h
  if y < 1 or y + 2 > h then return false end
  local i = (y - 1) * w + x
  return b[i] == HOLE and b[i + w] == HOLE and b[i + 2 * w] == HOLE
end
players.fits = fits

function players.reachable(b, px, py)
  local w = b.w
  local start = (py - 1) * w + px
  local parent, queue, head = { [start] = 0 }, { start }, 1
  local rests = {}
  while head <= #queue do
    local k = queue[head]; head = head + 1
    local x = (k - 1) % w + 1
    local y = (k - x) / w + 1
    local here = fits(b, x, y)
    if here and not fits(b, x, y + 1) then rests[#rests + 1] = { x = x, y = y } end
    for dx = -1, 1, 2 do
      local nx = x + dx
      if nx >= 1 and nx <= w and (y == 1 or fits(b, nx, y)) then
        local nk = k + dx
        if not parent[nk] then parent[nk] = k; queue[#queue + 1] = nk end
      end
    end
    if fits(b, x, y + 1) then
      local nk = k + w
      if not parent[nk] then parent[nk] = k; queue[#queue + 1] = nk end
    end
  end
  return rests, parent
end

function players.path(parent, w, x, y)
  local out, k = {}, (y - 1) * w + x
  while k and k ~= 0 do
    local cx = (k - 1) % w + 1
    table.insert(out, 1, { x = cx, y = (k - cx) / w + 1 })
    k = parent[k]
  end
  return out
end

-- colour of a matchable cell: 1..6, 0 for a wild; nil when not matchable
local function mcolor(c)
  local k = c % 8
  if k == 1 then return floor(c / 8) % 8 elseif k == 2 then return 0 end
  return nil
end
players.mcolor = mcolor

local DIRS = { { "horz", 1, 0 }, { "vert", 0, 1 }, { "downDiag", 1, 1 }, { "upDiag", 1, -1 } }

-- does a run of core.match's rule pass through (x, y)?
local function runAt(b, mins, x, y)
  local w, h = b.w, b.h
  local cc = mcolor(b[(y - 1) * w + x])
  if not cc then return false end
  for d = 1, 4 do
    local dir = DIRS[d]
    local min = mins[dir[1]]
    if min then
      local dx, dy = dir[2], dir[3]
      -- the segment of matchable cells through (x, y): colours from position -back to +fwd
      local seg, n = {}, 0
      local cx, cy = x - dx, y - dy
      local back = 0
      while cx >= 1 and cx <= w and cy >= 1 and cy <= h do
        local c = mcolor(b[(cy - 1) * w + cx])
        if not c then break end
        back = back + 1
        cx, cy = cx - dx, cy - dy
      end
      cx, cy = x - back * dx, y - back * dy
      while cx >= 1 and cx <= w and cy >= 1 and cy <= h do
        local c = mcolor(b[(cy - 1) * w + cx])
        if not c then break end
        n = n + 1; seg[n] = c
        cx, cy = cx + dx, cy + dy
      end
      if n >= min then
        local centre = back + 1
        local colours = {}
        if cc > 0 then colours[1] = cc
        else for i = 1, n do if seg[i] > 0 then colours[#colours + 1] = seg[i] end end end
        if #colours == 0 then return true end -- all wilds
        for _, col in ipairs(colours) do
          local lo, hi, has = centre, centre, seg[centre] == col
          while lo > 1 and (seg[lo - 1] == col or seg[lo - 1] == 0) do lo = lo - 1; has = has or seg[lo] == col end
          while hi < n and (seg[hi + 1] == col or seg[hi + 1] == 0) do hi = hi + 1; has = has or seg[hi] == col end
          if has and hi - lo + 1 >= min then return true end
        end
      end
    end
  end
  return false
end
players.runAt = runAt

local function copy(b)
  local out = { w = b.w, h = b.h }
  for i = 1, b.w * b.h do out[i] = b[i] end
  return out
end
players.copy = copy

function players.place(b, mins, x, y, cells, always)
  local nb = copy(b)
  local w = b.w
  local burn = false
  for i = 1, 3 do
    nb[(y + i - 2) * w + x] = cells[i]
    if cells[i] % 8 == 3 then burn = true end
  end
  local o = { cells = 0, rounds = 0, selHits = 0, bombs = 0, burnsUsed = 0, pinned = 0, wild = 0, stayHits = 0 }
  if not (always or burn or runAt(nb, mins, x, y) or runAt(nb, mins, x, y + 1) or runAt(nb, mins, x, y + 2)) then
    return nb, o
  end
  for _ = 1, 50 do
    local r = resolve.round(nb, mins)
    if not r then break end
    o.rounds = o.rounds + 1
    local burnHits = 0
    for _, e in ipairs(r.cleared) do
      local before = e.before
      local kind = before % 8
      if kind ~= 3 then o.cells = o.cells + 1 end
      if kind == 1 then
        if cell.selected(before) then o.selHits = o.selHits + 1 end
        if cell.stays(before) > 1 then o.stayHits = o.stayHits + 1 end
        if cell.bomb(before) ~= "" then o.bombs = o.bombs + 1 end
        if cell.pinned(before) and e.after == HOLE then o.pinned = o.pinned + 1 end
      elseif kind == 2 and e.cause == "run" then
        o.wild = o.wild + 1
      end
      if e.cause == "burn" and kind ~= 3 then burnHits = burnHits + 1 end
    end
    if r.burns > 0 and burnHits > 0 then o.burnsUsed = o.burnsUsed + r.burns end
    gravity.apply(nb)
  end
  return nb, o
end

-- the immediate value used by greedy and for the "meaningful decision" measure
local function immediate(o) return o.cells + 30 * o.selHits end
players.immediate = immediate

-- How far a gem at (x, y) is from being in a run: the fewest cells to change over every window
-- of the run length through it on an enabled line; a hole costs 1, another colour 2 (it has to
-- be cleared first), a wall, obstacle or burn gem makes the window impossible. 99: no window.
local function need(b, mins, x, y, open)
  local w, h = b.w, b.h
  local col = mcolor(b[(y - 1) * w + x])
  local best = 99
  for d = 1, 4 do
    local dir = DIRS[d]
    local L = mins[dir[1]]
    if L then
      local dx, dy = dir[2], dir[3]
      for start = -(L - 1), 0 do
        local cost = 0
        for k = start, start + L - 1 do
          if k ~= 0 then
            local cx, cy = x + k * dx, y + k * dy
            if cx < 1 or cx > w or cy < 1 or cy > h then cost = 99; break end
            local c = b[(cy - 1) * w + cx]
            if c == HOLE then cost = cost + ((not open or open[(cy - 1) * w + cx]) and 1 or 3)
            else
              local m = mcolor(c)
              if not m then cost = 99; break end
              if not (m == col or m == 0 or col == 0) then cost = cost + 2 end
            end
          end
        end
        if cost < best then best = cost end
      end
    end
  end
  return best
end
players.need = need

local BOMB_STEPS = { u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 },
  ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 } }

-- the need of every selected gem, lowered through bombs: a gem a bomb's line passes over is as
-- near to clearing as that bomb is (a chain of bombs counts). Sum over selected gems x stays.
local function selectedNeed(b, mins)
  local w, h = b.w, b.h
  local sel, bombs = {}, {}
  -- the holes a piece can occupy now (from anywhere on the top row)
  local open = {}
  do
    local _, parent = players.reachable(b, math.floor((w + 1) / 2), 1)
    for k in pairs(parent) do
      local x = (k - 1) % w + 1
      local y = (k - x) / w + 1
      if fits(b, x, y) then open[k] = true; open[k + w] = true; open[k + 2 * w] = true end
    end
  end
  for i = 1, w * h do
    local c = b[i]
    if c % 8 == 1 then
      local isSel, bomb = cell.selected(c), cell.bomb(c)
      if isSel or bomb ~= "" then
        local x = (i - 1) % w + 1
        local y = (i - x) / w + 1
        local node = { i = i, x = x, y = y, need = need(b, mins, x, y, open), stays = cell.stays(c), bomb = bomb }
        if isSel then sel[#sel + 1] = node end
        if bomb ~= "" then bombs[#bombs + 1] = node end
      end
    end
  end
  if #sel == 0 then return 0 end
  if #bombs > 0 then
    local byIndex = {}
    for _, n in ipairs(sel) do byIndex[n.i] = n end
    for _, n in ipairs(bombs) do byIndex[n.i] = n end
    for _ = 1, 6 do
      local changed = false
      for _, bn in ipairs(bombs) do
        for k = 1, #bn.bomb do
          local st = BOMB_STEPS[string.sub(bn.bomb, k, k)]
          local cx, cy = bn.x + st[1], bn.y + st[2]
          while cx >= 1 and cx <= w and cy >= 1 and cy <= h do
            local t = byIndex[(cy - 1) * w + cx]
            if t and t.need > bn.need then t.need = bn.need; changed = true end
            cx, cy = cx + st[1], cy + st[2]
          end
        end
      end
      if not changed then break end
    end
  end
  local total = 0
  for _, n in ipairs(sel) do total = total + math.min(n.need, 8) * n.stays end
  return total
end
players.selectedNeed = selectedNeed

-- free rows at the top of each column; the board summary the planner values
local function summary(b, mins)
  local w, h = b.w, b.h
  local depthSum, minDepth, maxDepth, danger = 0, h, 0, 0
  for x = 1, w do
    local d = 0
    while d < h and b[d * w + x] == HOLE do d = d + 1 end
    depthSum = depthSum + d
    if d < minDepth then minDepth = d end
    if d > maxDepth then maxDepth = d end
    if d < 8 then danger = danger + (8 - d) * (8 - d) end
  end
  -- pairs that can grow into runs, gems left, selected gems and what covers them
  local pairs_, gems, sel, buried, near = 0, 0, 0, 0, 0
  for y = 1, h do
    for x = 1, w do
      local c = b[(y - 1) * w + x]
      if c ~= HOLE then
        local kind = c % 8
        if kind == 1 or kind == 2 or kind == 4 or kind == 3 then gems = gems + 1 end
        local col = mcolor(c)
        if col then
          if kind == 1 and cell.selected(c) then
            sel = sel + cell.stays(c)
            -- gems of its colour (or wilds) on its lines, and open cells next to it
            for d = 1, 4 do
              local dir = DIRS[d]
              if mins[dir[1]] then
                for s = -1, 1, 2 do
                  for dist = 1, 2 do
                    local nx, ny = x + s * dist * dir[2], y + s * dist * dir[3]
                    if nx >= 1 and nx <= w and ny >= 1 and ny <= h then
                      local n = b[(ny - 1) * w + nx]
                      local n2 = mcolor(n)
                      if n2 and (n2 == col or n2 == 0) then near = near + (dist == 1 and 2 or 1)
                      elseif n == HOLE and dist == 1 then near = near + 0.5 end
                    end
                  end
                end
              end
            end
            local yy = y - 1
            while yy >= 1 do
              local a = b[(yy - 1) * w + x]
              if a == HOLE or cell.pinned(a) then break end
              buried = buried + 1
              yy = yy - 1
            end
          end
          for d = 1, 4 do
            local dir = DIRS[d]
            if mins[dir[1]] then
              local nx, ny = x + dir[2], y + dir[3]
              if nx >= 1 and nx <= w and ny >= 1 and ny <= h then
                local n2 = mcolor(b[(ny - 1) * w + nx])
                if n2 and (n2 == col or n2 == 0 or col == 0) then pairs_ = pairs_ + 1 end
              end
            end
          end
        end
      end
    end
  end
  local needSum = sel > 0 and selectedNeed(b, mins) or 0
  return { depthSum = depthSum, minDepth = minDepth, maxDepth = maxDepth, danger = danger, need = needSum,
           pairs = pairs_, gems = gems, sel = sel, buried = buried, near = near }
end
players.summary = summary

local function boardValue(s)
  if s.maxDepth < 3 then return -1e6 end
  return -6 * s.danger + 3 * s.pairs - 1 * s.gems - 4 * s.buried + 10 * s.near - 40 * s.need + s.depthSum
end

local function outcomeValue(o, timerUrgent, cascade)
  local v = 10 * o.cells + 600 * o.selHits + (cascade or 25) * math.max(0, o.rounds - 1)
  if timerUrgent and o.cells > 0 then v = v + 200 end
  return v
end

local function rotations(cells)
  local out = { { r = 0, cells = cells } }
  local a = { cells[2], cells[3], cells[1] }
  local b2 = { a[2], a[3], a[1] }
  if not (a[1] == cells[1] and a[2] == cells[2] and a[3] == cells[3]) then out[#out + 1] = { r = 1, cells = a } end
  if not (b2[1] == cells[1] and b2[2] == cells[2] and b2[3] == cells[3])
     and not (b2[1] == a[1] and b2[2] == a[2] and b2[3] == a[3]) then out[#out + 1] = { r = 2, cells = b2 } end
  return out
end
players.rotations = rotations

-- every (rest, rotation) of a piece with the board and outcome it gives
local function options(b, mins, px, py, cells, always)
  local rests = players.reachable(b, px, py)
  local out = {}
  for _, rest in ipairs(rests) do
    for _, rot in ipairs(rotations(cells)) do
      local nb, o = players.place(b, mins, rest.x, rest.y, rot.cells, always)
      out[#out + 1] = { x = rest.x, y = rest.y, r = rot.r, cells = rot.cells, board = nb, o = o }
    end
  end
  return out
end
players.options = options

local function int(ctx, n)
  local k
  ctx.rng.s, k = rng.int(ctx.rng.s, n)
  return k
end

local function median(list)
  table.sort(list)
  local n = #list
  if n == 0 then return 0 end
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

local function meaningful(opts)
  local imms, best = {}, -math.huge
  for i, op in ipairs(opts) do
    imms[i] = immediate(op.o)
    if imms[i] > best then best = imms[i] end
  end
  return #opts > 0 and best > median(imms)
end

function players.choose(name, ctx)
  local b, level, p = ctx.board, ctx.level, ctx.piece
  local mins = level.mins
  local opts = options(b, mins, p.x, p.y, p.cells, ctx.always)
  local info = { options = #opts, meaningful = meaningful(opts) }
  if #opts == 0 then return nil, info end

  if name == "random" then
    return opts[int(ctx, #opts)], info
  end

  if name == "greedy" then
    local best, bestV = nil, -math.huge
    for _, op in ipairs(opts) do
      local v = immediate(op.o) * 1000 + op.y
      if summary(op.board, mins).maxDepth < 3 then v = v - 1e7 end
      if v > bestV then best, bestV = op, v end
    end
    return best, info
  end

  -- planner and rewinder
  local urgent = level.timer and ctx.countdown and ctx.countdown < 2400
  local noise = ctx.noise or 0
  for _, op in ipairs(opts) do
    op.v1 = outcomeValue(op.o, urgent, ctx.cascade) + boardValue(summary(op.board, mins))
    if noise > 0 then op.v1 = op.v1 + int(ctx, noise) end
  end
  table.sort(opts, function(a, c) return a.v1 > c.v1 end)
  local K = math.min(#opts, ctx.beam or 4)
  local best, bestV = opts[1], -math.huge
  for i = 1, K do
    local op = opts[i]
    local v2 = -1e6
    if ctx.next and op.v1 > -1e5 then
      local seconds = options(op.board, mins, op.x, 1, ctx.next)
      for _, sp in ipairs(seconds) do
        local v = outcomeValue(sp.o, false, ctx.cascade) + boardValue(summary(sp.board, mins))
        if v > v2 then v2 = v end
      end
    elseif not ctx.next then
      v2 = 0
    end
    local v = outcomeValue(op.o, urgent, ctx.cascade) + 0.8 * v2
    if noise > 0 then v = v + int(ctx, noise) end
    if v > bestV then best, bestV = op, v end
  end
  return best, info
end

return players
