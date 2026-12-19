-- tests.support.replayer: replays a game.recording headless through game.session and checks
-- it like the fuzzer does (tests.support.invariants at every tick, the drawn list against the
-- state and the animations, rewinds), then prints the ticks around each mark. Pure Lua; used by
-- tools/replay.lua and by the smoke test inside LÖVE.
--
--   replayer.run(data, o) -> summary
--     data: a recording as saved (game.recording.export, read back through the sandbox)
--     o = { loadLevel = function(number) -> level,   (required)
--           print = function(line) (default: nothing printed),
--           before = 120, after = 60,                ticks shown around each mark
--           from = t, to = t                         also show the ticks whose sim tick is in
--                                                    from..to (every pass through them) }
--     summary = { violation = nil | { step, tick, message }, steps, rewinds (rewinds and other
--                 trips back in time), marks = n, final = fingerprint, expected = data.final,
--                 same = boolean or nil, desync = nil | message (a rewind logged at another
--                 tick than replayed, or a trip back to a tick the replay has not reached) }
--     Recordings of format 1 (before core.timeline) replay too: their rewinds go through
--     game.session.rewind, which keeps the rule game.history had. A newer format is an error.

local sim        = require("core.sim")
local session    = require("game.session")
local recording  = require("game.recording")
local invariants = require("tests.support.invariants")
local drawcheck  = require("tests.support.drawcheck")
local report     = require("tests.support.report")

local replayer = {}

local function shown(entry, lastBoard, out)
  local st, p = entry.state, entry.state.piece
  out[#out + 1] = string.format("-- step %d, tick %d -> %d, input: %s; %s, pieces %d, score %d%s", entry.step, entry.from,
    st.tick, report.input(entry.input), st.phase, st.pieces, st.score.score, p and string.format(", piece at (%d, %d)", p.x, p.y) or "")
  if entry.rewind then out[#out + 1] = "   REWIND to tick " .. entry.state.tick end
  if entry.mark then out[#out + 1] = "   MARK at tick " .. entry.mark end
  if entry.events and #entry.events > 0 then out[#out + 1] = report.events(entry.events) end
  if entry.violation then out[#out + 1] = "   VIOLATION: " .. entry.violation end
  local text = report.board(entry.state)
  if text ~= lastBoard then
    out[#out + 1] = text
    return text
  end
  return lastBoard
end

function replayer.run(data, o)
  local say = o.print or function() end
  local before, after = o.before or 120, o.after or 60
  local level = o.loadLevel(data.level)
  local s = session.new(level, { seed = data.seed, w = data.w, h = data.h, config = data.config,
                                 levelNumber = data.level, version = data.version })
  local dc = drawcheck.new(0)
  local summary = { steps = 0, rewinds = 0, marks = 0, expected = data.final }
  local ring, open = {}, {} -- the last steps; windows still collecting their "after" part
  local lastBoard = nil
  local step = 0

  local function record(entry)
    ring[#ring + 1] = entry
    if #ring > before then table.remove(ring, 1) end
    for i = #open, 1, -1 do
      local w = open[i]
      w.lines[#w.lines + 1] = entry
      w.left = w.left - 1
      if w.left <= 0 then
        say(string.format("==== mark at tick %d: %d ticks before, %d after ====", w.tick, before, after))
        local last = nil
        for _, e in ipairs(w.lines) do
          local out = {}
          last = shown(e, last, out)
          for _, line in ipairs(out) do say(line) end
        end
        table.remove(open, i)
      end
    end
    if o.from and entry.state.tick >= o.from and entry.state.tick <= o.to then
      local out = {}
      lastBoard = shown(entry, lastBoard, out)
      for _, line in ipairs(out) do say(line) end
    end
  end

  local function violation(message, tick)
    if not summary.violation then
      summary.violation = { step = step, tick = tick, message = message }
      say(string.format("VIOLATION at step %d (tick %d): %s", step, tick, message))
    end
    return message
  end

  for _, e in ipairs(recording.entries(data)) do
    if e.kind == "step" then
      step = step + 1
      local beforeState = sim.snapshot(s.state)
      local events = session.step(s, e.input)
      local state = s.state
      local entry = { step = step, from = beforeState.tick, input = e.input, events = events }
      local err = invariants.check(beforeState, e.input, events, state)
      drawcheck.events(dc, events, state.tick, state.config)
      while session.takeFinale(s) do end
      session.prune(s)
      if not err then
        for _, alpha in ipairs{ 0, 0.5, 0.999 } do
          local d = drawcheck.check(dc, state, session.drawList(s, alpha, 0), state.tick + alpha)
          if d then err = string.format("drawn at tick %d + %.3f: %s", state.tick, alpha, d); break end
        end
      end
      if err then entry.violation = violation(err, state.tick) end
      entry.state = sim.snapshot(state)
      summary.steps = step
      record(entry)
    elseif e.kind == "rewind" or e.kind == "travel" then
      -- format 1: a rewind pressed at tick e.tick (game.session's rule chooses how far back);
      -- format 2: the game went back to tick e.tick.
      local from = s.state.tick
      if e.kind == "rewind" and from ~= e.tick and not summary.desync then
        summary.desync = string.format("the recording rewinds at tick %d, the replay is at tick %d", e.tick, from)
        say("WARNING: " .. summary.desync)
      end
      if e.kind == "travel" and e.tick > from and not summary.desync then
        summary.desync = string.format("the recording goes back to tick %d, the replay is only at tick %d", e.tick, from)
        say("WARNING: " .. summary.desync)
      end
      if e.kind == "rewind" then session.rewind(s) else session.travel(s, math.min(e.tick, from)) end
      local err = invariants.checkState(s.state)
      if err then violation("after going back to tick " .. s.state.tick .. ": " .. err, s.state.tick) end
      drawcheck.reset(dc)
      summary.rewinds = summary.rewinds + 1
      record({ step = step, from = from, rewind = true, state = sim.snapshot(s.state), events = {}, violation = err })
    elseif e.kind == "mark" then
      summary.marks = summary.marks + 1
      local w = { tick = e.tick, lines = {}, left = after }
      for _, r in ipairs(ring) do w.lines[#w.lines + 1] = r end
      w.lines[#w.lines + 1] = { step = step, from = s.state.tick, mark = e.tick, state = sim.snapshot(s.state), events = {} }
      open[#open + 1] = w
    end
  end
  -- marks near the end: show what there is
  for _, w in ipairs(open) do
    w.left = 0
    say(string.format("==== mark at tick %d: %d ticks before, %d after (the recording ends) ====", w.tick, before, after))
    local last = nil
    for _, e in ipairs(w.lines) do
      local out = {}
      last = shown(e, last, out)
      for _, line in ipairs(out) do say(line) end
    end
  end
  summary.final = recording.fingerprint(s.state)
  if data.final then summary.same = summary.final == data.final end
  summary.state = s.state
  return summary
end

return replayer
