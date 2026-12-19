-- game.skins.kit.particles: draws game.frame's particles with one sprite batch per gem colour.
-- LÖVE drawing; the textures (one per colour) are the skin's.
--
--   local p = particles.new(textures, o)   textures[i]: a texture (image or canvas) for colour
--                                          i; o = { capacity (1024), half = the texture's
--                                          centre (default: half its width), usage ("stream") }
--   p:draw(particles, x0, y0, cell, hidden, keep)
--       adds every particle (frame.particles) at board units (x, y) from the board's top left
--       corner (x0, y0), cell units a gem, hidden rows not shown, and draws the batches in the
--       current colour and blend mode. keep(i) -> false leaves particle i out (optional).
--       Returns how many were drawn.
--   p:release()

local LG = love.graphics

local particles = {}
particles.__index = particles

function particles.new(textures, o)
  o = o or {}
  local self = setmetatable({ batches = {}, half = {} }, particles)
  for i, tex in ipairs(textures) do
    self.batches[i] = LG.newSpriteBatch(tex, o.capacity or 1024, o.usage or "stream")
    self.half[i] = o.half or tex:getWidth() / 2
  end
  return self
end

function particles:draw(p, x0, y0, cell, hidden, keep)
  local batches, half = self.batches, self.half
  for _, b in ipairs(batches) do b:clear() end
  local n = 0
  for i = 1, p.n do
    local c = p.color[i]
    local b = batches[c]
    if b and (not keep or keep(i)) then
      b:setColor(1, 1, 1, p.alpha[i])
      b:add(x0 + p.x[i] * cell, y0 + (p.y[i] - hidden) * cell, p.angle[i], p.size[i], p.size[i], half[c], half[c])
      n = n + 1
    end
  end
  for _, b in ipairs(batches) do LG.draw(b) end
  return n
end

function particles:release()
  for _, b in ipairs(self.batches) do if b.release then b:release() end end
  self.batches = {}
end

return particles
