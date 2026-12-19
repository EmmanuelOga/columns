-- game.skins.chill.sheet: Chill's sprites, computed pixel by pixel at the display's pixel density
-- (no image files). LÖVE: builds one image.
--
--   local sh = sheet.build(P, hash)   P: a cell's side in device pixels; hash: services.hash
--   sh.image                          the sheet (premultiplied alpha: draw it with the blend mode
--                                     "alpha", "premultiplied" and premultiplied colours)
--   sh.quad(name) -> quad             a sprite, S = sh.S pixels square, centred on the cell it
--                                     depicts: drawn with origin sh.S / 2 and scale size / P it
--                                     covers a size-unit cell (glows and halos reach past it)
--   sh.P, sh.S, sh.NAMES
--
-- Every shape is a signed distance field, antialiased over one device pixel, so the edges are
-- crisp on a Retina display. The light comes from the top left, a little in front.

local LG = love.graphics
local colors = require("game.skins.chill.colors")

local sheet = {}

local sqrt, exp, abs, min, max, floor, ceil, atan2 = math.sqrt, math.exp, math.abs, math.min, math.max, math.floor, math.ceil, math.atan2

sheet.NAMES = { "gem1", "gem2", "gem3", "gem4", "gem5", "gem6", "pearl", "iris", "burn", "obstacle", "wall",
                "shadow", "glow", "silhouette", "ghost", "prongs", "halo", "chevron", "badge", "glint" }
local COLS = 5

-- the gem's body: a rounded square B (half side) with corner radius R, in cell units where the
-- cell is -1 .. 1
sheet.B, sheet.R = 0.85, 0.5

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function smooth(e0, e1, x)
  local t = clamp((x - e0) / (e1 - e0), 0, 1)
  return t * t * (3 - 2 * t)
end

-- signed distances (negative inside)
local function sdBox(x, y, bx, by, r)
  local qx, qy = abs(x) - bx + r, abs(y) - by + r
  local ox, oy = max(qx, 0), max(qy, 0)
  return sqrt(ox * ox + oy * oy) + min(max(qx, qy), 0) - r
end
local function sdCircle(x, y, r) return sqrt(x * x + y * y) - r end
local function sdSeg(px, py, ax, ay, bx, by)
  local pax, pay, bax, bay = px - ax, py - ay, bx - ax, by - ay
  local h = clamp((pax * bax + pay * bay) / (bax * bax + bay * bay), 0, 1)
  local dx, dy = pax - bax * h, pay - bay * h
  return sqrt(dx * dx + dy * dy)
end
-- an equilateral triangle pointing up (y down), "radius" r
local function sdTriangle(x, y, r)
  local k = sqrt(3)
  local px, py = abs(x) - r, -y + r / k
  if px + k * py > 0 then px, py = (px - k * py) / 2, (-k * px - py) / 2 end
  px = px - clamp(px, -2 * r, 0)
  local l = sqrt(px * px + py * py)
  return py < 0 and l or -l
end

local MARK = {
  dot = function(u, v) return sdCircle(u, v, 0.15) end,
  triangle = function(u, v) return sdTriangle(u, v - 0.05, 0.2) end,
  ring = function(u, v) return abs(sdCircle(u, v, 0.15)) - 0.045 end,
  diamond = function(u, v) return (abs(u) + abs(v) - 0.22) / sqrt(2) end,
  plus = function(u, v) return min(sdBox(u, v, 0.2, 0.05, 0.03), sdBox(u, v, 0.05, 0.2, 0.03)) end,
  bar = function(u, v) return sdBox(u, v, 0.22, 0.055, 0.05) end,
}

local LX, LY, LZ -- the light's direction (towards it)
do
  local x, y, z = -0.45, -0.62, 0.64
  local l = sqrt(x * x + y * y + z * z)
  LX, LY, LZ = x / l, y / l, z / l
end

