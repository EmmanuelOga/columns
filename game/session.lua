-- game.session: the part of the game screen (game/single.lua) that is not drawing, sound or
-- love: the game's core.timeline, the playhead and its playback rate, the rewind key, the
-- recording of the game. Pure (no love), so the fuzzer (tools/fuzz.lua), the replayer
-- (tools/replay.lua) and the tests drive exactly what the game drives.
--
-- The playhead. s.T is a real number of ticks: its integer part is a tick of the timeline, its
-- fraction the progress towards the next tick. s.rate is the signed playback rate (1 = normal
-- speed). Each frame session.advance moves T by dticks * rate. Going forward at the head of
-- the timeline, every integer boundary T crosses takes one sim step with that tick's input
-- (game.input sampled once per tick), so any forward rate steps the right number of ticks.
-- Going backward nothing is stepped or forgotten: T moves into the recorded past (never below
-- 0). In the final phases ("won", "over") the head stops and T runs on past it ("this long
-- after the end": the end-of-game animations need the time).
--
-- The rewind key. While it is held the rate is -rewindSpeed(held), held = ticks of real time
-- since the press: session.REWIND.START (half speed) at first, doubling every
-- REWIND.DOUBLING ticks (1x after a second, 2x after two ...) up to REWIND.MAX; T stops at 0.
-- On release play resumes from the playhead: the timeline is truncated at floor(T) (the future
-- after it is forgotten, logged in the recording as "the game went back to that tick"), T keeps
-- its fraction (a frame depends only on the ticks up to floor(T), so nothing on screen moves),
-- game.input's state is reset (keys pressed while rewinding never reach the game), and the
-- rate ramps back from 0 to the set rate over REWIND.RAMP ticks. The acceleration starts over
-- on the next press. There is no rewind after the level is won; from game over the game comes
-- back to life (a press long after the end starts back from the end, not from the playhead).
--
--   local s = session.new(level, { seed, w, h, config, levelNumber, version })
--   s.timeline, s.state (the live state at the head; replaced by a truncate: read it through s),
--   s.recording, s.T, s.rate
--   s.rewinds, s.rewound      presses of the rewind key, ticks of game time rewound in total
--   s.lost                    ticks played in futures a rewind forgot
--   session.advance(s, dticks, keys, hooks) -> steps   one frame: dticks ticks of real time
--                             (dt * 60). steps = { { tick, actions, events }, ... } the sim
--                             steps taken. hooks (tests): before(state, actions) and
--                             after(state, actions, events) around each step, and
--                             actions(tick, actions) -> the actions to use instead
--   session.step(s, actions) -> events   one tick at the head: timeline.step and the recording
--   session.setRate(s, r)     the rate when the rewind key is not held (slow motion, fast
--                             forward; negative plays the past backwards without stepping)
--   session.startRewind(s) -> pressed     the rewind key went down (false after a win)
--   session.stopRewind(s, keys) -> tick   it went up: truncate at floor(T), reset keys
--   session.rewinding(s), session.canRewind(s), session.accepts(s, action) (a game action)
--   session.rewindSpeed(held), session.rewindDistance(h0, h1)   the curve
--   session.travel(s, t)      the game goes back to tick t at once (T = t, truncate): the
--                             replayer and the harness
--   session.mark(s) -> tick   the MARK key: the playhead's tick, in the recording and the notes
--   session.frame(s, options) -> game.frame data at the playhead

local timeline  = require("core.timeline")
local input     = require("game.input")
local recording = require("game.recording")
local frame     = require("game.frame")

local min, max, floor = math.min, math.max, math.floor

local session = {}

session.REWIND = {
  START = 0.5,     -- the rate as the key goes down (times normal speed)
  DOUBLING = 60,   -- ticks of holding that double it
  MAX = 64,        -- the fastest
  RAMP = 15,       -- ticks for the rate to come back from 0 to 1 after a release
}
local R = session.REWIND

function session.new(level, o)
  o = o or {}
  local s = { level = level, T = 0, rate = 1, target = 1, ramp = nil, isRewinding = false, held = 0,
              rewinds = 0, rewound = 0, lost = 0, notes = {}, frames = frame.new() }
  s.timeline = timeline.new(level, { seed = o.seed, w = o.w, h = o.h, config = o.config })
  s.state = timeline.state(s.timeline)
  local number = o.levelNumber
  if number == nil then number = level.number end
  s.recording = recording.new{ level = number, seed = o.seed, w = o.w, h = o.h, config = o.config, version = o.version }
  return s
end

-- the rewind speed after the key was held for held ticks (a positive number of times normal)
function session.rewindSpeed(held)
  return min(R.MAX, R.START * 2 ^ (held / R.DOUBLING))
end

-- ticks of game time the playhead goes back while the key is held from h0 to h1 ticks
local LN2 = math.log(2)
local CAP = R.DOUBLING * math.log(R.MAX / R.START) / LN2 -- held ticks when MAX is reached
local function area(h) -- integral of rewindSpeed from 0 to h
  if h <= CAP then return R.START * R.DOUBLING / LN2 * (2 ^ (h / R.DOUBLING) - 1) end
  return area(CAP) + R.MAX * (h - CAP)
end
function session.rewindDistance(h0, h1) return area(h1) - area(h0) end

function session.canRewind(s) return s.state.phase ~= "won" end
function session.rewinding(s) return s.isRewinding end

-- whether a key press of a game action reaches game.input now
function session.accepts(s, action)
  if s.isRewinding or action == nil then return false end
  local phase = s.state.phase
  return phase ~= "won" and phase ~= "over"
end

function session.setRate(s, r)
  s.target, s.ramp = r, nil
end

-- forget the future after tick t (t < head)
local function cut(s, t)
  local tl = s.timeline
  local head = timeline.head(tl)
  if t >= head then return end
  s.lost = s.lost + head - t
  timeline.truncate(tl, t)
  s.state = timeline.state(tl)
  recording.travel(s.recording, t)
  local notes = s.notes
  while #notes > 0 and notes[#notes].tick > t do notes[#notes] = nil end
end

function session.travel(s, t)
  cut(s, t)
  s.T = t
end

function session.startRewind(s)
  if s.isRewinding or not session.canRewind(s) then return false end
  s.isRewinding, s.held = true, 0
  -- (after the end the playhead ran on: the rewind starts from the end itself)
  local head = timeline.head(s.timeline)
  if s.T > head + 1 then s.T = head + 1 - 1e-9 end
  s.rewindFrom = min(s.T, head)
  s.rewinds = s.rewinds + 1
  s.rate = -session.rewindSpeed(0)
  return true
end

function session.stopRewind(s, keys)
  if not s.isRewinding then return nil end
  s.isRewinding = false
  local head = timeline.head(s.timeline)
  local at = min(s.T, head)
  s.rewound = s.rewound + max(0, s.rewindFrom - at)
  local t = floor(at)
  cut(s, t)
  if keys then input.reset(keys) end
  s.ramp, s.rate = 0, 0
  return t
end

function session.step(s, actions)
  if timeline.final(s.timeline) then return {} end
  local events = timeline.step(s.timeline, actions)
  recording.step(s.recording, actions)
  return events
end

function session.advance(s, dticks, keys, hooks)
  local steps = {}
  if dticks ~= dticks or dticks <= 0 then return steps end -- (NaN too)
  local tl = s.timeline
  if s.isRewinding then
    local h0, h1 = s.held, s.held + dticks
    s.held = h1
    s.rate = -session.rewindSpeed(h1)
    s.T = max(0, s.T - session.rewindDistance(h0, h1))
    return steps
  end
  local dist
  if s.ramp then
    local r0, r1 = s.ramp, min(R.RAMP, s.ramp + dticks)
    dist = s.target * ((r1 * r1 - r0 * r0) / (2 * R.RAMP) + (dticks - (r1 - r0)))
    if r1 < R.RAMP then s.ramp, s.rate = r1, s.target * r1 / R.RAMP else s.ramp, s.rate = nil, s.target end
  else
    dist, s.rate = s.target * dticks, s.target
  end
  if dist < 0 then
    s.T = max(0, s.T + dist)
    return steps
  end
  local T = s.T + dist
  while not timeline.final(tl) and T >= timeline.head(tl) + 1 do
    local actions = keys and input.tick(keys) or {}
    if hooks and hooks.actions then actions = hooks.actions(timeline.head(tl) + 1, actions) end
    if hooks and hooks.before then hooks.before(s.state, actions) end
    local events = session.step(s, actions)
    steps[#steps + 1] = { tick = s.state.tick, actions = actions, events = events }
    if hooks and hooks.after then hooks.after(s.state, actions, events) end
  end
  s.T = T
  return steps
end

function session.mark(s)
  local tick = min(floor(s.T), timeline.head(s.timeline))
  recording.mark(s.recording, tick)
  local notes, i = s.notes, #s.notes + 1
  while i > 1 and notes[i - 1].tick > tick do i = i - 1 end -- sorted by tick, stable
  table.insert(notes, i, { tick = tick, text = "Marked tick " .. tick .. " for review" })
  return tick
end

-- the frame at the playhead. options as for game.frame; rate, rewinding and notes are the
-- session's.
function session.frame(s, options)
  local o = {}
  for k, v in pairs(options or {}) do o[k] = v end
  o.rate, o.rewinding, o.notes = s.rate, s.isRewinding, s.notes
  return frame.at(s.frames, s.timeline, s.T, o)
end

return session
