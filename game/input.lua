-- game.input: turns key-down / key-up notifications into the one-shot actions core.sim takes
-- per tick (left, right, rotateUp, rotateDown, softDrop, hardDrop), plus "rewind", which is
-- the game screen's (it must be taken out before the actions go to sim.step). Pure: no love calls, so
-- it can be unit tested. Key repeat lives here, counted in ticks, so it is the same at any
-- frame rate.
--
--   local keys = input.new()
--   input.press(keys, action)      a key bound to action went down
--   input.release(keys, action)    it went up
--   input.tick(keys) -> actions    call once per sim tick, before sim.step; returns a table
--                                  of booleans for this tick
--   input.reset(keys)              forget everything (when the screen is left, e.g. pause)
--   input.held(keys, action)       whether the key of action is down
--
-- Rules:
--   * every press acts on a later tick, even when the key is released before that tick
--     (presses are queued; one queued press of an action is used per tick);
--   * rotateUp, rotateDown and hardDrop act once per press;
--   * left, right, softDrop and rewind also repeat while held: the first repeat comes
--     REPEAT_DELAYS[action] (default REPEAT_DELAY) ticks after the press, then one every
--     REPEAT_RATE[action] ticks;
--   * left and right held together: only the most recently pressed one repeats. When it is
--     released the other one starts its repeat delay again.

local input = {}

input.REPEAT_DELAY = 10
input.REPEAT_DELAYS = { rewind = 20 } -- a tap held a little long should not rewind twice
input.REPEAT_RATE = { left = 3, right = 3, softDrop = 2, rewind = 8 }

input.ACTIONS = { "left", "right", "rotateUp", "rotateDown", "softDrop", "hardDrop", "rewind" }

local OPPOSITE = { left = "right", right = "left" }

local function new()
  local keys = { order = 0 }
  for _, action in ipairs(input.ACTIONS) do
    keys[action] = { held = false, queued = 0, ticks = 0, pressedAt = 0 }
  end
  return keys
end

function input.new() return new() end

function input.reset(keys)
  local fresh = new()
  for k, v in pairs(fresh) do keys[k] = v end
end

local function get(keys, action)
  local a = keys[action]
  if not a then error("game.input: unknown action '" .. tostring(action) .. "'", 3) end
  return a
end

function input.press(keys, action)
  local a = get(keys, action)
  keys.order = keys.order + 1
  a.queued = a.queued + 1
  a.held = true
  a.ticks = 0
  a.pressedAt = keys.order
end

function input.release(keys, action)
  local a = get(keys, action)
  if not a.held then return end
  a.held = false
  local other = OPPOSITE[action] and keys[OPPOSITE[action]]
  -- the other direction takes over: it waits for the repeat delay again.
  if other and other.held and a.pressedAt > other.pressedAt then other.ticks = 0 end
end

-- whether a held key repeats on this tick.
local function repeats(keys, action, a)
  local rate = input.REPEAT_RATE[action]
  if not (rate and a.held) then return false end
  local other = OPPOSITE[action] and keys[OPPOSITE[action]]
  if other and other.held and other.pressedAt > a.pressedAt then return false end
  local delay = input.REPEAT_DELAYS[action] or input.REPEAT_DELAY
  return a.ticks >= delay and (a.ticks - delay) % rate == 0
end

function input.held(keys, action)
  return get(keys, action).held
end

function input.tick(keys)
  local actions = {}
  for _, action in ipairs(input.ACTIONS) do
    local a = keys[action]
    if a.queued > 0 then
      a.queued = a.queued - 1
      actions[action] = true
    elseif repeats(keys, action, a) then
      actions[action] = true
    end
    if a.held then a.ticks = a.ticks + 1 end
  end
  return actions
end

return input
