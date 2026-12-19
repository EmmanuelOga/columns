-- game.app: the in-level game loop every front end shares, and the contract between it and a
-- front end. Pure Lua 5.1 (no love): the LÖVE screen (game/single.lua), the headless front end
-- (frontends/headless.lua, the tests and the fuzzer) and the terminal one (frontends/tui/) all
-- play a level through these functions, so they play exactly the same game.
--
-- THE CONTRACT
--
-- What a front end gives the loop (all but present may be left out):
--   time       app.update(g, dt): dt seconds of real time since the last update (at most
--              app.MAX_DT are caught up after a stall). The simulation runs at 60 ticks per
--              second whatever the update rate: T moves by dt * 60 * rate ticks and one sim step
--              is taken per tick boundary crossed at the head. (app.advance(g, dticks) is the
--              same in ticks, unclamped: simulated time.)
--   input      app.press(g, action) / app.release(g, action) when the key of an action goes down
--              / up. Actions (app.ACTIONS): "left", "right", "rotateUp", "rotateDown",
--              "softDrop", "hardDrop" (game actions, key repeat is game.input's job), "rewind"
--              (held: the playhead runs backwards, faster and faster; released: play resumes
--              there), "mark" ("that looked wrong": the tick is marked in the recording, which
--              is saved), "pause" (any rewind ends; press returns "pause" and the front end
--              shows its pause screen; app.resume(g) when the level is shown again).
--   frontend   the table given to app.new:
--     present(data, info)          the frame to show: data is game.frame's plain data for the
--                                  playhead (gems, piece, particles, shake, osd, info lines,
--                                  score, timer, next, danger, stats, stripes, indicator; see
--                                  game/frame.lua), info the level's static information
--                                  { number, name, message, timer, music, background }. Called
--                                  by app.new and by every update. Required.
--     sound(name, pitch, volume)   play a one-shot sound cue (names: crackers, destroy, drop,
--                                  floor, rotate, shock, thunder, score, nonfit, alarm; see
--                                  game.frame.cues), in the order they happen.
--     rewindSound(speed)           the rewind loop: speed = times normal speed (positive) while
--                                  rewinding, nil = silence. Called on every update.
--     save(rec, state, name)       persist the game.recording rec (with the live state for its
--                                  fingerprint) under name (nil: choose one) -> the name used,
--                                  or nil. Called when a level is left (app.leave) and on mark.
--     reach(number)                progress: the level number the player may now play (called
--                                  once when a level is won).
--
-- What the loop gives back:
--   app.new(level, o) -> g   o = { frontend, number = the level's number, seed, w, h, config,
--                             version, scores = a game.scoreKeeper carried over from the levels
--                             before, options = game.frame options (default app.OPTIONS) }
--   app.update / advance -> result, steps   result: nil while the level goes on; "over" or
--                             "won" once the level has ended and its end message has left the
--                             screen (not while rewinding: rewinding out of game over is play
--                             again); steps: the sim steps taken (game.session.advance)
--   app.frame(g)              the frame presented last
--   app.leave(g)              the level is no longer shown (pause, end, quit): ends a rewind,
--                             saves the recording
--   app.save(g) -> name       saves the recording now
--   g.session (game.session: timeline, T, rate, recording), g.scores (game.scoreKeeper),
--   g.level, g.info, g.options, g.keys (game.input)
--
-- Nothing here reads a clock, a global or math.random: a level played with the same dt and the
-- same presses and releases at the same updates is the same game, frames and sounds included.

local session     = require("game.session")
local input       = require("game.input")
local frame       = require("game.frame")
local view        = require("game.view")
local timeline    = require("core.timeline")
local scoreKeeper = require("game.scoreKeeper")
local loader      = require("game.levelLoader")

local min = math.min

local app = {}

app.MAX_DT = 0.25         -- seconds of game time caught up at most after a stall
app.TICKS_PER_SECOND = 60
app.BOARD = { w = 9, h = 21 }

app.ACTIONS = { "left", "right", "rotateUp", "rotateDown", "softDrop", "hardDrop", "rewind", "mark", "pause" }
local GAME_ACTION = {}
for _, a in ipairs(input.ACTIONS) do GAME_ACTION[a] = true end

-- the game.frame options of the game (the LÖVE screen takes the same values from
-- game.constants: tests/constants_test.lua checks they agree)
app.OPTIONS = { hidden = 0, infoLines = 7, colors = 6, columnHeight = 3, maxTime = view.TIMER.MAX_TIME }

local NOOP = function() end

function app.new(level, o)
  o = o or {}
  local fe = o.frontend or {}
  local number = o.number
  if number == nil then number = level.number end
  local g = { level = level, number = number, fe = fe, keys = input.new() }
  g.session = session.new(level, { seed = o.seed, w = o.w or app.BOARD.w, h = o.h or app.BOARD.h, config = o.config,
                                   levelNumber = number, version = o.version })
  g.scores = o.scores or scoreKeeper()
  g.scores.attach(g.session.state)
  local options = {}
  for k, v in pairs(o.options or app.OPTIONS) do options[k] = v end
  options.baseScore = g.scores.baseScore()
  g.options = options
  g.info = { number = number, name = level.name, message = level.message, timer = level.timer,
             music = level.music, background = level.background }
  g.data = session.frame(g.session, options)
  if fe.present then fe.present(g.data, g.info) end
  return g
end

function app.frame(g) return g.data end

local function rewindSound(g, speed) (g.fe.rewindSound or NOOP)(speed) end

-- the rewind key went up (or the level is left while it is held): play resumes at the playhead
function app.stopRewind(g)
  local s = g.session
  local lost, rewound = s.lost, s.rewound
  local t = session.stopRewind(s, g.keys)
  if t then
    g.scores.attach(s.state)
    g.scores.rewound(s.rewound - rewound, s.lost - lost)
    rewindSound(g, nil)
  end
  return t
end

-- -> "pause" (the front end shows its pause screen), "rewind" (a rewind started), "mark" (the
-- tick marked), or nil
function app.press(g, action)
  local s = g.session
  if action == nil then return nil end
  if action == "pause" then
    app.stopRewind(g)
    return "pause"
  elseif action == "rewind" then
    return session.startRewind(s) and "rewind" or nil
  elseif action == "mark" then
    -- not a game action; it works while rewinding too
    session.mark(s)
    app.save(g)
    return "mark"
  end
  if not GAME_ACTION[action] then error("game.app: unknown action '" .. tostring(action) .. "'", 2) end
  if not session.accepts(s, action) then return nil end
  g.scores.keyPress()
  input.press(g.keys, action)
  return nil
end

-- -> the tick play resumes from, when it ended a rewind
function app.release(g, action)
  if action == "rewind" then return app.stopRewind(g) end
  if GAME_ACTION[action] then input.release(g.keys, action) end
  return nil
end

function app.resume(g)
  input.reset(g.keys) -- keys released while away (e.g. in the pause menu) are forgotten
end

function app.save(g)
  local save = g.fe.save
  if not save then return nil end
  local s = g.session
  local ok, name = pcall(save, s.recording, s.state, g.recordingName)
  if ok and name then
    g.recordingName = name
  elseif not ok then
    print("Could not save the recording: " .. tostring(name))
  end
  return ok and name or nil
end

function app.leave(g)
  app.stopRewind(g)
  rewindSound(g, nil)
  app.save(g)
end

-- one update: dticks ticks of real time (hooks: game.session.advance's, for the tests)
function app.advance(g, dticks, hooks)
  local s, fe = g.session, g.fe
  local T0 = s.T
  local steps = session.advance(s, dticks, g.keys, hooks)
  local tl = s.timeline
  local forward = s.T > T0 and not s.isRewinding

  -- the sounds of what happened in (T0, T]
  local cues = forward and frame.cues(s.frames, tl, T0, s.T, g.options) or {}
  if s.isRewinding then rewindSound(g, -s.rate) else rewindSound(g, nil) end

  local data = session.frame(s, g.options)
  g.data = data
  if forward then
    if data.score.rolling then cues[#cues + 1] = { name = "score" } end
    if data.piece and data.piece.blink then cues[#cues + 1] = { name = "nonfit" } end
    -- the timer's alarm, while its countdown is in the red
    if g.info.timer and data.timer and view.timerCritical(data.timer) then cues[#cues + 1] = { name = "alarm" } end
  end
  if fe.sound then
    for _, c in ipairs(cues) do fe.sound(c.name, c.pitch, c.volume) end
  end
  if fe.present then fe.present(data, g.info) end

  -- the end: once the "Game Over!" / "You Won!" message has left the screen
  local result
  if not s.isRewinding and s.T >= timeline.head(tl) + 1 and data.osd == nil then
    if data.phase == "over" then result = "over" elseif data.phase == "won" then result = "won" end
  end
  if result == "won" and not g.reached then
    g.reached = true
    if fe.reach and type(g.number) == "number" then fe.reach(loader.after(g.number) or g.number + 1) end
  end
  return result, steps
end

function app.update(g, dt)
  return app.advance(g, min(dt, app.MAX_DT) * app.TICKS_PER_SECOND)
end

return app
