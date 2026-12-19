-- the particles of the clears: game.frame computes every particle (where, how big, turned how
-- far, how faded) from the clears' ticks and hashes; this only draws them, one sprite batch
-- per gem colour with a glitter texture (game.skins.kit.particles).
local LG = love.graphics
local E = require("game.skins.classic.env")

local hsl = require("utils.hsl")
local glitter = require("game.skins.classic.gems.glitter")
local kitParticles = require("game.skins.kit.particles")

local unit = 16

-- render a particle to a canvas, to use it as the particle texture.
local function glitterImage(r, g, b, alpha)
  local canvas = LG.newCanvas(E.particleSize, E.particleSize)
  local size = E.particleSize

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
local batches, textures
local drawn, total = 0, 0 -- particles in the last frame, and drawn so far (the smoke test)

-- (re)creates the textures: they are sized from the gems.
self.initialize = function()
  self.release()
  textures = {}
  for i = 1, E.ncolors do
    local col = E.colors[i]
    textures[i] = glitterImage(hsl(col[1], col[2], col[3] * E.PARTICLES_INTENSITY))
  end
  batches = kitParticles.new(textures, { capacity = 1024, half = E.particleSize / 2 })
end

self.release = function()
  if batches then batches:release() end
  for _, t in ipairs(textures or {}) do t:release() end
  batches, textures = nil, nil
end

-- p: game.frame's particles; (x0, y0): the screen position of the board's top left corner.
self.render = function(p, x0, y0)
  batches:draw(p, x0, y0, E.cell, E.hidden)
  drawn, total = p.n, total + p.n
end

self.count = function() return drawn end
self.total = function() return total end
self.systems = 6

return self
