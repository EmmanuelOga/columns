-- Classic+: the Classic look refined. The same chunky faceted gems (bevelled, crisp at the
-- display's pixel density, a sheen sweeping the board now and then), the same low-resolution
-- animated backgrounds (dimmed, with a vignette, a dark panel behind the board), the same retro
-- fonts; a soft glow under the falling piece and a landing guide; clears that flash, ring and
-- shrink with sparks; clearer pins, selections, counters and bomb arrows; tidier windows; a
-- score that pops; scanlines and a greyed background while time runs backwards. Everything is a
-- function of the frame (and its T), so it runs backwards too. No shaders, no image files.
-- See game/skins/init.lua for the interface.
local LG = love.graphics
local cell = require("core.cell")
local hsl = require("utils.hsl")
local palette = require("game.skins.kit.palette")
local kitParticles = require("game.skins.kit.particles")
local sheet = require("game.skins.classicplus.sheet")
local hud = require("game.skins.classicplus.hud")

local skin = { title = "Classic+", order = 10 }

local floor, min, max, sin, pi = math.floor, math.min, math.max, math.sin, math.pi

local S, svc        -- settings, services
local L             -- the layout
local sh            -- the sprite sheet (game.skins.classicplus.sheet)
local gems, over, glow -- sprite batches on the sheet: the gems; overlays; additive light
local sparks        -- the particles (kit)
local vignette, scan, scanQuad, dangerMesh
local texts = {}    -- the counters to print after the batches: { x, y, size, n }

local VANISH_FLASH = 0.22 -- part of a clear the gem flashes white
local VANISH_HOLD = 0.6   -- (game.view.VANISH_HOLD: the gem keeps its size, then shrinks)

local function release(o) if o and o.release then o:release() end end

local function px(v) local d = L.dpi; return floor(v * d + 0.5) / d end

------------------------------------------------------------------------------------------------
-- resources

local function sparkTexture(c, size)
  local canvas = LG.newCanvas(size, size)
  local h, s, l = palette.hsl(c)
  canvas:renderTo(function()
    LG.push("all")
    LG.origin()
    LG.clear(0, 0, 0, 0)
    LG.setBlendMode("alpha")
    local m = size / 2
    -- a soft halo in the gem's colour, a four-pointed star, a white core
    for k = 12, 1, -1 do
      LG.setColor(hsl(h, s, min(1, l * 1.25), 0.045))
      LG.circle("fill", m, m, m * 0.5 * k / 12, 32)
    end
    local a, b = m * 0.42, m * 0.07
    LG.setColor(hsl(h, s * 0.7, 0.8, 1))
    -- (two thin rhombi: LÖVE fills convex polygons only)
    LG.polygon("fill", m, m - a, m + b, m, m, m + a, m - b, m)
    LG.polygon("fill", m - a, m, m, m - b, m + a, m, m, m + b)
    LG.setColor(1, 1, 1, 1)
    LG.circle("fill", m, m, m * 0.1, 16)
    LG.pop()
  end)
  return canvas
end

local function makeVignette(w, h)
  -- a small radial gradient, stretched over the screen (smooth when scaled up)
  local W, H = 64, max(8, floor(64 * h / w))
  local data = love.image.newImageData(W, H)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local dx, dy = (x + 0.5) / W * 2 - 1, (y + 0.5) / H * 2 - 1
      local d = min(1, math.sqrt(dx * dx * 0.8 + dy * dy * 0.9))
      local a = max(0, d - 0.45) / 0.55
      data:setPixel(x, y, 0, 0, 0, a * a * 0.55)
    end
  end
  local img = LG.newImage(data)
  img:setFilter("linear", "linear")
  return img
end

local function makeScanlines()
  local data = love.image.newImageData(1, 4)
  data:setPixel(0, 0, 0, 0, 0, 0.55)
  data:setPixel(0, 1, 0, 0, 0, 0.15)
  data:setPixel(0, 2, 0, 0, 0, 0)
  data:setPixel(0, 3, 0, 0, 0, 0)
  local img = LG.newImage(data)
  img:setFilter("nearest", "nearest")
  img:setWrap("repeat", "repeat")
  return img
end

-- the danger zone: a vertical fade from the top of the board, white (tinted when drawn)
local function makeDanger(b, top)
  return LG.newMesh({
    { b.x, b.y, 0, 0, 1, 1, 1, 1 }, { b.x + b.w, b.y, 0, 0, 1, 1, 1, 1 },
    { b.x + b.w, b.y + top, 0, 0, 1, 1, 1, 0 }, { b.x, b.y + top, 0, 0, 1, 1, 1, 0 },
  }, "fan", "static")
end

local function free()
  release(gems); release(over); release(glow)
  if sparks then sparks:release() end
  for _, t in ipairs(skin.sparkTextures or {}) do release(t) end
  if sh then release(sh.canvas) end
  release(vignette); release(scan); release(dangerMesh)
  gems, over, glow, sparks, sh, vignette, scan, dangerMesh = nil, nil, nil, nil, nil, nil, nil, nil
  skin.sparkTextures = nil
end

function skin.load(ctx)
  S, svc = ctx.settings, ctx.services
  hud.settings = S
end

function skin.unload()
  free()
end

function skin.resize(layout)
  free()
  L = layout
  local P = max(8, floor(L.cell * L.dpi + 0.5))
  sh = sheet.build(P)
  local n = L.board.cols * L.board.rows * 2 + 16
  gems = LG.newSpriteBatch(sh.canvas, n, "stream")
  over = LG.newSpriteBatch(sh.canvas, n * 2, "stream")
  glow = LG.newSpriteBatch(sh.canvas, n * 2, "stream")
  local textures = {}
  -- (the frame's particle sizes are scales of Classic's texture: 2^ceil(log2(3 cells)) wide)
  local size = 2 ^ math.ceil(math.log(L.cell * 3) / math.log(2))
  for c = 1, palette.count do textures[c] = sparkTexture(c, size) end
  skin.sparkTextures = textures
  sparks = kitParticles.new(textures, { capacity = 1024 })
  vignette = makeVignette(L.w, L.h)
  scan = makeScanlines()
  scanQuad = LG.newQuad(0, 0, L.w * L.dpi, L.h * L.dpi, 1, 4)
  dangerMesh = makeDanger(L.board, L.board.danger * L.cell)
  hud.resize(L, svc)
end

function skin.update() end

------------------------------------------------------------------------------------------------
-- gems

local DIR = { r = 0, ["4"] = pi / 4, d = pi / 2, ["3"] = 3 * pi / 4, l = pi, ["1"] = -3 * pi / 4, u = -pi / 2, ["2"] = -pi / 4 }
local STEP = { u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 }, ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 } }

