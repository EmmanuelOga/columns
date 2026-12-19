-- Classic+'s windows, score, big messages and rate indicator: the retro fonts in tidy panels
-- (consistent padding, a title rule, content clipped to the panel).
local LG = love.graphics
local hsl = require("utils.hsl")
local view = require("game.view")
local palette = require("game.skins.kit.palette")
local kitWindow = require("game.skins.kit.window")
local kitText = require("game.skins.kit.text")

local hud = {}

local floor, min, max, sin, pi = math.floor, math.min, math.max, math.sin, math.pi

local L, svc
local style, styleHigh
local ACCENT = { 0.55, 0.88, 1, 0.95 }
local GREEN = { 0.6, 1, 0.6, 1 }

hud.settings = nil -- the player's settings (set by init.lua's load)

function hud.resize(layout, services)
  L, svc = layout, services
  local pad = max(4, floor(L.cell * 0.32 + 0.5))
  local radius = max(2, floor(L.cell * 0.18 + 0.5))
  local function rule(w)
    local f = svc.fonts.default
    LG.setColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.28)
    LG.rectangle("fill", pad, pad + f:getHeight() + pad * 0.35, w - 2 * pad, 1)
  end
  style = { fill = { 0.02, 0.025, 0.07, 0.74 }, border = { 1, 1, 1, 0.17 }, titleColor = ACCENT, lineWidth = 1.5,
            lineStyle = "smooth", radius = radius, pad = pad, clip = true, before = rule }
  styleHigh = {}
  for k, v in pairs(style) do styleHigh[k] = v end
  styleHigh.fill = { 0.3, 0.02, 0.03, 0.78 }
  styleHigh.border = { 1, 0.3, 0.25, 0.6 }
end

