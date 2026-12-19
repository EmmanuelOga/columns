-- game.frame: everything about the game that is on screen at a time T, as plain data. Pure: no
-- love, no globals, no math.random, no clock of its own. The LÖVE renderers (game/render/**)
-- only draw what it returns; other renderers can consume the same data.
--
--   local cache = frame.new()
--   frame.at(cache, tl, T, options)      -> data (below)
--   frame.cues(cache, tl, T0, T1, options) -> the sounds of what happens in (T0, T1], T0 < T1,
--                                            { { name, pitch, volume }, ... }, in time order
--
-- tl is a core.timeline. T is the playhead: a real number of ticks, 0 <= T. Its integer part
-- n = floor(T) is a tick of the timeline (clamped to the head), the fraction is the progress
-- towards the next tick. T may run past the head (in the final phases "won" and "over": "this
-- long after the end"). The result depends only on the timeline's ticks 0 .. min(n, head), on T
-- and on options: frame.at for the same arguments gives the same data whatever was asked
-- before (scrubbing away and back, any order). The cache only remembers what never changes the
-- result: per-tick summaries of the past (events, messages, the rolling score, the big message
-- queue), filled in tick order from tick 0 and cut back when core.timeline reports a truncate
-- (timeline.revision / cutSince), and a few recent states.
--
-- Every animation is an event's tick (when it starts), a duration in ticks and
-- progress = clamp((T - start) / duration, 0, 1) through an easing function; the active ones
-- are found among the events of the ticks in a window before T. Variation (particle
-- directions, the shake, the flicker of the thunder) comes from frame.hash of ticks, cells and
-- indices.
--
-- options (all optional): hidden = rows at the top not shown (0), infoLines = lines in the
-- info window (7), colors = gem colours (6), columnHeight = rows of the danger zone (3),
-- maxTime = what the timer shows when full (110), baseScore = the score of the levels played
-- before (0), notes = { { tick, text }, ... } extra info lines sorted by tick (the MARK key),
-- rate = the playback rate (1), rewinding = boolean.
--
-- data = {
--   T, tick = n, phase = the phase at n (whether T is past the head is the timeline's business:
--   nothing here depends on ticks after n, the head included, so a frame drawn on the way forward
--   and the frame drawn at the same T after a rewind and the same inputs are identical),
--   gems = array, in drawing order, of
--     { source = "board",     cell, x, y, scale = 1, col, row }   the board cell (col, row); x, y
--                                                           differ while it slides (the floor
--                                                           rising, a lock's hand-off)
--     { source = "falling",   cell, x, y, scale = 1, col, row }   a board cell still falling to row
--                                                           after a clear (y fractional)
--     { source = "vanishing", cell, x, y, scale, p, highlight, hidden }   a cleared cell going
--                                                           away (the board has a hole); scale
--                                                           1 .. 0; highlight: the colour of
--                                                           the destroy highlight
--     { source = "flash",     cell, x, y, p, highlight, hidden }   a cleared gem that only lost
--                                                           a stay (drawn over the board cell)
--     { source = "piece",     cell, x, y, scale = 1, blink, blinkOn, slot }   the falling piece;
--                                                           blink: it overlaps the board (drawn
--                                                           only when blinkOn)
--     x is a column, y a board row (1 = top), both may be fractional;
--   piece = nil | { x, y, blink, blinkOn }        where its top cell is drawn (the outline)
--   ghost = nil | { x, y }   where the piece would come to rest if it were dropped now (the
--                 landing guide): y the row of its top cell there (an integer but while the
--                 floor rises: it is lifted with the board), x the drawn piece's column. Only
--                 with a drawn piece that does not blink; it may be where the piece is.
--   particles = { n, x = {}, y = {}, size = {}, angle = {}, alpha = {}, color = {}, id = {} }
--                 x, y in gem units from the board's top left corner (hidden rows included),
--                 size: a scale of the particle texture, color 1 .. colors
--   shake = { x, y, level }: x, y in -1 .. 1 (the renderer scales them; they jump from tick to
--           tick), level in 0 .. 1 the strength they are drawn from (it eases out smoothly after
--           each clear: for a light pulse in place of a shake), thunder = alpha of the white flash,
--   osd = nil | { text, pos }  the big message: pos -1 above the screen, 0 centred, 1 below
--   info = { lines = { text, ... } oldest first, light = brightness of the newest line }
--   score = { shown, target, rolling }, timer = nil | the timer window's number,
--   next = { top, middle, bottom }, danger = boolean, stats = colour percentages,
--   stripes = boolean (a combo of 3 or more: the striped background until the big messages end),
--   indicator = nil | { rate, rewinding }   shown while the playback rate is not 1,
-- }
--
-- Motion of the piece (frame.MOTION, ticks). Its drawn position is its simulated position plus
-- the unfinished part of each recent "moved" event, offsets added up, so it never jumps:
--   fall   a slide over config.fallTicks, linear: a freely falling piece moves at constant speed
--          with no pause between rows; the fall that brings it to rest lasts
--          min(fallTicks, LAND), so a resting piece is drawn on its cells before it locks; a
--          move that lands the piece (any cause) ends within LAND ticks the vertical slides of
--          earlier ticks still running
--   soft   SOFT, linear; sideways ("input") SIDE, out-quad; hard drop HARD, in-quad (a streak);
--          the floor pushing it up FLOOR, smoothstep (the board rises the same way)
--   a sideways move into a column with a gem in the two rows above the piece (an overhang of
--   pinned gems or walls): the slides down still running are finished in the first half of the
--   sideways slide and the piece moves sideways in the second half, so it is not drawn
--   through the overhang
--   rotation and spawn are instantaneous (the documented discrete moments, with game over)
--   lock: the locked gems take over the piece's unfinished offset at once, so the hand-off shows
--   no jump: without a hard drop they finish it in HANDOFF ticks; with one, first the sideways
--   and leftover part (SIDE ticks, when there is one: a piece moved and dropped at once goes
--   sideways first) and then the drop's streak (HARD ticks, in-quad); in all at most
--   config.clearTicks (the gems may be cleared and fall right after).

local cell        = require("core.cell")
local board       = require("core.board")
local timeline    = require("core.timeline")
local scoreKeeper = require("game.scoreKeeper")
local view        = require("game.view")

local floor, min, max = math.floor, math.min, math.max

local frame = {}

frame.MOTION = {
  SIDE = 4,     -- a sideways move
  SOFT = 3,     -- a soft drop
  HARD = 5,     -- a hard drop's streak
  LAND = 10,    -- at most: the fall onto the pile (a row's slide at the fall speed otherwise)
  FLOOR = 15,   -- the floor rising one row (board and piece)
  HANDOFF = 6,  -- a lock without a hard drop: what was left of the piece's slides
}

frame.FX = {
  VANISH_HOLD = view.VANISH_HOLD, -- part of the clearing phase a cleared gem keeps its size
  ROLL = 250 / 60,                -- points per tick the shown score rolls up
  -- particles: per cleared cell, RATE per tick over the clearing phase (a colourless cell:
  -- every other colour, for a sixth of it each); gem units and ticks
  RATE = 1.25, LIFE = 72, LIFE_SPREAD = 36, SPEED = 0.5, SPEED_SPREAD = 0.133,
  GRAVITY = 77 / 3600, SPREAD = math.pi / 16, SPIN = 2 / 60, SPIN_SPREAD = 3 / 60,
  SHAKE_PER_CELL = 6, SHAKE_MAX = 240,  -- ticks of shake per cleared cell, at most
  THUNDER_RISE = 3, THUNDER_FALL = 15,
  OSD_IN = 0.75, OSD_HOLD = 2.25, OSD_OUT = 0.75, OSD_THUNDER = 0.25, -- seconds
  INFO_LIGHT = 4,                 -- seconds the newest info line flashes
  BLINK = 2,                      -- ticks on, ticks off of an overlapping piece
}

local MOTION, FX = frame.MOTION, frame.FX
local handoffOffset
local OSD_TOTAL = FX.OSD_IN + FX.OSD_HOLD + FX.OSD_OUT
local EMPTY = {}

-- integer hash of up to four integers, in [0, 1). Exact in doubles (no bit library needed).
-- Each input goes through a MINSTD step and a modular squaring (non-linear), so neighbouring
-- inputs (particle j and j + 1) do not give values in arithmetic progression.
local P = 2147483647
local function mulmod(x, y) -- x * y mod P, exact (y split in 16 bit halves)
  local hi, lo = floor(y / 65536), y % 65536
  return ((x * hi) % P * 65536 + x * lo) % P
end
local function mix(h)
  h = (h * 48271) % P
  return (mulmod(h, h + 3) + 1013904223) % P
end
function frame.hash(a, b, c, d)
  local h = mix(a % P + 12345)
  h = mix((h + (b or 0)) % P)
  h = mix((h + (c or 0)) % P)
  h = mix((h + (d or 0)) % P)
  return mix(h) / P
end
local hash = frame.hash

-- easing, p in [0, 1]
local function clamp01(p) if p < 0 then return 0 elseif p > 1 then return 1 end return p end
local EASE = {
  linear = function(p) return p end,
  outQuad = function(p) return 1 - (1 - p) * (1 - p) end,
  inQuad = function(p) return p * p end,
  smooth = function(p) return p * p * (3 - 2 * p) end,
}
frame.EASE = EASE
local function outBounce(p)
  if p < 1 / 2.75 then return 7.5625 * p * p
  elseif p < 2 / 2.75 then p = p - 1.5 / 2.75; return 7.5625 * p * p + 0.75
  elseif p < 2.5 / 2.75 then p = p - 2.25 / 2.75; return 7.5625 * p * p + 0.9375
  end
  p = p - 2.625 / 2.75
  return 7.5625 * p * p + 0.984375
end
local function inOutBack(p)
  local s = 1.70158 * 1.525
  p = p * 2
  if p < 1 then return 0.5 * (p * p * ((s + 1) * p - s)) end
  p = p - 2
  return 0.5 * (p * p * ((s + 1) * p + s) + 2)
end

------------------------------------------------------------------------------------------------
-- the cache

local function reset(c)
  c.tl, c.rev, c.filled = nil, nil, -1
  c.ev, c.evTicks = {}, {}
  c.target, c.roll = {}, {}
  c.msgTick, c.msgText, c.msgHigh, c.hiIdx = {}, {}, {}, {}
  c.hiCount, c.osdF, c.osdP, c.osdThunder, c.stripes = {}, {}, {}, {}, {}
  c.states, c.stateTicks = {}, {}
end

function frame.new()
  local c = {}
  reset(c)
  return c
end

local STATES = 6 -- recent states kept

local function stateAt(c, tl, k)
  local s = c.states[k]
  if s then return s end
  s = timeline.at(tl, k)
  c.states[k] = s
  local ticks = c.stateTicks
  ticks[#ticks + 1] = k
  if #ticks > STATES then
    c.states[table.remove(ticks, 1)] = nil
  end
  return s
end

-- forget everything about ticks after t
local function cut(c, t)
  if c.filled <= t then return end
  for k = t + 1, c.filled do
    c.ev[k], c.target[k], c.roll[k] = nil, nil, nil
    c.hiCount[k], c.osdF[k], c.osdP[k], c.osdThunder[k], c.stripes[k] = nil, nil, nil, nil, nil
  end
  local ticks = c.evTicks
  while #ticks > 0 and ticks[#ticks] > t do ticks[#ticks] = nil end
  while #c.msgTick > 0 and c.msgTick[#c.msgTick] > t do
    local i = #c.msgTick
    if c.msgHigh[i] then c.hiIdx[#c.hiIdx] = nil end
    c.msgTick[i], c.msgText[i], c.msgHigh[i] = nil, nil, nil
  end
  local keep = {}
  for _, k in ipairs(c.stateTicks) do
    if k <= t then keep[#keep + 1] = k else c.states[k] = nil end
  end
  c.stateTicks = keep
  c.filled = t
end

local function sync(c, tl)
  if c.tl ~= tl then
    reset(c)
    c.tl, c.rev = tl, timeline.revision(tl)
    return
  end
  local r = timeline.revision(tl)
  if r ~= c.rev then
    local t = timeline.cutSince(tl, c.rev)
    if t then cut(c, t) end
    c.rev = r
  end
end

local function message(c, k, text, high)
  local i = #c.msgTick + 1
  c.msgTick[i], c.msgText[i], c.msgHigh[i] = k, text, high and true or false
  if high then c.hiIdx[#c.hiIdx + 1] = i end
end

local function free(b, x, y) return board.isFree(b, x, y) end

-- the first index i of the sorted array a with a[i] >= v (#a + 1 when none)
local function lowerBound(a, v)
  local lo, hi = 1, #a + 1
  while lo < hi do
    local mid = floor((lo + hi) / 2)
    if a[mid] < v then lo = mid + 1 else hi = mid end
  end
  return lo
end

-- calls fn(k, records) for every tick k with records, from <= k <= to, in order
local function eachTick(c, from, to, fn)
  local ticks = c.evTicks
  for i = lowerBound(ticks, from), #ticks do
    local k = ticks[i]
    if k > to then break end
    fn(k, c.ev[k])
  end
end

-- the drawn offset of the piece that spawned at tick from, at time T, from its moves up to n.
local function pieceOffset(c, from, n, T, noFloor)
  local ox, oy = 0, 0
  local lo = max(from + 1, n - c.maxMove)
  local elbows, xElbows, lands
  eachTick(c, lo, n, function(_, recs)
    for _, r in ipairs(recs) do
      if r.lands then
        lands = lands or {}
        lands[#lands + 1] = r
      end
      -- (once its first half is over an elbow keeps the slides it finished at 0)
      if r.t == "move" and r.elbow then
        elbows = elbows or {}
        elbows[#elbows + 1] = r
      end
      if r.t == "move" and r.xElbow then
        xElbows = xElbows or {}
        xElbows[#xElbows + 1] = r
      end
    end
  end)
  eachTick(c, lo, n, function(k, recs)
    for _, r in ipairs(recs) do
      if r.t == "move" and not (noFloor and r.cause == "floor") then
        local p = (T - k) / r.dur
        if p < 1 then
          if r.dx ~= 0 then
            local q
            if r.elbow then q = clamp01((p - 0.5) * 2) else q = clamp01(p) end
            local rem = 1 - EASE.outQuad(q)
            if xElbows then
              for _, e in ipairs(xElbows) do
                if e.k >= k then rem = rem * (1 - EASE.outQuad(clamp01((T - e.k) / (e.dur / 2)))) end
              end
            end
            ox = ox - r.dx * rem
          else
            local q = clamp01(p)
            if r.xElbow then q = clamp01((p - 0.5) * 2) end
            local rem = 1 - EASE[r.ease](q)
            -- (the floor's push is the board's rise: it is never cut short)
            if elbows and r.dy > 0 then
              for _, e in ipairs(elbows) do
                if e.k >= k then rem = rem * (1 - EASE.outQuad(clamp01((T - e.k) / (e.dur / 2)))) end
              end
            end
            if lands and r.cause ~= "floor" then
              for _, L in ipairs(lands) do
                if L.k > k then rem = rem * (1 - clamp01((T - L.k) / MOTION.LAND)) end
              end
            end
            oy = oy - r.dy * rem
          end
        end
      end
    end
  end)
  return ox, oy
end

-- the offset of a lock's gems from their cells at time T (the hand-off of the piece's slides)
function handoffOffset(L, T)
  local t = T - L.k0
  local x, y = 0, 0
  if L.h1 > 0 then
    if L.ox ~= 0 and L.oy ~= 0 then
      -- sideways first, then down: the order of the sim's sub-steps, never through a corner
      local h = L.h1 / 2
      x = L.ox * (1 - EASE.outQuad(clamp01(t / h)))
      y = L.oy * (1 - EASE.outQuad(clamp01((t - h) / h)))
    else
      local r = 1 - EASE.outQuad(clamp01(t / L.h1))
      x, y = L.ox * r, L.oy * r
    end
  end
  if L.hd > 0 then y = y - L.dyHard * (1 - EASE.inQuad(clamp01((t - L.h1) / L.hd))) end
  return x, y
end

local function init(c, tl)
  local st = stateAt(c, tl, 0)
  local cfg = st.config
  c.config, c.level, c.w, c.h = cfg, st.level, st.board.w, st.board.h
  c.maxMove = max(cfg.fallTicks, MOTION.SIDE, MOTION.SOFT, MOTION.HARD, MOTION.FLOOR)
  c.window = cfg.clearTicks + max(FX.SHAKE_MAX, FX.LIFE + FX.LIFE_SPREAD, cfg.settleTicks, MOTION.FLOOR,
                                  MOTION.HARD, MOTION.HANDOFF, FX.THUNDER_RISE + FX.THUNDER_FALL) + 1
  c.target[0] = st.score.score
  c.roll[0] = st.score.score
  local selected = board.selectedCount(st.board)
  if selected > 0 then message(c, 0, selected .. " selected gems left.", false) end
  c.hiCount[0] = #c.hiIdx
  c.osdF[0], c.osdP[0], c.stripes[0] = 1, 0, false
end

-- one step of the big message queue: front f (an index into the high messages), its progress
-- p (seconds), count high messages born so far; the time of a thunder crossing, if any, as a
-- fraction of the step.
local function osdStep(f, p, count, dt)
  if f > count then return f, p, nil end
  local q = count - f + 1
  local adv = (q > 1 and q * 2 or 1) * dt / 60
  local p1 = p + adv
  local thunder
  if p < FX.OSD_THUNDER and p1 >= FX.OSD_THUNDER then thunder = (FX.OSD_THUNDER - p) / adv * dt end
  if p1 >= OSD_TOTAL then
    if dt >= 1 then return f + 1, 0, thunder end
    return f, OSD_TOTAL, thunder
  end
  return f, p1, thunder
end

local function fillTick(c, tl, k)
  local cfg = c.config
  local events = timeline.events(tl, k)
  local st
  local function S()
    st = st or stateAt(c, tl, k)
    return st
  end
  local recs = {}
  local locked, over, scored = nil, false, false
  for _, e in ipairs(events) do
    if e.type == "locked" then locked = e; scored = true end
    if e.type == "over" then over = true end
    if e.type == "cleared" then scored = true end
    if e.type == "moved" and e.cause == "soft" then scored = true end
  end

  -- where the piece was after each move (walking back from where it ended the tick)
  local px, py
  if locked then px, py = locked.x, locked.y
  elseif not over and S().piece then px, py = st.piece.x, st.piece.y end
  local pos = {}
  if px then
    for i = #events, 1, -1 do
      local e = events[i]
      if e.type == "moved" then
        pos[i] = { px, py }
        px, py = px - e.dx, py - e.dy
      end
    end
  end

  for i, e in ipairs(events) do
    local t = e.type
    if t == "spawned" then
      recs[#recs + 1] = { t = "spawn", k = k }
    elseif t == "moved" then
      local r = { t = "move", k = k, dx = e.dx, dy = e.dy, cause = e.cause, ev = i }
      local landed = locked ~= nil
      if not landed and pos[i] then landed = not free(S().board, pos[i][1], pos[i][2] + 3) end
      -- a move that lands the piece ends the vertical slides still running within LAND ticks
      if landed then r.lands = true end
      if e.cause == "fall" then
        r.dur, r.ease = landed and min(cfg.fallTicks, MOTION.LAND) or cfg.fallTicks, "linear"
      elseif e.cause == "soft" then r.dur, r.ease = MOTION.SOFT, "linear"
      elseif e.cause == "hard" then r.dur, r.ease = MOTION.HARD, "inQuad"
      elseif e.cause == "floor" then r.dur, r.ease = MOTION.FLOOR, "smooth"
      else
        r.dur, r.ease = MOTION.SIDE, "outQuad"
        if not locked and pos[i] and S().piece then
          -- the rows above where the piece ends the tick, in the column this move took it to
          local b, x, y = st.board, pos[i][1], st.piece.y
          for dy = 1, 2 do
            if y - dy >= 1 and not free(b, x, y - dy) then r.elbow = true end
          end
        end
      end
      recs[#recs + 1] = r
    elseif t == "rotated" then
      recs[#recs + 1] = { t = "rot", k = k, dir = e.dir }
    elseif t == "locked" then
      recs[#recs + 1] = { t = "lock", k = k, x = e.x, y = e.y, hard = e.hard,
                          cells = { e.cells[1], e.cells[2], e.cells[3] } }
    elseif t == "cleared" then
      local r = { t = "clear", k = k, round = e.round, cells = {}, burn = false }
      local after = board.selectedCount(S().board)
      local before = after
      for _, x in ipairs(e.result.cleared) do
        r.cells[#r.cells + 1] = { x = x.x, y = x.y, before = x.before, after = x.after }
        if cell.kind(x.before) == "burn" then r.burn = true end
        if cell.selected(x.before) and not cell.selected(x.after) then before = before + 1 end
      end
      local msgs, effects = scoreKeeper.messagesFor(e.result, c.level.mins, st.score.combo,
                                                    st.score.levelMatches, before, after)
      r.stripes = effects.stripes
      for _, m in ipairs(msgs) do message(c, k, m.text, m.high) end
      recs[#recs + 1] = r
    elseif t == "fell" then
      local moves = {}
      for _, m in ipairs(e.moves) do moves[#moves + 1] = { x = m.x, from = m.from, to = m.to } end
      recs[#recs + 1] = { t = "fell", k = k, moves = moves }
    elseif t == "floorRose" then
      -- (the board rising under a piece it did not push lands it, as a move would)
      local r = { t = "rise", k = k }
      local p = S().piece
      if p and not locked and free(S().board, p.x, p.y + 2) and not free(S().board, p.x, p.y + 3) then r.lands = true end
      recs[#recs + 1] = r
    elseif t == "won" then
      message(c, k, "You Won!", true)
      recs[#recs + 1] = { t = "won", k = k }
    elseif t == "over" then
      message(c, k, "Game Over!", true)
      recs[#recs + 1] = { t = "over", k = k, reason = e.reason }
    end
  end

  if #recs > 0 then
    c.ev[k] = recs
    c.evTicks[#c.evTicks + 1] = k
  else
    c.ev[k] = false
  end

  -- a move down while a sideways slide still runs, next to a gem in the column the piece left
  -- (it would be drawn through its corner): the sideways slide finishes in the first half of
  -- the move down, which waits for it
  if not locked and not over and S().piece then
    local spawned = timeline.spawnTick(tl, st.pieces)
    for i, e in ipairs(events) do
      if e.type == "moved" and e.dy > 0 and pos[i] then
        local ox = pieceOffset(c, spawned, k, k)
        if ox ~= 0 then
          -- (every column the drawn piece still overlaps: two sideways slides may run)
          local x = pos[i][1]
          local lo, hi
          if ox < 0 then lo, hi = floor(x + ox), x - 1 else lo, hi = x + 1, math.ceil(x + ox) end
          for from = max(1, lo), min(c.w, hi) do
            for dy = 0, 2 do
              if not free(st.board, from, pos[i][2] + dy) then
                for _, r in ipairs(recs) do if r.t == "move" and r.ev == i then r.xElbow = true end end
              end
            end
          end
        end
      end
    end
  end

  -- a lock: the locked gems take over what is left of the piece's offset (computed now that
  -- this tick's moves are recorded). A piece that was still waiting for the gems of the lock
  -- before it (it spawned on that lock's tick: a hard drop right after a hard drop) was never
  -- drawn: its gems appear on that lock's slide, keeping the distance between the cells (above
  -- them, or beside them), so they never cross.
  for _, r in ipairs(recs) do
    if r.t == "lock" then
      local piece = timeline.pieceAt(tl, k - 1)
      local spawned = timeline.spawnTick(tl, piece)
      -- (without the floor's push: the locked gems go on rising with the board, see riseOffset)
      local ox, oy = pieceOffset(c, spawned, k, k, true)
      r.pushedBy = {}
      eachTick(c, max(spawned + 1, k - MOTION.FLOOR + 1), k, function(mk, mrecs)
        for _, m in ipairs(mrecs) do if m.t == "move" and m.cause == "floor" then r.pushedBy[mk] = true end end
      end)
      local dyHard = 0
      if r.hard then
        for _, m in ipairs(recs) do if m.t == "move" and m.cause == "hard" then dyHard = m.dy end end
      end
      -- phase 1: the sideways and leftover offsets; phase 2: the hard drop's streak
      r.ox, r.oy, r.dyHard = ox, oy + dyHard, dyHard
      if r.hard then
        -- (a slide nearly done takes as much less)
        r.h1 = MOTION.SIDE * min(1, max(math.abs(r.ox), math.abs(r.oy)))
        r.hd = dyHard ~= 0 and MOTION.HARD or 0
      else
        r.h1, r.hd = (r.ox ~= 0 or r.oy ~= 0) and MOTION.HANDOFF or 0, 0
      end
      local span, most = r.h1 + r.hd, max(1, cfg.clearTicks)
      if span > most then r.h1, r.hd = r.h1 * most / span, r.hd * most / span end
      r.k0, r.span = k, r.h1 + r.hd
      -- a lock still sliding in this column: this one's drop waits for it to land (its gems would
      -- cross the other one's corner or catch up with them)
      eachTick(c, k - MOTION.SIDE - MOTION.HARD - MOTION.HANDOFF, k - 1, function(_, lrecs)
        for _, L in ipairs(lrecs) do
          if L.t == "lock" and L.span and L.x == r.x and k < L.k0 + L.span then
            r.k0 = max(r.k0, L.k0 + L.span)
          end
        end
      end)
      -- (any lock still sliding where the piece is: the piece waited for it, see the frame)
      eachTick(c, k - 2 * (MOTION.SIDE + MOTION.HARD + MOTION.HANDOFF), k - 1, function(_, lrecs)
        for _, L in ipairs(lrecs) do
          if L.t == "lock" and k - L.k0 < L.span then
            local gx, gy = handoffOffset(L, k)
            gx, gy = gx + L.x, gy + L.y
            local x, y = r.x + ox, r.y + oy
            if math.abs(gx - x) < 1 and gy + 3 > y and gy < y + 3 then
              r.k0, r.h1, r.hd, r.span, r.follows = L.k0, L.h1, L.hd, L.span, L.k
              r.ox, r.oy, r.dyHard = L.ox, L.oy, L.dyHard -- the same path, where its cells are from L's
            end
          end
        end
      end)
    end
  end

  c.target[k] = scored and S().score.score or c.target[k - 1]
  c.roll[k] = min(c.target[k], c.roll[k - 1] + FX.ROLL)

  local f, p, thunder = osdStep(c.osdF[k - 1], c.osdP[k - 1], c.hiCount[k - 1], 1)
  c.hiCount[k] = #c.hiIdx
  c.osdF[k], c.osdP[k] = f, p
  if thunder then c.osdThunder[k] = k - 1 + thunder end
  local stripes = c.stripes[k - 1]
  for _, r in ipairs(recs) do if r.t == "clear" and r.stripes then stripes = true end end
  c.stripes[k] = stripes and f <= c.hiCount[k]
end

local function fill(c, tl, upto)
  for k = c.filled + 1, upto do
    if k == 0 then init(c, tl) else fillTick(c, tl, k) end
    c.filled = k
  end
end

------------------------------------------------------------------------------------------------
-- the big messages at T: front, progress, count, and the thunder times after tick n

local function osdAt(c, n, T, head, final)
  local f, p, count = c.osdF[n], c.osdP[n], c.hiCount[n]
  local thunders = {}
  local t, left = n, T - n
  if not final or n < head then left = min(left, 1) end
  while left >= 1 and f <= count do
    local th
    f, p, th = osdStep(f, p, count, 1)
    if th then thunders[#thunders + 1] = t + th end
    t, left = t + 1, left - 1
  end
  if left > 0 and f <= count then
    local th
    f, p, th = osdStep(f, p, count, left)
    if th then thunders[#thunders + 1] = t + th end
  end
  return f, p, count, thunders
end

local function osdPos(p)
  if p < FX.OSD_IN then return -1 + outBounce(p / FX.OSD_IN) end
  if p < FX.OSD_IN + FX.OSD_HOLD then return 0 end
  return inOutBack(clamp01((p - FX.OSD_IN - FX.OSD_HOLD) / FX.OSD_OUT))
end

local function thunderAlpha(age, T)
  local b
  if age < FX.THUNDER_RISE then b = EASE.outQuad(age / FX.THUNDER_RISE)
  else b = 1 - (age - FX.THUNDER_RISE) / FX.THUNDER_FALL end
  if b <= 0 then return 0 end
  if b > 212 / 255 then return (0.5 + hash(floor(T), 17) * (b - 0.5) / 10) / 1.5 end
  return b / 1.5
end

------------------------------------------------------------------------------------------------
-- the frame

-- whether the cell at (x, y) at tick time was put there by a lock at a tick in [since, time]

function frame.at(c, tl, T, o)
  o = o or EMPTY
  sync(c, tl)
  if T < 0 then T = 0 end
  local head = timeline.head(tl)
  local n = floor(T)
  if n > head then n = head end
  fill(c, tl, n)
  local st = stateAt(c, tl, n)
  local cfg, b = c.config, st.board
  local hidden = o.hidden or 0
  local final = st.phase == "won" or st.phase == "over"

  -- the records of the window before T
  local clears, fells, rises, locks = {}, {}, {}, {}
  eachTick(c, n - c.window, n, function(_, recs)
    for _, r in ipairs(recs) do
      if r.t == "clear" then clears[#clears + 1] = r
      elseif r.t == "fell" and T - r.k < cfg.settleTicks then fells[#fells + 1] = r
      elseif r.t == "rise" and T - r.k < MOTION.FLOOR then rises[#rises + 1] = r
      elseif r.t == "lock" and T - r.k < c.maxMove + MOTION.FLOOR then locks[#locks + 1] = r end
    end
  end)

  -- slides of board cells: falls after a clear, the hand-off of a lock
  local falling, handoff = {}, {}
  for _, f in ipairs(fells) do
    local p = clamp01((T - f.k) / cfg.settleTicks)
    for _, m in ipairs(f.moves) do falling[(m.to - 1) * b.w + m.x] = m.from + (m.to - m.from) * p * p end
  end
  for _, L in ipairs(locks) do
    if L.span and T - L.k0 < L.span then
      local hx, hy = handoffOffset(L, T)
      local shift = 0
      for _, r in ipairs(rises) do if r.k > L.k then shift = shift + 1 end end
      for i = 1, 3 do
        handoff[(L.y + i - 2 - shift) * b.w + L.x] = { hx, hy, L.cells[i], L.k }
      end
    end
  end
  -- a locked gem cleared at once but staying (its count goes down) slides on as what it became
  for _, C in ipairs(clears) do
    for _, e in ipairs(C.cells) do
      local h = handoff[(e.y - 1) * b.w + e.x]
      if h and h[3] == e.before and e.after ~= cell.HOLE then h.after = e.after end
    end
  end
  -- the floor rising: cells that were on the board before the rise slide up from a row below.
  -- The gems locked since a rise are not part of its slide: they are followed (fresh[r], by
  -- where they are at n) through the falls, the clears and the later rises.
  local fresh, clearFresh = {}, {}
  for ri, r in ipairs(rises) do
    local S = {}
    fresh[ri] = S
    eachTick(c, r.k, n, function(_, recs)
      for _, q in ipairs(recs) do
        if q.t == "rise" and q ~= r then
          local S2 = {}
          for key in pairs(S) do if key > b.w then S2[key - b.w] = true end end
          S = S2
          fresh[ri] = S
        elseif q.t == "lock" and not (q.pushedBy and q.pushedBy[r.k]) then
          for i = 0, 2 do S[(q.y + i - 1) * b.w + q.x] = true end
        elseif q.t == "clear" then
          for i, e in ipairs(q.cells) do
            local key = (e.y - 1) * b.w + e.x
            if S[key] then
              clearFresh[q] = clearFresh[q] or {}
              clearFresh[q][i] = clearFresh[q][i] or {}
              clearFresh[q][i][ri] = true
              if e.after == cell.HOLE then S[key] = nil end
            end
          end
        elseif q.t == "fell" then
          local moved = {}
          for _, m in ipairs(q.moves) do
            local key = (m.from - 1) * b.w + m.x
            if S[key] then moved[#moved + 1] = (m.to - 1) * b.w + m.x; S[key] = nil end
          end
          for _, key in ipairs(moved) do S[key] = true end
        end
      end
    end)
  end
  local function riseOffset(i)
    local off = 0
    for ri, r in ipairs(rises) do
      if not fresh[ri][i] then off = off + 1 - EASE.smooth(clamp01((T - r.k) / MOTION.FLOOR)) end
    end
    return off
  end
  local function clearRiseOffset(C, ci)
    local off = 0
    local f = clearFresh[C] and clearFresh[C][ci]
    for ri, r in ipairs(rises) do
      if r.k <= C.k and not (f and f[ri]) then off = off + 1 - EASE.smooth(clamp01((T - r.k) / MOTION.FLOOR)) end
    end
    return off
  end

  local gems = {}
  for y = hidden + 1, b.h do
    for x = 1, b.w do
      local i = (y - 1) * b.w + x
      local v = b[i]
      if v ~= cell.HOLE then
        local yy, src, xx = y, "board", x
        if falling[i] then yy, src = falling[i], "falling" end
        if #rises > 0 then yy = yy + riseOffset(i) end
        local h = handoff[i]
        if h and (h[3] == v or h.after == v) then xx, yy = xx + h[1], yy + h[2] end
        gems[#gems + 1] = { source = src, cell = v, x = xx, y = yy, scale = 1, col = x, row = y }
      end
    end
  end

  -- cleared cells going away
  for _, C in ipairs(clears) do
    if T - C.k < cfg.clearTicks then
      local p = clamp01((T - C.k) / cfg.clearTicks)
      for ci, e in ipairs(C.cells) do
        local xx, yy = e.x, e.y
        if #rises > 0 then yy = yy + clearRiseOffset(C, ci) end
        local h = handoff[(e.y - 1) * b.w + e.x]
        if h and h[3] == e.before then xx, yy = xx + h[1], yy + h[2] end
        local item = { cell = e.before, x = xx, y = yy, p = p, hidden = e.y <= hidden or nil }
        if cell.kind(e.before) == "wild" then
          item.highlight = 1 + floor(hash(floor(T), e.x, e.y) * (o.colors or 6))
        else
          item.highlight = cell.color(e.before)
        end
        if e.after ~= cell.HOLE then
          item.source = "flash"
        else
          item.source = "vanishing"
          item.scale = 1
          if p > FX.VANISH_HOLD then item.scale = 1 - (p - FX.VANISH_HOLD) / (1 - FX.VANISH_HOLD) end
        end
        gems[#gems + 1] = item
      end
    end
  end

  -- the piece. Right after a spawn it waits (is not drawn) while the gems of the lock of the same
  -- tick are still sliding through where it is (a hard drop from the top streaks down from
  -- there).
  local piece, ghost
  local p = st.piece
  if p then
    local spawned = timeline.spawnTick(tl, st.pieces)
    local ox, oy = pieceOffset(c, spawned, n, T)
    local x, y = p.x + ox, p.y + oy
    local waiting = false
    for _, L in ipairs(locks) do
      if L.span and T - L.k0 < L.span then
        local gx, gy = handoffOffset(L, T)
        gx, gy = gx + L.x, gy + L.y
        if math.abs(gx - x) < 1 and gy + 3 > y and gy < y + 3 then waiting = true end
      end
    end
    if not waiting then
      local blink = not view.pieceFits(st)
      local blinkOn = floor(T / FX.BLINK) % 2 == 0
      piece = { x = x, y = y, blink = blink, blinkOn = blinkOn }
      -- where it would come to rest if dropped now: its column's landing row (lifted with the
      -- board while the floor rises), in the column it is drawn in
      if not blink then
        local gy = p.y
        while free(b, p.x, gy + 3) do gy = gy + 1 end
        local lift = 0
        for _, r in ipairs(rises) do lift = lift + 1 - EASE.smooth(clamp01((T - r.k) / MOTION.FLOOR)) end
        ghost = { x = x, y = gy + lift }
      end
      for i = 1, 3 do
        gems[#gems + 1] = { source = "piece", cell = p.cells[i], x = x, y = y + i - 1, scale = 1,
                            blink = blink, blinkOn = blinkOn, slot = i }
      end
    end
  end

  -- particles, the shake and the thunder of the clears
  local px, py, psize, pangle, palpha, pcolor, pid = {}, {}, {}, {}, {}, {}, {}
  local np = 0
  local shake, thunder = 0, 0
  local colors = o.colors or 6
  local particleAge = cfg.clearTicks + FX.LIFE + FX.LIFE_SPREAD
  for _, C in ipairs(clears) do
    local e = C.k + cfg.clearTicks -- the clearing phase ends: the crash, the shake
    if T >= e then
      local dur = min(FX.SHAKE_MAX, #C.cells * FX.SHAKE_PER_CELL)
      if dur > 0 then shake = shake + max(0, 1 - (T - e) / dur) end
      if C.burn then thunder = max(thunder, thunderAlpha(T - e, T)) end
    end
    for ci, e2 in ipairs(C.cells) do
      if e2.y > hidden and T - C.k < particleAge then
        local color = cell.color(e2.before)
        local first, last, step, dur = color, color, 1, cfg.clearTicks
        if color == 0 then
          first = 1 + floor(hash(C.k, e2.x, e2.y) * 2)
          last, step, dur = colors, 2, cfg.clearTicks / colors
        end
        local count = floor(FX.RATE * dur)
        for col = first, last, step do
          for j = 0, count - 1 do
            local born = C.k + j / FX.RATE
            local age = T - born
            if age >= 0 then
              local h1 = hash(C.k, ci, col, j)
              local life = FX.LIFE + FX.LIFE_SPREAD * h1
              if age < life then
                local h2 = hash(C.k, ci, col, j + 7777)
                local h3 = hash(C.k, ci, col, j + 15551)
                local angle = -math.pi / 2 + (2 * h2 - 1) * FX.SPREAD
                local speed = FX.SPEED + FX.SPEED_SPREAD * h3
                np = np + 1
                px[np] = e2.x - 0.5 + math.cos(angle) * speed * age
                py[np] = e2.y - 0.5 + math.sin(angle) * speed * age + 0.5 * FX.GRAVITY * age * age
                psize[np] = 0.25 + 0.25 * age / (120 + 120 * h1)
                pangle[np] = (FX.SPIN + FX.SPIN_SPREAD * h2) * age
                palpha[np] = min(1, (life - age) / (0.2 * life))
                pcolor[np] = col
                pid[np] = ((C.k * 256 + ci) * 8 + col) * 64 + j
              end
            end
          end
        end
      end
    end
  end
  local shakeX, shakeY = 0, 0
  if shake > 0 then
    shake = min(1, shake)
    shakeX = shake * (2 * hash(floor(T), 11) - 1)
    shakeY = shake * (2 * hash(floor(T), 13) - 1)
  end

  -- the big messages, and the thunder each brings
  local f, op, count, later = osdAt(c, n, T, head, final)
  for k = max(1, n - FX.THUNDER_RISE - FX.THUNDER_FALL - 1), n do
    local t = c.osdThunder[k]
    if t and t <= T then thunder = max(thunder, thunderAlpha(T - t, T)) end
  end
  for _, t in ipairs(later) do thunder = max(thunder, thunderAlpha(T - t, T)) end
  local osd
  if f <= count then osd = { text = c.msgText[c.hiIdx[f]], pos = osdPos(op) } end

  -- the info window: the newest lines up to n, the notes merged in
  local lines, lineTicks = {}, {}
  local want = o.infoLines or 7
  local i = lowerBound(c.msgTick, n + 1) - 1
  local notes = o.notes or EMPTY
  local j = #notes
  while j > 0 and notes[j].tick > n do j = j - 1 end
  local picked = {}
  while #picked < want and (i > 0 or j > 0) do
    if j > 0 and (i == 0 or notes[j].tick >= c.msgTick[i]) then
      picked[#picked + 1] = { notes[j].text, notes[j].tick }
      j = j - 1
    else
      picked[#picked + 1] = { c.msgText[i], c.msgTick[i] }
      i = i - 1
    end
  end
  for k = #picked, 1, -1 do
    lines[#lines + 1] = picked[k][1]
    lineTicks[#lineTicks + 1] = picked[k][2]
  end
  local light = 0.5
  if #lineTicks > 0 then
    local age = (T - lineTicks[#lineTicks]) / 60
    if age < FX.INFO_LIGHT then light = 0.75 + 0.25 * math.cos(2 * math.pi * age / 0.2) end
  end

  -- the score rolls up; the timer runs down within a tick
  local base = o.baseScore or 0
  local target = c.target[n]
  local rolled = c.roll[n] + (T - n) * FX.ROLL
  local shown = min(target, rolled)
  local timer
  if c.level.timer and st.countdown then
    local cd = st.countdown
    if st.phase == "falling" and not final then cd = cd - min(1, T - n) * c.level.countDownSpeed end
    timer = view.countdownDisplay(max(0, cd), cfg.countdownStart, o.maxTime or 110)
  end

  local indicator
  local rate = o.rate or 1
  if o.rewinding or rate ~= 1 then indicator = { rate = rate, rewinding = o.rewinding or rate < 0 } end

  return {
    T = T, tick = n, phase = st.phase,
    gems = gems, piece = piece, ghost = ghost,
    particles = { n = np, x = px, y = py, size = psize, angle = pangle, alpha = palpha, color = pcolor, id = pid },
    shake = { x = shakeX, y = shakeY, level = shake }, thunder = thunder,
    osd = osd,
    info = { lines = lines, light = light },
    score = { shown = math.ceil(base + shown), target = base + target, rolling = rolled < target },
    timer = timer,
    next = { st.next[1], st.next[2], st.next[3] },
    danger = view.danger(b, o.columnHeight or 3),
    stats = view.colorStats(b, colors),
    stripes = (c.stripes[n] and osd ~= nil) or false,
    indicator = indicator,
  }
end

-- the sounds of (T0, T1]: the events of its ticks, the ends of clearing phases, the thunders.
function frame.cues(c, tl, T0, T1, o)
  local out = {}
  if T1 <= T0 then return out end
  sync(c, tl)
  local head = timeline.head(tl)
  local n1 = min(floor(T1), head)
  if n1 < 0 then return out end
  fill(c, tl, n1)
  local cfg = c.config
  local timed = {}
  local function cue(t, name, pitch, volume) timed[#timed + 1] = { t, #timed, { name = name, pitch = pitch or 1, volume = volume or 1 } } end
  eachTick(c, floor(T0) - cfg.clearTicks, n1, function(k, recs)
    for _, r in ipairs(recs) do
      if k > T0 and k <= T1 then
        if r.t == "move" and r.cause == "input" then cue(k, "rotate", r.dx < 0 and 2.1 or 2.2)
        elseif r.t == "rot" then cue(k, "rotate", 1.1)
        elseif r.t == "lock" then
          if r.hard then cue(k, "drop", 1.1) end
          cue(k, "drop", 1.5 + 0.5 * hash(k, r.x, r.y))
        elseif r.t == "clear" then
          cue(k, "crackers")
          if r.stripes then cue(k, "shock") end
        elseif r.t == "rise" then cue(k, "floor")
        end
      end
      if r.t == "clear" then
        local e = k + cfg.clearTicks
        if e > T0 and e <= T1 and e <= n1 then
          cue(e, "destroy")
          if r.burn then cue(e, "thunder") end
        end
      end
    end
  end)
  for k = max(1, floor(T0)), n1 do
    local t = c.osdThunder[k]
    if t and t > T0 and t <= T1 then cue(t, "thunder") end
  end
  local st = stateAt(c, tl, n1)
  local _, _, _, later = osdAt(c, n1, T1, head, st.phase == "won" or st.phase == "over")
  for _, t in ipairs(later) do if t > T0 and t <= T1 then cue(t, "thunder") end end
  table.sort(timed, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
  for _, x in ipairs(timed) do out[#out + 1] = x[3] end
  return out
end

return frame
