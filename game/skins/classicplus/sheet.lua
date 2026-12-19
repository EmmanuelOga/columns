-- Classic+'s sprites, drawn procedurally into one canvas at the display's pixel density (a
-- sprite is P x P device pixels, P = the cell in pixels): the faceted gems of Classic with a
-- bevel, a gradient table, an inner highlight and a crisp outline, a few frames of a sheen sweep
-- per colour, the wildcard's turning rainbow, the burn gem, the obstacle and the wall, and the
-- overlays (pins, selection corners, the stays badge, a bomb chevron, a white silhouette, a ring,
-- a soft glow). No image files.
local LG = love.graphics
local hsl = require("utils.hsl")
local palette = require("game.skins.kit.palette")

local sheet = {}

sheet.SHEEN = 6   -- sheen frames per colour (frame 0: none)
sheet.WILD = 12   -- frames of the wildcard's turning facets

local PAD = 2

-- the octagon of a gem in a P x P square: inset, cut corners
local function octagon(x0, y0, s, cut)
  return { x0 + cut, y0, x0 + s - cut, y0, x0 + s, y0 + cut, x0 + s, y0 + s - cut,
           x0 + s - cut, y0 + s, x0 + cut, y0 + s, x0, y0 + s - cut, x0, y0 + cut }
end

