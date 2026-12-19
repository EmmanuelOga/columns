-- Chill: a calm, polished look.
--
-- DESIGN
--   Scene    dusk: a deep indigo sky falling to plum, a faint warm glow low on the screen, haze
--            drifting very slowly (the only thing on wall time), a soft vignette. Low contrast
--            everywhere but where the game is.
--   Board    a tray of dark glass with rounded corners: a soft drop shadow, a gentle inner shadow,
--            a faint rim lit from above, tiny dots at the cell corners instead of grid lines.
--   Stones   rounded pebbles of tinted glass, a little smaller than their cell so the stack
--            breathes: lit from the top left (a soft bevel, a highlight streak and a small
--            specular spot), light gathered low inside, a dark rim against the neighbours and a
--            faint contact shadow. Computed per pixel at the display's density
--            (game.skins.chill.sheet). Six colours that differ in lightness as well as hue, each
--            with a small engraved mark (dot, triangle, ring, diamond, plus, bar): see
--            game.skins.chill.colors.
--   Special  wildcard: a pearl with a pastel sheen turning slowly over it; burn: a dark ember
--            stone with a warm core and veins, breathing a slow warm glow; obstacle: matte
--            speckled slate, squarer, no shine; wall: a flush tile of the tray's stone with a
--            faint hatch; pinned: four silver prongs and a thin bezel (set in place); selected: a
--            soft warm halo that breathes; counters: a small dark badge with the number; bombs:
--            white rounded chevrons inside the stone that drift gently outwards.
--   HUD      typography only: small warm labels over thin rules, the virgo face, generous
--            spacing, the board centred between two columns of a fixed width (own layout,
--            game.skins.chill.layout).
--   Motion   eased and slow, all of it a function of the frame and its T (so it runs backwards):
--            the piece floats on a soft shadow with a faint column of light; the landing guide
--            is a soft outline in the piece's colours that fades in as the drop gets longer; a
--            clear brightens the stones and blooms, they shrink and fade, a few motes drift up;
--            bomb lines are soft beams; the shake is a barely perceptible settle plus a soft
--            light on the tray's rim; thunder is a faint lilac wash; the danger zone a slow rose
--            breath; the big message rises into place on a soft band.
--   Rewind   a cool, slightly darker scene with a deeper vignette, and the rate in a small pill.
--   Shaders  one: the sky (gradient, haze, glow, vignette and a dither against banding). With it
--            off (skin.useShaders = false) or failing to compile, a mesh and two small generated
--            textures draw the same picture without the dither. No canvas is drawn into per
--            frame: the tray is drawn into one at resize, at the layout's pixel density.
-- See game/skins/init.lua for the interface.
local LG = love.graphics
local cell = require("core.cell")
local colors = require("game.skins.chill.colors")
local sheet = require("game.skins.chill.sheet")
local sky = require("game.skins.chill.sky")
local hud = require("game.skins.chill.hud")
local chillLayout = require("game.skins.chill.layout")

local skin = { title = "Chill", order = 20 }

-- the sky's shader (false: the plain path; the tests draw both)
skin.useShaders = true

local floor, min, max, sin, cos, pi, abs, sqrt, ceil = math.floor, math.min, math.max, math.sin, math.cos, math.pi, math.abs, math.sqrt, math.ceil

local S, svc        -- settings, services
local L             -- the layout
local sh            -- the sprite sheet
local under, shadows, gems, over, glow -- sprite batches on the sheet
local tray          -- { canvas, x, y }
local dangerMesh
local texts = {}    -- the counters to print after the batches

local VANISH_HOLD = 0.6 -- (game.view.VANISH_HOLD: a cleared gem keeps its size, then shrinks)

local function release(o) if o and o.release then o:release() end end
local function px(v) local d = L.dpi; return floor(v * d + 0.5) / d end
local function smooth(x) if x <= 0 then return 0 elseif x >= 1 then return 1 end return x * x * (3 - 2 * x) end

function skin.layout(base) return chillLayout.compute(base) end

------------------------------------------------------------------------------------------------
-- resources

