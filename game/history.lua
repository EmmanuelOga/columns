-- game.history: the checkpoints a rewind goes back to. Pure (no love), so it can be unit
-- tested; the game screen (game/single.lua) and the headless tests use the same functions.
--
-- A checkpoint is a core.sim snapshot taken at the start of the level and right after each
-- sim.step that spawned a piece, so each one is "the moment this piece appeared": the board
-- settled, the score as it was, the generator ready to draw the same pieces again.
-- There is no cap: the whole level is kept (the author's decision: rewind is unlimited and
-- free). The checkpoints are copies: nothing the caller does to its state reaches them, and
-- what rewind returns is a fresh state (sim.restore), never a stored table.
--
--   local h = history.new()
--   history.record(h, state)          store a checkpoint of state (a copy)
--   history.observe(h, state, events) after each sim.step: records when events has a
--                                     "spawned" event; returns true when it recorded
--   history.count(h)                  -> number of checkpoints
--   history.latest(h)                 -> the latest checkpoint (a snapshot; read only)
--   history.rewind(h, state)          -> a new state, or nil when there is nothing to do
--
-- What one rewind does, given the live state:
--   * the current piece has been in play for more than GRACE_TICKS ticks since the latest
--     checkpoint, or the phase is "clearing", "settling" or "over": back to the latest
--     checkpoint (the current piece is at the top again, as if it had just appeared);
--   * otherwise (pressed again right after a rewind, or right after a piece appeared) the
--     latest checkpoint is dropped and the game goes back to the one before it, so repeated
--     rewinds walk back piece by piece;
--   * at the first checkpoint it restarts the first piece: a rewind always restores
--     something while there is a checkpoint.
--   * from "over", a checkpoint whose piece appeared on top of the pile is no use (the piece
--     would lock into game over again within a moment), so that one is dropped as well and
--     the game goes back to the piece before it, the one whose placement can be changed.
-- Afterwards the history ends at the restored checkpoint: the abandoned future is gone (no
-- redo). Phase "won" is final: rewind returns nil and changes nothing.

local sim   = require("core.sim")
local board = require("core.board")

local history = {}

-- how long (ticks) a piece may have been in play for a rewind to go to the piece before it.
history.GRACE_TICKS = 30

function history.new()
  return { n = 0 }
end

function history.record(h, state)
  h.n = h.n + 1
  h[h.n] = sim.snapshot(state)
end

function history.observe(h, state, events)
  for _, e in ipairs(events) do
    if e.type == "spawned" then
      history.record(h, state)
      return true
    end
  end
  return false
end

function history.count(h)
  return h.n
end

function history.latest(h)
  return h[h.n]
end

-- whether the piece of a checkpoint appeared overlapping gems already on the board.
local function buried(snapshot)
  local p = snapshot.piece
  if not p then return false end
  for i = 0, 2 do
    if not board.isFree(snapshot.board, p.x, p.y + i) then return true end
  end
  return false
end

function history.rewind(h, state)
  if h.n == 0 then error("game.history: rewind with no checkpoint", 2) end
  if state.phase == "won" then return nil end
  local fresh = state.phase == "falling" and state.tick - h[h.n].tick <= history.GRACE_TICKS
  if fresh and h.n > 1 then
    h[h.n] = nil
    h.n = h.n - 1
  end
  if state.phase == "over" and h.n > 1 and buried(h[h.n]) then
    h[h.n] = nil
    h.n = h.n - 1
  end
  return sim.restore(h[h.n])
end

return history
