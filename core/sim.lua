-- core.sim: the whole game as one state table advanced by one function on a fixed tick.
--
--   sim.new(level, opts)     -> state
--   sim.step(state, input)   -> events          (mutates state; one call == one tick)
--   sim.snapshot(state)      -> snapshot        (independent deep copy, plain data)
--   sim.restore(snapshot)    -> state           (independent copy; the snapshot stays usable)
--
-- Determinism: the state after N steps is a pure function of (level, opts, the N inputs).
-- Everything the simulation needs to continue lives in the state table as plain data
-- (numbers, strings, booleans, tables of those) - no closures, no upvalue state - so a
-- snapshot taken at any tick and replayed with the same inputs gives the same result.
-- level is NOT part of the snapshot: it is immutable configuration; sim keeps a reference
-- in state.level and snapshot/restore carry that reference over without copying it.
--
-- opts = { seed = integer (default 1), w = 9, h = 21, config = { overrides of sim.defaults } }
--
-- sim.defaults (ticks; the caller runs 60 ticks per second):
--   fallTicks      = 45    a falling piece moves down one row every fallTicks ticks
--   lockTicks      = 42    a resting piece locks when it has rested for MORE than lockTicks ticks
--   softLockTicks  = 6     a soft drop on a resting piece adds this much to the rest counter
--   clearTicks     = 30    how long the "clearing" phase lasts
--   settleTicks    = 12    how long the "settling" phase lasts
--   countdownStart = 6600  timer levels: the countdown restarts from here
--
-- level (new format; the level files are ported to it in this phase):
--   mins            = { vert, horz, upDiag, downDiag }   see core.match
--   timer           = boolean, countDownSpeed = number subtracted from the countdown per tick
--   map, legend     = optional ASCII board for core.board.parse (placed at the bottom)
--   newPiece(ctx)   -> { top, middle, bottom } cells. ctx = { index = n (1 for the first
--                      piece), cells = three normal gems of random colours already drawn
--                      from the state's generator, random = function(n) -> 1..n drawing from
--                      the same generator (core.rng.int) }. There is no float form: odds are
--                      integer draws ("one in ten" is random(10) == 1), so no rule depends
--                      on a floating point value.
--                      It must be a pure function of ctx: no upvalue state, no math.random
--                      ("first piece has a wildcard" is ctx.index == 1). Optional; the
--                      default returns ctx.cells.
--   checkObjectives(view) -> true when the level is won. view = { levelMatches, matches,
--                      score, pieces, selectedCount, board }. Must be pure. Optional.
--   Presentation fields (name, message, music, background, number) are ignored here.
--
-- state (read-only for everyone but sim):
--   tick       number of steps taken
--   phase      "falling" | "clearing" | "settling" | "won" | "over"
--   board      core.board
--   piece      { x = x, y = y, cells = { top, middle, bottom } } while falling, else nil.
--              It occupies (x, y), (x, y + 1), (x, y + 2).
--   next       { top, middle, bottom }: the piece that spawns next
--   pieces     how many pieces have been spawned (1 right after sim.new)
--   seed       generator state (core.rng)
--   score      core.score table
--   countdown  timer levels only (nil otherwise)
-- Every number in the state is an integer (tests/support/invariants.lua checks it).
--   level, config
--   plus whatever private counters sim needs (plain data only)
--
-- sim.new: board from level.map (or empty), no gravity applied; the first piece is drawn
-- (three colours, then level.newPiece), then the next one; the piece spawns at
-- x = floor(w / 2 + 0.5) (= ceil(w / 2)), y = 1; tick = 0; phase = "falling".
--
-- input = nil or a table of booleans: left, right, rotateUp, rotateDown, softDrop,
-- hardDrop. Each true value is ONE action on this tick; key repeat is the caller's job.
--
-- One tick: sim.step(state, input) is a fixed sequence of named sub-steps (the functions of
-- sim.steps, below). Phases "won" and "over" are final: step returns {} and changes nothing,
-- tick included. Otherwise tick + 1, then, by phase:
--
--   "falling":
--     1. rotate      2. shift      3. hardDrop  -- true: Lock (hard) and stop here
--     4. softDrop    5. countdown  -- true: the game is over, stop here
--     6. fall        7. rest       -- true: Lock (not hard)
--   "clearing":  clearing -- true: settle -- false: Resolve
--   "settling":  settling -- true: Resolve
--
--   Lock:     lock -- true: Resolve
--   Resolve:  resolve -- false: objectives -- false: spawn
--
-- So a lock, its first resolve round and the next spawn (or the win) happen on the same tick,
-- and so do the end of a clearing phase with nothing to fall, the next round and the spawn.
--
-- The sub-steps (sim.steps.<name>(state, ...)). Each reads and changes only what its contract
-- names, appends its own events to the events array it is given, in the order things happen,
-- and returns what the sequencer needs to continue (nothing unless stated). They are exposed
-- for tests; the game only calls sim.step. "Can move down" means all three cells of the piece
-- one row lower are free (core.board.isFree: inside the board and a hole).
--
--   rotate(state, input, events)       falling. Reads input.rotateUp / rotateDown. rotateUp:
--       cells (a, b, c) -> (b, c, a), then rotateDown: (a, b, c) -> (c, a, b); both apply when
--       both are asked. Changes piece.cells. Events: "rotated" (dir "up", then "down").
--   shift(state, input, events)        falling. Reads input.left / right, piece, board. left is
--       tried first, then right: the piece moves one column when the target column is inside
--       the board and either piece.y == 1 (the top row may slide over anything: the old game's
--       last-chance rule) or the three target cells are free. Changes piece.x. Events:
--       "moved" (cause "input", dx -1 or 1, dy 0) per column moved.
--   hardDrop(state, input, events) -> true when input.hardDrop (the piece must lock now, as a
--       hard lock, and steps 4-7 are skipped), else false and nothing happens. The piece moves
--       down while it can move down. Changes piece.y. Events: "moved" (cause "hard", dy = the
--       distance) only when the piece actually moved (a drop of zero rows emits nothing).
--   softDrop(state, input, events)     falling. Reads input.softDrop. If the piece can move
--       down: y + 1, score.softDrop, fall counter = 0, event "moved" (cause "soft", dy 1);
--       otherwise rest counter += softLockTicks and no event.
--   countdown(state, events) -> true when the game ended. Timer levels only (otherwise
--       nothing, false): countdown -= level.countDownSpeed; when it is <= 0 the floor rises:
--       if any cell of row 1 is not a hole the game is over (phase "over", piece nil, event
--       "over" reason "floor"; returns true); otherwise every row moves up one, the bottom row
--       becomes walls, countdown = countdownStart, event "floorRose", and the piece moves up one
--       row unless it is at y == 1 (event "moved" cause "floor", dy -1, after "floorRose").
--   fall(state, events)                fall counter += 1; when it reaches fallTicks: counter =
--       0 and, if the piece can move down, y + 1 with event "moved" (cause "fall", dy 1). The
--       fall counter is reset only here (when it reaches fallTicks, whether or not the piece
--       moved), by a soft drop that moved the piece, and by spawn.
--   rest(state, events) -> true when the piece must lock (rest counter > lockTicks). If the
--       piece cannot move down, rest counter += 1, else rest counter = 0 (a piece that can move
--       again starts resting from zero). No events.
--   lock(state, events, hard) -> true when the piece was written to the board. If any of the
--       three cells under the piece is not a hole the game is over: phase "over", piece nil,
--       event "over" reason "lock" only (no "locked", no score), returns false. Otherwise the
--       cells are written to the board, event "locked" { x, y, cells, hard }, score.lock,
--       piece nil, spawnX = the piece's column, round = 0; returns true.
--   resolve(state, events) -> true when the round cleared something. result =
--       core.resolve.round(board, level.mins) (match, burn, bombs, apply: see core.resolve).
--       nil: nothing changes, returns false. A result: round + 1, score.round, on timer levels
--       countdown = countdownStart, phase "clearing", phaseCount 0, piece nil, event "cleared"
--       { round, result }. The board already shows the cleared cells as holes.
--   objectives(state, events) -> true when the level is won: level.checkObjectives(view) is
--       true (view below). Then phase "won", piece nil, event "won". Otherwise nothing.
--   spawn(state, events)               piece = next at (spawnX, y = 1), a new next is drawn
--       from the generator (level.newPiece), pieces + 1, fall and rest counters = 0, phase
--       "falling", event "spawned". (A piece may spawn overlapping gems; it then cannot move
--       down and will lock into game over unless the player slides it away along the top row.)
--   clearing(state, events) -> true when the clearing phase ends on this tick: phaseCount += 1,
--       true when it reaches clearTicks. No events.
--   settle(state, events) -> true when gems fell. core.gravity.apply(board); when anything
--       moved: phase "settling", phaseCount 0, event "fell" { round, moves } (round = the round
--       of the clear it follows). Nothing moved: false, no event.
--   settling(state, events) -> true when the settling phase ends on this tick: phaseCount += 1,
--       true when it reaches settleTicks. No events.
--
-- events: an array, in the order things happened on this tick, of
--   { type = "spawned", piece = { x, y, cells } }
--   { type = "moved", dx = , dy = , cause = "input" | "fall" | "soft" | "hard" | "floor" }
--   { type = "rotated", dir = "up" | "down" }
--   { type = "locked", x = , y = , cells = { top, middle, bottom }, hard = boolean }
--   { type = "cleared", round = n, result = <core.resolve result> }   n = 1 for the first round after a lock
--   { type = "fell", round = n, moves = <core.gravity moves> }
--   { type = "floorRose" }
--   { type = "won" }
--   { type = "over", reason = "lock" | "floor" }
-- Events are for presentation only; they are not stored in the state.
--
-- Details the above leaves open, as implemented:
--   * In "won" and "over" piece is nil.
--   * view.board given to checkObjectives is a copy of the board.
--   * level.map must be exactly opts.w wide, a timer level must have a numeric
--     countDownSpeed, opts.config may only name keys of sim.defaults, and newPiece must
--     return three numbers; anything else is an error from sim.new / sim.step.