local function buildTray()
  local b, cs = L.board, L.cell
  local m = max(2, floor(cs * 0.32 + 0.5))     -- the tray's margin around the cells
  local spread = ceil(cs * 1.1)                  -- room for the drop shadow
  local tw, th = b.w + 2 * m, b.h + 2 * m
  local r = cs * 0.55
  local w, h = tw + 2 * spread, th + 2 * spread
  local canvas = LG.newCanvas(w, h, { dpiscale = L.dpi })
  LG.push("all")
  LG.setCanvas({ canvas, stencil = true })
  LG.origin()
  LG.clear(0, 0, 0, 0)
  LG.setBlendMode("alpha")
  LG.translate(spread, spread)
  -- the drop shadow: layers growing outwards, a little lower
  for i = 14, 1, -1 do
    local e = spread * i / 14
    LG.setColor(0.0, 0.0, 0.03, 0.03)
    LG.rectangle("fill", -e, -e * 0.55, tw + 2 * e, th + e * 1.75, r + e, r + e)
  end
  -- the glass
  local t = colors.TRAY
  LG.setColor(t[1], t[2], t[3], 0.8)
  LG.rectangle("fill", 0, 0, tw, th, r, r)
  -- a faint sheen: lighter at the top, a breath of the warm glow at the bottom (inside only)
  LG.stencil(function() LG.rectangle("fill", 0, 0, tw, th, r, r) end, "replace", 1)
  LG.setStencilTest("greater", 0)
  local sheen = LG.newMesh({
    { 0, 0, 0, 0, 0.75, 0.75, 1, 0.06 }, { tw, 0, 0, 0, 0.75, 0.75, 1, 0.06 },
    { tw, th * 0.45, 0, 0, 0.75, 0.75, 1, 0 }, { 0, th * 0.45, 0, 0, 0.75, 0.75, 1, 0 },
    { 0, th * 0.75, 0, 0, 0.9, 0.6, 0.5, 0 }, { tw, th * 0.75, 0, 0, 0.9, 0.6, 0.5, 0 },
    { tw, th, 0, 0, 0.9, 0.6, 0.5, 0.035 }, { 0, th, 0, 0, 0.9, 0.6, 0.5, 0.035 },
  }, "triangles", "static")
  sheen:setVertexMap(1, 2, 3, 1, 3, 4, 5, 6, 7, 5, 7, 8)
  LG.setColor(1, 1, 1, 1)
  LG.draw(sheen)
  sheen:release()
  -- the inner shadow: rings fading inwards
  local k = max(1, cs * 0.07)
  for i = 1, 9 do
    LG.setLineWidth(k)
    LG.setColor(0, 0, 0.02, 0.16 * (1 - (i - 1) / 9) ^ 2)
    local e = (i - 0.5) * k
    LG.rectangle("line", e, e, tw - 2 * e, th - 2 * e, max(1, r - e), max(1, r - e))
  end
  -- the rim, lit from above
  LG.setStencilTest()
  LG.setLineWidth(1 / L.dpi)
  LG.setColor(1, 1, 1, 0.06)
  LG.rectangle("line", 0.5 / L.dpi, 0.5 / L.dpi, tw - 1 / L.dpi, th - 1 / L.dpi, r, r)
  -- (brighter towards the top: a fading gradient seen through the rim's line)
  LG.stencil(function()
    LG.setLineWidth(1.5 / L.dpi)
    LG.rectangle("line", 0.75 / L.dpi, 0.75 / L.dpi, tw - 1.5 / L.dpi, th - 1.5 / L.dpi, r, r)
  end, "replace", 1)
  LG.setStencilTest("greater", 0)
  local lit = LG.newMesh({
    { 0, 0, 0, 0, 1, 1, 1, 0.16 }, { tw, 0, 0, 0, 1, 1, 1, 0.16 },
    { tw, th * 0.4, 0, 0, 1, 1, 1, 0 }, { 0, th * 0.4, 0, 0, 1, 1, 1, 0 },
  }, "fan", "static")
  LG.setColor(1, 1, 1, 1)
  LG.draw(lit)
  lit:release()
  LG.setStencilTest()
  -- dots at the cell corners
  local dot = max(0.6, cs * 0.035)
  LG.setColor(1, 1, 1, 0.055)
  for cx = 1, b.cols - 1 do
    for cy = 1, b.rows - b.hidden - 1 do
      LG.circle("fill", m + cx * cs, m + cy * cs, dot, 8)
    end
  end
  -- the top of the danger zone: a faint dotted line
  LG.setColor(1, 1, 1, 0.07)
  local y = m + b.danger * cs
  for x = m + cs * 0.25, m + b.w - cs * 0.25, cs * 0.25 do LG.circle("fill", x, y, dot * 0.9, 6) end
  LG.pop()
  return { canvas = canvas, x = b.x - m - spread, y = b.y - m - spread, m = m, r = r }
end

-- the danger zone's breath: a fade from the top of the board (white, tinted when drawn)
local function makeDanger(b, top)
  return LG.newMesh({
    { b.x, b.y, 0, 0, 1, 1, 1, 1 }, { b.x + b.w, b.y, 0, 0, 1, 1, 1, 1 },
    { b.x + b.w, b.y + top, 0, 0, 1, 1, 1, 0 }, { b.x, b.y + top, 0, 0, 1, 1, 1, 0 },
  }, "fan", "static")
end

local function free()
  release(under); release(shadows); release(gems); release(over); release(glow)
  if sh then release(sh.image) end
  if tray then release(tray.canvas) end
  release(dangerMesh)
  under, shadows, gems, over, glow, sh, tray, dangerMesh = nil, nil, nil, nil, nil, nil, nil, nil
end

function skin.load(ctx)
  S, svc = ctx.settings, ctx.services
  hud.settings = S
  sky.load(skin.useShaders)
end

function skin.unload()
  free()
  sky.unload()
  hud.unload()
end

function skin.resize(layout)
  free()
  L = layout
  sh = sheet.build(L.cell * L.dpi, svc.hash)
  local n = L.board.cols * L.board.rows * 2 + 32
  under = LG.newSpriteBatch(sh.image, 64, "stream")
  shadows = LG.newSpriteBatch(sh.image, n, "stream")
  gems = LG.newSpriteBatch(sh.image, n, "stream")
  over = LG.newSpriteBatch(sh.image, n * 4, "stream")
  glow = LG.newSpriteBatch(sh.image, n * 6, "stream")
  tray = buildTray()
  dangerMesh = makeDanger(L.board, (L.board.danger + 0.5) * L.cell)
  sky.resize(L)
  hud.resize(L, svc)
end

-- (wall time for the sky's haze only; it is read inside services.ambient when drawn)
function skin.update(dt)
  sky.advance(dt, S.backgroundCellSize == 0)
end

------------------------------------------------------------------------------------------------
-- stones

local DIR = { r = 0, ["4"] = pi / 4, d = pi / 2, ["3"] = 3 * pi / 4, l = pi, ["1"] = -3 * pi / 4, u = -pi / 2, ["2"] = -pi / 4 }
local STEP = { u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 }, ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 } }

