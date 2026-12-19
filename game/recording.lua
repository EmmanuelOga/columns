-- game.recording: a log of everything needed to replay a played level exactly. Pure (no love):
-- the game screen feeds it (through game.session) and game.recordings writes it to disk;
-- tools/replay.lua plays it back headless.
--
--   local rec = recording.new{ level = n | "endless", seed = s, w = 9, h = 21, config = {...}?,
--                              version = "2.0.0" }
--   recording.step(rec, input)      one sim.step with this input (a table of booleans)
--   recording.travel(rec, tick)     the game went back to tick (a rewind: game.session.travel)
--   recording.mark(rec, tick)       the player's "that looked wrong" mark at tick
--   recording.export(rec, state)    -> plain table to save (see below), with the fingerprint
--                                      of the state the game has now
--   recording.entries(data)         -> array of { kind = "step", input = {...} } |
--                                      { kind = "travel", tick = t } | { kind = "mark", tick = t }
--                                      | (format 1 only) { kind = "rewind", tick = t }, from an
--                                      exported (or loaded) table; an error for a format newer
--                                      than this code knows
--   recording.fingerprint(state)    -> a short string that changes when anything in the state
--                                      (but the level) changes
--
-- The log is a journal of everything the player did, abandoned futures included (a mark can be
-- in one), so it is not derived from the core.timeline, which forgets a future it is truncated
-- out of. Only steps that advanced the game are logged (none in "won" or "over").
-- Exported table:
--   { format = 2, version, level, seed, w, h, config, ticks = steps logged,
--     log = "12 l lu 40 ^317 #250 ...", final = fingerprint, finalTick = state.tick }
-- log tokens: a number n = n steps with no input; letters = one step with these actions
-- (l left, r right, u rotateUp, d rotateDown, s softDrop, h hardDrop); "^t" = the game went back
-- to tick t; "#t" = a mark at tick t.
-- Format 1 (before the timeline) had "<t" = a rewind pressed at tick t, where game.history's
-- rule chose how far back; tools/replay.lua replays those with game.session.rewind, the same
-- rule, and its steps in "won" or "over" (logged then) change nothing.

local recording = {}

recording.FORMAT = 2

local LETTERS = { { "left", "l" }, { "right", "r" }, { "rotateUp", "u" }, { "rotateDown", "d" },
                  { "softDrop", "s" }, { "hardDrop", "h" } }
local ACTION = {}
for _, p in ipairs(LETTERS) do ACTION[p[2]] = p[1] end

function recording.new(o)
  return { level = o.level, seed = o.seed, w = o.w, h = o.h, config = o.config, version = o.version,
           log = {}, ticks = 0 }
end

function recording.encode(input)
  local s = ""
  if input then
    for _, p in ipairs(LETTERS) do if input[p[1]] then s = s .. p[2] end end
  end
  return s
end

function recording.decode(token)
  local input = {}
  for i = 1, #token do
    local a = ACTION[string.sub(token, i, i)]
    if not a then error("game.recording: unknown action letter in '" .. token .. "'") end
    input[a] = true
  end
  return input
end

function recording.step(rec, input)
  local token = recording.encode(input)
  local log = rec.log
  rec.ticks = rec.ticks + 1
  if token == "" then
    if type(log[#log]) == "number" then log[#log] = log[#log] + 1 else log[#log + 1] = 1 end
  else
    log[#log + 1] = token
  end
end

function recording.travel(rec, tick) rec.log[#rec.log + 1] = "^" .. tick end
function recording.mark(rec, tick) rec.log[#rec.log + 1] = "#" .. tick end

-- a polynomial hash of a canonical dump of the state (sorted keys; the level left out).
local function dump(v, out)
  local t = type(v)
  if t == "table" then
    local keys = {}
    for k in pairs(v) do if k ~= "level" then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b)
      if type(a) == type(b) then return a < b end
      return type(a) == "number"
    end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do
      out[#out + 1] = tostring(k)
      out[#out + 1] = "="
      dump(v[k], out)
      out[#out + 1] = ","
    end
    out[#out + 1] = "}"
  else
    out[#out + 1] = tostring(v)
  end
end

function recording.fingerprint(state)
  local out = {}
  dump(state, out)
  local text, hash = table.concat(out), 7
  for i = 1, #text do hash = (hash * 31 + string.byte(text, i)) % 2147483647 end
  return string.format("t%d-%s-p%d-s%d-%08x", state.tick, state.phase, state.pieces, state.score.score, hash)
end

function recording.export(rec, state)
  local log = {}
  for i, v in ipairs(rec.log) do log[i] = tostring(v) end
  return { format = recording.FORMAT, version = rec.version, level = rec.level, seed = rec.seed,
           w = rec.w, h = rec.h, config = rec.config, ticks = rec.ticks, log = table.concat(log, " "),
           final = state and recording.fingerprint(state) or nil, finalTick = state and state.tick or nil }
end

function recording.entries(data)
  local format = data.format or 1
  if format > recording.FORMAT then
    error(string.format("game.recording: the recording is in format %s, newer than this game's %d", tostring(format), recording.FORMAT), 2)
  end
  local out = {}
  for token in string.gmatch(data.log or "", "%S+") do
    local n = tonumber(token)
    local first = string.sub(token, 1, 1)
    if n then
      for _ = 1, n do out[#out + 1] = { kind = "step", input = {} } end
    elseif first == "^" then
      out[#out + 1] = { kind = "travel", tick = tonumber(string.sub(token, 2)) }
    elseif first == "<" and format == 1 then
      out[#out + 1] = { kind = "rewind", tick = tonumber(string.sub(token, 2)) }
    elseif first == "#" then
      out[#out + 1] = { kind = "mark", tick = tonumber(string.sub(token, 2)) }
    else
      out[#out + 1] = { kind = "step", input = recording.decode(token) }
    end
  end
  return out
end

return recording