-- the sheen: a diagonal wave crossing the board every few seconds (a function of T and place)
local function sheenFrame(x, y, sec)
  local phase = (sec / 3.5 - (x + y) * 0.035) % 1
  local w = 0.16
  if phase < w then return 1 + floor(phase / w * sheet.SHEEN) end
  return 0
end

local function rgb(c, k, a)
  local h, s, l = palette.hsl(c)
  return hsl(h, s, min(1, l * (k or 1)), a or 1)
end

local function gemColor(c)
  local k = cell.color(c)
  if k > 0 then return rgb(k) end
  if cell.kind(c) == "burn" then return 1, 0.55, 0.15, 1 end
  return 0.92, 0.92, 1, 1
end

-- adds cell c centred at (cx, cy), size units wide, to the batches. bx, by: where it is on the
-- board (the sheen's place; nil: none). alpha: premultiplied fade.
local function addGem(c, cx, cy, size, scale, angle, alpha, sec, bx, by, noOverlays)
  local kind = cell.kind(c)
  local P = sh.P
  local k = size / P * (scale or 1)
  local quad
  if kind == "normal" then
    quad = sh.quad("gem" .. cell.color(c), bx and sheenFrame(bx, by, sec) or 0)
  elseif kind == "wild" then
    quad = sh.quad("wild", floor(sec * 6) % sheet.WILD)
  elseif kind == "burn" then
    quad = sh.quad("burn")
  elseif kind == "obstacle" then
    quad = sh.quad("obstacle")
  elseif kind == "wall" then
    quad = sh.quad("wall")
  end
  if not quad then return end
  alpha = alpha or 1
  gems:setColor(alpha, alpha, alpha, alpha)
  gems:add(quad, cx, cy, angle or 0, k, k, P / 2, P / 2)
  if kind == "burn" then
    local f = 0.55 + 0.45 * svc.noise(sec * 5, 0, 7)
    local a = 0.55 * f * alpha
    glow:setColor(1 * a, 0.45 * a, 0.1 * a, a)
    glow:add(sh.quad("glow"), cx, cy, 0, k * 1.6, k * 1.6, P / 2, P / 2)
  end
  if noOverlays or kind ~= "normal" then return end
  if cell.pinned(c) then
    over:setColor(alpha, alpha, alpha, alpha)
    over:add(sh.quad("pins"), cx, cy, angle or 0, k, k, P / 2, P / 2)
  end
  if cell.selected(c) then
    local a = (0.6 + 0.3 * sin(sec * 2 * pi * 0.8)) * alpha
    over:setColor(a, a, a, a)
    over:add(sh.quad("select"), cx, cy, angle or 0, k * 0.98, k * 0.98, P / 2, P / 2)
  end
  local dirs = cell.bomb(c)
  if dirs ~= "" then
    local pulse = 0.5 + 0.5 * sin(sec * 2 * pi * 1.2)
    local a = 0.95 * alpha
    for i = 1, #dirs do
      local d = string.sub(dirs, i, i)
      local ang = DIR[d]
      local r = size * scale * (0.32 + 0.04 * pulse)
      over:setColor(a, a, a, a)
      over:add(sh.quad("chevron"), cx + math.cos(ang) * r, cy + math.sin(ang) * r, ang, k * 0.42, k * 0.42, P / 2, P / 2)
    end
  end
  local stays = cell.stays(c)
  if stays > 1 then
    local bs = size * scale * 0.42
    local bx2, by2 = cx + size * scale * 0.27, cy + size * scale * 0.27
    over:setColor(alpha, alpha, alpha, alpha)
    over:add(sh.quad("badge"), bx2, by2, 0, bs / P, bs / P, P / 2, P / 2)
    texts[#texts + 1] = { bx2, by2, bs, stays - 1, alpha }
  end
end
skin.addGem = addGem

local function flushTexts()
  if #texts == 0 then return end
  local f = svc.fonts.small
  LG.setFont(f)
  for i, t in ipairs(texts) do
    local s = tostring(t[4])
    local scale = t[3] * 0.8 / f:getHeight()
    LG.setColor(1, 1, 1, t[5])
    LG.print(s, px(t[1] - f:getWidth(s) * scale / 2), px(t[2] - f:getHeight() * scale / 2), 0, scale, scale)
    texts[i] = nil
  end
end

local function drawBatches()
  LG.setColor(1, 1, 1, 1)
  LG.setBlendMode("alpha", "premultiplied")
  LG.draw(gems)
  LG.draw(over)
  LG.setBlendMode("add", "premultiplied")
  LG.draw(glow)
  LG.setBlendMode("alpha")
  flushTexts()
  gems:clear(); over:clear(); glow:clear()
end
skin.drawBatches = drawBatches

------------------------------------------------------------------------------------------------
-- the board

local function drawPanel(data, sec)
  local b, cs = L.board, L.cell
  local r = max(2, floor(cs * 0.22))
  -- the dark panel and a soft edge around it
  LG.setColor(0, 0, 0, 0.22)
  LG.rectangle("fill", b.x - 6, b.y - 6, b.w + 12, b.h + 12, r + 6, r + 6)
  LG.setColor(0.015, 0.02, 0.06, 0.82)
  LG.rectangle("fill", b.x - 2, b.y - 2, b.w + 4, b.h + 4, r, r)
  -- column guides
  LG.setColor(1, 1, 1, 0.035)
  for x = 1, b.cols - 1 do LG.rectangle("fill", px(b.x + x * cs) - 0.5, b.y + 2, 1, b.h - 4) end
  -- the danger zone: a fade from the top, red and pulsing while something is in it
  if data.danger then
    local a = 0.32 + 0.16 * sin(sec * 2 * pi * 1.5)
    LG.setColor(0.95, 0.12, 0.1, a)
  else
    LG.setColor(0.2, 0.35, 1, 0.2)
  end
  LG.draw(dangerMesh)
  local y = px(b.y + b.danger * cs)
  LG.setColor(1, 1, 1, data.danger and 0.22 or 0.12)
  for x = b.x + 4, b.x + b.w - 8, 10 do LG.rectangle("fill", x, y, 5, 1) end
  -- the border
  LG.setLineWidth(1.5)
  LG.setColor(1, 1, 1, 0.2)
  LG.rectangle("line", b.x - 2, b.y - 2, b.w + 4, b.h + 4, r, r)
end

local function center(x, y)
  local b, cs = L.board, L.cell
  return b.x + (x - 0.5) * cs, b.y + (y - 0.5 - b.hidden) * cs
end

local function drawPiece(data, sec)
  local p = data.piece
  if not p then return end
  local cs = L.cell
  local cx, cy = center(p.x, p.y + 1)
  local P = sh.P
  -- the glow under it (red and pulsing while it overlaps the board)
  local a
  if p.blink then
    a = 0.5 + 0.3 * sin(sec * 2 * pi * 3)
    glow:setColor(0.9 * a, 0.1 * a, 0.1 * a, a)
  else
    a = 0.3
    glow:setColor(0.55 * a, 0.7 * a, 1 * a, a)
  end
  glow:add(sh.quad("glow"), cx, cy, 0, cs * 1.9 / P, cs * 4.2 / P, P / 2, P / 2)
  LG.setBlendMode("add", "premultiplied")
  LG.setColor(1, 1, 1, 1)
  LG.draw(glow)
  glow:clear()
  LG.setBlendMode("alpha")
  -- the landing guide: outlines where the piece would rest, when it is a row or more away
  local g = data.ghost
  if g and g.y - p.y >= 1 then
    local pieceCells = {}
    for _, it in ipairs(data.gems) do if it.source == "piece" then pieceCells[it.slot] = it.cell end end
    LG.setLineWidth(max(1, cs / 14))
    local inset = cs * 0.1
    local r = cs * 0.16
    for i = 1, 3 do
      local x0, y0 = center(g.x, g.y + i - 1)
      local rr, gg, bb = gemColor(pieceCells[i] or 0)
      LG.setColor(rr, gg, bb, 0.07)
      LG.rectangle("fill", x0 - cs / 2 + inset, y0 - cs / 2 + inset, cs - 2 * inset, cs - 2 * inset, r, r)
      LG.setColor(rr, gg, bb, 0.42)
      LG.rectangle("line", x0 - cs / 2 + inset, y0 - cs / 2 + inset, cs - 2 * inset, cs - 2 * inset, r, r)
    end
  end
end

-- the lines of the bombs of the gems being cleared: a beam to the board's edge with chevrons
-- running out along it
local function drawBeams(vanishing, sec)
  local b, cs = L.board, L.cell
  local P = sh.P
  local any = false
  for _, v in ipairs(vanishing) do
    local dirs = cell.bomb(v.cell)
    if dirs ~= "" and not v.hidden then
      local p = v.p or 0
      local fade = 1 - p
      local cr, cg, cb = gemColor(v.cell)
      local cx, cy = center(v.x, v.y)
      for i = 1, #dirs do
        local d = string.sub(dirs, i, i)
        local st = STEP[d]
        -- cells to the edge
        local n = 0
        local x, y = floor(v.x + 0.5) + st[1], floor(v.y + 0.5) + st[2]
        while x >= 1 and x <= b.cols and y > b.hidden and y <= b.rows do n = n + 1; x, y = x + st[1], y + st[2] end
        if n > 0 then
          any = true
          local len = n * cs * math.sqrt(st[1] * st[1] + st[2] * st[2])
          local ang = DIR[d]
          local ex, ey = cx + math.cos(ang) * len, cy + math.sin(ang) * len
          LG.setBlendMode("add")
          LG.setColor(cr, cg, cb, 0.35 * fade)
          LG.setLineWidth(cs * 0.28)
          LG.line(cx, cy, ex, ey)
          LG.setColor(1, 1, 1, 0.5 * fade)
          LG.setLineWidth(max(1, cs * 0.06))
          LG.line(cx, cy, ex, ey)
          for k = 0, n - 1 do
            local t = (k + (p * 3) % 1) / n
            local a = fade * 0.9
            glow:setColor(cr * a, cg * a, cb * a, a)
            glow:add(sh.quad("chevron"), cx + (ex - cx) * t, cy + (ey - cy) * t, ang, cs * 0.55 / P, cs * 0.55 / P, P / 2, P / 2)
          end
        end
      end
    end
  end
  if any then
    LG.setBlendMode("add", "premultiplied")
    LG.setColor(1, 1, 1, 1)
    LG.draw(glow)
    glow:clear()
    LG.setBlendMode("alpha")
  end
end

local function drawGems(data, sec)
  local cs = L.cell
  local P = sh.P
  local vanishing = {}
  for _, it in ipairs(data.gems) do
    local src = it.source
    if not it.hidden then
      local cx, cy = center(it.x, it.y)
      if src == "board" or src == "falling" then
        addGem(it.cell, px(cx), px(cy), cs, 1, 0, 1, sec, it.x, it.y)
      elseif src == "piece" then
        if not it.blink or it.blinkOn then addGem(it.cell, px(cx), px(cy), cs, 1, 0, 1, sec, it.x, it.y) end
      elseif src == "vanishing" or src == "flash" then
        vanishing[#vanishing + 1] = it
        local p = it.p or 0
        local cr, cg, cb = gemColor(it.cell)
        if it.highlight and cell.kind(it.cell) == "wild" then cr, cg, cb = rgb(it.highlight) end
        if src == "vanishing" then
          local scale = it.scale or 1
          -- a quick swell, then the shrink the frame gives, turning a little
          local swell = p < VANISH_HOLD and 1 + 0.08 * sin(p / VANISH_HOLD * pi) or scale
          addGem(it.cell, cx, cy, cs, swell, (1 - scale) * 0.8, 1, sec, nil, nil, true)
          -- the ring
          if p < VANISH_HOLD then
            local q = p / VANISH_HOLD
            local a = (1 - q) * 0.8
            glow:setColor(cr * a, cg * a, cb * a, a)
            local k = cs * (0.9 + 0.7 * q) / P
            glow:add(sh.quad("ring"), cx, cy, 0, k, k, P / 2, P / 2)
          end
        end
        -- the flash
        if p < VANISH_FLASH then
          local a = (1 - p / VANISH_FLASH) * 0.85
          local k = cs / P * (src == "vanishing" and 1.04 or 1)
          glow:setColor(a, a, a, a)
          glow:add(sh.quad("silhouette"), cx, cy, 0, k, k, P / 2, P / 2)
        end
      end
    end
  end
  drawBatches()
  drawBeams(vanishing, sec)
end

local function drawSparks(data)
  if not S.particles or data.particles.n == 0 then return end
  local b = L.board
  LG.setBlendMode("add")
  LG.setColor(1, 1, 1, 1)
  local ids = data.particles.id
  sparks:draw(data.particles, b.x, b.y, L.cell, b.hidden, function(i) return ids[i] % 2 == 0 end)
  LG.setBlendMode("alpha")
end

------------------------------------------------------------------------------------------------
-- the screen

local function drawBackground(data, info, rewinding)
  svc.backdrop.draw(data.stripes and "stripes" or info.background)
  LG.setBlendMode("alpha")
  -- dimmed, greyed while time runs backwards
  if rewinding then
    LG.setColor(0.42, 0.44, 0.5, 0.55)
  else
    LG.setColor(0, 0, 0, 0.3)
  end
  LG.rectangle("fill", 0, 0, L.w, L.h)
  LG.setColor(1, 1, 1, 1)
  local vw, vh = vignette:getDimensions()
  LG.draw(vignette, 0, 0, 0, L.w / vw, L.h / vh)
end

local function drawRewind(data)
  -- scanlines over everything, moving with the playhead (upwards while it runs back)
  local T = data.T
  local off = floor(T / 3) % 4
  scanQuad:setViewport(0, off, L.w * L.dpi, L.h * L.dpi, 1, 4)
  LG.setColor(1, 1, 1, 0.5)
  LG.draw(scan, scanQuad, 0, 0, 0, 1 / L.dpi, 1 / L.dpi)
end

local function drawThunder(alpha)
  if not S.thunder or alpha <= 0 then return end
  LG.setBlendMode("add")
  LG.setColor(1, 1, 1, alpha * 0.6)
  LG.rectangle("fill", 0, 0, L.w, L.h)
  LG.setBlendMode("alpha")
end

function skin.draw(data, info, layout)
  L = layout
  local sec = data.T / 60
  local lineWidth, lineStyle, font = LG.getLineWidth(), LG.getLineStyle(), LG.getFont()
  local ind = data.indicator
  local rewinding = ind and ind.rewinding

  drawBackground(data, info, rewinding)

  LG.push()
  if S.shake and (data.shake.x ~= 0 or data.shake.y ~= 0) then
    LG.translate(data.shake.x * L.shake / 2, data.shake.y * L.shake / 2)
  end
  hud.drawWindows(data, info, sec, skin)
  drawPanel(data, sec)
  drawPiece(data, sec)
  drawGems(data, sec)
  drawSparks(data)
  LG.pop()

  drawThunder(data.thunder)
  hud.drawOsd(data.osd)
  hud.drawScore(data.score)
  if ind then
    if rewinding then drawRewind(data) end
    hud.drawIndicator(ind)
  end

  LG.setColor(1, 1, 1, 1)
  LG.setBlendMode("alpha")
  LG.setLineWidth(lineWidth)
  LG.setLineStyle(lineStyle)
  if font then LG.setFont(font) end
end

return skin