local function lightOf(c)
  return colors.light(cell.kind(c), cell.color(c))
end

local function quadOf(c)
  local kind = cell.kind(c)
  if kind == "normal" then return sh.quad("gem" .. cell.color(c)) end
  if kind == "wild" then return sh.quad("pearl") end
  if kind == "burn" then return sh.quad("burn") end
  if kind == "obstacle" then return sh.quad("obstacle") end
  if kind == "wall" then return sh.quad("wall") end
  return nil
end

-- adds cell c centred at (cx, cy), size units wide, to the batches.
--   scale: of the stone; alpha: its fade; sec: the playhead in seconds; lift: how far its shadow
--   falls (0: no shadow); bare: no overlays (pins, arrows ...)
local function addGem(c, cx, cy, size, scale, alpha, sec, lift, bare)
  local quad = quadOf(c)
  if not quad then return end
  local kind = cell.kind(c)
  local P, O = sh.P, sh.S / 2
  scale, alpha = scale or 1, alpha or 1
  local k = size / P * scale
  if lift and lift > 0 and kind ~= "wall" then
    local a = alpha * min(1, 0.55 + lift)
    shadows:setColor(a, a, a, a)
    shadows:add(sh.quad("shadow"), cx + size * 0.04 * (1 + lift), cy + size * (0.06 + 0.07 * lift), 0, k * (1 + 0.04 * lift), k * (1 + 0.04 * lift), O, O)
  end
  gems:setColor(alpha, alpha, alpha, alpha)
  gems:add(quad, cx, cy, 0, k, k, O, O)
  if kind == "wild" then
    local a = 0.85 * alpha
    over:setColor(a, a, a, a)
    over:add(sh.quad("iris"), cx, cy, sec * 0.9, k, k, O, O)
  elseif kind == "burn" then
    local b = 0.5 + 0.5 * sin(sec * 2 * pi * 0.3)
    local a = (0.2 + 0.16 * b) * alpha
    local wc = colors.BURN
    glow:setColor(wc[1] * a, wc[2] * a, wc[3] * a, a)
    glow:add(sh.quad("glow"), cx, cy, 0, k * (1.45 + 0.12 * b), k * (1.45 + 0.12 * b), O, O)
  end
  if bare or kind ~= "normal" then return end
  if cell.selected(c) then
    local b = 0.5 + 0.5 * sin(sec * 2 * pi / 2.6)
    local a = (0.35 + 0.3 * b) * alpha
    glow:setColor(1 * a, 0.88 * a, 0.68 * a, a)
    local hk = k * (1.02 + 0.03 * b)
    glow:add(sh.quad("halo"), cx, cy, 0, hk, hk, O, O)
    local ga = (0.55 + 0.45 * b) * alpha
    glow:setColor(ga, 0.95 * ga, 0.85 * ga, ga)
    local gk = k * (0.55 + 0.12 * b)
    glow:add(sh.quad("glint"), cx + size * scale * 0.3, cy - size * scale * 0.3, sec * 0.25, gk, gk, O, O)
  end
  if cell.pinned(c) then
    over:setColor(alpha, alpha, alpha, alpha)
    over:add(sh.quad("prongs"), cx, cy, 0, k, k, O, O)
  end
  local dirs = cell.bomb(c)
  if dirs ~= "" then
    local drift = 0.5 + 0.5 * sin(sec * 2 * pi * 0.45)
    local a = 0.9 * alpha
    over:setColor(a, a, a, a)
    for i = 1, #dirs do
      local ang = DIR[string.sub(dirs, i, i)]
      local rr = size * scale * (0.27 + 0.04 * drift)
      over:add(sh.quad("chevron"), cx + cos(ang) * rr, cy + sin(ang) * rr, ang, k * 0.48, k * 0.48, O, O)
    end
  end
  local stays = cell.stays(c)
  if stays > 1 then
    local bs = size * scale * 0.46
    local bx, by = cx + size * scale * 0.3, cy + size * scale * 0.3
    over:setColor(alpha, alpha, alpha, alpha)
    over:add(sh.quad("badge"), bx, by, 0, bs / P, bs / P, O, O)
    texts[#texts + 1] = { bx, by, bs, stays - 1, alpha }
  end
end

local function flushTexts()
  if #texts == 0 then return end
  local f = svc.fonts.small
  LG.setFont(f)
  for i, t in ipairs(texts) do
    local s = tostring(t[4])
    local scale = t[3] * 0.62 / f:getHeight()
    LG.setColor(colors.TEXT[1], colors.TEXT[2], colors.TEXT[3], t[5])
    LG.print(s, px(t[1] - f:getWidth(s) * scale / 2), px(t[2] - f:getHeight() * scale / 2), 0, scale, scale)
    texts[i] = nil
  end
end

local function drawBatches()
  LG.setColor(1, 1, 1, 1)
  LG.setBlendMode("add", "premultiplied")
  LG.draw(under)
  LG.setBlendMode("alpha", "premultiplied")
  LG.draw(shadows)
  LG.draw(gems)
  LG.draw(over)
  LG.setBlendMode("add", "premultiplied")
  LG.draw(glow)
  LG.setBlendMode("alpha")
  flushTexts()
  under:clear(); shadows:clear(); gems:clear(); over:clear(); glow:clear()
end

------------------------------------------------------------------------------------------------
-- the board

local function center(x, y)
  local b, cs = L.board, L.cell
  return b.x + (x - 0.5) * cs, b.y + (y - 0.5 - b.hidden) * cs
end

local function drawTray(data, sec, pulse)
  LG.setBlendMode("alpha", "premultiplied")
  LG.setColor(1, 1, 1, 1)
  LG.draw(tray.canvas, tray.x, tray.y)
  LG.setBlendMode("alpha")
  -- the danger zone: a slow rose breath while something is in it
  if data.danger then
    local b = 0.5 + 0.5 * sin(sec * 2 * pi * 0.5)
    local d = colors.DANGER
    LG.setColor(d[1], d[2], d[3], 0.1 + 0.08 * b)
    LG.draw(dangerMesh)
  end
  -- the clears' settle: a soft light on the rim
  if pulse > 0.01 then
    local b, m, r = L.board, tray.m, tray.r
    local a = colors.ACCENT
    LG.setBlendMode("add")
    for i = 1, 3 do
      LG.setLineWidth(L.cell * 0.09 * i)
      LG.setColor(a[1], a[2], a[3], pulse * 0.09 / i)
      LG.rectangle("line", b.x - m, b.y - m, b.w + 2 * m, b.h + 2 * m, r, r)
    end
    LG.setBlendMode("alpha")
  end
end

-- the piece's light and the landing guide
local function addPiece(data, pieceCells)
  local p = data.piece
  if not p then return end
  local cs, P, O = L.cell, sh.P, sh.S / 2
  local cx, cy = center(p.x, p.y + 1)
  local a = 0.11
  under:setColor(0.8 * a, 0.78 * a, 1 * a, a)
  under:add(sh.quad("glow"), cx, cy, 0, cs * 1.7 / P, cs * 4.4 / P, O, O)
  local g = data.ghost
  if g and not p.blink then
    local k = smooth((g.y - p.y - 0.5) / 2.5)
    if k > 0 then
      for i = 1, 3 do
        local c = lightOf(pieceCells[i] or 0)
        local x0, y0 = center(g.x, g.y + i - 1)
        local ga = 0.42 * k
        shadows:setColor(c[1] * ga, c[2] * ga, c[3] * ga, ga)
        shadows:add(sh.quad("ghost"), px(x0), px(y0), 0, cs / P, cs / P, O, O)
      end
    end
  end
end

-- a cleared stone: brightens and blooms, then shrinks and fades with the frame's scale; motes
-- drift up from it
local function addVanishing(it, sec, cx, cy)
  local cs, P, O = L.cell, sh.P, sh.S / 2
  local p = it.p or 0
  local c = lightOf(it.cell)
  if it.highlight and cell.kind(it.cell) == "wild" then c = colors.GEMS[it.highlight] or c end
  local q = smooth(min(1, p / VANISH_HOLD))
  if it.source == "vanishing" then
    local scale = (it.scale or 1) * (1 + 0.05 * q)
    local alpha = min(1, (it.scale or 1) * 1.4)
    addGem(it.cell, cx, cy, cs, scale, alpha, sec, 0, true)
    -- brightening
    local wa = 0.45 * q * alpha
    over:setColor(wa, wa, wa, wa)
    over:add(sh.quad("silhouette"), cx, cy, 0, cs / P * scale, cs / P * scale, O, O)
  end
  -- the bloom
  local ba = 0.42 * sin(min(1, p) * pi)
  local bk = cs / P * (1.1 + 0.7 * p)
  glow:setColor(c[1] * ba, c[2] * ba, c[3] * ba, ba)
  glow:add(sh.quad("glow"), cx, cy, 0, bk, bk, O, O)
  -- the motes
  if S.particles and it.source == "vanishing" then
    local col, row = floor(it.x + 0.5), floor(it.y + 0.5)
    for m = 1, 3 do
      local h1, h2, h3 = svc.hash(col, row, m, 1), svc.hash(col, row, m, 2), svc.hash(col, row, m, 3)
      local ma = 0.55 * sin(min(1, p) * pi) * (0.6 + 0.4 * h3)
      local mx = cx + ((h1 - 0.5) * 0.7 + 0.18 * sin(p * pi * 1.5 + h2 * 6)) * cs
      local my = cy + (0.2 - (0.5 + 0.9 * h2) * p) * cs
      local mk = cs / P * (0.18 + 0.12 * h3)
      glow:setColor((c[1] * 0.6 + 0.4) * ma, (c[2] * 0.6 + 0.4) * ma, (c[3] * 0.6 + 0.4) * ma, ma)
      glow:add(sh.quad("glow"), mx, my, 0, mk, mk, O, O)
    end
  end
  -- a bomb's lines: soft beams to the board's edge, with light running out along them
  local dirs = cell.bomb(it.cell)
  if dirs ~= "" then
    local b = L.board
    for i = 1, #dirs do
      local d = string.sub(dirs, i, i)
      local st = STEP[d]
      local n = 0
      local x, y = floor(it.x + 0.5) + st[1], floor(it.y + 0.5) + st[2]
      while x >= 1 and x <= b.cols and y > b.hidden and y <= b.rows do n = n + 1; x, y = x + st[1], y + st[2] end
      if n > 0 then
        local len = n * cs * sqrt(st[1] * st[1] + st[2] * st[2])
        local ang = DIR[d]
        local ex, ey = cx + cos(ang) * len, cy + sin(ang) * len
        local a = 0.3 * sin(min(1, p) * pi)
        glow:setColor(c[1] * a, c[2] * a, c[3] * a, a)
        glow:add(sh.quad("glow"), (cx + ex) / 2, (cy + ey) / 2, ang, (len + cs) / P * 0.95, cs * 0.42 / P, O, O)
        for j = 0, n - 1 do
          local t = (j + (p * 2) % 1) / n
          local la = a * 1.6 * (1 - t)
          glow:setColor((c[1] * 0.5 + 0.5) * la, (c[2] * 0.5 + 0.5) * la, (c[3] * 0.5 + 0.5) * la, la)
          glow:add(sh.quad("glow"), cx + (ex - cx) * t, cy + (ey - cy) * t, 0, cs * 0.3 / P, cs * 0.3 / P, O, O)
        end
      end
    end
  end
end

local function drawBoard(data, sec)
  local cs = L.cell
  local pieceCells = {}
  for _, it in ipairs(data.gems) do if it.source == "piece" then pieceCells[it.slot] = it.cell end end
  addPiece(data, pieceCells)
  for _, it in ipairs(data.gems) do
    local src = it.source
    if not it.hidden then
      local cx, cy = center(it.x, it.y)
      if src == "board" then
        addGem(it.cell, px(cx), px(cy), cs, 1, 1, sec, 0.01)
      elseif src == "falling" then
        addGem(it.cell, px(cx), px(cy), cs, 1, 1, sec, 0.25)
      elseif src == "piece" then
        if not it.blink or it.blinkOn then addGem(it.cell, px(cx), px(cy), cs, 1, 1, sec, 1) end
      elseif src == "vanishing" or src == "flash" then
        addVanishing(it, sec, cx, cy)
      end
    end
  end
  drawBatches()
end

------------------------------------------------------------------------------------------------
-- the screen

local function hudGem(c, cx, cy, size)
  addGem(c, px(cx), px(cy), size, 1, 1, 0, 0.01)
end

function skin.draw(data, info, layout)
  L = layout
  local sec = data.T / 60
  local lineWidth, lineStyle, font = LG.getLineWidth(), LG.getLineStyle(), LG.getFont()
  local ind = data.indicator
  local rewinding = ind and ind.rewinding

  svc.ambient(sky.draw)

  hud.drawWindows(data, info, sec, hudGem, drawBatches)

  -- the shake: a settle of a pixel or two, and a soft light on the tray's rim
  local sx, sy = data.shake.x, data.shake.y
  local pulse = 0
  if S.shake then pulse = data.shake.level or max(abs(sx), abs(sy)) end
  LG.push()
  if S.shake and (sx ~= 0 or sy ~= 0) then
    LG.translate(px(sx * L.shake * 0.06), px(sy * L.shake * 0.06))
  end
  -- a won level: the rim lit warm; a lost one: the board veiled
  if data.phase == "won" then pulse = max(pulse, 0.85) end
  drawTray(data, sec, pulse)
  drawBoard(data, sec)
  if data.phase == "over" then
    local b, m, r = L.board, tray.m, tray.r
    LG.setColor(0.02, 0.02, 0.06, 0.4)
    LG.rectangle("fill", b.x - m, b.y - m, b.w + 2 * m, b.h + 2 * m, r, r)
  end
  LG.pop()

  if S.thunder and data.thunder > 0 then
    LG.setColor(0.86, 0.84, 1, data.thunder * 0.2)
    LG.rectangle("fill", 0, 0, L.w, L.h)
  end
  if rewinding then
    -- a cool, darker scene and a deeper vignette
    LG.setBlendMode("multiply", "premultiplied")
    LG.setColor(0.78, 0.86, 1, 1)
    LG.rectangle("fill", 0, 0, L.w, L.h)
    LG.setBlendMode("add")
    LG.setColor(0.03, 0.05, 0.09, 1)
    LG.rectangle("fill", 0, 0, L.w, L.h)
    LG.setBlendMode("alpha")
    sky.vignette(0.9)
  end
  hud.drawOsd(data.osd)
  if ind then hud.drawIndicator(ind, sec) end

  LG.setColor(1, 1, 1, 1)
  LG.setBlendMode("alpha")
  LG.setLineWidth(lineWidth)
  LG.setLineStyle(lineStyle)
  if font then LG.setFont(font) end
end

return skin
