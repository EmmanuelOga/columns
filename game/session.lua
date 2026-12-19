-- game.session: the part of the game screen (game/single.lua) that is not drawing, sound or
-- love: the sim state, the rewind checkpoints, the presentation animations the events start,
-- the pending end-of-clear effect and the recording of the game. Pure (no love), so the fuzzer
-- (tools/fuzz.lua) and the replayer (tools/replay.lua) drive exactly what the game drives.
--
--   local s = session.new(level, { seed, w, h, config, levelNumber, version })
--   s.state          the core.sim state (replaced by a rewind: always read it through s)
--   s.fx             game.anim
--   s.checkpoints    game.history
--   s.recording      game.recording
--   s.finales        the pending ends of clearing phases, { tick, cells, burn } each, oldest
--                    first: one per "cleared" event (the crash, the thunder, the shake). A list:
--                    a clear can end on the tick the next one starts.
--
--   session.accepts(s, action)  -> whether a key press of action reaches game.input now (none
--                                  after the level is won; only rewind after game over)
--   session.tick(s, keys)       -> events, rewound, actions. One tick of the screen: game.input's actions;
--                                  a rewind when asked for (and possible), else a sim step unless
--                                  the rewind key is held (the game waits). events is nil when no
--                                  step was taken; actions is what game.input gave this tick.
--   session.step(s, input)      -> events: sim.step, then the checkpoint, the recording, the
--                                  animations and the finale
--   session.canRewind(s), session.rewind(s) -> true when it rewound
--   session.resetPresentation(s) forgets the animations and the pending finales
--   session.takeFinale(s)       -> the oldest finale whose tick has come (and forgets it), else
--                                  nil; call it until it returns nil
--   session.prune(s)            drops finished animations (after the ticks of a frame)
--   session.mark(s)             -> tick; adds a mark to the recording
--   session.drawList(s, alpha, hidden) -> game.view.drawList for now = tick + alpha

local sim       = require("core.sim")
local cell      = require("core.cell")
local input     = require("game.input")
local anim      = require("game.anim")
local view      = require("game.view")
local history   = require("game.history")
local recording = require("game.recording")

local session = {}

function session.new(level, o)
  o = o or {}
  local s = { level = level, fx = anim.new(), finales = {}, checkpoints = history.new() }
  s.state = sim.new(level, { seed = o.seed, w = o.w, h = o.h, config = o.config })
  history.record(s.checkpoints, s.state)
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

function session.rewind(s)
  if not session.canRewind(s) then return false end
  local tick = s.state.tick
  s.state = history.rewind(s.checkpoints, s.state)
  recording.rewind(s.recording, tick)
  session.resetPresentation(s)
  return true
end

function session.step(s, actions)
  local state = s.state
  local events = sim.step(state, actions)
  recording.step(s.recording, actions)
  history.observe(s.checkpoints, state, events)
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
