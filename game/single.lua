-- game.single: the single player game screen of the LÖVE front end.
--
-- An adapter between LÖVE and game.app (the in-level game loop every front end shares, and its
-- contract): LÖVE's key callbacks become the loop's actions (K.KEYS_SINGLE, escape = pause),
-- love.update's dt is the loop's time, the frame the loop presents is drawn by the LÖVE
-- renderers (game/render/**), its sound cues are played by game.sounds, recordings go to the
-- save directory (game.recordings) and progress to mlr.dat (game.progress). Everything on screen
-- is game.frame's data for the playhead; what is kept here is only what LÖVE needs (the
-- background's mode, sprite batches and the renderers' ambient effects, the key repeat setting).
--
-- The recording is saved whenever the screen is left (pause, game over, next level, restart,
-- exit), on quit, and when the player presses the MARK key: tools/replay.lua replays it headless.
local K = require('game.constants')
local LG = love.graphics

local app = require('game.app')
local session = require('game.session')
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

-- the smoke test (tools/smoke.lua) plays with a fixed seed.
local SMOKE_SEED = os.getenv("COLUMNS_SMOKE") == "1" and 20261218 or nil

-- K.KEYS_SINGLE names -> game.app actions, in the order a key bound twice is looked up.
local KEY_ACTIONS = {
  { "REWIND", "rewind" }, { "MARK", "mark" },
  { "LEFT", "left" }, { "RIGHT", "right" }, { "RUP", "rotateUp" }, { "RDOWN", "rotateDown" },
  { "DOWN", "softDrop" }, { "DROP", "hardDrop" },
}

local function actionFor(key)
  if key == 'escape' then return "pause" end
  for _, p in ipairs(KEY_ACTIONS) do
    if K.KEYS_SINGLE[p[1]] == key then return p[2] end
  end
end

local MAX_SONG_SECONDS = 60 * 5 -- do not bore the player.

local function singlePlayer(levelNumber, prevScores)
  local level = levelLoader(levelNumber or 1)
  if not level then error("game.single: there is no level " .. tostring(levelNumber)) end

  local self = { level = level }
  local data -- what is drawn: the frame the loop presented last

  local frontend = {
    present = function(d) data = d end,
    sound = sounds.sfx,
    rewindSound = sounds.rewindCue,
    save = recordings.save,
    -- (no reach: the progress is saved by the next level menu, game.menus.next, as it always was)
  }
  local options = {
    hidden = K.HIDDEN_LINES, infoLines = K.NUM_MESSAGES, colors = K.NUM_GEMS,
    columnHeight = K.COLUMN_HEIGHT, maxTime = K.TIMER.MAX_TIME,
  }
  local game = app.new(level, { frontend = frontend, seed = SMOKE_SEED or os.time(), w = K.BOARD_WIDTH,
                                h = K.BOARD_HEIGHT, number = levelNumber or 1, version = COLUMNS_VERSION,
                                scores = prevScores or scoreKeeper(), options = options })
  self.scores = game.scores

  -- read-only access for the menus and the smoke test.
  function self.getState() return game.session.state end
  function self.getSession() return game.session end
  function self.frameOptions() return game.options end
  function self.frame() return data end
  function self.countdown() return data.timer end -- what the timer window shows

  local background = level.background
  local mode -- the background mode set last
  local keyRepeat  -- LÖVE's key repeat setting before this screen

  local function setBackground(m)
    if m ~= mode then mode = m; chunky.setMode(m) end
  end

  function self.saveRecording() return app.save(game) end
  function self.recordingName() return game.recordingName end

  -- a little less boredom in the endless mode. Randomize the bg every while.
  local chunkySetter
  if level.number == "endless" then
    chunkySetter = timing.interval(60 * 5, function() background = chunky.randomMode(); mode = nil end)
  end

  -- not after a level is won; from game over it brings the game back to life (the game over
  -- menu presses the rewind key itself).
  function self.canRewind() return session.canRewind(game.session) end
  function self.rewinding() return session.rewinding(game.session) end
  function self.startRewind() return app.press(game, "rewind") == "rewind" end
  function self.stopRewind() return app.stopRewind(game) end

  self.onEnter = function()
    if level.number == "endless" then sounds.shuffleTime = MAX_SONG_SECONDS end
    mode = nil
    setBackground(data.stripes and "stripes" or background)
    sounds.bgm(level.music)
    -- key repeat is game.input's job here; menus keep LÖVE's.
    keyRepeat = love.keyboard.hasKeyRepeat()
    love.keyboard.setKeyRepeat(false)
    app.resume(game)
    recordings.setActive(self.saveRecording) -- saved on quit
  end

  self.onExit = function()
    app.leave(game) -- (leaving while the key is held: play resumes from the playhead)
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
      level = game.info,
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
    local result = app.update(game, dt) -- (presents the new frame, plays its sounds)
    setBackground(data.stripes and "stripes" or background)

    if chunkySetter then chunkySetter(dt) end
    for _, u in ipairs(UPDATABLES) do u.update(dt) end

    if result == "over" then return require('game.menus.gameOver')(self) end
    if result == "won" then return require("game.menus.next")(self) end
  end

  self.keypressed = function(key)
    if app.press(game, actionFor(key)) == "pause" then return require('game.menus.pause')(self) end
  end

  self.keyreleased = function(key)
    app.release(game, actionFor(key))
  end

  return self
end

return singlePlayer
