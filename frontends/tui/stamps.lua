-- frontends.tui.stamps: how each board cell looks at each scale of the terminal front end, and
-- the canvas the board is drawn on. Pure; frontends/tui/screen.lua uses it.
--
-- At scale s a board cell is 2s characters wide and s rows tall. A canvas is a block of
-- characters whose rows are split in two "pixels" (the upper and the lower half of a character,
-- drawn with the half blocks ▀ ▄ and two colours), so a gem can stand half a row lower than a
-- whole row: positions are shown to 1 / (2s) of a cell. Glyphs (marks, symbols) sit on top of
-- the pixels, a whole character each.
--
--   stamps.get(c, s, ascii, body, ink) -> stamp   cell c at scale s (cached per value, scale,
--                                     mode and variant); body / ink: the body colour and the
--                                     glyph colour put in place of the cell's own (the piece's
--                                     blink, a flash, the clear highlight)
--     stamp = { w = 2s, ph = 2s, pix = { colour | false, ... } row by row, ov = { { dx, k, ch,
--               fg, bg, bold }, ... } glyphs at character dx, row k of the cell (0-based; bg nil:
--               the colour under it) }
--   stamps.canvas(w, h, rowBg) -> canvas   w characters, h rows; rowBg[1 .. 2h] the background of
--                                     each pixel row (nil: the terminal's)
--   stamps.paint(cv, stamp, cx, py)   a stamp with its top left at character column cx, pixel row
--                                     py (0-based, may be odd or outside: clipped). Between two
--                                     rows (py odd) the glyphs of the stamp's last row are left
--                                     out; at scale 1 that is all of them.
--   stamps.mark(cv, cx, cy, ch, fg, bg, bold)   a glyph at character cx, row cy (0-based)
--   stamps.free(cv, cx, cy) -> whether nothing was painted there
--   stamps.compose(cv, grid, x, y, ascii)       the canvas into a grid at x, y (1-based)
--   stamps.gemColor(color), stamps.mix(a, b, t), stamps.GLYPHS, stamps.glyphs(c, G) (scale 1)
--
-- Scale 1 is the original look: two characters of the gem's colour, a mark at the left
-- (selected ◆, pinned ▪) and at the right (the stays counter, the bomb's arrow), wild ✦✦,
-- burn ▒▒, obstacle ░░, wall ▓▓. From scale 2 on: a gem has a lighter top edge, a darker
-- bottom edge and rounded corners (ASCII: / \ in the corners); selected ◆ at both sides of the
-- middle row; pinned: square corners and ▪ at the bottom corners; the counter a centred digit
-- (from scale 3 a big one, frontends.tui.font); bomb arrows drawn from the centre to the cell's
-- edges (─ │ ╲ ╱ with ▲ ▼ ◀ ▶ ◤ ◥ ◣ ◢ heads); wild: rainbow stripes with stars; burn: an ember
-- with flames shading from ▓ to ░; obstacle: grey stone of ░; wall: square ▓ blocks.

local cell = require("core.cell")
local font = require("frontends.tui.font")

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local stamps = {}

-- the gem colours of the LÖVE game (game.constants GEM_HSL_COLORS), as RGB
local function hsl(h, s, l)
  local function f(n)
    local k = (n + h * 12) % 12
    local a = s * min(l, 1 - l)
    return l - a * max(-1, min(k - 3, 9 - k, 1))
  end
  return floor(f(0) * 255 + 0.5) * 65536 + floor(f(8) * 255 + 0.5) * 256 + floor(f(4) * 255 + 0.5)
end
local GEMS = {}
for i, light in ipairs{ 0.55, 0.50, 0.50, 0.55, 0.50, 0.50 } do GEMS[i] = hsl(((60 + 60 * (i - 1)) % 360) / 360, 1, light) end
function stamps.gemColor(c) return GEMS[c] or 0xc0c0c0 end

local function mix(a, b, t) -- colours a and b mixed, t = 0 .. 1 of b
  local out = 0
  for _, s in ipairs{ 65536, 256, 1 } do
    local ca, cb = floor(a / s) % 256, floor(b / s) % 256
    out = out + floor(ca + (cb - ca) * t + 0.5) * s
  end
  return out
end
stamps.mix = mix

-- the shades of a body colour at scale 2 and more: its top and bottom edges
function stamps.shades(body) return mix(body, 0xffffff, 0.4), mix(body, 0x000000, 0.45) end

local GLYPHS = {
  unicode = { selected = "◆", pinned = "▪", wild = "✦", burn = "▒", obstacle = "░", wall = "▓",
              shrink = { "▓", "▒", "░" }, multi = "✛",
              arrows = { u = "↑", d = "↓", l = "←", r = "→", ["1"] = "↖", ["2"] = "↗", ["3"] = "↙", ["4"] = "↘" },
              heads = { u = "▲", d = "▼", l = "◀", r = "▶", ["1"] = "◤", ["2"] = "◥", ["3"] = "◣", ["4"] = "◢" },
              shafts = { u = "│", d = "│", l = "─", r = "─", ["1"] = "╲", ["2"] = "╱", ["3"] = "╱", ["4"] = "╲" },
              flames = { "░", "▒", "▓" }, corners = nil,
              box = { h = "─", v = "│", tl = "┌", tr = "┐", bl = "└", br = "┘" } },
  ascii   = { selected = "*", pinned = "=", wild = "*", burn = "%", obstacle = ":", wall = "#",
              shrink = { "@", "%", "." }, multi = "+",
              arrows = { u = "^", d = "v", l = "<", r = ">", ["1"] = "\\", ["2"] = "/", ["3"] = "/", ["4"] = "\\" },
              heads = { u = "^", d = "v", l = "<", r = ">", ["1"] = "\\", ["2"] = "/", ["3"] = "/", ["4"] = "\\" },
              shafts = { u = "|", d = "|", l = "-", r = "-", ["1"] = "\\", ["2"] = "/", ["3"] = "/", ["4"] = "\\" },
              flames = { "^", "%", "%" }, corners = { "/", "\\", "\\", "/" },
              box = { h = "-", v = "|", tl = "+", tr = "+", bl = "+", br = "+" } },
}
stamps.GLYPHS = GLYPHS

-- the two glyphs of cell c at scale 1: left, right, fg, bg
local function glyphs(c, G)
  local kind = cell.kind(c)
  if kind == "normal" then
    local color = stamps.gemColor(cell.color(c))
    local left = cell.selected(c) and G.selected or (cell.pinned(c) and G.pinned) or " "
    local right = " "
    local stays, bomb = cell.stays(c), cell.bomb(c)
    if stays > 1 then right = stays <= 9 and tostring(stays) or "+"
    elseif #bomb == 1 then right = G.arrows[bomb]
    elseif #bomb > 1 then right = G.multi end
    return left, right, 0x000000, color
  elseif kind == "wild" then return G.wild, G.wild, 0xffffff, 0x505060
  elseif kind == "burn" then return G.burn, G.burn, 0xff7010, 0x401000
  elseif kind == "obstacle" then return G.obstacle, G.obstacle, 0xb8b8b8, 0x505050
  elseif kind == "wall" then return G.wall, G.wall, 0x909090, 0x242424
  end
  return nil
end
stamps.glyphs = glyphs

local DIRS = { u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 }, ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 } }

