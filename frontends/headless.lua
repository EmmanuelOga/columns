-- frontends.headless: the front end with no window (game.app's contract, see game/app.lua). Time
-- is simulated (ticks per update chosen by the caller), input comes from a script of frame
-- events or a policy, every frame the loop presents is kept (and can be checked by a callback),
-- sound cues are collected in a list, recordings are kept in memory. Pure Lua 5.1.
--
--   local h = headless.new(level, o)   o: game.app's options (seed, w, h, config, number,
--                                      version, scores, options) plus check = function(data,
--                                      info) called with every frame presented
--   h.game                 the game.app game (h.game.session: the timeline, T ...)
--   h.cues                 { { name, pitch, volume, update = n }, ... } every one-shot cue played
--   h.rewindSound          the rewind loop's speed set last (nil: silent)
--   h.frames               frames presented; h.last the last one; h.updates updates so far
--   h.saved[name]          recordings saved (game.recording.export tables); h.reached progress
--   h.result               what the last update returned (nil, "over", "won")
--   headless.frame(h, evs, on, hooks) -> stop, result, steps
--                          one update: apply the frame events evs, then advance (game.app.advance
--                          with the session hooks). Frame events (the fuzzer's language, see
--                          tests/support/harness.lua): "+x" / "-x" the key of action x (a letter
--                          of headless.LETTERS) goes down / up, "~d" this update lasts d ticks
--                          (default 1), "*r" the playback rate is r from now on, "<n" the game goes
--                          back n ticks at once (game.session.travel). on (optional) is told:
--                          on.press(action, result, acceptedBefore, phaseBefore),
--                          on.release(action, tick, Tbefore, headBefore) (tick: where a rewind
--                          ended, nil otherwise), on.travel(to), on.rate(r); a non-nil value
--                          returned stops the frame there and is returned as stop.
--   headless.run(h, input, o) -> h       updates until input (an array of frame events, or a
--                          function(n, h) -> frame events | false) ends, or o.maxUpdates
--   headless.encode(frames) / headless.decode(text)   "3 +l -l +h-h +w 40 -w ~0.5 ..."
--   headless.playRecording(data, loadLevel, on) -> session    a game.recording's log, step by
--                          step: on.step(entry, events, s), on.travel(entry, from, s),
--                          on.mark(entry, s) (all optional; on.stop(entry, s) -> true stops
--                          before an entry)

local app       = require("game.app")
local session   = require("game.session")
local timeline  = require("core.timeline")
local recording = require("game.recording")

local headless = {}

headless.LETTERS = { left = "l", right = "r", rotateUp = "u", rotateDown = "d", softDrop = "s", hardDrop = "h",
                     rewind = "w", mark = "m", pause = "p" }
headless.ACTION = {}
for a, l in pairs(headless.LETTERS) do headless.ACTION[l] = a end

function headless.new(level, o)
  o = o or {}
  local h = { cues = {}, frames = 0, saved = {}, updates = 0 }
  local fe = {}
  function fe.present(data, info)
    h.frames = h.frames + 1
    h.last = data
    if o.check then o.check(data, info) end
  end
  function fe.sound(name, pitch, volume)
    h.cues[#h.cues + 1] = { name = name, pitch = pitch, volume = volume, update = h.updates }
  end
  function fe.rewindSound(speed) h.rewindSound = speed end
  function fe.save(rec, state, name)
    name = name or ("recording-" .. tostring(rec.level) .. "-" .. tostring(rec.seed) .. ".rec")
    h.saved[name] = recording.export(rec, state)
    return name
  end
  function fe.reach(number) h.reached = number end
  local opts = {}
  for k, v in pairs(o) do opts[k] = v end
  opts.check, opts.frontend = nil, fe
  h.game = app.new(level, opts)
  return h
end

function headless.frame(h, evs, on, hooks)
  on = on or {}
  local g = h.game
  local s = g.session
  local dticks = 1
  for _, ev in ipairs(evs) do
    local sign, rest = string.sub(ev, 1, 1), string.sub(ev, 2)
    local stop
    if sign == "<" then
      local to = math.max(0, timeline.head(s.timeline) - tonumber(rest))
      if s.isRewinding then app.stopRewind(g) end
      session.travel(s, to)
      if on.travel then stop = on.travel(to) end
    elseif sign == "~" then
      dticks = tonumber(rest)
    elseif sign == "*" then
      session.setRate(s, tonumber(rest))
      if on.rate then stop = on.rate(tonumber(rest)) end
    else
      local action = headless.ACTION[rest]
      if not action then error("frontends.headless: unknown frame event '" .. ev .. "'", 2) end
      if sign == "+" then
        local accepted, phase = session.accepts(s, action), s.state.phase
        local result = app.press(g, action)
        if on.press then stop = on.press(action, result, accepted, phase) end
      else
        local T, head = s.T, timeline.head(s.timeline)
        local tick = app.release(g, action)
        if on.release then stop = on.release(action, tick, T, head) end
      end
    end
    if stop ~= nil then return stop end
  end
  h.updates = h.updates + 1
  h.T0 = s.T
  local result, steps = app.advance(g, dticks, hooks)
  h.result = result
  return nil, result, steps
end

function headless.run(h, input, o)
  o = o or {}
  local n = 0
  while not o.maxUpdates or n < o.maxUpdates do
    n = n + 1
    local evs
    if type(input) == "function" then evs = input(n, h) else evs = input[n] end
    if not evs then break end
    headless.frame(h, evs)
  end
  return h
end

function headless.encode(frames)
  local out = {}
  for _, evs in ipairs(frames) do
    if #evs == 0 then
      if type(out[#out]) == "number" then out[#out] = out[#out] + 1 else out[#out + 1] = 1 end
    else
      out[#out + 1] = table.concat(evs)
    end
  end
  for i, v in ipairs(out) do out[i] = tostring(v) end
  return table.concat(out, " ")
end

function headless.decode(text)
  local frames = {}
  for token in string.gmatch(text, "%S+") do
    local n = tonumber(token)
    if n then
      for _ = 1, n do frames[#frames + 1] = {} end
    else
      local evs = {}
      for ev in string.gmatch(token, "[%+%-<~%*][^%+%-<~%*]+") do evs[#evs + 1] = ev end
      frames[#frames + 1] = evs
    end
  end
  return frames
end

function headless.playRecording(data, loadLevel, on)
  on = on or {}
  local level = loadLevel(data.level)
  local s = session.new(level, { seed = data.seed, w = data.w, h = data.h, config = data.config,
                                 levelNumber = data.level, version = data.version })
  for _, e in ipairs(recording.entries(data)) do
    if on.stop and on.stop(e, s) then break end
    if e.kind == "step" then
      local events = session.step(s, e.input)
      if on.step then on.step(e, events, s) end
    elseif e.kind == "rewind" or e.kind == "travel" then
      local from = s.state.tick
      local to = on.travel and on.travel(e, from, s)
      if to == nil then to = math.min(e.tick, from) end
      if to then session.travel(s, to) end
      if on.travelled then on.travelled(e, from, s) end
    elseif e.kind == "mark" then
      if on.mark then on.mark(e, s) end
    end
  end
  return s
end

return headless
