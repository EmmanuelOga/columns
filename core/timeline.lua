-- core.timeline: a game's whole history. It owns the core.sim state of a game, the inputs of
-- every tick and keyframes, and can give back the exact state and events of any past tick.
-- Pure (no love, no globals, plain data), Lua 5.1, like the rest of core/.
--
--   local tl = timeline.new(level, opts)  the game at tick 0 (sim.new(level, opts)). opts as for
--                                          sim.new, plus keyframeTicks (default 60) and
--                                          cacheBlocks (default 3), see the cost model.
--   timeline.step(tl, input) -> events    one tick at the head: records the input, steps the
--                                          state (sim.step), returns sim.step's events. In the
--                                          final phases ("won", "over") sim.step changes nothing,
--                                          so neither does this: it returns {} and the head
--                                          stays (the head is always state(tl).tick).
--   timeline.head(tl)        -> tick       the current tick
--   timeline.state(tl)       -> state      the live state at the head. Read only by convention:
--                                          it is the timeline's own table, stepped in place (and
--                                          replaced by truncate), so read it through state(tl).
--   timeline.final(tl)       -> boolean    the head is in phase "won" or "over"
--   timeline.at(tl, t)       -> state      the state after tick t, 0 <= t <= head: a fresh,
--                                          independent copy (sim.snapshot), changing it changes
--                                          nothing in the timeline. state.level is the level.
--   timeline.events(tl, t)   -> events     what sim.step returned on tick t, 1 <= t <= head: a
--                                          fresh copy ({} on a tick without events)
--   timeline.input(tl, t)    -> input      the input of tick t, 1 <= t <= head: a fresh table of
--                                          the actions that were true (left, right, rotateUp,
--                                          rotateDown, softDrop, hardDrop)
--   timeline.truncate(tl, t)               makes t the head and forgets every tick after it (the
--                                          player went back to t and plays on from there). The
--                                          live state becomes at(t); its generator state is part
--                                          of it, so the same pieces come again.
--   timeline.revision(tl)    -> r          how many truncates changed the timeline so far (a
--                                          truncate to the head changes nothing and is not counted)
--   timeline.cutSince(tl, r) -> t          the lowest tick the timeline was truncated to since
--                                          revision r, nil when there was none: whoever keeps
--                                          data derived from ticks (a presentation cache) drops
--                                          what it has after t. Ticks up to t never changed.
--
-- Queries (exact, no replay; O(log n) or O(1)):
--   timeline.pieces(tl)          -> n      pieces spawned up to the head (= state(tl).pieces)
--   timeline.spawnTick(tl, n)    -> tick   the tick on which piece n spawned (piece 1: tick 0);
--                                          nil when n is not in 1..pieces(tl)
--   timeline.pieceAt(tl, t)      -> n      the piece number at tick t (= at(t).pieces)
--   timeline.phaseAt(tl, t)      -> phase, from, to   the phase after tick t and the run of ticks
--                                          it belongs to: from = the first tick of that phase,
--                                          to = its last tick up to the head. A clearing or
--                                          settling phase is one round: the next round's
--                                          clearing phase is a new run even when it starts on
--                                          the tick the previous one ends. Falling runs from a
--                                          clear (or tick 0) to the next clear, whatever pieces
--                                          spawned in between (see spawnTick for those).
--
-- Storage (memory is unlimited by the author's decision: the whole level can be rewound to tick
-- 0; measured numbers in tests/core/timeline_test.lua's benchmark and the phase-b report):
--   * inputs: a bit mask per tick, stored as one character per tick in a string per block
--     (K bytes per block) once the block is complete, in a small array before;
--   * keyframes: the state packed into a string (core.pack, about 0.6 KB) at every tick that is
--     a multiple of keyframeTicks, tick 0 included;
--   * spawn ticks (one number per piece) and phase changes (two values per change);
--   * events are not stored: they are a pure function of the state before the tick and its
--     input, so events(t) replays tick t (from the cached block, see below).
--
-- Cost model. A block b is the ticks b*K .. (b+1)*K (K = keyframeTicks). Materialising it
-- unpacks keyframe b and replays up to K ticks with the recorded inputs, keeping a snapshot of
-- every state and the events of every tick. The last cacheBlocks blocks used are kept (least
-- recently used goes first); a block cached before the head moved on is extended, not redone.
--   * step: one sim.step; every K ticks one pack (~60 us).
--   * at(head): one copy. at(t) with t a multiple of K: one unpack (~40 us).
--   * at(t) or events(t) in a cached block: one copy. Otherwise one block (one unpack, up to K
--     sim.steps and K snapshots, ~2 ms at K = 60) and then one copy.
--   * so scrubbing tick by tick in either direction, any number of ticks per call, costs about
--     one sim.step and two copies per tick on average, and no call replays from a keyframe
--     more than once per block.
--   * truncate(t): one at(t) plus work proportional to the ticks forgotten.
-- Results are always copies, so no caller can corrupt a cached block or a keyframe.

local sim  = require("core.sim")
local pack = require("core.pack")

local timeline = {}

local ACTIONS = { "left", "right", "rotateUp", "rotateDown", "softDrop", "hardDrop" }

local function encodeInput(input)
  if not input then return 0 end
  local mask, bit = 0, 1
  for _, a in ipairs(ACTIONS) do
    if input[a] then mask = mask + bit end
    bit = bit * 2
  end
  return mask
end

-- the inputs of a whole block: one character per tick (the mask plus 48: "0" is no input).
local function packInputs(masks, from, to)
  local chars = {}
  for i = from, to do chars[#chars + 1] = string.char(48 + masks[i]) end
  return table.concat(chars)
end

-- the input mask of tick t (1 <= t <= head).
local function maskAt(tl, t)
  local i = (t - 1) % tl.K + 1        -- position in its block
  local b = (t - i) / tl.K            -- the block holding ticks b*K + 1 .. (b + 1)*K
  local s = tl.inputs[b]
  if s then return string.byte(s, i) - 48 end
  return tl.pending[i]
end

local function decodeInput(mask)
  local input = {}
  if not mask then return input end
  for _, a in ipairs(ACTIONS) do
    if mask % 2 == 1 then input[a] = true end
    mask = (mask - mask % 2) / 2
  end
  return input
end

-- a deep copy of plain data; the level is shared (as sim.snapshot does).
local function copy(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do
    if k == "level" then out[k] = v else out[k] = copy(v) end
  end
  return out
end

local function final(state) return state.phase == "won" or state.phase == "over" end

function timeline.new(level, opts)
  opts = opts or {}
  local state = sim.new(level, { seed = opts.seed, w = opts.w, h = opts.h, config = opts.config })
  local tl = {
    level = level, live = state, head = 0,
    K = opts.keyframeTicks or 60, maxBlocks = opts.cacheBlocks or 3,
    inputs = {}, pending = {}, keyframes = {}, blocks = {},
    spawns = { 0 }, phaseTicks = { 0 }, phaseNames = { state.phase },
    cuts = {}, -- the tick of every truncate, in order
  }
  if tl.K < 1 or tl.K ~= math.floor(tl.K) then error("core.timeline: keyframeTicks must be a positive integer", 2) end
  tl.keyframes[0] = pack.encode(state, "level")
  return tl
end

function timeline.head(tl) return tl.head end
function timeline.state(tl) return tl.live end
function timeline.final(tl) return final(tl.live) end

function timeline.step(tl, input)
  local state = tl.live
  if final(state) then return {} end
  local events = sim.step(state, input)
  local t = state.tick
  tl.head = t
  local pending = tl.pending
  pending[#pending + 1] = encodeInput(input)
  if t % tl.K == 0 then
    local b = t / tl.K
    tl.keyframes[b] = pack.encode(state, "level")
    tl.inputs[b - 1] = packInputs(pending, 1, #pending)
    tl.pending = {}
  end
  local started = false -- a clearing or settling phase started on this tick
  for _, e in ipairs(events) do
    if e.type == "spawned" then tl.spawns[#tl.spawns + 1] = t end
    if e.type == "cleared" or e.type == "fell" then started = true end
  end
  if started or state.phase ~= tl.phaseNames[#tl.phaseNames] then
    tl.phaseTicks[#tl.phaseTicks + 1] = t
    tl.phaseNames[#tl.phaseNames + 1] = state.phase
  end
  return events
end

local function check(tl, t, low)
  if type(t) ~= "number" or t ~= math.floor(t) or t < low or t > tl.head then
    error(string.format("core.timeline: tick %s is not in %d..%d", tostring(t), low, tl.head), 3)
  end
end

local function keyframe(tl, b)
  local state = pack.decode(tl.keyframes[b])
  state.level = tl.level
  return state
end

-- the cached block b covering at least up to tick last (materialised or extended as needed).
local function block(tl, b, last)
  local blocks = tl.blocks
  local found
  for i, blk in ipairs(blocks) do
    if blk.b == b then
      found = blk
      table.remove(blocks, i)
      break
    end
  end
  if not found then
    local first = b * tl.K
    found = { b = b, first = first, last = first, states = {}, events = {}, work = keyframe(tl, b) }
    found.states[first] = copy(found.work)
  end
  table.insert(blocks, 1, found) -- most recently used first
  while #blocks > tl.maxBlocks do blocks[#blocks] = nil end
  if found.last < last then
    local work = found.work or copy(found.states[found.last])
    for t = found.last + 1, last do
      found.events[t] = sim.step(work, decodeInput(maskAt(tl, t)))
      found.states[t] = copy(work)
    end
    found.work, found.last = work, last
  end
  return found
end

function timeline.at(tl, t)
  check(tl, t, 0)
  if t == tl.head then return copy(tl.live) end
  if t % tl.K == 0 then return keyframe(tl, t / tl.K) end
  local b = (t - t % tl.K) / tl.K
  return copy(block(tl, b, t).states[t])
end

function timeline.events(tl, t)
  check(tl, t, 1)
  local b = (t - 1 - (t - 1) % tl.K) / tl.K
  return copy(block(tl, b, t).events[t])
end

function timeline.input(tl, t)
  check(tl, t, 1)
  return decodeInput(maskAt(tl, t))
end

function timeline.truncate(tl, t)
  check(tl, t, 0)
  if t == tl.head then return end
  local live = timeline.at(tl, t)
  local K = tl.K
  local b = (t - t % K) / K -- the block t is in; its first t % K inputs stay, pending
  local pending = {}
  for k = b * K + 1, t do pending[#pending + 1] = maskAt(tl, k) end
  for k = b, (tl.head - tl.head % K) / K do tl.inputs[k] = nil end
  for k = b + 1, (tl.head - tl.head % K) / K do tl.keyframes[k] = nil end
  tl.pending = pending
  local spawns, ticks, names = tl.spawns, tl.phaseTicks, tl.phaseNames
  while spawns[#spawns] > t do spawns[#spawns] = nil end
  while ticks[#ticks] > t do ticks[#ticks] = nil; names[#names] = nil end
  -- cached blocks keep their ticks up to t (those did not change) and forget the rest
  local kept = {}
  for _, blk in ipairs(tl.blocks) do
    if blk.first <= t then
      for k = t + 1, blk.last do blk.states[k] = nil; blk.events[k] = nil end
      if blk.last > t then blk.last, blk.work = t, nil end
      kept[#kept + 1] = blk
    end
  end
  tl.blocks = kept
  tl.live, tl.head = live, t
  tl.cuts[#tl.cuts + 1] = t
end

function timeline.revision(tl) return #tl.cuts end

function timeline.cutSince(tl, r)
  local low
  for i = r + 1, #tl.cuts do
    if not low or tl.cuts[i] < low then low = tl.cuts[i] end
  end
  return low
end

function timeline.pieces(tl) return #tl.spawns end

function timeline.spawnTick(tl, n) return tl.spawns[n] end

-- the last index i of the sorted array a with a[i] <= t (a[1] <= t always holds here).
local function search(a, t)
  local lo, hi = 1, #a
  while lo < hi do
    local mid = math.ceil((lo + hi) / 2)
    if a[mid] <= t then lo = mid else hi = mid - 1 end
  end
  return lo
end

function timeline.pieceAt(tl, t)
  check(tl, t, 0)
  return search(tl.spawns, t)
end

function timeline.phaseAt(tl, t)
  check(tl, t, 0)
  local i = search(tl.phaseTicks, t)
  local to = tl.phaseTicks[i + 1] and tl.phaseTicks[i + 1] - 1 or tl.head
  return tl.phaseNames[i], tl.phaseTicks[i], to
end

return timeline
