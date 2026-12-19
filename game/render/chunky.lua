local K = require("game.constants")
local LG = love.graphics

local hsl = require("utils.hsl")
local buffer = require('utils.buffer')

local presented = 0 -- frames drawn through the texture (the smoke test checks it)

-- draw scenes using 'chunky pixels': the effects write a W x H grid of h,s,l colours, which is
-- shown as one image of W x H pixels, scaled up to the screen with hard edges (one cell is
-- S x S units).
local function chunkyInit()
  local S = math.sqrt(math.min(SCREEN_WIDTH, SCREEN_HEIGHT)) * K.BACKGROUND_CELL_SIZE
  local W, H = math.floor(SCREEN_WIDTH / S) + 1, math.floor(SCREEN_HEIGHT / S) + 1

  local self = buffer(W, H)

  self.clear({0, 0, 0}) -- initial h,s,l for each point.

  local pixels = love.image.newImageData(W, H)
  local image = LG.newImage(pixels)
  image:setFilter("nearest", "nearest")
  local dirty = true -- the grid changed since it was uploaded

  local c
  function self.render()
    if dirty then
      for i, j in self.coords() do
        c = self[i][j]
        pixels:setPixel(i - 1, j - 1, hsl(c[1], c[2], c[3]))
      end
      image:replacePixels(pixels)
      dirty = false
    end

    LG.setBlendMode("alpha")
    LG.setColor(1, 1, 1, 1)
    LG.draw(image, 0, 0, 0, S, S)
    presented = presented + 1
  end

  local bufferPut = self.put
  function self.put(x, y, h, s, l, ww, hh)
    bufferPut({h or 0, s or 1, l or 0.5}, x, y, ww, hh)
    dirty = true
  end

  local bufferClear = self.clear
  function self.clear(h, s, l)
    bufferClear({h or 0, s or 1, l or 0.5})
    dirty = true
  end

  return self
end

local self = {} -- singleton.

-- how many frames were drawn through the background texture so far.
self.presentedFrames = function() return presented end

self.modes = {"checkers", "drops", "fire", "interference", "stripes"}
self.randomModes = {"checkers", "drops", "fire", "interference"}

self.randomMode = function()
  local options = {}
  for _, mode in ipairs(self.randomModes) do if self.mode ~= mode then options[#options+1] = mode end end
  return options[math.random(#options)]
end

-- set a random state different to the current one.
self.randomize = function()
  self.setMode(self.randomMode())
end

-- (re)creates the grid for the current screen and cell size, and restarts the current effect
-- on it.
self.initialize = function()
  local mode = self.mode
  self.mode = nil -- or setMode would see no change
  self.render = function()end
  self.update = function()end
  if K.BACKGROUND_CELL_SIZE ~= 0 then
    self.chunky = chunkyInit()
    self.render = self.chunky.render
  end
  self.setMode(mode)
end

self.setMode = function(mode)
  if mode == self.mode then return end
  self.mode = mode
  if K.BACKGROUND_CELL_SIZE ~= 0 and mode then
    self.render = self.chunky.render
    self.update = require('game.render.chunky.' .. mode)(self.chunky)
  else
    self.render = function()end
    self.update = function()end
  end
end

self.initialize()

-- a new window size: a new grid. The effects start dark and build up, so the new one is run
-- for a moment, or the background would go black while the window is being resized.
local WARM_UP_STEPS, WARM_UP_DT = 60, 1 / 30
require("game.display").onResize(function()
  self.initialize()
  for _ = 1, WARM_UP_STEPS do self.update(WARM_UP_DT) end
end)

return self
