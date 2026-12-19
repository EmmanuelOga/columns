-- tests.support.policy: input policies for the fuzzer that resemble play. A driver is a
-- function(t, session) -> the key events of tick t (see tests.support.harness), or false to end
-- the game. It decides from a generator (tests.support.prop) and from what it sees in the state,
-- like a player looking at the screen.
--
--   policy.driver(g, style, opts) -> driver     style: "player", "chaos", "rewinder", "idle", "mixed"
--     opts.timeTravel = true: the rewind key is held for random lengths at random moments
--     (taps, holds of a second or two, long holds that reach far back or to tick 0), in every
--     phase but "won", and after game over; now and then frames of other lengths ("~x" ticks:
--     a slow or stuttering frame rate) and other playback rates ("*x": slow motion, fast
--     forward), and trips back in time ("<n" ticks back at once). Without it the driver makes
--     exactly the choices it made before (tools/golden.lua relies on that).
--   policy.STYLES
--
-- Behaviours, mixed by style: doing nothing (short and long), long holds of left / right /
-- soft drop (key repeat), bursts of rotation, hard drops, soft-drop holds, column-targeting play
-- (picks the column and rotation that clears most or keeps the pile low, walks the piece there
-- and drops it: it builds runs and plays long games), random key mashing, and rewinds at random
-- moments: taps and holds, during clearing and settling, and after game over.

local cell  = require("core.cell")
local board = require("core.board")
local resolve = require("core.resolve")
local gravity = require("core.gravity")

local policy = {}

policy.STYLES = { "player", "player", "mixed", "chaos", "rewinder", "idle" }

local L = { left = "l", right = "r", rotateUp = "u", rotateDown = "d", softDrop = "s", hardDrop = "h", rewind = "w" }