local function luma(c) return 0.2126 * c[1] + 0.7152 * c[2] + 0.0722 * c[3] end

-- the sprites as functions of (u, v) in cell units -> r, g, b, a (straight alpha)
local function painters(P, hash)
  local px = 2 / P -- a device pixel in cell units
  local function cov(d) return clamp(0.5 - d / px, 0, 1) end

  -- a softly lit pebble. o = { base, b, r (shape), gloss (highlight), glass (light gathered
  -- low inside), mark (a MARK function), grain (0 .. 1: a speckled matte surface), flat }
  local function pebble(o)
    local base, B, R = o.base, o.b or sheet.B, o.r or sheet.R
    local gloss, glass, grain = o.gloss or 1, o.glass or 1, o.grain or 0
    local markDark = luma(base) > 0.55
    local bevel = o.bevel or 0.46
    return function(u, v, ix, iy)
      local d = sdBox(u, v, B, B, R)
      local a = cov(d)
      if a <= 0 then return 0, 0, 0, 0 end
      local e = px * 0.5
      local gx = sdBox(u + e, v, B, B, R) - sdBox(u - e, v, B, B, R)
      local gy = sdBox(u, v + e, B, B, R) - sdBox(u, v - e, B, B, R)
      local gl = sqrt(gx * gx + gy * gy)
      if gl > 0 then gx, gy = gx / gl, gy / gl end
      local depth = clamp(-d / bevel, 0, 1)
      local slope = (1 - depth) * (1 - depth) * (o.flat and 0.8 or 1.9)
      local nx, ny, nz = gx * slope, gy * slope, 1
      local nl = sqrt(nx * nx + ny * ny + 1)
      nx, ny, nz = nx / nl, ny / nl, nz / nl
      local diff = max(0, nx * LX + ny * LY + nz * LZ)
      local shade = (0.36 + 0.72 * diff) * (1.1 - 0.24 * (v + 1) / 2)
      local r, g, b = base[1] * shade, base[2] * shade, base[3] * shade
      -- glass: light gathered low inside the stone
      if glass > 0 then
        local k = smooth(-0.3, 0.8, v) * (1 - smooth(0.1, 0.95, abs(u))) * smooth(-0.02, -0.25, d) * 0.42 * glass
        r = r + (base[1] * 0.55 + 0.45 - r) * k
        g = g + (base[2] * 0.55 + 0.45 - g) * k
        b = b + (base[3] * 0.55 + 0.45 - b) * k
      end
      if grain > 0 then
        local n = 1 + grain * (hash(ix, iy, 7) - 0.5)
        r, g, b = r * n, g * n, b * n
      end
      if o.extra then r, g, b = o.extra(u, v, d, r, g, b) end
      -- the engraved mark
      if o.mark then
        local m = cov(o.mark(u, v)) * 0.34
        if m > 0 then
          if markDark then
            r, g, b = r * (1 - m * 0.75), g * (1 - m * 0.75), b * (1 - m * 0.75)
          else
            r, g, b = r + (1 - r) * m, g + (1 - g) * m, b + (1 - b) * m
          end
        end
      end
      -- a darker rim against the neighbours
      local edge = clamp(1 + d / (px * 1.6), 0, 1)
      local dim = 1 - 0.38 * edge
      r, g, b = r * dim, g * dim, b * dim
      -- the highlight: a soft streak along the top, brightest to the left
      local hx, hy = (u + 0.22) / 0.42, (v + 0.55) / 0.13
      local w = exp(-(hx * hx + hy * hy)) * 0.5 * gloss * smooth(0.02, -0.06, d)
      local sx, sy = (u + 0.42) / 0.12, (v + 0.5) / 0.1
      w = min(1, w + exp(-(sx * sx + sy * sy)) * 0.3 * gloss)
      r, g, b = r + (1 - r) * w, g + (1 - g) * w, b + (1 - b) * w
      return clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1), a
    end
  end

  local p = {}
  for i = 1, 6 do p["gem" .. i] = pebble{ base = colors.GEMS[i], mark = MARK[colors.MARKS[i]] } end

  -- the wildcard: a pearl (pale, a soft sheen of every colour turns over it: "iris")
  p.pearl = pebble{ base = colors.WILD, glass = 0.6, gloss = 1.1, r = sheet.B * 0.98 }
  p.iris = function(u, v)
    local rr = sqrt(u * u + v * v)
    local band = exp(-((rr - 0.4) / 0.2) ^ 2) * (1 - smooth(0.66, 0.74, rr))
    if band <= 0.003 then return 0, 0, 0, 0 end
    local h = (atan2(v, u) / (2 * math.pi)) % 1
    -- hue -> a pastel rgb
    local function ch(n) local k = (n + h * 6) % 6; return 1 - 0.5 * max(0, min(k, 4 - k, 1)) end
    return ch(5), ch(3), ch(1), 0.62 * band
  end

  -- the burn gem: a dark ember stone with a warm core and glowing veins
  p.burn = pebble{ base = colors.EMBER, glass = 0, gloss = 0.55, extra = function(u, v, d, r, g, b)
    local rc = u * u + (v - 0.04) * (v - 0.04)
    local core = exp(-rc / 0.1) * 1.05
    local n = (hash(floor((u + 1) * 5), floor((v + 1) * 5), 3) + hash(floor((u + 1) * 9), floor((v + 1) * 9), 4)) / 2
    local vein = exp(-((n - 0.5) / 0.06) ^ 2) * smooth(-0.05, -0.3, d) * 0.5
    local k = min(1, core + vein)
    local c = colors.BURN
    return r + (c[1] - r) * k, g + (c[2] * (0.75 + 0.25 * core) - g) * k, b + (c[3] - b) * k
  end }

  -- obstacles: matte slate, squarer, speckled, no glass
  p.obstacle = pebble{ base = colors.SLATE, r = 0.22, gloss = 0.18, glass = 0, grain = 0.22, flat = true }

  -- walls: flush tiles of the tray's stone, bevelled, with a faint hatch
  p.wall = pebble{ base = colors.WALL, b = 0.97, r = 0.1, gloss = 0, glass = 0, flat = true, bevel = 0.18,
    extra = function(u, v, d, r, g, b)
      local s = ((u + v) * 3) % 1
      local k = (s < 0.5 and 0.05 or 0) * smooth(-0.04, -0.2, d)
      return r + k, g + k, b + k * 1.3
    end }

  -- a contact shadow (dark, soft)
  p.shadow = function(u, v)
    local d = sdBox(u, v, 0.78, 0.78, 0.4)
    local a = (1 - smooth(-0.28, 0.24, d)) * 0.6
    return 0.01, 0.01, 0.04, a
  end
  -- a soft round light (white; tinted when drawn)
  p.glow = function(u, v)
    local rr = sqrt(u * u + v * v) / 1.12
    local a = exp(-rr * rr * 4) * (1 - smooth(0.82, 1, rr))
    return 1, 1, 1, a
  end
  p.silhouette = function(u, v) return 1, 1, 1, cov(sdBox(u, v, sheet.B, sheet.B, sheet.R)) end
  -- the landing guide: a soft rounded outline with a faint fill
  p.ghost = function(u, v)
    local d = sdBox(u, v, 0.8, 0.8, 0.34)
    local lw = max(px * 1.3, 0.05)
    local a = cov(abs(d) - lw / 2) * 0.9 + cov(d) * 0.05 + (d > 0 and exp(-(d / 0.08) ^ 2) * 0.18 or 0)
    return 1, 1, 1, min(1, a)
  end
  -- pinned: four silver prongs holding the stone, and a thin bezel
  p.prongs = function(u, v)
    local ring = abs(sdBox(u, v, sheet.B - 0.035, sheet.B - 0.035, sheet.R - 0.03)) - max(px * 0.8, 0.03)
    local a = cov(ring) * 0.85
    local best = 1
    for _, c in ipairs{ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
      best = min(best, sdCircle(u - c[1] * 0.58, v - c[2] * 0.58, 0.14))
    end
    local pa = cov(best)
    local l = 0.95 - 0.3 * (u + v + 2) / 4
    if pa > 0 then
      -- a bead: lit at its top left
      local bx, by = (abs(u) - 0.58) + 0.05, (abs(v) - 0.58) + 0.05
      local spec = exp(-(bx * bx + by * by) / 0.003) * 0.6
      l = min(1, l * (0.75 + 0.25 * pa) + spec)
      a = max(a, pa)
    end
    return l, l, l * 1.04, a
  end
  -- selected: a soft halo hugging the stone
  p.halo = function(u, v)
    local d = sdBox(u, v, sheet.B, sheet.B, sheet.R)
    local a = exp(-((d - 0.04) / 0.1) ^ 2) * smooth(-0.1, 0.01, d) * 0.8
    return 1, 1, 1, a
  end
  -- a small four-pointed glint (selected stones wear one)
  p.glint = function(u, v)
    local au, av = abs(u), abs(v)
    local star = exp(-(au * 4 + av * av * 300)) + exp(-(av * 4 + au * au * 300))
    local core = exp(-(u * u + v * v) * 25)
    return 1, 1, 1, min(1, star * 0.9 + core * 0.8)
  end
  -- a bomb's arrow: a rounded chevron pointing right, white on a soft dark edge
  p.chevron = function(u, v)
    local d = min(sdSeg(u, v, -0.24, -0.42, 0.22, 0), sdSeg(u, v, -0.24, 0.42, 0.22, 0)) - 0.12
    local inner = cov(d)
    local outer = (1 - smooth(0, 0.16, d)) * 0.4
    local a = inner + outer * (1 - inner)
    if a <= 0 then return 0, 0, 0, 0 end
    local l = inner / a
    return l, l, l, a
  end
  -- the counter's badge: a dark disc with a light rim
  p.badge = function(u, v)
    local d = sdCircle(u, v, 0.9)
    local a = cov(d)
    if a <= 0 then return 0, 0, 0, 0 end
    local rim = cov(abs(d + 0.08) - max(px * 0.6, 0.03))
    local c = 0.07 + 0.6 * rim
    return c, c, c + 0.05 * (1 - rim), a * (0.9 + 0.1 * rim)
  end
  return p
end

function sheet.build(P, hash)
  P = max(8, floor(P))
  local pad = max(2, ceil(P * 0.14))
  local S = P + 2 * pad
  local n = #sheet.NAMES
  local rows = ceil(n / COLS)
  local W, H = COLS * S, rows * S
  local data = love.image.newImageData(W, H)
  local paint = painters(P, hash)
  local quads = {}
  local unit = 2 / P
  for k, name in ipairs(sheet.NAMES) do
    local f = paint[name]
    local ox, oy = ((k - 1) % COLS) * S, floor((k - 1) / COLS) * S
    for iy = 0, S - 1 do
      local v = (iy + 0.5 - S / 2) * unit
      for ix = 0, S - 1 do
        local u = (ix + 0.5 - S / 2) * unit
        local r, g, b, a = f(u, v, ix, iy)
        if a > 0 then data:setPixel(ox + ix, oy + iy, r * a, g * a, b * a, a) end
      end
    end
    quads[name] = LG.newQuad(ox, oy, S, S, W, H)
  end
  local image = LG.newImage(data, { mipmaps = true })
  image:setFilter("linear", "linear")
  image:setMipmapFilter("linear")
  if data.release then data:release() end
  return {
    image = image, P = P, S = S, NAMES = sheet.NAMES,
    quad = function(name) return quads[name] end,
  }
end

return sheet