local function build(c, s, ascii, bodyO, inkO)
  local G = ascii and GLYPHS.ascii or GLYPHS.unicode
  local kind = cell.kind(c)
  local cw, ph = 2 * s, 2 * s
  local st = { w = cw, ph = ph, pix = {}, ov = {} }
  local byPos = {}
  local function ov(dx, k, ch, fg, bg, keepInk)
    if dx < 0 or dx >= cw or k < 0 or k >= s then return end
    local o = { dx, k, ch, (not keepInk and inkO) or fg, bg, true }
    local at = k * cw + dx
    if byPos[at] then st.ov[byPos[at]] = o else st.ov[#st.ov + 1] = o; byPos[at] = #st.ov end
  end
  if s == 1 then
    local l, r, fg, bg = glyphs(c, G)
    if not l then return nil end
    bg = bodyO or bg
    for i = 1, 4 do st.pix[i] = bg end
    if l ~= " " then ov(0, 0, l, fg, bg) end
    if r ~= " " then ov(1, 0, r, fg, bg) end
    return st
  end

  local body, rainbow, square
  if kind == "normal" then body, square = stamps.gemColor(cell.color(c)), cell.pinned(c)
  elseif kind == "wild" then body, rainbow = 0x505060, not ascii
  elseif kind == "burn" then body = 0x401000
  elseif kind == "obstacle" then body = 0x505050
  elseif kind == "wall" then body, square = 0x242424, true
  else return nil end
  if bodyO then body, rainbow = bodyO, false end
  local light, dark = stamps.shades(body)
  for p = 0, ph - 1 do
    local col = body
    if rainbow then col = mix(GEMS[(p % 6) + 1], 0x000000, 0.15)
    elseif not ascii and kind ~= "wall" then
      if p == 0 then col = light elseif p == ph - 1 then col = dark end
    end
    for i = 0, cw - 1 do st.pix[p * cw + i + 1] = col end
  end
  -- the corners: rounded (half a character in Unicode, a / or \ in ASCII)
  local cornerChars = {}
  if not square then
    local cs = { { 0, 0 }, { cw - 1, 0 }, { 0, s - 1 }, { cw - 1, s - 1 } }
    for n, q in ipairs(cs) do
      cornerChars[q[2] * cw + q[1]] = true
      if ascii then
        st.pix[2 * q[2] * cw + q[1] + 1], st.pix[(2 * q[2] + 1) * cw + q[1] + 1] = false, false
      else
        local p = q[2] == 0 and 0 or ph - 1
        st.pix[p * cw + q[1] + 1] = false
      end
      cs[n].ch = ascii and G.corners[n]
    end
    cs.list = cs
    st.corners = cs
  end
  local function fill(fn)
    for k = 0, s - 1 do
      for dx = 0, cw - 1 do
        if not cornerChars[k * cw + dx] or square then
          local ch, fg = fn(dx, k)
          if ch then ov(dx, k, ch, fg, nil) end
        end
      end
    end
  end

  local xc, kc = cw / 2 - 1, floor((s - 1) / 2)
  local ink = 0x000000
  if kind == "wild" then
    if ascii then fill(function(dx, k) if (dx + k) % 2 == 0 then return G.wild, 0xffffff end end)
    else ov(xc, kc, G.wild, 0xffffff); ov(xc + 1, kc, G.wild, 0xffffff)
      if s >= 3 then ov(1, s - 1, "·", 0xffffff); ov(cw - 2, 0, "·", 0xffffff) end
    end
  elseif kind == "burn" then
    fill(function(dx, k)
      local f = s > 1 and k / (s - 1) or 1
      local ch = ascii and (k == 0 and G.flames[1] or G.burn) or G.flames[min(3, 1 + floor(f * 2.999))]
      return ch, mix(0xff3010, 0xffd040, f)
    end)
  elseif kind == "obstacle" then
    fill(function() return G.obstacle, 0xb8b8b8 end)
  elseif kind == "wall" then
    fill(function() return G.wall, 0x909090 end)
  else
    -- the counter, the bomb's arrows, selected, pinned
    local stays, bomb = cell.stays(c), cell.bomb(c)
    if stays > 1 then
      local text = stays <= 9 and tostring(stays) or "+"
      local rows = s >= 3 and stays <= 9 and font.glyph(text, false)
      if rows and not ascii then
        local x0, k0 = floor((cw - 3) / 2), floor((s - 3) / 2)
        for r, row in ipairs(rows) do
          local n = 0
          for ch in string.gmatch(row, "[%z\1-\127\194-\244][\128-\191]*") do
            if ch ~= " " then ov(x0 + n, k0 + r - 1, ch, ink) end
            n = n + 1
          end
        end
      else
        ov(xc, kc, text, ink, body); ov(xc + 1, kc, " ", ink, body)
      end
    end
    if #bomb > 0 then
      local heads = {}
      for d in string.gmatch(bomb, ".") do
        local v = DIRS[d]
        local ex = v[1] < 0 and 0 or v[1] > 0 and cw - 1 or xc
        local ey = v[2] < 0 and 0 or v[2] > 0 and s - 1 or kc
        local n = max(abs(ex - xc), abs(ey - kc))
        for t = 1, n - 1 do
          ov(xc + floor((ex - xc) * t / n + 0.5), kc + floor((ey - kc) * t / n + 0.5), G.shafts[d], ink)
        end
        heads[#heads + 1] = { ex, ey, G.heads[d] }
      end
      ov(xc, kc, #bomb > 1 and G.multi or G.shafts[bomb], ink)
      for _, h in ipairs(heads) do ov(h[1], h[2], h[3], ink) end
    end
    if cell.selected(c) then ov(0, kc, G.selected, ink); ov(cw - 1, kc, G.selected, ink) end
    if cell.pinned(c) then ov(0, s - 1, G.pinned, ink); ov(cw - 1, s - 1, G.pinned, ink) end
    if s >= 3 and not ascii and stays <= 1 and #bomb == 0 then
      ov(1, 0, "▀", mix(body, 0xffffff, 0.8), body) -- a highlight
    end
  end
  if ascii and st.corners then
    for _, q in ipairs(st.corners) do
      if not byPos[q[2] * cw + q[1]] then ov(q[1], q[2], q.ch, body, nil, true) end
    end
  end
  st.corners = nil
  return st
end

local cache = {}
function stamps.get(c, s, ascii, body, ink)
  local key = c .. ":" .. s .. (ascii and "a" or "u") .. ":" .. (body or "") .. ":" .. (ink or "")
  local st = cache[key]
  if st == nil then
    st = build(c, s, ascii, body, ink) or false
    cache[key] = st
  end
  return st or nil
end

function stamps.canvas(w, h, rowBg)
  return { w = w, h = h, pix = {}, ov = {}, occ = {}, rowBg = rowBg or {} }
end

function stamps.paint(cv, st, cx0, py0)
  local w, H = cv.w, cv.h * 2
  local pix, occ, ovs = cv.pix, cv.occ, cv.ov
  local sw = st.w
  for p = 0, st.ph - 1 do
    local y = py0 + p
    if y >= 0 and y < H then
      local base, row, crow = p * sw, y * w, floor(y / 2) * w
      for i = 0, sw - 1 do
        local col = st.pix[base + i + 1]
        local x = cx0 + i
        if col and x >= 0 and x < w then
          pix[row + x + 1] = col
          occ[crow + x + 1] = true
          ovs[crow + x + 1] = nil
        end
      end
    end
  end
  local aligned = py0 % 2 == 0
  local s = st.ph / 2
  local crow0 = aligned and py0 / 2 or (py0 + 1) / 2
  for _, o in ipairs(st.ov) do
    if aligned or o[2] < s - 1 then
      local cy, cx = crow0 + o[2], cx0 + o[1]
      if cx >= 0 and cx < w and cy >= 0 and cy < cv.h then
        local ci = cy * w + cx + 1
        ovs[ci] = o
        occ[ci] = true
      end
    end
  end
end

function stamps.mark(cv, cx, cy, ch, fg, bg, bold)
  if cx < 0 or cx >= cv.w or cy < 0 or cy >= cv.h then return end
  cv.ov[cy * cv.w + cx + 1] = { 0, 0, ch, fg, bg, bold or false }
end

function stamps.free(cv, cx, cy)
  if cx < 0 or cx >= cv.w or cy < 0 or cy >= cv.h then return false end
  return not cv.occ[cy * cv.w + cx + 1]
end

function stamps.compose(cv, g, gx, gy, ascii)
  local w, gw = cv.w, g.w
  local pix, ovs, rowBg = cv.pix, cv.ov, cv.rowBg
  local GCH, GFG, GBG, GBOLD = g.ch, g.fg, g.bg, g.bold
  for cy = 0, cv.h - 1 do
    local yy = gy + cy
    if yy >= 1 and yy <= g.h then
      local tb, bb = rowBg[2 * cy + 1], rowBg[2 * cy + 2]
      local trow, brow, crow = 2 * cy * w + 1, (2 * cy + 1) * w + 1, cy * w + 1
      for cx = 0, w - 1 do
        local xx = gx + cx
        if xx >= 1 and xx <= gw then
          local i = (yy - 1) * gw + xx
          local tp, bp = pix[trow + cx], pix[brow + cx]
          local t, b = tp or tb, bp or bb
          local o = ovs[crow + cx]
          local ch, fg, bg, bold = " ", nil, t, false
          if o then
            ch, fg, bold = o[3], o[4], o[6]
            bg = o[5] or t or b
          elseif t == b then
            -- (one colour)
          elseif ascii then
            bg = tp or bp or t or b
          elseif t == nil or (tp == nil and bp ~= nil) then ch, fg, bg = "▄", b, t
          else ch, fg, bg = "▀", t, b end
          GCH[i], GFG[i], GBG[i], GBOLD[i] = ch, fg, bg, bold
        end
      end
    end
  end
end

return stamps
