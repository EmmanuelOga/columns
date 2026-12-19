-- Chill's HUD: quiet typography on the sky, no boxes. Each section is a small label in warm caps
-- over a thin rule, with its content below; the left column has the timer, the level and the
-- info lines, the right one the score, the next piece and the colour statistics. The big message
-- floats in on a soft band; the playback rate sits in a small pill above the board.
local LG = love.graphics
local view = require("game.view")
local cell = require("core.cell")
local colors = require("game.skins.chill.colors")

local hud = {}

local floor, min, max, sin, pi, abs, ceil = math.floor, math.min, math.max, math.sin, math.pi, math.abs, math.ceil

local L, svc
local bandMesh
hud.settings = nil -- the player's settings (set by init.lua's load)

local TEXT, MUTED, ACCENT = colors.TEXT, colors.MUTED, colors.ACCENT

local function px(v) local d = L.dpi; return floor(v * d + 0.5) / d end

function hud.resize(layout, services)
  L, svc = layout, services
  if bandMesh and bandMesh.release then bandMesh:release() end
  -- a soft horizontal band (transparent at its top and bottom edges), 1 x 1, stretched
  bandMesh = LG.newMesh({
    { 0, 0, 0, 0, 1, 1, 1, 0 }, { 1, 0, 0, 0, 1, 1, 1, 0 },
    { 1, 0.3, 0, 0, 1, 1, 1, 1 }, { 0, 0.3, 0, 0, 1, 1, 1, 1 },
    { 0, 0.7, 0, 0, 1, 1, 1, 1 }, { 1, 0.7, 0, 0, 1, 1, 1, 1 },
    { 1, 1, 0, 0, 1, 1, 1, 0 }, { 0, 1, 0, 0, 1, 1, 1, 0 },
  }, "triangles", "static")
  bandMesh:setVertexMap(1, 2, 3, 1, 3, 4, 4, 3, 6, 4, 6, 5, 5, 6, 7, 5, 7, 8)
end

function hud.unload()
  if bandMesh and bandMesh.release then bandMesh:release() end
  bandMesh = nil
end

local function color(c, a) LG.setColor(c[1], c[2], c[3], a or 1) end

local function fonts()
  local f = svc.fonts
  return f.small, f.lcd
end

-- a section's label and rule; returns the y its content starts at
local function section(title, r)
  local body = fonts()
  local s = 0.78
  local fh = body:getHeight() * s
  color(ACCENT, 0.72)
  LG.setFont(body)
  LG.print(string.upper(title), px(r.x), px(r.y), 0, s, s)
  local ry = px(r.y + fh + L.cell * 0.22)
  LG.setColor(1, 1, 1, 0.11)
  LG.rectangle("fill", px(r.x), ry, r.w, 1 / L.dpi)
  return ry + L.cell * 0.45
end

-- text cut to fit a width
local function fit(font, s, width, scale)
  scale = scale or 1
  if font:getWidth(s) * scale <= width then return s end
  local n = #s
  while n > 0 and font:getWidth(string.sub(s, 1, n) .. "...") * scale > width do n = n - 1 end
  return string.sub(s, 1, n) .. "..."
end

