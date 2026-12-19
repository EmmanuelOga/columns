--[[
      ____ ___  _    _   _ __  __ _   _ ____  _
     / ___/ _ \| |  | | | |  \/  | \ | / ___|| |
    | |  | | | | |  | | | | |\/| |  \| \___ \| |
    | |__| |_| | |__| |_| | |  | | |\  |___) |_|
     \____\___/|_____\___/|_|  |_|_| \_|____/(_)

            a Game made in Buenos Aires

Made by Emmanuel Oga (http://emmanueloga.com), powered by löve (http://love2d.org)

Please inspect the CREDITS file for information about the game assets.
Please inspect the LICENSE file for license information.

]]--

-- the window may not get the exact size we asked for (e.g. desktop fullscreen, or a saved
-- size that does not fit this desktop), and all the layout is derived from SCREEN_WIDTH and
-- SCREEN_HEIGHT: set them before anything reads them. game.display keeps them up to date.
local display = require("game.display")
display.init()

-- the love-free modules (levels, recordings, progress) read and write through love.filesystem.
require("game.files").use(require("game.loveFiles"))

local LG = love.graphics
local transition = require("utils.transition")
local konami = require('game.konami')
local delay = require('game.delay')
local rthunder = require('game.render.thunder')

local K, state, sounds, chunky

COLUMNS_VERSION = "2.0.0"

function love.load()
  K = require("game.constants") -- defines constants and initializes some stuff
  K.restore() -- try to restore previous user settings.

  chunky = require('game.render.chunky')
  sounds = require("game.sounds")

  -- delay: windows takes some time to stabilize the window.
  state = transition(state, delay(2, require('game.intros.love')()))
  chunky.setMode("interference")

  -- after a change of window size (the modules' own rebuilds registered first): the current
  -- screen lays itself out again, if it keeps positions of its own.
  display.onResize(function(w, h)
    if state and state.resize then state.resize(w, h) end
  end)
end

function love.resize()
  display.refresh()
end

local function altDown() return love.keyboard.isDown("lalt", "ralt") end

-- all love callbacks get delegated to the current state.
-- any callback can change the state to the next one.
for _, callbackName in ipairs{"mousepressed", "mousemoved", "wheelmoved"} do
  love[callbackName] = function(...)
    local callback = state[callbackName]
    if callback then state = transition(state, callback(...)) end
  end
end

-- specialized callbacks which do other things appart from the stuff that
-- happens in the current state
function love.keypressed(key, scancode, isrepeat)
  -- fullscreen toggle, on every screen (and not seen by the screen: alt+return is no Enter).
  if key == "f11" or (key == "return" and altDown()) then
    if not isrepeat then display.toggleFullscreen() end
    return
  end
  if konami(key) then state = transition(state, require('game.intros.konami')(state)) end
  if key == "n" then rthunder.trigger() end
  if state.keypressed then state = transition(state, state.keypressed(key, scancode, isrepeat)) end
end

function love.keyreleased(key, scancode)
  if state.keyreleased then state = transition(state, state.keyreleased(key, scancode)) end
end

-- closing the window (or Exit) never loses the settings; a failed write is only printed.
function love.quit()
  local ok, err = pcall(require("game.recordings").saveActive) -- the game being played
  if not ok then print("Could not save the recording: " .. tostring(err)) end
  K.store()
  display.save()
  return false
end

function love.update(dt)
  display.refresh() -- a size change love.resize did not report (e.g. right after setMode)
  sounds.update(dt)
  chunky.update(dt)
  if state.update then state = transition(state, state.update(dt)) end
end

function love.draw()
  -- background is drawn in all states (but the game screen, whose skin draws its own). If it is
  -- disabled draw a solid color.
  if state.drawsBackground then
    -- (game.skins.host)
  elseif K.BACKGROUND_CELL_SIZE ~= 0 then chunky.render() else
    LG.setBlendMode("alpha")
    LG.setColor(love.math.colorFromBytes(0, 32, 0))
    LG.rectangle('fill', 0, 0, SCREEN_WIDTH, SCREEN_HEIGHT)
  end

  if state.draw then state = transition(state, state.draw()) end

  if K.SHOW_FPS then
    LG.setFont(K.DEFAULT_FONT)
    LG.setBlendMode("alpha")
    LG.setColor(1, 1, 1)
    LG.print(love.timer.getFPS() .. " FPS", 0, 0)
  end
end

-- dev smoke test (tools/smoke.lua), off unless COLUMNS_SMOKE=1.
if os.getenv("COLUMNS_SMOKE") == "1" then
  require("tools.smoke").install{
    getState = function() return state end,
    setState = function(newState) state = newState end,
    transition = transition,
  }
end