local cell    = require("core.cell")
local board   = require("core.board")
local rng     = require("core.rng")
local resolve = require("core.resolve")
local gravity = require("core.gravity")
local score   = require("core.score")

local sim = {}

sim.defaults = {
  fallTicks      = 45,
  lockTicks      = 42,
  softLockTicks  = 6,
  clearTicks     = 30,
  settleTicks    = 12,
  countdownStart = 6600,
}

-- Private counters kept in the state (all numbers):
--   fallCount   ticks since the piece last fell (step 6)
--   restCount   the rest counter (steps 4 and 7)
--   phaseCount  ticks spent in the current "clearing" or "settling" phase
--   round       resolve rounds since the last lock
--   spawnX      column of the piece that locked last; the next piece spawns there

-- Draws a piece: three colours from the generator, then level.newPiece. Updates state.seed.
local function drawPiece(state, index)
  local seed = state.seed
  local cells = {}
  for i = 1, 3 do
    local color
    seed, color = rng.int(seed, 6)
    cells[i] = cell.normal{ color = color }
  end
  local ctx = {
    index = index,
    cells = cells,
    random = function(n)
      if n == nil then error("core.sim: ctx.random needs n (there is no float form)", 2) end
      local value
      seed, value = rng.int(seed, n)
      return value
    end,
  }
  local piece = state.level.newPiece and state.level.newPiece(ctx) or ctx.cells
  state.seed = seed
  if type(piece) ~= "table" then error("core.sim: level.newPiece must return three cells", 3) end
  for i = 1, 3 do
    if type(piece[i]) ~= "number" then error("core.sim: level.newPiece must return three cells", 3) end
  end
  return { piece[1], piece[2], piece[3] }
