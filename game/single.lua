-- game.single: the single player game screen.
--
-- It owns one game.session (the game's core.timeline, the playhead T and its rate, the rewind
-- key, the recording) and draws game.frame's data for the playhead: everything on screen is a
-- function of the timeline and T (game/frame.lua), so moving T backwards (the rewind key)
-- shows the past exactly as it was drawn, and nothing here keeps presentation state of its own
-- beyond what LÖVE needs (sprite batches, fonts, the background's ambient effects).
--
-- Each love.update: session.advance moves T by dt * 60 * rate ticks (one sim step per tick
-- boundary crossed at the head, with that tick's game.input actions), then the sounds of the
-- events crossed going forward (frame.cues) are played, the frame for the new T is computed
-- and kept for love.draw. While rewinding no event sound plays; a looping cue whose pitch
-- follows the rewind speed does.
--
-- The recording (game.recording) is saved into the save directory's recordings/ (game.recordings)
-- whenever the screen is left (pause, game over, next level, restart, exit), on quit, and when
-- the player presses the MARK key ("that looked wrong"): tools/replay.lua replays it headless.
local K = require('game.constants')
local LG = love.graphics

local input = require('game.input')
local session = require('game.session')
local frame = require('game.frame')
local timeline = require('core.timeline')
local recordings = require('game.recordings')

local timing = require('utils.timing')
local sounds = require('game.sounds')
local scoreKeeper = require('game.scoreKeeper')
local levelLoader = require('game.levelLoader')

local particles = require('game.render.bursts')
local osd    = require('game.render.osd')
local chunky = require('game.render.chunky')

local rboard   = require('game.render.gems.board')
local rhud     = require('game.render.hudSingle').render
local rthunder = require('game.render.thunder')
local rscores  = require('game.render.scores')
local rtimer   = require('game.render.hud.timer')

local MAX_DT = 0.25 -- seconds of game time caught up at most after a stall

-- the smoke test (tools/smoke.lua) plays with a fixed seed.
local SMOKE_SEED = os.getenv("COLUMNS_SMOKE") == "1" and 20261218 or nil

-- K.KEYS_SINGLE names -> game.input actions (REWIND and MARK are the screen's own keys).
local KEY_ACTIONS = {
  LEFT = "left", RIGHT = "right", RUP = "rotateUp", RDOWN = "rotateDown", DOWN = "softDrop", DROP = "hardDrop",
}

local function actionFor(key)
  for name, action in pairs(KEY_ACTIONS) do
    if K.KEYS_SINGLE[name] == key then return action end
  end
end

local MAX_SONG_SECONDS = 60 * 5 -- do not bore the player.

local function singlePlayer(levelNumber, prevScores)
  local level = levelLoader(levelNumber or 1)
  if not level then error("game.single: there is no level " .. tostring(levelNumber)) end

  local game = session.new(level, { seed = SMOKE_SEED or os.time(), w = K.BOARD_WIDTH, h = K.BOARD_HEIGHT,
                                    levelNumber = levelNumber or 1, version = COLUMNS_VERSION })

  local self = { level = level, scores = prevScores or scoreKeeper() }
  self.scores.attach(game.state)

  local options = {
    hidden = K.HIDDEN_LINES, infoLines = K.NUM_MESSAGES, colors = K.NUM_GEMS,
    columnHeight = K.COLUMN_HEIGHT, maxTime = K.TIMER.MAX_TIME, baseScore = self.scores.baseScore(),
  }

  -- read-only access for the pause menu and the smoke test.
  function self.getState() return game.state end
  function self.getSession() return game end
  function self.frameOptions() return options end

  local data = session.frame(game, options) -- what is drawn: the frame at the playhead
  function self.frame() return data end

  -- what the timer window shows.
  function self.countdown() return data.timer end

  local keys     = input.new()
  local background = level.background
  local mode -- the background mode set last
  local keyRepeat  -- LÖVE's key repeat setting before this screen
  local recordingName -- the file the recording of this game is saved to (chosen on the first save)

  local function setBackground(m)
    if m ~= mode then mode = m; chunky.setMode(m) end
  end

  -- writes the recording; a failure is printed and otherwise ignored.
  function self.saveRecording()
    local ok, name = pcall(recordings.save, game.recording, game.state, recordingName)
    if ok and name then
      recordingName = name
    elseif not ok then
      print("Could not save the recording: " .. tostring(name))
    end
    return ok and name or nil
  end
  function self.recordingName() return recordingName end

  -- a little less boredom in the endless mode. Randomize the bg every while.
  local chunkySetter
  if level.number == "endless" then
    chunkySetter = timing.interval(60 * 5, function() background = chunky.randomMode(); mode = nil end)
  end

  -- not after a level is won; from game over it brings the game back to life.
  function self.canRewind() return session.canRewind(game) end
  function self.rewinding() return session.rewinding(game) end

  -- the rewind key went down
  function self.startRewind() return session.startRewind(game) end

  -- the rewind key went up: play resumes from the playhead
  function self.stopRewind()
    local lost, rewound = game.lost, game.rewound
    local t = session.stopRewind(game, keys)
    if t then
      self.scores.attach(game.state)
      self.scores.rewound(game.rewound - rewound, game.lost - lost)
      sounds.rewindCue(nil)
    end
    return t
  end

  self.onEnter = function()
    if level.number == "endless" then sounds.shuffleTime = MAX_SONG_SECONDS end
    mode = nil
    setBackground(data.stripes and "stripes" or background)
    sounds.bgm(level.music)
    -- key repeat is game.input's job here; menus keep LÖVE's.
    keyRepeat = love.keyboard.hasKeyRepeat()
    love.keyboard.setKeyRepeat(false)
    input.reset(keys) -- keys released while away (e.g. in the pause menu) are forgotten
    recordings.setActive(self.saveRecording) -- saved on quit
  end

  self.onExit = function()
    self.stopRewind() -- (leaving while the key is held: play resumes from the playhead)
    sounds.rewindCue(nil)
    self.saveRecording()
    recordings.setActive(nil)
    sounds.shuffleTime = false -- make sure shuffle gets reseted after exiting the game state.
    if keyRepeat ~= nil then love.keyboard.setKeyRepeat(keyRepeat) end
  end

  -- the rewind indicator: a small "<<" and the rate (or ">" and the rate, slow / fast motion)
  local function renderIndicator(ind)
    local x, y = K.SINGLE.BOARD.x + K.SINGLE.BOARD.w, K.SINGLE.BOARD.y
    local r = math.abs(ind.rate)
    local text = (ind.rewinding and "<< " or "> ") .. (r >= 10 and string.format("%d", r) or string.format("%.1f", r)) .. "x"
    local f = K.DEFAULT_FONT
    LG.setFont(f)
    LG.setBlendMode("alpha")
    LG.setColor(1, 1, 1, 0.85)
    LG.print(text, x - f:getWidth(text) - 6, y + 4)
  end

  self.draw = function()
    local board = K.SINGLE.BOARD
    LG.push()

    if K.SHAKE_ENABLED and (data.shake.x ~= 0 or data.shake.y ~= 0) then
      LG.translate(data.shake.x * K.BOARD_SHAKE_OFFSET / 2, data.shake.y * K.BOARD_SHAKE_OFFSET / 2)
    end
    rhud({
      time = data.timer,
      level = level,
      info = data.info.lines,
      light = data.info.light,
      next = data.next,
      stats = data.stats,
      danger = data.danger,
    })
    rboard.render(data, board.x, board.y)

    LG.setBlendMode("add")
    if K.PARTICLES_ENABLED then particles.render(data.particles, board.x, board.y) end

    rthunder.render(data.thunder)

    LG.setBlendMode("add")
    osd.render(data.osd)

    rscores.score(data.score.shown, K.SINGLE.SCORE.x, K.SINGLE.SCORE.y)
    if data.indicator then renderIndicator(data.indicator) end
    LG.pop()
  end

  local UPDATABLES = {
    rboard, require("game.render.gems.arrows"), require('game.render.gems.burn'), require("game.render.globalTweens")
  }
  self.update = function(dt)
    local T0 = game.T
    session.advance(game, math.min(dt, MAX_DT) * 60, keys)
    local tl = game.timeline
    local forward = game.T > T0 and not game.isRewinding

    -- the sounds of what happened in (T0, T]
    if forward then
      for _, c in ipairs(frame.cues(game.frames, tl, T0, game.T, options)) do
        sounds.sfx(c.name, c.pitch, c.volume)
      end
    end
    if game.isRewinding then sounds.rewindCue(-game.rate) else sounds.rewindCue(nil) end

    data = session.frame(game, options)
    setBackground(data.stripes and "stripes" or background)

    if chunkySetter then chunkySetter(dt) end
    for _, u in ipairs(UPDATABLES) do u.update(dt) end

    if forward then
      if data.score.rolling then sounds.sfx("score") end
      if data.piece and data.piece.blink then sounds.sfx("nonfit") end
      -- the timer's alarm, while its countdown is in the red (it is a 'seq' effect: one at a time).
      if level.timer and data.timer and rtimer.isCritical(data.timer) then sounds.sfx("alarm") end
    end

    -- the end: once the "Game Over!" / "You Won!" message has left the screen.
    if not game.isRewinding and game.T >= timeline.head(tl) + 1 and data.osd == nil then
      if data.phase == "over" then return require('game.menus.gameOver')(self) end
      if data.phase == "won" then return require("game.menus.next")(self) end
    end
  end

  self.keypressed = function(key)
    if key == 'escape' then
      self.stopRewind()
      return require('game.menus.pause')(self)
    end
    if key == K.KEYS_SINGLE.REWIND then
      self.startRewind()
      return
    end
    -- "that looked wrong": a mark in the recording (the playhead's tick), saved at once. Not a
    -- game action; it works while rewinding too.
    if key == K.KEYS_SINGLE.MARK then
      session.mark(game)
      self.saveRecording()
      return
    end
    local action = actionFor(key)
    if not session.accepts(game, action) then return end

    self.scores.keyPress()
    input.press(keys, action)
  end

  self.keyreleased = function(key)
    if key == K.KEYS_SINGLE.REWIND then
      self.stopRewind()
      return
    end
    local action = actionFor(key)
    if action then input.release(keys, action) end
  end

  return self
end

return singlePlayer
