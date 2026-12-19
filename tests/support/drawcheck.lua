-- tests.support.drawcheck: what game.frame says is drawn, against the sim state and an
-- independent record of the events. Pure; used by the fuzzer (the harness), the replayer and
-- the tests.
--
--   local d = drawcheck.new(hidden)        hidden: K.HIDDEN_LINES (0)
--   drawcheck.events(d, events, tick, config)   after each sim.step: what the events start
--   drawcheck.truncate(d, t)               the timeline was truncated at t: forget later ticks
--   drawcheck.check(d, state, data, T) -> nil or a description. data = game.frame data at T,
--                                          state = the sim state at tick data.tick
--
-- What is checked:
--   * every non-hole board cell below the hidden rows is drawn exactly once, as itself, for
--     its row: on it, or near it while something that moves board gems is running (a fall
--     after a clear: between the rows it fell from and to; the floor rising: up to a row
--     below; a lock's hand-off: within a few cells); exactly on it when nothing runs;
--   * a vanishing or flashing gem is drawn exactly for the cells a still-running clear took
--     away (or took a stay from), as the cell it was, a vanishing gem never over a board gem;
--   * the piece: its three cells in order and one under the other, near its column and row;
--     blinking exactly when the sim has it overlapping the board; drawn exactly on its cells
--     when it rests and none of its slides runs (frame.MOTION);
--   * no two drawn gems overlap (the piece too, unless the sim itself has it overlapping), and
--     nothing is drawn below the floor (but the new bottom row while the floor rises);
--   * when no animation of any kind runs, the drawn gems are exactly the board plus the piece;
--   * the ghost (the landing guide): there exactly when a piece is drawn and does not blink, in
--     its column, on the row it would come to rest on.

local cell  = require("core.cell")
local frame = require("game.frame")

local drawcheck = {}

local fmt = string.format
local M = frame.MOTION
local EPS = 1e-9

function drawcheck.new(hidden)
  return { hidden = hidden or 0, recs = {}, config = nil, overlapAt = {}, spawnAt = {} }
end

-- records: { tick, kind, ... } in tick order. before (optional): the state before the step; a
-- lock of a piece that overlapped the board then is marked, its gems may overlap while they
-- slide into place (what the sim itself overlapped)
function drawcheck.events(d, events, tick, config, before)
  d.config = config
  local bp = before and before.piece
  if bp then
    for k = 0, 2 do
      if before.board[(bp.y + k - 1) * before.board.w + bp.x] ~= cell.HOLE then d.overlapAt[tick] = true end
    end
  end
  -- (whether the piece that locks this tick overlapped: before the spawn of the next one)
  local overlapped = drawcheck.overlappedLately(d, tick)
  for _, e in ipairs(events) do if e.type == "spawned" then d.spawnAt[tick] = true end end
  for _, e in ipairs(events) do
    local t = e.type
    local r
    if t == "cleared" then r = { kind = "clear", cells = e.result.cleared }
    elseif t == "fell" then r = { kind = "fell", moves = e.moves }
    elseif t == "floorRose" then r = { kind = "rise" }
    elseif t == "locked" then r = { kind = "lock", x = e.x, y = e.y, hard = e.hard, overlapped = overlapped }
    elseif t == "moved" then r = { kind = "move", cause = e.cause, dx = e.dx, dy = e.dy }
    elseif t == "spawned" then r = { kind = "spawn" }
    elseif t == "rotated" then r = { kind = "rotate" }
    end
    if r then
      r.tick = tick
      if r.kind == "lock" then
        -- its hand-off may wait for an earlier lock in the column still sliding into place
        local start = tick
        for i = #d.recs, math.max(1, #d.recs - 200), -1 do
          local q = d.recs[i]
          if q.kind == "lock" and q.x == r.x and q.untilT > start then start = q.untilT end
        end
        r.untilT = start + M.HARD + M.HANDOFF
      end
      d.recs[#d.recs + 1] = r
    end
  end
end

-- the piece overlapped the board on tick n or shortly before, since its spawn (its slides
-- may carry that on)
function drawcheck.overlappedLately(d, n)
  for k = n, n - (M.SIDE + M.HARD + M.HANDOFF), -1 do
    if d.overlapAt[k] then return true end
    if d.spawnAt[k] then return false end
  end
  return false
end

function drawcheck.truncate(d, t)
  for k in pairs(d.overlapAt) do if k > t then d.overlapAt[k] = nil end end
  for k in pairs(d.spawnAt) do if k > t then d.spawnAt[k] = nil end end
  local recs = d.recs
  while #recs > 0 and recs[#recs].tick > t do recs[#recs] = nil end
end

local function where(it) return fmt("%s %s at (%.3f, %.3f)", it.source, cell.describe(it.cell), it.x, it.y) end

function drawcheck.check(d, state, data, T)
  local b, hidden, cfg = state.board, d.hidden, state.config
  local n = data.tick
  -- what runs now, from the records of ticks <= n
  local vanish, slides = {}, {}
  local rising, handing, anyRun = false, false, false
  local rises = 0 -- the floor rises still sliding (each lifts what was there by up to a row)
  local overlapping = {} -- cells of a lock whose piece overlapped the board: they may overlap
  local lastMove, lastSpawn, lastRise = -math.huge, 0, -math.huge
  local longest = math.max(cfg.fallTicks, cfg.clearTicks, cfg.settleTicks, M.FLOOR, M.SIDE, M.SOFT, M.HARD, M.HANDOFF, M.LAND)
  for i = #d.recs, 1, -1 do
    local r = d.recs[i]
    if r.tick <= n then
      local age = T - r.tick
      if r.tick < n - 2 * longest - 2 then break end
      if r.kind == "clear" and age < cfg.clearTicks then
        for _, e in ipairs(r.cells) do vanish[e.x .. ":" .. e.y] = e end
        anyRun = true
      elseif r.kind == "fell" and age < cfg.settleTicks then
        for _, m in ipairs(r.moves) do slides[m.x .. ":" .. m.to] = m end
        anyRun = true
      elseif r.kind == "rise" and age < M.FLOOR then rising, anyRun, rises = true, true, rises + 1
      elseif r.kind == "lock" and T < r.untilT then
        handing, anyRun = true, true
        if r.overlapped then
          for k = -1, 2 do overlapping[r.x .. ":" .. (r.y + k)] = true end
        end
      elseif r.kind == "move" and age < longest then anyRun = true
      end
      if r.kind == "move" and r.tick > lastMove then lastMove = r.tick end
      if r.kind == "rise" and r.tick > lastRise then lastRise = r.tick end
      if r.kind == "spawn" and r.tick > lastSpawn then lastSpawn = r.tick end
    end
  end

  local seen, pieceItems, solid, cleared = {}, {}, {}, {}
  for _, it in ipairs(data.gems) do
    local src = it.source
    if src == "board" or src == "falling" then
      local y, col = it.row, it.col
      local key = col .. ":" .. y
      if src == "falling" then
        local m = slides[key]
        if not m then return "drawn falling gem with no running fall behind it: " .. where(it) end
        local low = m.to + rises + EPS
        if not (it.y >= m.from - EPS and it.y <= low) then
          return fmt("falling gem drawn at %.3f, outside its fall %d -> %d: %s", it.y, m.from, m.to, where(it))
        end
        if it.x ~= col then return "falling gem drawn off its column: " .. where(it) end
      else
        local dx, dy = it.x - col, it.y - y
        if slides[key] then return "a gem that is still falling is drawn as resting: " .. where(it) end
        if handing then
          if math.abs(dx) > 2 or dy < -b.h or dy > math.max(1, rises) + EPS then return "board gem drawn far from its cell: " .. where(it) end
        elseif rising then
          if dx ~= 0 or dy < -EPS or dy > rises + EPS then return "board gem drawn off its row while the floor rises: " .. where(it) end
        elseif dx ~= 0 or dy ~= 0 then
          return "board gem drawn off its cell (" .. key .. "): " .. where(it)
        end
      end
      if seen[key] then return "board cell drawn twice: " .. where(it) end
      seen[key] = true
      if y <= hidden or y > b.h or col < 1 or col > b.w then return "gem drawn outside the shown board: " .. where(it) end
      if b[(y - 1) * b.w + col] ~= it.cell then
        return fmt("drawn %s where the board has %s at (%d, %d)", where(it), cell.describe(b[(y - 1) * b.w + col]), col, y)
      end
      if not overlapping[key] then solid[#solid + 1] = it end
    elseif src == "vanishing" or src == "flash" then
      if not it.hidden then cleared[#cleared + 1] = it end
    elseif src == "piece" then
      pieceItems[#pieceItems + 1] = it
    else
      return "unknown drawn source " .. tostring(src)
    end
  end

  -- the cleared cells drawn: each for one cell of a running clear, on it exactly first, else the
  -- nearest one it can be (a lock's hand-off or the floor rising move it)
  -- (pass 2 only lets the floor's rise move it, pass 3 a hand-off too: a gem of a lock that
  -- rises with the board is not taken for the one below it)
  local function claim(it, pass)
    local best, bestD
    for _, c in pairs(vanish) do
      if c.before == it.cell and not seen["v" .. c.x .. ":" .. c.y] then
        local dx, dy = it.x - c.x, it.y - c.y
        local ok
        if pass == 1 then ok = dx == 0 and dy == 0
        elseif pass == 2 then ok = dx == 0 and dy >= -EPS and dy <= rises + EPS
        else ok = math.abs(dx) <= (handing and 2 or 0) + EPS and dy <= rises + EPS and -dy <= (handing and b.h or 0) + EPS end
        local dist = math.abs(dx) + math.abs(dy)
        if ok and (not best or dist < bestD) then best, bestD = c, dist end
      end
    end
    return best
  end
  local pending, pending3 = {}, {}
  for pass = 1, 3 do
    for _, it in ipairs(pass == 1 and cleared or pass == 2 and pending or pending3) do
      local e = claim(it, pass)
      if not e and pass < 3 then
        local into = pass == 1 and pending or pending3
        into[#into + 1] = it
      elseif not e then
        return "drawn " .. where(it) .. " with no running clear of that cell"
      else
        if (it.source == "flash") ~= (e.after ~= cell.HOLE) then return "a cleared cell drawn as " .. where(it) end
        seen["v" .. e.x .. ":" .. e.y] = true
        if it.source == "vanishing" then
          if not (it.scale >= 0 and it.scale <= 1) then return "vanishing gem scale " .. tostring(it.scale) end
          if b[(e.y - 1) * b.w + e.x] ~= cell.HOLE then return "vanishing gem drawn over a board gem: " .. where(it) end
        end
      end
    end
  end

  for i = 1, b.w * b.h do
    local y = math.ceil(i / b.w)
    local x = i - (y - 1) * b.w
    if y > hidden and b[i] ~= cell.HOLE and not seen[x .. ":" .. y] then
      return fmt("board cell (%d, %d) %s is not drawn", x, y, cell.describe(b[i]))
    end
  end
  for key, e in pairs(vanish) do
    if e.y > hidden and not seen["v" .. key] then return fmt("the clear of (%d, %d) is not drawn", e.x, e.y) end
  end

  -- the piece
  local p = state.piece
  local overlaps = false
  local waits = false -- right after a spawn on the tick of a lock, the piece may wait for the lock's gems
  for _, r in ipairs(d.recs) do
    -- (a piece waits while the gems of a lock still slide where it is: a lock since shortly
    -- before its spawn)
    local slide = M.SIDE + M.HARD + M.HANDOFF
    if r.kind == "lock" and r.tick <= lastSpawn and lastSpawn - r.tick <= slide and T - r.tick < slide then waits = true end
  end
  if not p then
    if #pieceItems > 0 then return "a piece is drawn while the sim has none" end
  elseif #pieceItems == 0 and waits then
    p = nil
  else
    if #pieceItems ~= 3 then return #pieceItems .. " piece cells drawn" end
    for k = 0, 2 do if b[(p.y + k - 1) * b.w + p.x] ~= cell.HOLE then overlaps = true end end
    local x1, y1 = pieceItems[1].x, pieceItems[1].y
    for k, it in ipairs(pieceItems) do
      if it.cell ~= p.cells[k] then return "piece cell " .. k .. " drawn as another cell" end
      if it.x ~= x1 or math.abs(it.y - (y1 + k - 1)) > EPS then return "piece cells drawn apart" end
      if (it.blink == true) ~= overlaps then return "piece blinking is " .. tostring(it.blink) .. " but overlapping is " .. tostring(overlaps) end
    end
    if math.abs(x1 - p.x) > 3 then return fmt("piece drawn in column %.3f, the sim has %d", x1, p.x) end
    if y1 < p.y - 3 - EPS or y1 > p.y + math.max(1, rises) + EPS then return fmt("piece drawn at row %.3f, the sim has it at %d", y1, p.y) end
    -- at rest, with no slide of its own running: exactly on its cells
    local below = p.y + 3
    local rests = below > b.h or b[(below - 1) * b.w + p.x] ~= cell.HOLE
    -- (a rise under the piece lands it as a move would: its slides end within LAND)
    local still = (lastMove <= lastSpawn or T - lastMove >= math.max(math.min(cfg.fallTicks, M.LAND), M.SOFT, M.SIDE, M.HARD, M.FLOOR))
      and T - lastRise >= M.LAND
    if rests and still and (x1 ~= p.x or y1 ~= p.y) then
      return fmt("the piece rests at (%d, %d) and no slide runs, but it is drawn at (%.3f, %.3f)", p.x, p.y, x1, y1)
    end
    -- a piece that overlapped the board a moment ago may still be drawn sliding out of it
    local recently = drawcheck.overlappedLately(d, n)
    if not overlaps and not recently then for _, it in ipairs(pieceItems) do solid[#solid + 1] = it end end
  end

  -- the landing guide: with every drawn piece that does not blink, in its column, on the row the
  -- piece would come to rest on (lifted by the rises still sliding)
  local gh = data.ghost
  if gh then
    if not p or #pieceItems == 0 then return "a ghost is drawn with no piece" end
    if pieceItems[1].blink then return "a blinking piece has a ghost" end
    if gh.x ~= pieceItems[1].x then return fmt("the ghost is in column %.3f, the piece is drawn in %.3f", gh.x, pieceItems[1].x) end
    local land = p.y
    while land + 3 <= b.h and b[(land + 2) * b.w + p.x] == cell.HOLE do land = land + 1 end
    if gh.y < land - EPS or gh.y > land + rises + EPS then
      return fmt("the ghost is on row %.3f, the piece would land on row %d", gh.y, land)
    end
  elseif p and #pieceItems == 3 and not pieceItems[1].blink then
    return "a piece that does not blink has no ghost"
  end

  if not anyRun and T == math.floor(T) then
    for _, it in ipairs(data.gems) do
      if it.source ~= "board" and it.source ~= "piece" then return "drawn " .. where(it) .. " with no animation running" end
      if it.source == "board" and (it.x ~= it.col or it.y ~= it.row) then return "drawn " .. where(it) .. " off its cell with no animation running" end
    end
    if p and (pieceItems[1].x ~= p.x or pieceItems[1].y ~= p.y) and not overlaps then
      return fmt("with no animation running the piece is drawn at (%.3f, %.3f), the sim has (%d, %d)", pieceItems[1].x, pieceItems[1].y, p.x, p.y)
    end
  end

  -- nothing overlaps, nothing below the floor
  for _, it in ipairs(solid) do
    if it.y > b.h + rises + EPS then return "gem drawn below the floor: " .. where(it) end
  end
  table.sort(solid, function(a, c) if a.x ~= c.x then return a.x < c.x end return a.y < c.y end)
  for i = 1, #solid do
    local a = solid[i]
    for j = i + 1, #solid do
      local c = solid[j]
      if c.x - a.x >= 1 - 1e-6 then break end
      if math.abs(c.y - a.y) < 1 - 1e-6 and math.abs(c.x - a.x) < 1 - 1e-6 then
        return "drawn gems overlap: " .. where(a) .. " and " .. where(c)
      end
    end
  end
  return nil
end

return drawcheck
