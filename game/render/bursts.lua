-- particle system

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
    LG.setBlendMode("alpha")
    for i = 1, 32 do
      LG.setColor(r, g, b, (i * 128 / 32 + 64) / 255)
      LG.circle("fill", size / 2, size / 2, size / 4 + ( 8 - i / 2 ) * 4, 100)
    end
    LG.push()
    LG.scale(size / unit, size / unit)
    glitter(r, g, b, alpha)
    LG.pop()
  end)
  LG.setColor(1, 1, 1, 1)
  return canvas
end

-- one burst lasts as long as the explode() call says; while it lasts, its cell emits this many
-- particles per second (what each cell's own ParticleSystem used to emit).
local RATE = 75
local BUFFER_SIZE = 4096 -- particles alive at once, per colour

-- the particle system of one colour. It never emits by itself (emission rate 0): update()
-- moves it to each bursting cell and emits that cell's share there.
local function burstPS(image)
  local p = LG.newParticleSystem(image, BUFFER_SIZE)

  p:setEmissionRate(0)

  p:setLinearAcceleration(0, 2000) -- gravity
  p:setParticleLifetime(2, 4)

  p:setOffset(K.PARTICLES_BASE_SIZE / 2, K.PARTICLES_BASE_SIZE / 2) -- rotation offset
  p:setSpin(2, 5)
  p:setSpeed(800, 1000)
  p:setSizes(0.25, 0.5)

  p:setDirection(math.pi / 4 * 6) -- radians
  p:setSpread(math.pi / 8)

  p:setRadialAcceleration( 50, 50 )
  p:setTangentialAcceleration( 50, 50 )

  p:start() -- emit() does nothing on a stopped system
  return p
end

local emitted = 0 -- particles emitted so far (the smoke test checks a clear emitted some)

-- factory method for the bursts: one particle system per gem colour, drawn at the board's
-- origin; positions are in board units (a cell's centre is ((x - 0.5), (y - 0.5)) * K.GEM_SIZE).
local function bursts()
  local systems = {}
  for i = 1, K.NUM_GEMS do
    local col = K.GEM_HSL_COLORS[i]
    systems[i] = burstPS(glitterImage(hsl(col[1], col[2], col[3] * K.PARTICLES_INTENSITY)))
  end

  -- the cells bursting now: { color, x, y, time left, fraction of a particle owed }
  local emitters = {}

  -- cell (x, y) bursts in colour colorNumber for time seconds (more time if it already does).
  local function explode(colorNumber, x, y, time)
    for _, e in ipairs(emitters) do
      if e.color == colorNumber and e.x == x and e.y == y then
        e.time = e.time + time
        return
      end
    end
    if time > 0 then
      emitters[#emitters + 1] = { color = colorNumber, x = x, y = y, time = time, owed = 0 }
    end
  end

  local function render(x0, y0)
    x0, y0 = x0 or 0, y0 or 0
    for _, ps in ipairs(systems) do LG.draw(ps, x0, y0) end
  end

  local function update(dt)
    for i = #emitters, 1, -1 do
      local e = emitters[i]
      e.owed = e.owed + RATE * math.min(dt, e.time)
      local n = math.floor(e.owed)
      if n > 0 then
        e.owed = e.owed - n
        local ps = systems[e.color]
        ps:setPosition((e.x - 0.5) * K.GEM_SIZE, (e.y - 0.5) * K.GEM_SIZE)
        ps:emit(n)
        emitted = emitted + n
      end
      e.time = e.time - dt
      if e.time <= 0 then table.remove(emitters, i) end
    end

    for _, ps in ipairs(systems) do ps:update(dt) end
  end

  -- stop every burst and drop its particles (a rewind abandons them).
  local function clear()
    emitters = {}
    for _, ps in ipairs(systems) do
      ps:reset()
      ps:start()
    end
  end

  -- particles alive now, over all colours.
  local function count()
    local n = 0
    for _, ps in ipairs(systems) do n = n + ps:getCount() end
    return n
  end

  return {
    explode = explode,
    render = render,
    update = update,
    clear = clear,
    count = count,
    systems = #systems,
  }
end

local self = {} -- singleton.

-- (re)creates the systems: their textures are sized from the gems.
self.initialize = function()
  local b = bursts()
  self.render = b.render
  self.explode = b.explode
  self.update = b.update
  self.clear = b.clear
  self.count = b.count
  self.systems = b.systems
end

-- particles emitted since the game started.
self.emitted = function() return emitted end

self.initialize()
require("game.display").onResize(self.initialize)

return self
