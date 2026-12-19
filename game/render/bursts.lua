-- the particles of the clears: game.frame computes every particle (where, how big, turned how
-- far, how faded) from the clears' ticks and hashes; this only draws them, one sprite batch
-- per gem colour with a glitter texture.
local K = require("game.constants")
local LG = love.graphics

local hsl = require("utils.hsl")
local glitter = require("game.render.gems.glitter")

local unit = 16

-- render a particle to a canvas, to use it as the particle texture.
local function glitterImage(r, g, b, alpha)
  local canvas = LG.newCanvas(K.PARTICLES_BASE_SIZE, K.PARTICLES_BASE_SIZE)
  local size = K.PARTICLES_BASE_SIZE

  canvas:renderTo(function()
    LG.push("all")
    LG.setBlendMode("alpha")
    for i = 1, 32 do
      LG.setColor(r, g, b, (i * 128 / 32 + 64) / 255)
      LG.circle("fill", size / 2, size / 2, size / 4 + ( 8 - i / 2 ) * 4, 100)
    end
    LG.scale(size / unit, size / unit)
    glitter(r, g, b, alpha)
    LG.pop()
  end)
  return canvas
end

local self = {} -- singleton.
local batches = {}
local drawn, total = 0, 0 -- particles in the last frame, and drawn so far (the smoke test)

-- (re)creates the textures: they are sized from the gems.
self.initialize = function()
  batches = {}
  for i = 1, K.NUM_GEMS do
    local col = K.GEM_HSL_COLORS[i]
    batches[i] = LG.newSpriteBatch(glitterImage(hsl(col[1], col[2], col[3] * K.PARTICLES_INTENSITY)), 1024, "stream")
  end
end

-- p: game.frame's particles; (x0, y0): the screen position of the board's top left corner.
self.render = function(p, x0, y0)
  local G, half, hidden = K.GEM_SIZE, K.PARTICLES_BASE_SIZE / 2, K.HIDDEN_LINES
  for _, b in ipairs(batches) do b:clear() end
  for i = 1, p.n do
    local b = batches[p.color[i]]
    if b then
      b:setColor(1, 1, 1, p.alpha[i])
      b:add(x0 + p.x[i] * G, y0 + (p.y[i] - hidden) * G, p.angle[i], p.size[i], p.size[i], half, half)
    end
  end
  for _, b in ipairs(batches) do LG.draw(b) end
  drawn, total = p.n, total + p.n
end

self.count = function() return drawn end
self.total = function() return total end
self.systems = K.NUM_GEMS

self.initialize()
require("game.display").onResize(self.initialize)

return self
