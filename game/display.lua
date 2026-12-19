-- game.display: the window. Keeps SCREEN_WIDTH and SCREEN_HEIGHT equal to the size of the
-- drawing area and rebuilds what was made for the old size when it changes (a resize, the
-- fullscreen toggle, the screen menu's Apply), toggles fullscreen and saves the window
-- settings (utils.screenLoader).
--
-- Units: the window is highdpi and the game draws in LÖVE's DPI-scaled units, not in pixels.
-- love.graphics.getDimensions(), mouse positions and love.resize are all in those units, and
-- fonts and canvases are created at the display's DPI scale, so the layout of an 800x600
-- window is the same on a Retina display as on any other; there it is just sharper.
--
-- Whatever caches something sized from the screen registers a rebuild with onResize; they run
-- in registration order, after K.update().
local screenLoader = require('utils.screenLoader')

local display = {}

local listeners = {}
local windowW, windowH -- the window size when not fullscreen (what screen.dat keeps)

-- fn(w, h) runs after every change of size.
function display.onResize(fn)
  listeners[#listeners + 1] = fn
end

-- call once, when the window exists and before anything reads SCREEN_WIDTH / SCREEN_HEIGHT
-- (main.lua): shrinks a saved window size that does not fit this desktop.
function display.init()
  windowW, windowH = SCREEN_WIDTH, SCREEN_HEIGHT -- the saved window size (conf.lua)
  if not love.window.getFullscreen() then
    local w, h = love.window.getMode()
    local cw, ch = screenLoader.clamp(w, h, love.window.getDesktopDimensions())
    if cw ~= w or ch ~= h then
      print(string.format("Window %dx%d does not fit the desktop, using %dx%d.", w, h, cw, ch))
      love.window.updateMode(cw, ch)
    end
    windowW, windowH = love.window.getMode()
  end
  SCREEN_WIDTH, SCREEN_HEIGHT = love.graphics.getDimensions()
end

-- picks up a change of size: updates the globals and the layout, runs the rebuilds. Returns
-- true when something was rebuilt. Cheap when nothing changed; force rebuilds anyway.
function display.refresh(force)
  SCREEN_FULLSCREEN = love.window.getFullscreen()
  if not SCREEN_FULLSCREEN then windowW, windowH = love.window.getMode() end

  local w, h = love.graphics.getDimensions()
  if not force and w == SCREEN_WIDTH and h == SCREEN_HEIGHT then return false end

  SCREEN_WIDTH, SCREEN_HEIGHT = w, h
  require("game.constants").update()
  for _, fn in ipairs(listeners) do fn(w, h) end
  return true
end

function display.windowSize() return windowW, windowH end

function display.save()
  return screenLoader.store(windowW, windowH)
end

-- desktop fullscreen on or off (F11, alt+return, the screen menu).
function display.setFullscreen(on)
  if on ~= love.window.getFullscreen() then
    love.window.setFullscreen(on, "desktop")
    if not on then
      -- back to the window size it had, which may not fit this desktop (a screen.dat
      -- from the old resolution picker, or another monitor).
      local w, h = love.window.getMode()
      local cw, ch = screenLoader.clamp(w, h, love.window.getDesktopDimensions())
      if cw ~= w or ch ~= h then love.window.updateMode(cw, ch) end
    end
    display.refresh()
    display.save()
  end
  return love.window.getFullscreen()
end

function display.toggleFullscreen()
  return display.setFullscreen(not love.window.getFullscreen())
end

-- the screen menu's Apply: fullscreen, vsync and MSAA (the window keeps its size).
function display.apply(fullscreen, vsync, msaa)
  local config = { SCREEN_FULLSCREEN = fullscreen, SCREEN_VSYNC = vsync, SCREEN_MSAA = msaa }
  if not love.window.setMode(windowW, windowH, screenLoader.windowFlags(config)) then return false end
  SCREEN_VSYNC, SCREEN_MSAA = vsync, msaa
  display.refresh(true)
  display.save()
  return true
end

return display