local function tap(a) return { "+" .. L[a], "-" .. L[a] } end
local function idle(q, n) for _ = 1, n do q[#q + 1] = {} end end
local function hold(q, a, n)
  q[#q + 1] = { "+" .. L[a] }
  idle(q, n - 1)
  q[#q + 1] = { "-" .. L[a] }
end

-- where the piece would land in column x (nil when it cannot get there at y = 1 or not at all)
local function landing(b, x)
  if not (board.isFree(b, x, 1) and board.isFree(b, x, 2) and board.isFree(b, x, 3)) then return nil end
  local y = 1
  while board.isFree(b, x, y + 3) do y = y + 1 end
  return y
end

-- what placing cells at (x, y) does: the whole resolution played on a copy of the board.
local function evaluate(state, x, y, cells)
  local b = board.copy(state.board)
  for i = 1, 3 do b[(y + i - 2) * b.w + x] = cells[i] end
  local value = 0
  for _ = 1, 12 do
    local r = resolve.round(b, state.level.mins)
    if not r then break end
    for _, c in ipairs(r.cleared) do
      value = value + 10
      if cell.selected(c.before) and c.after == cell.HOLE then value = value + 400 end
      if cell.pinned(c.before) then value = value + 100 end
    end
    gravity.apply(b)
  end
  -- keep the pile low: the highest cell of the board
  for i = 1, b.w * b.h do
    if b[i] ~= cell.HOLE and not cell.pinned(b[i]) then
      local top = math.ceil(i / b.w)
      value = value + top * 2
      if top <= 4 then value = value - 200 end
      break
    end
  end
  return value
end

-- the best (column, rotations) for the piece: most cleared (selected gems above all), then a low pile.
local function plan(state, g)
  local b, p = state.board, state.piece
  local best, bestScore = nil, -math.huge
  for x = 1, b.w do
    local y = landing(b, x)
    if y then
      local cells = p.cells
      for r = 0, 2 do
        local score = evaluate(state, x, y, cells) + g:int(0, 3)
        if score > bestScore then best, bestScore = { x = x, r = r }, score end
        cells = { cells[2], cells[3], cells[1] }
      end
    end
  end
  return best
end

local WEIGHTS = {
  player   = { target = 30, idle = 2, hold = 1, burst = 1, hard = 1, soft = 1, mash = 0, rewind = 1, travel = 1 },
  mixed    = { target = 10, idle = 3, hold = 3, burst = 2, hard = 2, soft = 2, mash = 1, rewind = 2, travel = 2 },
  chaos    = { target = 2,  idle = 2, hold = 4, burst = 3, hard = 3, soft = 3, mash = 4, rewind = 2, travel = 2 },
  rewinder = { target = 10, idle = 2, hold = 1, burst = 1, hard = 2, soft = 1, mash = 1, rewind = 6, travel = 4 },
  idle     = { target = 1,  idle = 12, hold = 1, burst = 0, hard = 0, soft = 1, mash = 0, rewind = 1, travel = 1 },
}

-- travel last, and weighing nothing without opts.timeTravel: the other draws stay as they were.
local function choose(g, weights, travel)
  local total = 0
  for name, w in pairs(weights) do if name ~= "travel" or travel then total = total + w end end
  local r = g:int(1, total)
  for _, name in ipairs{ "target", "idle", "hold", "burst", "hard", "soft", "mash", "rewind", "travel" } do
    r = r - weights[name]
    if r <= 0 then return name end
  end
end

local SIDE = { "left", "right" }
local ALL = { "left", "right", "rotateUp", "rotateDown", "softDrop", "hardDrop", "rewind" }

local function trip(g) return { "<" .. g:int(1, 299) } end

-- holding the rewind key: a tap, a second or two, or long (at the top speed a long hold goes
-- back thousands of ticks, often to tick 0)
local function rewindHold(g, q)
  local r = g:int(1, 10)
  local n
  if r <= 4 then n = g:int(1, 8) elseif r <= 8 then n = g:int(9, 150) else n = g:int(151, 700) end
  hold(q, "rewind", n)
end

-- a burst of frames that are not one tick long, or a change of the playback rate
local function timing(g, q)
  if g:oneIn(2) then
    local dt = g:pick{ 0.25, 0.5, 0.75, 1.5, 2, 3, 0.1 }
    for _ = 1, g:int(5, 120) do q[#q + 1] = { "~" .. dt } end
  else
    q[#q + 1] = { "*" .. g:pick{ 0.5, 0.25, 2, 3, 1 } }
    idle(q, g:int(10, 200))
    q[#q + 1] = { "*1" }
  end
end

function policy.driver(g, style, opts)
  local timeTravel = opts and opts.timeTravel
  local travel = timeTravel
  local weights = WEIGHTS[style] or WEIGHTS.mixed
  local queue, head = {}, 1
  local overs, lastPieces = 0, nil
  local overLimit = g:int(0, 4)

  local function refill(s)
    local state, q = s.state, {}
    if state.phase == "won" then return false end
    if state.phase == "over" then
      overs = overs + 1
      if overs > overLimit then return false end
      idle(q, g:int(0, 90))
      if timeTravel then
        if g:oneIn(4) then q[#q + 1] = trip(g) else rewindHold(g, q) end
        return q
      end
      if g:oneIn(3) then hold(q, "rewind", g:int(2, 80)) else q[#q + 1] = tap("rewind") end
      return q
    end
    if state.phase ~= "falling" then
      -- clearing or settling: wait, or rewind in the middle of it
      if g:oneIn(style == "rewinder" and 3 or 25) then
        idle(q, g:int(0, 20))
        if timeTravel then rewindHold(g, q) else q[#q + 1] = tap("rewind") end
      else
        idle(q, g:int(1, 10))
      end
      return q
    end
    local what = choose(g, weights, travel)
    if what == "target" then
      if state.pieces == lastPieces then idle(q, g:int(1, 20)); return q end
      lastPieces = state.pieces
      local best = plan(state, g)
      if not best then q[#q + 1] = tap("hardDrop"); return q end
      for _ = 1, best.r do q[#q + 1] = tap("rotateUp"); idle(q, g:int(0, 2)) end
      local dx = best.x - state.piece.x
      local side = dx < 0 and "left" or "right"
      if math.abs(dx) > 3 and g:oneIn(2) then
        hold(q, side, 10 + 3 * (math.abs(dx) - 1)) -- the key repeat walks it there
      else
        for _ = 1, math.abs(dx) do q[#q + 1] = tap(side); idle(q, g:int(0, 2)) end
      end
      local finish = g:int(1, 10)
      if finish <= 6 then q[#q + 1] = tap("hardDrop")
      elseif finish <= 8 then hold(q, "softDrop", g:int(10, 120))
      else idle(q, g:int(10, 200)) end
    elseif what == "idle" then
      idle(q, g:oneIn(4) and g:int(60, 900) or g:int(1, 40))
    elseif what == "hold" then
      hold(q, g:pick(SIDE), g:int(5, 120))
    elseif what == "burst" then
      for _ = 1, g:int(2, 8) do
        q[#q + 1] = tap(g:pick{ "rotateUp", "rotateDown" })
        if g:oneIn(2) then idle(q, g:int(1, 3)) end
      end
    elseif what == "hard" then
      q[#q + 1] = tap("hardDrop")
    elseif what == "soft" then
      hold(q, "softDrop", g:int(5, 200))
    elseif what == "mash" then
      local down = {}
      for _ = 1, g:int(5, 60) do
        local evs = {}
        for _ = 1, g:int(0, 2) do
          local a = g:pick(ALL)
          if a ~= "rewind" or g:oneIn(4) then
            if down[a] then evs[#evs + 1] = "-" .. L[a]; down[a] = nil
            else evs[#evs + 1] = "+" .. L[a]; down[a] = true end
          end
        end
        q[#q + 1] = evs
      end
      local release = {}
      for a in pairs(down) do release[#release + 1] = "-" .. L[a] end
      table.sort(release)
      q[#q + 1] = release
    elseif what == "travel" then
      if g:oneIn(3) then q[#q + 1] = trip(g) else timing(g, q) end
    elseif what == "rewind" then
      if timeTravel then rewindHold(g, q)
      elseif g:oneIn(4) then hold(q, "rewind", g:int(2, 120)) else q[#q + 1] = tap("rewind") end
    end
    return q
  end

  return function(t, s)
    if head > #queue then
      local q = refill(s)
      if not q then return false end
      queue, head = q, 1
      if #queue == 0 then queue[1] = {} end
    end
    local evs = queue[head]
    head = head + 1
    return evs
  end
end

return policy