-- clips the convex polygon pts by the half plane a*x + b*y <= c (Sutherland-Hodgman)
local function clip(pts, a, b, c)
  local out = {}
  local n = #pts / 2
  for i = 1, n do
    local x1, y1 = pts[2 * i - 1], pts[2 * i]
    local j = i % n + 1
    local x2, y2 = pts[2 * j - 1], pts[2 * j]
    local in1, in2 = a * x1 + b * y1 <= c, a * x2 + b * y2 <= c
    if in1 then out[#out + 1] = x1; out[#out + 1] = y1 end
    if in1 ~= in2 then
      local d1, d2 = a * x1 + b * y1 - c, a * x2 + b * y2 - c
      local t = d1 / (d1 - d2)
      out[#out + 1] = x1 + (x2 - x1) * t; out[#out + 1] = y1 + (y2 - y1) * t
    end
  end
  return out
end
sheet.clip = clip

local function col(h, s, l, k, a)
  return hsl(h, s, math.max(0, math.min(1, l * k)), a or 1)
end

-- a mesh of the polygon pts with a vertical gradient from colour top to colour bottom
local function gradient(pts, top, bottom, y0, y1)
  local verts = {}
  for i = 1, #pts / 2 do
    local x, y = pts[2 * i - 1], pts[2 * i]
    local t = (y - y0) / (y1 - y0)
    verts[i] = { x, y, 0, 0, top[1] + (bottom[1] - top[1]) * t, top[2] + (bottom[2] - top[2]) * t,
                 top[3] + (bottom[3] - top[3]) * t, top[4] + (bottom[4] - top[4]) * t }
  end
  local mesh = LG.newMesh(verts, "fan", "static")
  LG.setColor(1, 1, 1, 1)
  LG.draw(mesh)
  mesh:release()
end

-- one faceted gem of colour (h, s, l) in the square at (x0, y0) of side P
local function gem(x0, y0, P, h, s, l, o)
  o = o or {}
  local gap = math.max(1, math.floor(P * 0.04 + 0.5))
  local S = P - 2 * gap
  local gx, gy = x0 + gap, y0 + gap
  local cut = S * 0.12
  local bev = math.max(2, S * 0.23)
  local outer = octagon(gx, gy, S, cut)
  local inner = octagon(gx + bev, gy + bev, S - 2 * bev, math.max(1, cut * 0.5))
  -- the bevel: four sides, lit from the top left
  local shades = { top = 1.6, left = 1.2, right = 0.72, bottom = 0.48 }
  local function quad(i, j, k)
    local a1, a2 = outer[2 * i - 1], outer[2 * i]
    local b1, b2 = outer[2 * j - 1], outer[2 * j]
    local c1, c2 = inner[2 * j - 1], inner[2 * j]
    local d1, d2 = inner[2 * i - 1], inner[2 * i]
    LG.setColor(col(h, s, l, k))
    LG.polygon("fill", a1, a2, b1, b2, c1, c2, d1, d2)
  end
  -- (octagon corners: 1 top-left of the top edge, clockwise)
  quad(8, 1, (shades.top + shades.left) / 2)
  quad(1, 2, shades.top)
  quad(2, 3, (shades.top + shades.right) / 2)
  quad(3, 4, shades.right)
  quad(4, 5, (shades.right + shades.bottom) / 2)
  quad(5, 6, shades.bottom)
  quad(6, 7, (shades.bottom + shades.left) / 2)
  quad(7, 8, shades.left)
  -- the table: a gradient, lighter at the top
  local top = { col(h, s, l, o.tableTop or 1.12) }
  local bottom = { col(h, s, l, o.tableBottom or 0.92) }
  gradient(inner, top, bottom, gy + bev, gy + S - bev)
  if o.table then o.table(inner, gx, gy, S, bev) end
  -- the inner highlight: a soft spot at the table's top left, and a lit edge on the bevel
  if not o.noHighlight then
    -- a pixel-art glint: an L of light in the table's top left corner
    local u = math.max(1, math.floor(S * 0.06 + 0.5))
    local tx, ty = math.floor(gx + bev + u * 0.5), math.floor(gy + bev + u * 0.5)
    LG.setColor(1, 1, 1, 0.8)
    LG.rectangle("fill", tx, ty, u * 3, u)
    LG.rectangle("fill", tx, ty + u, u, u * 2)
    LG.setColor(1, 1, 1, 0.35)
    LG.rectangle("fill", tx + u, ty + u, u, u)
    LG.setLineWidth(math.max(1, P / 40))
    LG.setColor(1, 1, 1, 0.35)
    LG.line(outer[15] + 1, outer[16], outer[1], outer[2] + 1, outer[3], outer[4] + 1)
  end
  -- the outline
  LG.setLineWidth(math.max(1, P / 32))
  LG.setLineJoin("miter")
  LG.setColor(0, 0, 0, 0.55)
  LG.polygon("line", outer)
  return outer, inner, gx, gy, S, bev
end

-- the sheen: a light band across the table at position t (0 .. 1 along the diagonal)
local function sheen(inner, gx, gy, S, t)
  local w = S * 0.22
  local c = (gx + gy) + (0.35 + t * 1.3) * S -- the band's centre line: x + y = c
  local band = clip(clip(inner, 1, 1, c + w / 2), -1, -1, -(c - w / 2))
  if #band >= 6 then
    LG.setColor(1, 1, 1, 0.32)
    LG.polygon("fill", band)
  end
end

local function cellOf(self, name, i)
  local x, y = self.slots[name][1] + (i or 0) * (self.P + PAD), self.slots[name][2]
  return x, y
end

-- builds the sheet for cells of P device pixels. Returns { canvas, quad(name, frame), P }
function sheet.build(P)
  local self = { P = P, slots = {}, quads = {} }
  local names = {}
  for c = 1, palette.count do names[#names + 1] = { "gem" .. c, sheet.SHEEN + 1 } end
  names[#names + 1] = { "wild", sheet.WILD }
  for _, n in ipairs{ "burn", "obstacle", "wall", "silhouette", "ring", "glow", "pins", "select", "badge", "chevron" } do
    names[#names + 1] = { n, 1 }
  end
  local cols = sheet.WILD
  local W = cols * (P + PAD) + PAD
  -- rows: one per colour, then the wildcard, then the rest packed in rows of cols
  local row, colIdx = 0, 0
  for _, n in ipairs(names) do
    if n[2] > 1 or colIdx + n[2] > cols then
      if colIdx > 0 then row, colIdx = row + 1, 0 end
    end
    self.slots[n[1]] = { PAD + colIdx * (P + PAD), PAD + row * (P + PAD), n[2] }
    colIdx = colIdx + n[2]
    if n[2] > 1 then row, colIdx = row + 1, 0 end
  end
  if colIdx > 0 then row = row + 1 end
  local H = row * (P + PAD) + PAD

  local canvas = LG.newCanvas(W, H, { dpiscale = 1 })
  canvas:setFilter("linear", "linear")
  self.canvas = canvas
  canvas:renderTo(function()
    LG.push("all")
    LG.origin()
    LG.clear(0, 0, 0, 0)
    LG.setBlendMode("alpha")
    for c = 1, palette.count do
      local h, s, l = palette.hsl(c)
      for f = 0, sheet.SHEEN do
        local x, y = cellOf(self, "gem" .. c, f)
        local _, inner, gx, gy, S = gem(x, y, P, h, s, l)
        if f > 0 then sheen(inner, gx, gy, S, (f - 0.5) / sheet.SHEEN) end
      end
    end
    -- the wildcard: a pearl with the six colours on its table, turning
    for f = 0, sheet.WILD - 1 do
      local x, y = cellOf(self, "wild", f)
      gem(x, y, P, 0, 0, 0.82, { tableTop = 1.2, tableBottom = 0.9, table = function(inner, gx, gy, S, bev)
        local cx, cy = gx + S / 2, gy + S / 2
        local r = (S - 2 * bev) / 2
        for k = 0, 5 do
          local a0 = (k + f / sheet.WILD) * math.pi / 3
          local a1 = a0 + math.pi / 3
          local pts = { cx, cy, cx + math.cos(a0) * r * 1.5, cy + math.sin(a0) * r * 1.5, cx + math.cos(a1) * r * 1.5, cy + math.sin(a1) * r * 1.5 }
          -- (clipped to the table: the triangle against each edge of the inner octagon)
          local n = #inner / 2
          for e = 1, n do
            local x1, y1 = inner[2 * e - 1], inner[2 * e]
            local e2 = e % n + 1
            local x2, y2 = inner[2 * e2 - 1], inner[2 * e2]
            -- inside: to the right of the clockwise edge (y down): a x + b y <= a x1 + b y1
            local a, b = y2 - y1, x1 - x2
            pts = clip(pts, a, b, a * x1 + b * y1)
            if #pts < 6 then break end
          end
          if #pts >= 6 then
            local hh = palette.hsl(k + 1)
            LG.setColor(hsl(hh, 1, 0.6, 0.55))
            LG.polygon("fill", pts)
          end
        end
      end })
    end
    -- the burn gem: charcoal with glowing cracks
    do
      local x, y = cellOf(self, "burn")
      local _, _, gx, gy, S, bev = gem(x, y, P, 0.03, 0.6, 0.16, { tableTop = 1.4, tableBottom = 0.7, noHighlight = true })
      local cx, cy = gx + S / 2, gy + S / 2
      LG.setLineWidth(math.max(1, P / 18))
      LG.setColor(1, 0.55, 0.1, 0.95)
      local r = (S - 2 * bev) / 2
      LG.line(cx - r * 0.7, cy - r * 0.3, cx - r * 0.1, cy + r * 0.05, cx + r * 0.25, cy - r * 0.45, cx + r * 0.7, cy - r * 0.1)
      LG.line(cx - r * 0.1, cy + r * 0.05, cx - r * 0.2, cy + r * 0.7)
      LG.setColor(1, 0.9, 0.4, 0.9)
      LG.circle("fill", cx, cy, r * 0.22)
    end
    -- the obstacle: a stone; the wall: a steel plate with rivets
    do
      local x, y = cellOf(self, "obstacle")
      local _, _, gx, gy, S = gem(x, y, P, 0, 0, 0.42, { tableTop = 1.15, tableBottom = 0.8, noHighlight = true })
      LG.setColor(0, 0, 0, 0.18)
      for k = 1, 7 do
        local a, b = (k * 37 % 11) / 11, (k * 53 % 13) / 13
        LG.circle("fill", gx + S * (0.3 + 0.4 * a), gy + S * (0.3 + 0.4 * b), math.max(1, S * 0.03))
      end
      x, y = cellOf(self, "wall")
      local _, _, wx, wy, WS = gem(x, y, P, 0.6, 0.08, 0.24, { tableTop = 1.3, tableBottom = 0.75, noHighlight = true })
      for _, p in ipairs{ { 0.24, 0.24 }, { 0.76, 0.24 }, { 0.24, 0.76 }, { 0.76, 0.76 } } do
        LG.setColor(0, 0, 0, 0.45)
        LG.circle("fill", wx + WS * p[1] + 0.5, wy + WS * p[2] + 0.5, WS * 0.06)
        LG.setColor(0.75, 0.78, 0.85, 0.9)
        LG.circle("fill", wx + WS * p[1], wy + WS * p[2], WS * 0.045)
      end
    end
    -- overlays
    do
      local x, y = cellOf(self, "silhouette")
      local gap = math.max(1, math.floor(P * 0.04 + 0.5))
      LG.setColor(1, 1, 1, 1)
      LG.polygon("fill", octagon(x + gap, y + gap, P - 2 * gap, (P - 2 * gap) * 0.2))

      x, y = cellOf(self, "ring")
      LG.setLineWidth(math.max(1.5, P / 14))
      LG.setColor(1, 1, 1, 1)
      LG.circle("line", x + P / 2, y + P / 2, P * 0.4, 48)

      x, y = cellOf(self, "glow")
      for k = 24, 1, -1 do
        LG.setColor(1, 1, 1, 0.045)
        LG.circle("fill", x + P / 2, y + P / 2, P / 2 * k / 24, 40)
      end

      x, y = cellOf(self, "pins")
      for _, p in ipairs{ { 0.17, 0.17 }, { 0.83, 0.17 }, { 0.17, 0.83 }, { 0.83, 0.83 } } do
        LG.setColor(0, 0, 0, 0.6)
        LG.circle("fill", x + P * p[1] + 0.6, y + P * p[2] + 0.6, P * 0.075)
        LG.setColor(0.92, 0.94, 1, 1)
        LG.circle("fill", x + P * p[1], y + P * p[2], P * 0.055)
      end

      x, y = cellOf(self, "select")
      local L, w = P * 0.3, math.max(2, P / 10)
      LG.setColor(1, 1, 1, 1)
      for _, c in ipairs{ { 0, 0, 1, 1 }, { P, 0, -1, 1 }, { 0, P, 1, -1 }, { P, P, -1, -1 } } do
        local cx, cy = x + c[1] + c[3] * w / 2, y + c[2] + c[4] * w / 2
        LG.rectangle("fill", math.min(cx, cx + c[3] * L), cy - w / 2, L, w)
        LG.rectangle("fill", cx - w / 2, math.min(cy, cy + c[4] * L), w, L)
      end

      x, y = cellOf(self, "badge")
      LG.setColor(0, 0, 0, 0.78)
      LG.circle("fill", x + P / 2, y + P / 2, P * 0.48, 32)
      LG.setLineWidth(math.max(1, P / 24))
      LG.setColor(1, 1, 1, 0.85)
      LG.circle("line", x + P / 2, y + P / 2, P * 0.44, 32)

      x, y = cellOf(self, "chevron") -- pointing right, centred, with a dark rim
      local chev = { x + P * 0.28, y + P * 0.18, x + P * 0.78, y + P * 0.5, x + P * 0.28, y + P * 0.82, x + P * 0.44, y + P * 0.5 }
      LG.setColor(0, 0, 0, 0.7)
      LG.setLineWidth(math.max(2, P / 10))
      LG.setLineJoin("miter")
      LG.polygon("line", chev)
      LG.setColor(1, 1, 1, 1)
      LG.polygon("fill", chev)
    end
    LG.pop()
  end)

  for name, s in pairs(self.slots) do
    local list = {}
    for i = 0, s[3] - 1 do
      list[i] = LG.newQuad(s[1] + i * (P + PAD), s[2], P, P, W, H)
    end
    self.quads[name] = list
  end
  function self.quad(name, i) return self.quads[name][i or 0] end
  return self
end

return sheet
