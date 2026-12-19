-- tests.support.invariants: what must hold across one core.sim tick, checked from outside.
--
--   invariants.check(before, input, events, after) -> nil, or a string describing the first
--     violation ("<name>: <what>"). before is a snapshot (sim.snapshot) taken just before
--     sim.step(state, input) returned events and left the state as after. input is what was
--     given to sim.step (nil allowed).
--   invariants.checkState(state) -> nil or a string: the checks that need one state only
--     (plain integer data, valid cells, the piece inside the board, phase and piece agree).
--   invariants.NAMES            -> the names of all checks, for reports
--
-- Written from the header comments of core/*.lua. Where a check needs to know what a clear or a
-- fall should have done it asks the slow reference model (tests/support/reference.lua), so a
-- wrong clear in a real game is caught at the tick it happens.
--
-- This lives in tests/support/, not in core/: the game never runs it, it may use the reference
-- model, and the fuzzer, the replayer and the tests share it. It is pure Lua (no love), so the
-- smoke test can use it inside LÖVE as well.

local cell      = require("core.cell")
local board     = require("core.board")
local reference = require("tests.support.reference")

local invariants = {}

invariants.NAMES = {
  "plain-data", "cells", "board-shape", "piece-inside", "phase-piece", "final-phase", "tick",
  "transition", "events-order", "board-accounting", "pinned", "walls", "gravity", "clear",
  "settled-while-falling", "piece-continuity", "piece-moves", "spawn", "piece-end", "pieces",
  "score", "score-monotonic", "countdown", "seed", "objectives", "phase-timing", "rules",
}

local fmt = string.format

local function isInt(n) return type(n) == "number" and n == n and n == math.floor(n) and n > -2^53 and n < 2^53 end

local function deepEqual(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not deepEqual(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end
invariants.deepEqual = deepEqual

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

-- every number an integer, no functions, no metatables (the level reference excluded). The
-- path is only built when something is wrong.
local function plain(v, seen, top)
  local t = type(v)
  if t == "number" then
    if not isInt(v) then return { tostring(v) .. " is not an integer" } end
  elseif t == "function" or t == "userdata" or t == "thread" then
    return { "a " .. t }
  elseif t == "table" then
    if getmetatable(v) then return { "a table with a metatable" } end
    if seen[v] then return { "a table shared with another place in the state" } end
    seen[v] = true
    for k, x in pairs(v) do
      if type(k) ~= "string" and not isInt(k) then return { "a key of type " .. type(k) } end
      if not (top and k == "level") then
        local e = plain(x, seen, false)
        if e then table.insert(e, 1, tostring(k)); return e end
      end
    end
  end
  return nil
end

local valid = {} -- memo: validity is a pure function of the integer

function invariants.validCell(c)
  if valid[c] then return true end
  if not isInt(c) or c < 0 then return false end
  local ok = invariants.validCellUncached(c)
  if ok then valid[c] = true end
  return ok
end

function invariants.validCellUncached(c)
  local kind = cell.kind(c)
  if kind == "invalid" then return false end
  if kind == "hole" then return c == cell.HOLE end
  if kind ~= "normal" then return c == cell[kind]() end
  local ok, back = pcall(cell.normal, { color = cell.color(c), stays = cell.stays(c), bomb = cell.bomb(c),
                                         pinned = cell.pinned(c), selected = cell.selected(c) })
  return ok and back == c
end

local function at(b, x, y) return board.get(b, x, y) end
local function free(b, x, y) return board.isFree(b, x, y) end
local function fits(b, x, y) return free(b, x, y) and free(b, x, y + 1) and free(b, x, y + 2) end

local function settled(b)
  local _, moves = reference.gravity(b)
  return #moves == 0
end

function invariants.checkState(s)
  local e = plain(s, {}, true)
  if e then
    local what = table.remove(e)
    return "plain-data: state." .. table.concat(e, ".") .. ": " .. what
  end
  local b = s.board
  for k in pairs(b) do
    if not (k == "w" or k == "h" or (isInt(k) and k >= 1 and k <= b.w * b.h)) then
      return "board-shape: the board table has the extra key " .. tostring(k)
    end
  end
  for i = 1, b.w * b.h do
    if not invariants.validCell(b[i]) then return fmt("cells: board[%d] = %s is not a valid cell", i, tostring(b[i])) end
  end
  local falling = s.phase == "falling"
  if falling ~= (s.piece ~= nil) then return "phase-piece: phase " .. s.phase .. " with piece " .. tostring(s.piece) end
  local p = s.piece
  if p then
    if p.x < 1 or p.x > b.w or p.y < 1 or p.y + 2 > b.h then
      return fmt("piece-inside: the piece at (%d, %d) is outside the %dx%d board", p.x, p.y, b.w, b.h)
    end
    for i = 1, 3 do
      if not invariants.validCell(p.cells[i]) or p.cells[i] == cell.HOLE then return "cells: piece cell " .. i .. " is not a gem" end
    end
  end
  for i = 1, 3 do
    if not invariants.validCell(s.next[i]) or s.next[i] == cell.HOLE then return "cells: next cell " .. i .. " is not a gem" end
  end
  if s.level.timer then
    if not isInt(s.countdown) then return "countdown: a timer level without an integer countdown" end
  elseif s.countdown ~= nil then
    return "countdown: a countdown on a level without timer"
  end
  return nil
end

local ALLOWED = {
  falling  = { falling = true, clearing = true, won = true, over = true },
  clearing = { clearing = true, settling = true, falling = true, won = true },
  settling = { clearing = true, falling = true, won = true, settling = true },
}

local function rotate(cells, dir)
  if dir == "up" then return { cells[2], cells[3], cells[1] } end
  return { cells[3], cells[1], cells[2] }
end

-- the score the header of core.score gives for events, from the score before.
local function expectedScore(s0, events, mins, h)
  local s = copy(s0)
  for _, e in ipairs(events) do
    if e.type == "moved" and e.cause == "soft" then
      s.softDrops = s.softDrops + 1; s.score = s.score + 1
    elseif e.type == "locked" then
      if s.combo > 0 then s.combos[s.combo] = (s.combos[s.combo] or 0) + 1; s.combo = 0 end
      if e.hard then s.hardDrops = s.hardDrops + 1; s.score = s.score + h end
    elseif e.type == "cleared" then
      local r = e.result
      local cells = #r.cleared - r.burns
      s.matches = s.matches + cells; s.levelMatches = s.levelMatches + cells; s.score = s.score + 13 * cells
      local streaks = #r.runs + r.chains
      s.combo = s.combo + streaks
      if streaks > 0 then s.score = s.score + 39 * s.combo end
      local dirs, seen = 0, {}
      for _, run in ipairs(r.runs) do
        if not seen[run.dir] then seen[run.dir] = true; dirs = dirs + 1 end
        if run.len > mins[run.dir] then s.longMatches = s.longMatches + 1 end
      end
      if dirs > 1 then s.multiple = s.multiple + dirs; s.score = s.score + 26 * dirs end
    end
  end
  return s
end

local function runKey(r)
  local cells = {}
  for i, c in ipairs(r.cells) do cells[i] = c end
  table.sort(cells)
  return r.dir .. "/" .. r.color .. "/" .. r.len .. "/" .. table.concat(cells, ",")
end

-- a "cleared" result against the reference round on the board it was made from.
local function sameResult(got, want)
  if got.burns ~= want.burns then return fmt("burns %d, the reference %d", got.burns, want.burns) end
  if got.chains ~= want.chains then return fmt("chains %d, the reference %d", got.chains, want.chains) end
  if #got.runs ~= #want.runs then return fmt("%d runs, the reference %d", #got.runs, #want.runs) end
  local keys = {}
  for _, r in ipairs(want.runs) do keys[runKey(r)] = (keys[runKey(r)] or 0) + 1 end
  for _, r in ipairs(got.runs) do
    local k = runKey(r)
    if not keys[k] or keys[k] == 0 then return "run " .. k .. " is not one the reference finds" end
    keys[k] = keys[k] - 1
  end
  if #got.cleared ~= #want.cleared then return fmt("%d cells cleared, the reference %d", #got.cleared, #want.cleared) end
  local byPos = {}
  for _, c in ipairs(want.cleared) do byPos[c.x .. ":" .. c.y] = c end
  for _, c in ipairs(got.cleared) do
    local w = byPos[c.x .. ":" .. c.y]
    if not w then return fmt("(%d, %d) cleared, the reference keeps it", c.x, c.y) end
    if w.before ~= c.before or w.after ~= c.after or w.cause ~= c.cause then
      return fmt("(%d, %d) cleared as %s -> %s (%s), the reference %s -> %s (%s)", c.x, c.y,
        cell.describe(c.before), cell.describe(c.after), c.cause, cell.describe(w.before), cell.describe(w.after), w.cause)
    end
  end
  return nil
end

-- The events a tick in phase "falling" must start with, from the header of core.sim (steps 1 to 7
-- and Lock), worked out on a copy of the board: { type, dir | dx, dy, cause | hard | reason }.
local function fallingRules(before, input, config, level)
  local b = board.copy(before.board)
  local w = b.w
  local p = { x = before.piece.x, y = before.piece.y, cells = copy(before.piece.cells) }
  local out = {}
  local function lockOrOver(hard)
    if fits(b, p.x, p.y) then out[#out + 1] = { type = "locked", hard = hard }
    else out[#out + 1] = { type = "over", reason = "lock" } end
    return out
  end
  if input.rotateUp then out[#out + 1] = { type = "rotated", dir = "up" } end
  if input.rotateDown then out[#out + 1] = { type = "rotated", dir = "down" } end
  for _, dx in ipairs{ input.left and -1 or 0, input.right and 1 or 0 } do
    local x = p.x + dx
    if dx ~= 0 and x >= 1 and x <= w and (p.y == 1 or fits(b, x, p.y)) then
      p.x = x
      out[#out + 1] = { type = "moved", dx = dx, dy = 0, cause = "input" }
    end
  end
  if input.hardDrop then
    local y0 = p.y
    while fits(b, p.x, p.y + 1) do p.y = p.y + 1 end
    if p.y > y0 then out[#out + 1] = { type = "moved", dx = 0, dy = p.y - y0, cause = "hard" } end
    return lockOrOver(true)
  end
  local fallCount, restCount = before.fallCount, before.restCount
  if input.softDrop then
    if fits(b, p.x, p.y + 1) then
      p.y = p.y + 1
      fallCount = 0
      out[#out + 1] = { type = "moved", dx = 0, dy = 1, cause = "soft" }
    else
      restCount = restCount + config.softLockTicks
    end
  end
  if level.timer and before.countdown - level.countDownSpeed <= 0 then
    for x = 1, w do
      if b[x] ~= cell.HOLE then
        out[#out + 1] = { type = "over", reason = "floor" }
        return out
      end
    end
    for i = 1, w * (b.h - 1) do b[i] = b[i + w] end
    for x = 1, w do b[(b.h - 1) * w + x] = cell.wall() end
    out[#out + 1] = { type = "floorRose" }
    if p.y > 1 then
      p.y = p.y - 1
      out[#out + 1] = { type = "moved", dx = 0, dy = -1, cause = "floor" }
    end
  end
  fallCount = fallCount + 1
  if fallCount >= config.fallTicks and fits(b, p.x, p.y + 1) then
    p.y = p.y + 1
    out[#out + 1] = { type = "moved", dx = 0, dy = 1, cause = "fall" }
  end
  if fits(b, p.x, p.y + 1) then restCount = 0 else restCount = restCount + 1 end
  if restCount > config.lockTicks then return lockOrOver(false) end
  return out
end

local function describeRule(e)
  if not e then return "nothing" end
  local parts = { e.type }
  for _, k in ipairs{ "dir", "dx", "dy", "cause", "hard", "reason" } do
    if e[k] ~= nil then parts[#parts + 1] = k .. "=" .. tostring(e[k]) end
  end
  return table.concat(parts, " ")
end

local function objectives(level, b, sc, pieces)
  if not level.checkObjectives then return false end
  return level.checkObjectives{ levelMatches = sc.levelMatches, matches = sc.matches, score = sc.score,
                                pieces = pieces, selectedCount = board.selectedCount(b), board = board.copy(b) } == true
end

function invariants.check(before, input, events, after)
  input = input or {}
  local e = invariants.checkState(after)
  if e then return e end
  local level, config = after.level, after.config
  local b0, w, h = before.board, before.board.w, before.board.h

  -- final phases: nothing changes at all
  if before.phase == "won" or before.phase == "over" then
    if #events > 0 then return "final-phase: events in phase " .. before.phase end
    if not deepEqual(before, after) then return "final-phase: the state changed in phase " .. before.phase end
    return nil
  end
  if after.tick ~= before.tick + 1 then return fmt("tick: %d after %d", after.tick, before.tick) end
  if not ALLOWED[before.phase][after.phase] then
    return fmt("transition: %s -> %s is not a transition of core.sim", before.phase, after.phase)
  end
  if after.board.w ~= w or after.board.h ~= h then return "board-shape: the board changed size" end

  -- a falling tick follows the rules of the header of core.sim, event by event
  if before.phase == "falling" then
    local want = fallingRules(before, input, config, level)
    for i, r in ipairs(want) do
      local got = events[i]
      local same = got and got.type == r.type
      if same then
        for k, v in pairs(r) do if got[k] ~= v then same = false end end
      end
      if not same then
        return fmt("rules: event %d of the falling tick is %s, the header of core.sim gives %s", i,
          got and describeRule({ type = got.type, dir = got.dir, dx = got.dx, dy = got.dy, cause = got.cause,
                                 hard = got.hard, reason = got.reason }) or "nothing", describeRule(r))
      end
    end
    local extra = events[#want + 1]
    if extra and (extra.type == "moved" or extra.type == "rotated" or extra.type == "locked" or extra.type == "over" or extra.type == "floorRose") then
      return "rules: the falling tick has an extra '" .. extra.type .. "' event the header of core.sim does not give"
    end
  end

  -- walk the events in order, replaying what each one says on a copy of the board
  local B = board.copy(b0)
  local piece = before.piece and { x = before.piece.x, y = before.piece.y, cells = copy(before.piece.cells) } or nil
  local stage, nSpawned, ended = 0, 0, 0
  local spawnX = nil
  local function order(want, name)
    if want <= stage then return fmt("events-order: '%s' out of order in phase %s", name, before.phase) end
    stage = want
  end
  local function noResolve(what)
    local _, result = reference.round(B, level.mins)
    if result then return "clear: the sim " .. what .. " but the reference finds a clear on\n" .. board.format(B) end
    return nil
  end

  for _, ev in ipairs(events) do
    local t = ev.type
    local err
    if before.phase ~= "falling" and (t == "moved" or t == "rotated" or t == "locked" or t == "floorRose") then
      return fmt("events-order: '%s' in phase %s", t, before.phase)
    end
    if t == "rotated" then
      err = order(ev.dir == "up" and 1 or 2, t)
      if not err and not input[ev.dir == "up" and "rotateUp" or "rotateDown"] then err = "piece-moves: a rotation without its input" end
      if not err then piece.cells = rotate(piece.cells, ev.dir) end
    elseif t == "moved" then
      local c = ev.cause
      if c == "input" then
        err = order(ev.dx < 0 and 3 or 4, "moved input")
        if not err and (math.abs(ev.dx) ~= 1 or ev.dy ~= 0) then err = "piece-moves: a sideways move by " .. ev.dx .. "," .. ev.dy end
        if not err and not input[ev.dx < 0 and "left" or "right"] then err = "piece-moves: a sideways move without its input" end
        if not err and piece.y ~= 1 and not fits(B, piece.x + ev.dx, piece.y) then
          err = fmt("piece-moves: moved sideways into occupied cells at x=%d y=%d", piece.x + ev.dx, piece.y)
        end
      elseif c == "hard" then
        err = order(5, "moved hard")
        if not err and not input.hardDrop then err = "piece-moves: a hard drop without its input" end
        if not err and (ev.dx ~= 0 or ev.dy < 1) then err = "piece-moves: a hard drop by " .. ev.dx .. "," .. ev.dy end
        if not err then
          for k = 1, ev.dy do
            if not fits(B, piece.x, piece.y + k) then err = "piece-moves: the hard drop went through cells"; break end
          end
        end
      elseif c == "soft" then
        err = order(6, "moved soft")
        if not err and (not input.softDrop or ev.dx ~= 0 or ev.dy ~= 1) then err = "piece-moves: a bad soft drop" end
        if not err and not fits(B, piece.x, piece.y + 1) then err = "piece-moves: the soft drop went into cells" end
      elseif c == "floor" then
        err = order(8, "moved floor")
        if not err and (ev.dx ~= 0 or ev.dy ~= -1) then err = "piece-moves: a floor move by " .. ev.dx .. "," .. ev.dy end
      elseif c == "fall" then
        err = order(9, "moved fall")
        if not err and (ev.dx ~= 0 or ev.dy ~= 1) then err = "piece-moves: a fall by " .. ev.dx .. "," .. ev.dy end
        if not err and not fits(B, piece.x, piece.y + 1) then err = "piece-moves: the piece fell into cells" end
      else
        err = "events-order: unknown move cause " .. tostring(c)
      end
      if not err then piece.x, piece.y = piece.x + ev.dx, piece.y + ev.dy end
      if not err and (piece.x < 1 or piece.x > w or piece.y < 1 or piece.y + 2 > h) then
        err = fmt("piece-inside: a '%s' move took the piece to (%d, %d)", c, piece.x, piece.y)
      end
    elseif t == "floorRose" then
      err = order(7, t)
      if not err and not level.timer then err = "events-order: the floor rose on a level without timer" end
      if not err then
        for x = 1, w do if at(B, x, 1) ~= cell.HOLE then err = "board-accounting: the floor rose with row 1 not empty" end end
      end
      if not err then
        for y = 1, h - 1 do for x = 1, w do B[(y - 1) * w + x] = B[y * w + x] end end
        for x = 1, w do B[(h - 1) * w + x] = cell.wall() end
      end
    elseif t == "locked" then
      err = order(10, t)
      if not err and (ev.x ~= piece.x or ev.y ~= piece.y) then
        err = fmt("piece-continuity: locked at (%d, %d), the moves put the piece at (%d, %d)", ev.x, ev.y, piece.x, piece.y)
      end
      if not err and not deepEqual(ev.cells, piece.cells) then err = "piece-continuity: locked cells differ from the piece" end
      if not err and ev.hard ~= (input.hardDrop == true) then err = "piece-end: locked.hard does not match the input" end
      if not err and fits(B, piece.x, piece.y + 1) then err = "piece-end: the piece locked while it could still move down" end
      if not err and not fits(B, piece.x, piece.y) then err = "piece-end: locked over occupied cells" end
      if not err then
        for i = 1, 3 do
          local c = piece.cells[i]
          if cell.kind(c) == "wall" then err = "walls: a wall came from a piece" end
          B[(piece.y + i - 2) * w + piece.x] = c
        end
        spawnX = piece.x
        ended = ended + 1
        piece = nil
      end
    elseif t == "over" then
      err = order(11, t)
      if not err and before.phase ~= "falling" then err = "transition: game over outside the falling phase" end
      if not err and ev.reason == "lock" then
        ended = ended + 1
        if fits(B, piece.x, piece.y) then err = "piece-end: game over by lock although the piece fits" end
        if not err and not input.hardDrop and fits(B, piece.x, piece.y + 1) then err = "piece-end: game over while the piece could move down" end
      elseif not err and ev.reason == "floor" then
        local empty = true
        for x = 1, w do if at(B, x, 1) ~= cell.HOLE then empty = false end end
        if empty then err = "board-accounting: game over by the floor with row 1 empty" end
        ended = ended + 1
      elseif not err then
        err = "events-order: unknown game over reason " .. tostring(ev.reason)
      end
      piece = nil
    elseif t == "cleared" then
      err = order(12, t)
      local round = before.phase == "falling" and 1 or before.round + 1
      if not err and ev.round ~= round then err = fmt("events-order: cleared round %d, expected %d", ev.round, round) end
      if not err then
        local _, want = reference.round(B, level.mins)
        if not want then
          err = "clear: the sim cleared cells the reference keeps, on\n" .. board.format(B)
        else
          local d = sameResult(ev.result, want)
          if d then err = "clear: " .. d .. ", on\n" .. board.format(B) end
        end
      end
      if not err then
        for _, c in ipairs(ev.result.cleared) do
          local i = (c.y - 1) * w + c.x
          if B[i] ~= c.before then err = fmt("board-accounting: cleared (%d, %d) was %s, not %s", c.x, c.y, cell.describe(B[i]), cell.describe(c.before)) break end
          B[i] = c.after
        end
      end
    elseif t == "fell" then
      err = order(12, t)
      if not err and (before.phase ~= "clearing" or ev.round ~= before.round) then err = "events-order: a fall outside the end of a clear" end
      local _, wantMoves = reference.gravity(B)
      if not err and #wantMoves ~= #ev.moves then
        err = fmt("gravity: %d cells fell, the reference drops %d, on\n%s", #ev.moves, #wantMoves, board.format(B))
      end
      if not err then
        local cells = {}
        for _, m in ipairs(ev.moves) do
          local i = (m.from - 1) * w + m.x
          if m.to <= m.from then err = "gravity: a cell moved up or stayed" break end
          if B[i] ~= m.cell then err = fmt("gravity: the cell that fell from (%d, %d) was not there", m.x, m.from) break end
          if cell.pinned(m.cell) then err = "pinned: a pinned cell fell" break end
          for y = m.from + 1, m.to - 1 do
            if cell.pinned(at(B, m.x, y)) then err = fmt("gravity: a cell fell through the pinned cell at (%d, %d)", m.x, y) break end
          end
          if err then break end
          cells[#cells + 1] = m
        end
        if not err then
          for _, m in ipairs(cells) do B[(m.from - 1) * w + m.x] = cell.HOLE end
          for _, m in ipairs(cells) do
            local i = (m.to - 1) * w + m.x
            if B[i] ~= cell.HOLE then err = fmt("gravity: two cells fell onto (%d, %d)", m.x, m.to) break end
            B[i] = m.cell
          end
        end
        if not err and not settled(B) then err = "gravity: the board is not settled after the fall:\n" .. board.format(B) end
      end
    elseif t == "spawned" then
      err = order(12, t)
      nSpawned = nSpawned + 1
      if not err then
        local e2 = noResolve("spawned a piece")
        if e2 then err = "settled-while-falling: " .. e2 end
      end
      if not err and objectives(level, B, after.score, before.pieces) then err = "objectives: a piece spawned although the level is won" end
      if not err then
        local p = ev.piece
        local x = spawnX or before.spawnX
        if p.y ~= 1 or p.x ~= x then err = fmt("spawn: the piece spawned at (%d, %d), expected (%d, 1)", p.x, p.y, x) end
        if not err and not deepEqual(p.cells, before.next) then err = "spawn: the spawned piece is not the previous next piece" end
        if not err and not (after.piece and after.piece.x == p.x and after.piece.y == p.y and deepEqual(after.piece.cells, p.cells)) then
          err = "spawn: the spawned event does not match the new piece"
        end
        if not err and (not settled(B)) then err = "settled-while-falling: a piece spawned over a board that is not settled" end
      end
    elseif t == "won" then
      err = order(12, t)
      if not err then err = noResolve("won") end
      if not err and not objectives(level, B, after.score, before.pieces) then err = "objectives: won although checkObjectives is false" end
    else
      err = "events-order: unknown event " .. tostring(t)
    end
    if err then return err end
  end

  -- the board is exactly what the events say
  if not board.equals(B, after.board) then
    for i = 1, w * h do
      if B[i] ~= after.board[i] then
        local y = math.ceil(i / w)
        return fmt("board-accounting: at (%d, %d) the board has %s, the events explain %s", i - (y - 1) * w, y,
          cell.describe(after.board[i]), cell.describe(B[i]))
      end
    end
  end

  -- the piece
  if input.hardDrop and before.phase == "falling" and ended == 0 then return "piece-end: a hard drop that did not end the piece" end
  if ended > 1 then return "piece-end: more than one end of the piece on one tick" end
  if before.phase == "falling" then
    if ended == 0 then
      if not after.piece then return "piece-end: the piece is gone without locked or over" end
      if after.piece.x ~= piece.x or after.piece.y ~= piece.y then
        return fmt("piece-continuity: the piece is at (%d, %d), its moved events put it at (%d, %d)", after.piece.x, after.piece.y, piece.x, piece.y)
      end
      if not deepEqual(after.piece.cells, piece.cells) then return "piece-continuity: the cells changed without rotation events" end
    elseif nSpawned == 0 and after.phase == "falling" then
      return "piece-end: a piece ended and none spawned, yet the phase is falling"
    end
  end
  if after.pieces ~= before.pieces + nSpawned then
    return fmt("pieces: %d after %d with %d spawned", after.pieces, before.pieces, nSpawned)
  end
  if nSpawned == 0 then
    if not deepEqual(after.next, before.next) then return "spawn: next changed without a spawn" end
    if after.seed ~= before.seed then return "seed: the generator moved without a spawn" end
  end

  -- phase timing of clearing and settling: the phase ends (with an event) exactly on its last tick
  if before.phase == "clearing" or before.phase == "settling" then
    local limit = before.phase == "clearing" and config.clearTicks or config.settleTicks
    local due = before.phaseCount + 1 >= limit
    if due ~= (#events > 0) then
      return fmt("phase-timing: %s with %d events after %d ticks of %d", before.phase, #events, before.phaseCount + 1, limit)
    end
  end

  -- score
  local want = expectedScore(before.score, events, level.mins, h)
  if not deepEqual(want, after.score) then
    for k, v in pairs(want) do
      if not deepEqual(v, after.score[k]) then return fmt("score: %s is %s, the events give %s", k, tostring(after.score[k]), tostring(v)) end
    end
    return "score: the score table has unexpected fields"
  end
  for _, k in ipairs{ "score", "matches", "levelMatches", "longMatches", "multiple", "softDrops", "hardDrops" } do
    if after.score[k] < before.score[k] then return "score-monotonic: " .. k .. " went down" end
  end
  for k, v in pairs(before.score.combos) do
    if (after.score.combos[k] or 0) < v then return "score-monotonic: combos[" .. k .. "] went down" end
  end

  -- countdown
  if level.timer then
    local rose, cleared = false, false
    for _, ev in ipairs(events) do
      if ev.type == "floorRose" then rose = true end
      if ev.type == "cleared" then cleared = true end
    end
    local want = before.countdown
    if before.phase == "falling" and not input.hardDrop then want = want - level.countDownSpeed end
    if rose or cleared then want = config.countdownStart end
    if after.countdown ~= want then
      return fmt("countdown: %s after %s, expected %s", tostring(after.countdown), tostring(before.countdown), tostring(want))
    end
  end
  return nil
end

return invariants