local function window(title, rect, content, high, sec)
  local st = style
  if high then
    st = styleHigh
    local a = 0.45 + 0.35 * sin(sec * 2 * pi * 1.5)
    st.border[4] = a
  end
  st.font, st.title = svc.fonts.default, title
  -- (the content starts below the title's rule)
  kitWindow.draw(rect, st, function(w, h)
    local gap = st.pad * 0.6
    LG.translate(0, gap)
    content(w, h - gap)
  end)
end

local function fitTitle(s, w) return kitText.fit(svc.fonts.default, s, w) end

local function levelWindow(info, rect)
  window(fitTitle(info.name or "", rect.w - 2 * style.pad), rect, function(w)
    local f = svc.fonts.medium
    LG.setFont(f)
    LG.setColor(GREEN)
    LG.printf(info.message or "", 0, 0, w)
  end)
end

local function infoWindow(lines, light, rect)
  window("Info", rect, function(w, h)
    local f = svc.fonts.default
    LG.setFont(f)
    local step = f:getHeight() * 1.2
    local n = min(#lines, floor(h / step))
    for i = 1, n do
      local text = lines[#lines - i + 1]
      local a
      if i == 1 then
        local l = light or 0.5
        LG.setColor(hsl(0.3, 1, min(0.85, l)))
      else
        a = max(0.22, 0.85 - (i - 1) * 0.11)
        LG.setColor(GREEN[1], GREEN[2], GREEN[3], a)
      end
      LG.print(kitText.fit(f, text, w), 0, floor((i - 1) * step))
    end
  end)
end

local function nextWindow(cells, rect, sec, skin)
  window("Next", rect, function(w, h)
    local size = floor(min(h / 3.15, w * 0.62))
    if size <= 2 then return end
    local x = w / 2
    local y0 = (h - size * 3) / 2
    for j = 1, 3 do skin.addGem(cells[j], x, y0 + (j - 0.5) * size, size, 1, 0, 1, sec) end
    skin.drawBatches()
  end)
end

local function statsWindow(stats, rect, sec, skin)
  window("Stats", rect, function(w, h)
    local f = svc.fonts.small
    local n = palette.count
    local row = h / n
    local icon = floor(min(row * 0.85, w * 0.2))
    if icon <= 2 then return end
    local barX = icon * 1.4
    local textW = f:getWidth("100.0%")
    local barW = max(0, w - barX - textW - 6)
    for i = 1, n do
      local cy = (i - 0.5) * row
      skin.addGem(require("core.cell").normal{ color = i }, icon / 2, cy, icon, 1, 0, 1, sec)
    end
    skin.drawBatches()
    LG.setFont(f)
    for i = 1, n do
      local cy = (i - 0.5) * row
      local v = stats and stats[i] or 0
      LG.setColor(1, 1, 1, 0.08)
      LG.rectangle("fill", barX, cy - row * 0.18, barW, row * 0.36, 2, 2)
      if v > 0 then
        local h2, s2, l2 = palette.hsl(i)
        LG.setColor(hsl(h2, s2, l2, 0.75))
        LG.rectangle("fill", barX, cy - row * 0.18, barW * min(1, v / 100), row * 0.36, 2, 2)
      end
      local t = string.format("%.1f%%", v)
      LG.setColor(1, 1, 1, v > 0 and 0.9 or 0.35)
      LG.print(t, w - f:getWidth(t), floor(cy - f:getHeight() / 2))
    end
  end)
end

local function timerWindow(time, rect, sec)
  local shown = view.timerShown(time)
  local critical = view.timerCritical(time)
  window("Timer", rect, function(w, h)
    local f = svc.fonts.lcd
    local t = string.format("%05.2f", shown)
    local scale = min(1, h / f:getHeight())
    local tw = f:getWidth(t) * scale
    LG.setFont(f)
    if critical then
      local a = 0.75 + 0.25 * sin(sec * 2 * pi * 3)
      LG.setColor(1, 0.35, 0.3, a)
    else
      LG.setColor(1, 1, 1, 0.95)
    end
    LG.print(t, 0, floor((h - f:getHeight() * scale) / 2), 0, scale, scale)
    -- the bar: segments from red (empty) to green (full), the lit ones up to the time left
    local seg = view.TIMER.SEGMENTS
    local total = seg[1] + seg[2] + seg[3]
    local x0 = tw + max(6, w * 0.04)
    local bw = w - x0
    if bw <= total * 2 then return end
    local sw = bw / total
    local bh = max(4, h * 0.5)
    local y = floor((h - bh) / 2)
    local lit = shown / view.TIMER.MAX_SHOWN * total
    for i = 1, total do
      local hue = 0.3 * (i - 1) / (total - 1)
      local on = i <= lit + 1e-9
      LG.setColor(hsl(hue, on and 1 or 0.4, on and 0.5 or 0.2, on and 1 or 0.6))
      LG.rectangle("fill", x0 + (i - 1) * sw + 1, y, sw - 2, bh, 1.5, 1.5)
    end
  end, critical, sec)
end

function hud.drawWindows(data, info, sec, skin)
  local H = L.hud
  local st = hud.settings
  if st.showStats then statsWindow(data.stats, H.stats, sec, skin) end
  if st.showNext then nextWindow(data.next, H.next, sec, skin) end
  if info.timer then
    timerWindow(data.timer, H.timer, sec)
    levelWindow(info, H.level)
    if st.showInfo then infoWindow(data.info.lines, data.info.light, H.info) end
  else
    levelWindow(info, H.levelNoTimer)
    if st.showInfo then infoWindow(data.info.lines, data.info.light, H.infoNoTimer) end
  end
end

-- the big message: a band across the screen behind it, the text with a dark outline
function hud.drawOsd(o)
  if not o then return end
  local f = svc.fonts.osd
  local h = f:getHeight() / L.h
  local mid = (1 - h) / 2
  local y
  if o.pos <= 0 then y = mid + o.pos * (mid + h) else y = mid + o.pos * (1 + h - mid) end
  local _, lines = f:getWrap(o.text, L.w * 0.92)
  local th = f:getHeight() * #lines
  local py = y * L.h + (f:getHeight() - th) / 2
  local vis = max(0, 1 - math.abs(o.pos) * 1.4)
  LG.setBlendMode("alpha")
  LG.setColor(0, 0, 0, 0.42 * vis)
  LG.rectangle("fill", 0, py - f:getHeight() * 0.15, L.w, th + f:getHeight() * 0.3)
  LG.setColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.35 * vis)
  LG.rectangle("fill", 0, py - f:getHeight() * 0.15, L.w, 1)
  LG.rectangle("fill", 0, py + th + f:getHeight() * 0.15 - 1, L.w, 1)
  LG.setFont(f)
  local off = max(1, f:getHeight() / 24)
  LG.setColor(0, 0, 0, 0.75)
  for _, d in ipairs{ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { 2, 2 } } do
    LG.printf(o.text, L.w * 0.04 + d[1] * off, py + d[2] * off, L.w * 0.92, "center")
  end
  LG.setColor(1, 1, 1, 0.96)
  LG.printf(o.text, L.w * 0.04, py, L.w * 0.92, "center")
end

-- the score, right-aligned; it swells a little and warms while it rolls up to a bigger one, with
-- what is still to come below it
function hud.drawScore(score)
  local shown = score.shown
  if shown <= 0 and not score.rolling then return end
  local f = svc.fonts.lcd
  local text = tostring(shown)
  local x, y = L.hud.score.x, L.hud.score.y
  local pending = score.target - shown
  local pop = score.rolling and 1 + 0.14 * min(1, pending / 400) or 1
  LG.setFont(f)
  LG.push()
  LG.translate(x, y + f:getHeight() / 2)
  LG.scale(pop, pop)
  local w = f:getWidth(text)
  LG.setColor(0, 0, 0, 0.6)
  LG.print(text, -w + 2, -f:getHeight() / 2 + 2)
  if score.rolling then LG.setColor(1, 0.93, 0.7, 1) else LG.setColor(1, 1, 1, 1) end
  LG.print(text, -w, -f:getHeight() / 2)
  LG.pop()
  if score.rolling and pending > 0 then
    local s = svc.fonts.default
    local p = "+" .. tostring(math.ceil(pending))
    LG.setFont(s)
    LG.setColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
    LG.print(p, x - s:getWidth(p), y + f:getHeight() * 1.02)
  end
end

-- the playback rate in a pill at the board's top right: two arrows back while rewinding, one
-- forward in slow or fast motion
function hud.drawIndicator(ind)
  local b = L.board
  local f = svc.fonts.default
  local r = math.abs(ind.rate)
  local text = (r >= 10 and string.format("%d", r) or string.format("%.1f", r)) .. "x"
  local th = f:getHeight()
  local aw = th * (ind.rewinding and 1.3 or 0.7)
  local w = aw + f:getWidth(text) + th * 0.9
  local h = th * 1.4
  local x, y = b.x + b.w - w - 6, b.y + 6
  LG.setColor(0, 0, 0, 0.62)
  LG.rectangle("fill", x, y, w, h, h / 2, h / 2)
  LG.setColor(ind.rewinding and 0.55 or 1, ind.rewinding and 0.85 or 1, 1, 0.95)
  local cy, s = y + h / 2, th * 0.32
  local ax = x + th * 0.45
  if ind.rewinding then
    LG.polygon("fill", ax, cy, ax + s * 1.2, cy - s, ax + s * 1.2, cy + s)
    LG.polygon("fill", ax + s * 1.2, cy, ax + s * 2.4, cy - s, ax + s * 2.4, cy + s)
  else
    LG.polygon("fill", ax + s * 1.2, cy, ax, cy - s, ax, cy + s)
  end
  LG.setFont(f)
  LG.print(text, x + th * 0.45 + aw, floor(cy - th / 2))
end

return hud
