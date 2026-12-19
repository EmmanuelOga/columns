-- game.single: the single player game screen.
--
-- It owns one game.session (the core.sim state, its rewind checkpoints, the animations and the
-- recording of the game) and is the only caller of session.tick; nothing here writes to the
-- state. A rewind (game.history) replaces the whole state with one restored from a
-- checkpoint; every reader goes through `game.state` (getState, the score keeper's attach,
-- the renderers' arguments), so they all see the new one. Everything on screen is a function of that state, of the events sim.step returned
-- and of presentation-only animation state (game.anim, particles, messages, shake), which
-- resetPresentation() clears so the screen can be redrawn from the state alone.
--
-- The recording (game.recording) is saved into the save directory's recordings/ (game.recordings)
-- whenever the screen is left (pause, game over, next level, restart, exit), on quit, and when
-- the player presses the MARK key ("that looked wrong"): tools/replay.lua replays it headless.
--
-- Time: love.update adds dt to a backlog and runs one sim tick per 1/60 s (game.input turns
-- key presses into that tick's actions); the backlog is capped so a stall does not cause a
-- burst of ticks. Drawing interpolates with the part of the next tick already elapsed.
local K = require('game.constants')
local LG = love.graphics

local cell  = require('core.cell')
local input = require('game.input')
local view  = require('game.view')
local session = require('game.session')
local recordings = require('game.recordings')

local timing = require('utils.timing')
local sounds = require('game.sounds')
local scoreKeeper = require('game.scoreKeeper')
local levelLoader = require('game.levelLoader')

local bt     = require('game.render.bursts')
local osd    = require('game.render.osd')
local chunky = require('game.render.chunky')

local rboard   = require('game.render.gems.board')
local rhud     = require('game.render.hudSingle').render
local rinfo    = require('game.render.hud.info')
local rthunder = require('game.render.thunder')
local rscores  = require('game.render.scores')
local rtimer   = require('game.render.hud.timer')

local random = math.random

local STEP = 1 / 60     -- one sim tick
local MAX_BACKLOG = 0.25 -- seconds of game time caught up at most after a stall

-- the smoke test (tools/smoke.lua) plays with a fixed seed.
local SMOKE_SEED = os.getenv("COLUMNS_SMOKE") == "1" and 20261218 or nil

-- K.KEYS_SINGLE names -> game.input actions.
local KEY_ACTIONS = {
  LEFT = "left", RIGHT = "right", RUP = "rotateUp", RDOWN = "rotateDown", DOWN = "softDrop", DROP = "hardDrop",
  REWIND = "rewind", MARK = "mark",
}

local function actionFor(key)
  for name, action in pairs(KEY_ACTIONS) do
    if K.KEYS_SINGLE[name] == key then return action end
  end
end

local MAX_SONG_SECONDS = 60 * 5 -- do not bore the player.

-- the rewind cue, rate limited so holding the key is no strobe: the flash at most once per
-- REWIND_FLASH_TICKS, the sound at most once per REWIND_SOUND_TICKS (ticks of the screen).
local REWIND_FLASH_TICKS = 45
local REWIND_SOUND_TICKS = 12

local function singlePlayer(levelNumber, prevScores)
  local level = levelLoader(levelNumber or 1)
  if not level then error("game.single: there is no level " .. tostring(levelNumber)) end

  local game = session.new(level, { seed = SMOKE_SEED or os.time(), w = K.BOARD_WIDTH, h = K.BOARD_HEIGHT,
                                    levelNumber = levelNumber or 1, version = COLUMNS_VERSION })

  local self = { level = level, scores = prevScores or scoreKeeper() }
  self.scores.attach(game.state)

  -- read-only access for the pause menu and the smoke test.
  function self.getState() return game.state end
  function self.getSession() return game end

  -- what the timer window shows.
  function self.countdown()
    return view.countdownDisplay(game.state.countdown, game.state.config.countdownStart, K.TIMER.MAX_TIME)
  end

  local keys     = input.new()
  local messages = require("game.messages")()
  local quake    = require("game.quake")()
  local backlog  = 0
  local background = level.background
  local keyRepeat  -- LÖVE's key repeat setting before this screen
  local recordingName -- the file the recording of this game is saved to (chosen on the first save)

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

  -- the checkpoints for rewinding (the start of the level, then every spawned piece) are
  -- game.checkpoints.
  local clock = 0 -- ticks this screen has run, the sim's or not (the rewind cue's clock)
  local lastFlash, lastSound = -math.huge, -math.huge

  -- forget every running animation; the next draw shows the state alone.
  function self.resetPresentation()
    session.resetPresentation(game)
    quake.quake = 0
    backlog = 0
  end

  -- a little less boredom in the endless mode. Randomize the bg every while.
  local chunkySetter
  if level.number == "endless" then
    chunkySetter = timing.interval(60 * 5, function() background = chunky.randomMode() end)
  end

  -- info window, and the big on-screen display for the important ones.
  self.addMessage = function(msg, high)
    if high then osd.add(msg, function() rthunder.trigger() end) end
    rinfo.colorReset()
    messages.add(msg)
  end

  local function rewindCue()
    if clock - lastFlash >= REWIND_FLASH_TICKS then
      lastFlash = clock
      rthunder.trigger(0) -- the flash, without the thunder's sound
    end
    if clock - lastSound >= REWIND_SOUND_TICKS then
      lastSound = clock
      sounds.sfx("rotate", 0.5, 0.8)
    end
  end

  -- not after a level is won; from game over it brings the game back to life.
  function self.canRewind() return session.canRewind(game) end

  -- one rewind (game.history decides how far back). The abandoned future's animations,
  -- particles, big messages and info lines are dropped.
  local function afterRewind()
    self.scores.attach(game.state)
    self.scores.rewound()
    self.resetPresentation()
    bt.clear()
    osd.clear()
    messages.clear()
    for _, m in ipairs(self.scores.startMessages()) do self.addMessage(m.text, m.high) end
    self.addMessage("Rewind: piece " .. game.state.pieces)
    rewindCue()
  end

  function self.rewind()
    if not session.rewind(game) then return false end
    afterRewind()
    return true
  end

  local function burst(c)
    if c.y <= K.HIDDEN_LINES then return end
    local time = game.state.config.clearTicks * STEP
    local color = cell.color(c.before)
    if color > 0 then
      bt.explode(color, c.x, c.y - K.HIDDEN_LINES, time)
    else
      local evenOrOdd = random(2) -- let's try to emit less particles
      for i = 1, K.NUM_GEMS do
        if i % 2 == evenOrOdd then bt.explode(i, c.x, c.y - K.HIDDEN_LINES, time / K.NUM_GEMS) end
      end
    end
  end

  -- the animations and the finale were started by session.step.
  local function onCleared(e)
    sounds.sfx("crackers")
    for _, c in ipairs(e.result.cleared) do burst(c) end

    local msgs, effects = self.scores.clearedMessages(e)
    for _, m in ipairs(msgs) do self.addMessage(m.text, m.high) end
    if effects.stripes then chunky.setMode("stripes"); sounds.sfx("shock") end
  end

  local function handle(events)
    for _, e in ipairs(events) do
      local t = e.type
      if t == "moved" and e.cause == "input" then
        sounds.sfx("rotate", e.dx < 0 and 2.1 or 2.2)
      elseif t == "rotated" then
        sounds.sfx("rotate", 1.1)
      elseif t == "locked" then
        if e.hard then sounds.sfx("drop", 1.1) end
        sounds.sfx("drop", random() * 0.5 + 1.5)
      elseif t == "cleared" then
        onCleared(e)
      elseif t == "floorRose" then
        sounds.sfx("floor")
      elseif t == "won" then
        self.addMessage("You Won!", true)
      elseif t == "over" then
        self.addMessage("Game Over!", true)
      end
    end
  end

  self.onEnter = function()
    if level.number == "endless" then sounds.shuffleTime = MAX_SONG_SECONDS end
    chunky.setMode(background)
    sounds.bgm(level.music)
    osd.clear()
    -- key repeat is game.input's job here; menus keep LÖVE's.
    keyRepeat = love.keyboard.hasKeyRepeat()
    love.keyboard.setKeyRepeat(false)
    input.reset(keys) -- keys released while away (e.g. in the pause menu) are forgotten
    backlog = 0
    recordings.setActive(self.saveRecording) -- saved on quit
  end

  self.onExit = function()
    self.saveRecording()
    recordings.setActive(nil)
    sounds.shuffleTime = false -- make sure shuffle gets reseted after exiting the game state.
    osd.clear()
    if keyRepeat ~= nil then love.keyboard.setKeyRepeat(keyRepeat) end
  end

  self.draw = function()
    local alpha = backlog / STEP
    local now = game.state.tick + alpha

    LG.push()

    if K.SHAKE_ENABLED then quake.apply() end
    rhud({
      time = self.countdown(),
      level = level,
      info = messages.info,
      next = game.state.next,
      stats = view.colorStats(game.state.board, K.NUM_GEMS),
      danger = view.danger(game.state.board, K.COLUMN_HEIGHT),
    })
    rboard.render(game.state, game.fx, now, alpha, K.SINGLE.BOARD.x, K.SINGLE.BOARD.y)

    LG.setBlendMode("add")
    if K.PARTICLES_ENABLED then bt.render(K.SINGLE.BOARD.x, K.SINGLE.BOARD.y) end

    rthunder.render()

    LG.setBlendMode("add")
    osd.render()

    rscores.score(self.scores.shown(), K.SINGLE.SCORE.x, K.SINGLE.SCORE.y)
    LG.pop()
  end

  local UPDATABLES = {
    osd, quake, rinfo, bt, rthunder, rboard,
    require("game.render.gems.arrows"), require('game.render.gems.burn'), require("game.render.globalTweens")
  }
  self.update = function(dt)
    local state = game.state
    if state.phase == "won" or osd.size() == 0 then chunky.setMode(background) end

    backlog = math.min(backlog + dt, MAX_BACKLOG)
    while backlog >= STEP do
      backlog = backlog - STEP
      clock = clock + 1
      local events, rewound = session.tick(game, keys)
      if rewound then afterRewind() elseif events then handle(events) end
    end
    state = game.state

    -- the cleared cells are gone: the crash, the thunder of a gem destroyer, the shake.
    while true do
      local finale = session.takeFinale(game)
      if not finale then break end
      sounds.sfx("destroy")
      if finale.burn then rthunder.trigger() end
      quake.shake(finale.cells * 0.1)
    end
    session.prune(game)

    if chunkySetter then chunkySetter(dt) end
    for _, u in ipairs(UPDATABLES) do u.update(dt) end
    if self.scores.update(dt) then sounds.sfx("score") end

    if state.phase == "falling" and not view.pieceFits(state) then sounds.sfx("nonfit") end

    -- the timer's alarm, while its countdown is in the red (it is a 'seq' effect: one at a time).
    if level.timer and rtimer.isCritical(self.countdown()) then sounds.sfx("alarm") end

    -- wait for the "Game Over!" / "You Won!" message to leave the screen.
    if state.phase == "over" and osd.empty() then return require('game.menus.gameOver')(self) end
    if state.phase == "won" and osd.empty() then return require("game.menus.next")(self) end
  end

  self.keypressed = function(key)
    if key == 'escape' then return require('game.menus.pause')(self) end
    local action = actionFor(key)
    -- "that looked wrong": a mark in the recording, saved at once. Not a game action.
    if action == "mark" then
      local tick = session.mark(game)
      self.addMessage("Marked tick " .. tick .. " for review")
      self.saveRecording()
      return
    end
    if not session.accepts(game, action) then return end

    self.scores.keyPress()
    if action then input.press(keys, action) end
  end

  self.keyreleased = function(key)
    local action = actionFor(key)
    if action and action ~= "mark" then input.release(keys, action) end
  end

  self.resetPresentation()
  for _, m in ipairs(self.scores.startMessages()) do self.addMessage(m.text, m.high) end

  return self
end

return singlePlayer