local function levelSection(info, r)
  local body = fonts()
  local y = r.y
  if info.name and info.name ~= "" then y = section(info.name, r) end
  local msg = info.message or ""
  local s = 0.92
  local _, lines = body:getWrap(msg, r.w / s)
  local step = body:getHeight() * s * 1.3
  local room = r.y + r.h - y
  local n = min(#lines, floor(room / step))
  LG.setFont(body)
  color(MUTED, 0.95)
  for i = 1, n do
    local line = lines[i]
    if i == n and n < #lines then line = fit(body, line .. " ...", r.w, s) end
    LG.print(line, px(r.x), px(y + (i - 1) * step), 0, s, s)
  end
  return y + n * step
end

local function infoSection(lines, light, r)
  local body = fonts()
  local y = section("Info", r)
  local s = 0.86
  local step = body:getHeight() * s * 1.3
  local n = min(#lines, floor((r.y + r.h - y) / step))
  LG.setFont(body)
  for i = 1, n do
    local text = fit(body, lines[#lines - i + 1], r.w, s)
    if i == 1 then
      local k = max(0, min(1, light or 0))
      LG.setColor(TEXT[1] + (ACCENT[1] - TEXT[1]) * k, TEXT[2] + (ACCENT[2] - TEXT[2]) * k, TEXT[3] + (ACCENT[3] - TEXT[3]) * k, 0.95)
    else
      color(MUTED, max(0.2, 0.8 - (i - 2) * 0.12))
    end
    LG.print(text, px(r.x), px(y + (i - 1) * step), 0, s, s)
  end
end

local function timerSection(time, r, sec)
  local _, big = fonts()
  local y = section("Time", r)
  local shown = view.timerShown(time)
  local critical = view.timerCritical(time)
  local t = string.format("%05.2f", shown)
  local s = min(1, (r.y + r.h - y) * 0.62 / big:getHeight())
  LG.setFont(big)
  if critical then
    local k = 0.5 + 0.5 * sin(sec * 2 * pi * 0.7)
    LG.setColor(1, 0.62 + 0.1 * k, 0.66 + 0.08 * k, 0.85 + 0.15 * k)
  else
    color(TEXT, 0.95)
  end
  LG.print(t, px(r.x), px(y), 0, s, s)
  -- a slim bar of the time left
  local by = px(y + big:getHeight() * s + L.cell * 0.3)
  local bh = max(2 / L.dpi, px(L.cell * 0.1))
  LG.setColor(1, 1, 1, 0.08)
  LG.rectangle("fill", px(r.x), by, r.w, bh, bh / 2, bh / 2)
  local f = shown / view.TIMER.MAX_SHOWN
  if f > 0 then
    if critical then LG.setColor(colors.DANGER[1], colors.DANGER[2], colors.DANGER[3], 0.85)
    else LG.setColor(0.56, 0.86, 0.82, 0.8) end
    LG.rectangle("fill", px(r.x), by, max(bh, r.w * min(1, f)), bh, bh / 2, bh / 2)
  end
end

local function scoreSection(score, r)
  local body, big = fonts()
  local y = section("Score", r)
  local shown = score.shown or 0
  local s = min(1, L.cell * 1.25 / big:getHeight())
  LG.setFont(big)
  if score.rolling then color(ACCENT, 1) else color(TEXT, 0.97) end
  LG.print(tostring(shown), px(r.x), px(y - big:getHeight() * s * 0.12), 0, s, s)
  local pending = (score.target or shown) - shown
  if score.rolling and pending > 0 then
    -- what is still to come: a small plus (drawn: the face has none) and the points
    local p = tostring(ceil(pending))
    LG.setFont(body)
    color(ACCENT, 0.75)
    local tx = r.x + r.w - body:getWidth(p)
    local ty = y + big:getHeight() * s * 0.5 - body:getHeight() * 0.5
    LG.print(p, px(tx), px(ty))
    local ps, pw = body:getHeight() * 0.36, max(1 / L.dpi, px(body:getHeight() * 0.07))
    local pcx, pcy = tx - ps * 0.9, ty + body:getHeight() * 0.5
    LG.rectangle("fill", px(pcx - ps / 2), px(pcy - pw / 2), px(ps), pw)
    LG.rectangle("fill", px(pcx - pw / 2), px(pcy - ps / 2), pw, px(ps))
  end
end

-- the next piece: three stones in a column (drawn by the skin: gem(c, cx, cy, size))
local function nextSection(cells, r, gem, flush)
  local y = section("Next", r)
  local size = min(L.cell * 1.1, (r.y + r.h - y) / 3.2)
  if size <= 2 then return end
  local cx = r.x + size * 0.5 + L.cell * 0.15
  for j = 1, 3 do gem(cells[j], cx, y + (j - 0.5) * size, size) end
  flush()
end

local function statsSection(stats, r, gem, flush)
  local body = fonts()
  local y = section("Colours", r)
  local n = 6
  local row = (r.y + r.h - y) / n
  local icon = min(row * 0.78, L.cell * 0.8)
  if icon <= 2 then return end
  for i = 1, n do gem(cell.normal{ color = i }, r.x + icon / 2, y + (i - 0.5) * row, icon) end
  flush()
  local s = 0.85
  LG.setFont(body)
  local textW = body:getWidth("100%") * s
  local barX = r.x + icon + L.cell * 0.45
  local barW = max(0, r.w - (barX - r.x) - textW - L.cell * 0.3)
  local bh = max(2 / L.dpi, px(L.cell * 0.09))
  for i = 1, n do
    local cy = y + (i - 0.5) * row
    local v = stats and stats[i] or 0
    LG.setColor(1, 1, 1, 0.07)
    LG.rectangle("fill", px(barX), px(cy - bh / 2), barW, bh, bh / 2, bh / 2)
    if v > 0 then
      local c = colors.GEMS[i]
      LG.setColor(c[1], c[2], c[3], 0.8)
      LG.rectangle("fill", px(barX), px(cy - bh / 2), max(bh, barW * min(1, v / 100)), bh, bh / 2, bh / 2)
    end
    local t = string.format("%d%%", floor(v + 0.5))
    color(MUTED, v > 0 and 0.9 or 0.45)
    LG.print(t, px(r.x + r.w - body:getWidth(t) * s), px(cy - body:getHeight() * s / 2), 0, s, s)
  end
end

-- gem(c, cx, cy, size) adds a stone to the skin's batches, flush() draws them
function hud.drawWindows(data, info, sec, gem, flush)
  local H = L.hud
  local st = hud.settings
  LG.setBlendMode("alpha")
  scoreSection(data.score, H.scoreBox)
  if st.showNext then nextSection(data.next, H.next, gem, flush) end
  if st.showStats then statsSection(data.stats, H.stats, gem, flush) end
  if info.timer then timerSection(data.timer, H.timer, sec) end
  -- the level's message may take room from the info lines (down to a few of them); the info
  -- section starts where it is laid out or below the message
  local lr, ir = H.levelNoTimer, H.infoNoTimer
  if info.timer then lr, ir = H.level, H.info end
  local bottom = ir.y + ir.h
  local lvl = { x = lr.x, y = lr.y, w = lr.w, h = max(lr.h, bottom - L.cell * 5.5 - lr.y) }
  local ends = levelSection(info, lvl)
  if st.showInfo then
    local iy = max(ir.y, ends + L.cell * 1.1)
    infoSection(data.info.lines, data.info.light, { x = ir.x, y = iy, w = ir.w, h = bottom - iy })
  end
end

-- the big message: it rises gently into the middle of the screen and fades out above it, on a soft
-- band of shade
function hud.drawOsd(o)
  if not o then return end
  local f = svc.fonts.score
  local s = 0.42
  local vis = 1 - min(1, abs(o.pos))
  vis = vis * vis * (3 - 2 * vis)
  if vis <= 0.002 then return end
  local width = L.w * 0.9
  local _, lines = f:getWrap(o.text, width / s)
  local th = f:getHeight() * s * #lines
  local cy = L.h / 2 - o.pos * L.h * 0.05
  local bandH = th + f:getHeight() * s * 1.4
  LG.setColor(0.03, 0.03, 0.08, 0.42 * vis)
  LG.draw(bandMesh, 0, cy - bandH / 2, 0, L.w, bandH)
  LG.setFont(f)
  LG.setColor(0, 0, 0, 0.25 * vis)
  local off = max(1, f:getHeight() * s / 30)
  LG.printf(o.text, px((L.w - width) / 2), px(cy - th / 2 + off), width / s, "center", 0, s, s)
  color(TEXT, vis)
  LG.printf(o.text, px((L.w - width) / 2), px(cy - th / 2), width / s, "center", 0, s, s)
end

-- the playback rate: a small pill above the board (inside its top when there is no room)
function hud.drawIndicator(ind, sec)
  local b = L.board
  local f = svc.fonts.small
  local r = abs(ind.rate)
  local text = (r >= 10 and string.format("%d", floor(r + 0.5)) or string.format("%.1f", r)) .. "x"
  local th = f:getHeight()
  local aw = th * (ind.rewinding and 1.1 or 0.6)
  local w = aw + f:getWidth(text) + th * 1.1
  local h = th * 1.45
  -- (centred on the tray's top edge, like a tab)
  local x = px(b.x + (b.w - w) / 2)
  local y = px(max(2, b.y - L.cell * 0.32 - h / 2))
  LG.setColor(0.05, 0.06, 0.13, 0.7)
  LG.rectangle("fill", x, y, w, h, h / 2, h / 2)
  local c = ind.rewinding and colors.COOL or TEXT
  LG.setColor(c[1], c[2], c[3], 0.28)
  LG.setLineWidth(1 / L.dpi)
  LG.rectangle("line", x, y, w, h, h / 2, h / 2)
  LG.setColor(c[1], c[2], c[3], 0.95)
  local cy, s = y + h / 2, th * 0.26
  local ax = x + th * 0.55
  if ind.rewinding then
    LG.polygon("fill", ax, cy, ax + s * 1.3, cy - s, ax + s * 1.3, cy + s)
    LG.polygon("fill", ax + s * 1.4, cy, ax + s * 2.7, cy - s, ax + s * 2.7, cy + s)
  else
    LG.polygon("fill", ax + s * 1.3, cy, ax, cy - s, ax, cy + s)
  end
  LG.setFont(f)
  LG.print(text, px(x + th * 0.55 + aw), px(cy - th / 2))
end

return hud
