-- game.session: the part of the game screen (game/single.lua) that is not drawing, sound or
-- love: the game's core.timeline, the rewind, the presentation animations the events start, the
-- pending end-of-clear effect and the recording of the game. Pure (no love), so the fuzzer
-- (tools/fuzz.lua) and the replayer (tools/replay.lua) drive exactly what the game drives.
--
--   local s = session.new(level, { seed, w, h, config, levelNumber, version })
--   s.timeline       core.timeline: the game and its whole history
--   s.state          the live core.sim state, timeline.state(s.timeline) (replaced by a rewind:
--                    always read it through s). Read only.
--   s.fx             game.anim
--   s.recording      game.recording
--   s.finales        the pending ends of clearing phases, { tick, cells, burn } each, oldest
--                    first: one per "cleared" event (the crash, the thunder, the shake). A list:
--                    a clear can end on the tick the next one starts.
--
--   session.accepts(s, action)  -> whether a key press of action reaches game.input now (none
--                                  after the level is won; only rewind after game over)
--   session.tick(s, keys)       -> events, rewound, actions. One tick of the screen: game.input's actions;
--                                  a rewind when asked for (and possible), else a step unless
--                                  the rewind key is held (the game waits). events is nil when no
--                                  step was taken; actions is what game.input gave this tick.
--   session.step(s, input)      -> events: timeline.step, then the recording, the animations
--                                  and the finale. In "won" and "over" nothing happens ({}).
--   session.canRewind(s)        -> false after the level is won
--   session.rewindTarget(s)     -> the tick one rewind goes back to (see below), nil when won
--   session.rewind(s)           -> true when it rewound: session.travel(s, rewindTarget(s))
--   session.travel(s, t)        the game goes back to tick t (0 <= t <= head) and the future is
--                                  forgotten (timeline.truncate); recorded; presentation reset
--   session.resetPresentation(s) forgets the animations and the pending finales
--   session.takeFinale(s)       -> the oldest finale whose tick has come (and forgets it), else
--                                  nil; call it until it returns nil
--   session.prune(s)            drops finished animations (after the ticks of a frame)
--   session.mark(s)             -> tick; adds a mark to the recording
--   session.drawList(s, alpha, hidden) -> game.view.drawList for now = tick + alpha
--
-- What one rewind does: it goes back to the tick on which a piece spawned (tick 0 for the
-- first piece), found with timeline.pieces and timeline.spawnTick:
--   * the current piece has been in play for more than GRACE_TICKS ticks, or the phase is
--     "clearing", "settling" or "over": back to the tick the current (latest) piece spawned;
--   * otherwise (pressed again right after a rewind, or right after a piece appeared) back to
--     the spawn of the piece before it, so repeated rewinds walk back piece by piece;
--   * at the first piece it restarts the first piece: a rewind always goes somewhere;
--   * from "over", a piece that appeared on top of the pile is no use (it would lock into game
--     over again within a moment), so the rewind goes to the piece before it.
-- The future after that tick is forgotten (no redo). Phase "won" is final: no rewind.

local cell      = require("core.cell")
local board     = require("core.board")
local timeline  = require("core.timeline")
local input     = require("game.input")
local anim      = require("game.anim")
local view      = require("game.view")
local recording = require("game.recording")

local session = {}

-- how long (ticks) a piece may have been in play for a rewind to go to the piece before it.
session.GRACE_TICKS = 30

function session.new(level, o)
  o = o or {}
  local s = { level = level, fx = anim.new(), finales = {} }
  s.timeline = timeline.new(level, { seed = o.seed, w = o.w, h = o.h, config = o.config })
  s.state = timeline.state(s.timeline)
  local number = o.levelNumber
  if number == nil then number = level.number end
  s.recording = recording.new{ level = number, seed = o.seed, w = o.w, h = o.h, config = o.config, version = o.version }
  return s
end

function session.accepts(s, action)
  local phase = s.state.phase
  if phase == "won" then return false end
  if phase == "over" then return action == "rewind" end
  return true
end

function session.canRewind(s) return s.state.phase ~= "won" end

-- whether the piece that spawned at tick t appeared overlapping gems already on the board.
local function buried(tl, t)
  local snapshot = timeline.at(tl, t)
  local p = snapshot.piece
  if not p then return false end
  for i = 0, 2 do
    if not board.isFree(snapshot.board, p.x, p.y + i) then return true end
  end
  return false
end

function session.rewindTarget(s)
  local state, tl = s.state, s.timeline
  if state.phase == "won" then return nil end
  local n = timeline.pieces(tl)
  if n > 1 and state.phase == "falling" and state.tick - timeline.spawnTick(tl, n) <= session.GRACE_TICKS then
    n = n - 1
  end
  if n > 1 and state.phase == "over" and buried(tl, timeline.spawnTick(tl, n)) then n = n - 1 end
  return timeline.spawnTick(tl, n)
end

function session.travel(s, t)
  timeline.truncate(s.timeline, t)
  s.state = timeline.state(s.timeline)
  recording.travel(s.recording, t)
  session.resetPresentation(s)
end

function session.rewind(s)
  local t = session.rewindTarget(s)
  if not t then return false end
  session.travel(s, t)
  return true
end

function session.step(s, actions)
  if timeline.final(s.timeline) then return {} end
  local events = timeline.step(s.timeline, actions)
  local state = s.state
  recording.step(s.recording, actions)
  for _, e in ipairs(events) do
    if e.type == "cleared" then
      anim.cleared(s.fx, e, state.tick, state.config.clearTicks)
      local burned = false
      for _, c in ipairs(e.result.cleared) do
        if cell.kind(c.before) == "burn" then burned = true end
      end
      s.finales[#s.finales + 1] = { tick = state.tick + state.config.clearTicks, cells = #e.result.cleared, burn = burned }
    elseif e.type == "fell" then
      anim.fell(s.fx, e, state.tick, state.config.settleTicks)
    end
  end
  return events
end

function session.tick(s, keys)
  local actions = input.tick(keys)
  local rewind = actions.rewind
  actions.rewind = nil -- not a sim action
  if rewind and session.canRewind(s) then
    session.rewind(s)
    return nil, true, actions
  elseif not input.held(keys, "rewind") then -- the game waits while the rewind key is down
    return session.step(s, actions), false, actions
  end
  return nil, false, actions
end

function session.takeFinale(s)
  local f = s.finales[1]
  if f and s.state.tick >= f.tick then
    table.remove(s.finales, 1)
    return f
  end
  return nil
end

-- forgets the animations and the pending finales (a rewind, or the screen's own reset).
function session.resetPresentation(s)
  anim.reset(s.fx)
  s.finales = {}
end

function session.prune(s) anim.prune(s.fx, s.state.tick) end

function session.mark(s)
  recording.mark(s.recording, s.state.tick)
  return s.state.tick
end

function session.drawList(s, alpha, hidden)
  return view.drawList(s.state, s.fx, s.state.tick + alpha, alpha, hidden)
end

return session