end

local function pieceEvent(piece)
  return { x = piece.x, y = piece.y, cells = { piece.cells[1], piece.cells[2], piece.cells[3] } }
end

local function fits(state, x, y)
  for i = 0, 2 do
    if not board.isFree(state.board, x, y + i) then return false end
  end
  return true
end

local function canMoveDown(state)
  return fits(state, state.piece.x, state.piece.y + 1)
end

local function gameOver(state, events, reason)
  state.phase = "over"
  state.piece = nil
  events[#events + 1] = { type = "over", reason = reason }
end

local function won(state)
  local check = state.level.checkObjectives
  if not check then return false end
  local s = state.score
  return check{ levelMatches = s.levelMatches, matches = s.matches, score = s.score,
                pieces = state.pieces, selectedCount = board.selectedCount(state.board),
                board = board.copy(state.board) } == true
end

-- The sub-steps of a tick (see the header). Exposed for tests; the game calls sim.step only.
local steps = {}
sim.steps = steps

function steps.rotate(state, input, events)
  local p = state.piece
  if input.rotateUp then
    p.cells = { p.cells[2], p.cells[3], p.cells[1] }
    events[#events + 1] = { type = "rotated", dir = "up" }
  end
  if input.rotateDown then
    p.cells = { p.cells[3], p.cells[1], p.cells[2] }
    events[#events + 1] = { type = "rotated", dir = "down" }
  end
end

function steps.shift(state, input, events)
  local p = state.piece
  for _, dx in ipairs{ input.left and -1 or 0, input.right and 1 or 0 } do
    local x = p.x + dx
    if dx ~= 0 and x >= 1 and x <= state.board.w and (p.y == 1 or fits(state, x, p.y)) then
      p.x = x
      events[#events + 1] = { type = "moved", dx = dx, dy = 0, cause = "input" }
    end
  end
end

function steps.hardDrop(state, input, events)
  if not input.hardDrop then return false end
  local p = state.piece
  local y0 = p.y
  while canMoveDown(state) do p.y = p.y + 1 end
  if p.y > y0 then events[#events + 1] = { type = "moved", dx = 0, dy = p.y - y0, cause = "hard" } end
  return true
end

function steps.softDrop(state, input, events)
  if not input.softDrop then return end
  if canMoveDown(state) then
    state.piece.y = state.piece.y + 1
    score.softDrop(state.score)
    state.fallCount = 0
    events[#events + 1] = { type = "moved", dx = 0, dy = 1, cause = "soft" }
  else
    state.restCount = state.restCount + state.config.softLockTicks
  end
end

function steps.countdown(state, events)
  if not state.level.timer then return false end
  state.countdown = state.countdown - state.level.countDownSpeed
  if state.countdown > 0 then return false end
  -- the floor rises one row
  local b = state.board
  for x = 1, b.w do
    if board.get(b, x, 1) ~= cell.HOLE then
      gameOver(state, events, "floor")
      return true
    end
  end
  for y = 1, b.h - 1 do
    for x = 1, b.w do board.set(b, x, y, board.get(b, x, y + 1)) end
  end
  for x = 1, b.w do board.set(b, x, b.h, cell.wall()) end
  state.countdown = state.config.countdownStart
  events[#events + 1] = { type = "floorRose" }
  if state.piece.y > 1 then
    state.piece.y = state.piece.y - 1
    events[#events + 1] = { type = "moved", dx = 0, dy = -1, cause = "floor" }
  end
  return false
end

function steps.fall(state, events)
  state.fallCount = state.fallCount + 1
  if state.fallCount >= state.config.fallTicks then
    state.fallCount = 0
    if canMoveDown(state) then
      state.piece.y = state.piece.y + 1
      events[#events + 1] = { type = "moved", dx = 0, dy = 1, cause = "fall" }
    end
  end
end

function steps.rest(state, events)
  if canMoveDown(state) then
    state.restCount = 0
  else
    state.restCount = state.restCount + 1
  end
  return state.restCount > state.config.lockTicks
end

function steps.lock(state, events, hard)
  local p = state.piece
  if not fits(state, p.x, p.y) then
    gameOver(state, events, "lock")
    return false
  end
  for i = 1, 3 do board.set(state.board, p.x, p.y + i - 1, p.cells[i]) end
  events[#events + 1] = { type = "locked", x = p.x, y = p.y,
                          cells = { p.cells[1], p.cells[2], p.cells[3] }, hard = hard }
  score.lock(state.score, hard, state.board.h)
  state.piece = nil
  state.spawnX = p.x
  state.round = 0
  return true
end

function steps.resolve(state, events)
  local result = resolve.round(state.board, state.level.mins)
  if not result then return false end
  state.round = state.round + 1
  score.round(state.score, result, state.level.mins)
  if state.level.timer then state.countdown = state.config.countdownStart end
  state.phase = "clearing"
  state.phaseCount = 0
  state.piece = nil
  events[#events + 1] = { type = "cleared", round = state.round, result = result }
  return true
end

function steps.objectives(state, events)
  if not won(state) then return false end
  state.phase = "won"
  state.piece = nil
  events[#events + 1] = { type = "won" }
  return true
end

function steps.spawn(state, events)
  state.piece = { x = state.spawnX, y = 1, cells = state.next }
  state.pieces = state.pieces + 1
  state.next = drawPiece(state, state.pieces + 1)
  state.fallCount, state.restCount = 0, 0
  state.phase = "falling"
  events[#events + 1] = { type = "spawned", piece = pieceEvent(state.piece) }
end

function steps.clearing(state, events)
  state.phaseCount = state.phaseCount + 1
  return state.phaseCount >= state.config.clearTicks
end

function steps.settle(state, events)
  local moves = gravity.apply(state.board)
  if #moves == 0 then return false end
  state.phase = "settling"
  state.phaseCount = 0
  events[#events + 1] = { type = "fell", round = state.round, moves = moves }
  return true
end

function steps.settling(state, events)
  state.phaseCount = state.phaseCount + 1
  return state.phaseCount >= state.config.settleTicks
end

function sim.new(level, opts)
  opts = opts or {}
  local config = {}
  for k, v in pairs(sim.defaults) do config[k] = v end
  for k, v in pairs(opts.config or {}) do
    if sim.defaults[k] == nil then error("core.sim: unknown config key '" .. tostring(k) .. "'", 2) end
    config[k] = v
  end
  if level.timer and type(level.countDownSpeed) ~= "number" then
    error("core.sim: a timer level needs a countDownSpeed", 2)
  end

  local w, h = opts.w or 9, opts.h or 21
  local b = board.new(w, h)
  if level.map then
    b = board.parse(level.map, level.legend, h)
    if b.w ~= w then error(string.format("core.sim: the level map is %d wide, the board %d", b.w, w), 2) end
  end

  local state = {
    tick = 0, phase = "falling", board = b, pieces = 1, seed = rng.seed(opts.seed or 1),
    score = score.new(), countdown = level.timer and config.countdownStart or nil,
    level = level, config = config,
    fallCount = 0, restCount = 0, phaseCount = 0, round = 0, spawnX = (w + 1 - (w + 1) % 2) / 2,
  }
  state.piece = { x = state.spawnX, y = 1, cells = drawPiece(state, 1) }
  state.next = drawPiece(state, 2)
  return state
end

-- Resolve: a round of clearing, else the win, else the next piece.
local function resolveOrSpawn(state, events)
  if steps.resolve(state, events) then return end
  if steps.objectives(state, events) then return end
  steps.spawn(state, events)
end

function sim.step(state, input)
  if state.phase == "won" or state.phase == "over" then return {} end
  input = input or {}
  local events = {}
  state.tick = state.tick + 1

  if state.phase == "falling" then
    steps.rotate(state, input, events)                            -- 1
    steps.shift(state, input, events)                             -- 2
    local lock, hard = steps.hardDrop(state, input, events), true -- 3
    if not lock then
      hard = false
      steps.softDrop(state, input, events)                        -- 4
      if steps.countdown(state, events) then return events end    -- 5
      steps.fall(state, events)                                   -- 6
      lock = steps.rest(state, events)                            -- 7
    end
    if lock and steps.lock(state, events, hard) then resolveOrSpawn(state, events) end
  elseif state.phase == "clearing" then
    if steps.clearing(state, events) and not steps.settle(state, events) then resolveOrSpawn(state, events) end
  elseif state.phase == "settling" then
    if steps.settling(state, events) then resolveOrSpawn(state, events) end
  end
  return events
end

-- a deep copy of plain data; the level is shared, not copied.
local function copy(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do
    if k == "level" then out[k] = v else out[k] = copy(v) end
  end
  return out
end

function sim.snapshot(state)
  return copy(state)
end

function sim.restore(snapshot)
  return copy(snapshot)
end

return sim
