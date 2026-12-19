-- frontends.tui.screen: a pure function from game.frame data to a grid of styled character cells
-- (the terminal front end draws the grid with frontends.tui.ansi). No IO, no clock: the same
-- frame always gives the same grid, so clears, falls and rewinds animate exactly as the frames
-- do, backwards too.
--
--   local grid = screen.new(w, h)              w x h cells, blank
--   screen.put(grid, x, y, text, fg, bg, bold) text (UTF-8) from column x of row y, clipped
--   screen.fill(grid, x, y, w, h, bg)
--   screen.game(grid, data, info, o) -> layout   the game screen for a frame: o = { ascii = true
--                                     (ASCII glyphs only), help = footer line, status = a line
--                                     above it (the replay viewer's), title, scale = n (forced;
--                                     nil or "auto": the largest that fits), hidden = rows not
--                                     shown (0), columnHeight (3) }; layout: screen.layout's,
--                                     or nil when the terminal is too small (a message says so)
--   screen.layout(w, h, o) -> layout | nil      where everything goes (below)
--   screen.box(grid, x, y, w, h, title, lines, o)   a framed box of text lines (menus, pause)
--   screen.text(grid) -> { line, ... }          the characters only (tests)
--   screen.MIN_W, screen.MIN_H                   the smallest terminal with the board and a panel
--                                                beside it (a narrower, taller one stacks them)
--   screen.gemColor(color) -> 0xRRGGBB           the LÖVE game's gem colours
--
-- A cell is a character (one column wide), a foreground and a background colour (0xRRGGBB, nil =
-- the terminal's default) and bold.
--
-- Scale. A board cell is 2s characters wide and s rows tall (terminal characters are about twice
-- as tall as wide, so it looks square); the scale s is the largest at which the board (9 x 21
-- cells and a border) and the panels fit the terminal, with the footer (and the viewer's status
-- line) below. Layouts, in order of preference at a scale:
--   "two"    a panel on each side of the board: the level (name, message, info lines) on the
--            left, the score, the timer, the next piece and the colour stats on the right
--   "side"   one panel at the right of the board with all of it (the original layout)
--   "stack"  a narrow, tall terminal: the level above the board, the rest below it
-- The whole composition is centred. How each cell looks at each scale: frontends/tui/stamps.lua.
-- Positions are fractional (the piece glides, gems slide): with Unicode they are drawn to half a
-- character row (half blocks), in ASCII to whole rows.
--
-- layout = { scale, kind, w, h, frame = { x, y, w, h } (the board's border), board = { x, y, w,
--   h } (inside the border, characters), panels = { name = { x, y, w, h } }, message = the level
--   message's lines, statusRow = row of the status line (or nil: it is in a panel), note = why
--   a forced scale was not used }

local cell = require("core.cell")
local view = require("game.view")
local stamps = require("frontends.tui.stamps")
local font = require("frontends.tui.font")

local floor, max, min = math.floor, math.max, math.min

local screen = {}

screen.MIN_W, screen.MIN_H = 46, 24

local BOARD_BG, DANGER_BG, ALARM_BG = 0x0c0c16, 0x101034, 0x3a0c0c
local BORDER, BORDER_FLASH, BORDER_REWIND = 0x8080a0, 0xffffff, 0xb09040
local TEXT, DIM, LABEL, GHOST = 0xd8d8d8, 0x808080, 0x80c0ff, 0x707090

screen.gemColor = stamps.gemColor
screen.mix = stamps.mix
screen.GLYPHS = stamps.GLYPHS
screen.glyphs = stamps.glyphs
local mix, GLYPHS = stamps.mix, stamps.GLYPHS

local GAP = 2           -- columns between the board and a panel
local SIDE_MIN, SIDE_MAX = 24, 40     -- the one panel of "side"
local LEFT_MIN, LEFT_MAX = 22, 44     -- "two"
local RIGHT_MIN, RIGHT_MAX = 20, 36
local STACK_MIN = 26

function screen.new(w, h)
  local g = { w = w, h = h, ch = {}, fg = {}, bg = {}, bold = {} }
  local ch, bold = g.ch, g.bold
  for i = 1, w * h do ch[i] = " "; bold[i] = false end
  return g
end

local function set(g, x, y, ch, fg, bg, bold)
  if x < 1 or y < 1 or x > g.w or y > g.h then return end
  local i = (y - 1) * g.w + x
  g.ch[i], g.fg[i], g.bold[i] = ch, fg, bold or false
  if bg ~= nil then g.bg[i] = bg end
end
screen.set = set

local UTF8 = "[%z\1-\127\194-\244][\128-\191]*"
function screen.chars(text)
  local out = {}
  for c in string.gmatch(text, UTF8) do out[#out + 1] = c end
  return out
end
local function len(text) return #screen.chars(text) end

function screen.put(g, x, y, text, fg, bg, bold)
  for i, c in ipairs(screen.chars(text)) do set(g, x + i - 1, y, c, fg, bg, bold) end
end

function screen.fill(g, x, y, w, h, bg)
  for yy = y, y + h - 1 do
    for xx = x, x + w - 1 do set(g, xx, yy, " ", nil, bg) end
  end
end

function screen.text(g)
  local lines = {}
  for y = 1, g.h do
    local row = {}
    for x = 1, g.w do row[x] = g.ch[(y - 1) * g.w + x] end
    lines[y] = (table.concat(row):gsub("%s+$", ""))
  end
  return lines
end

-- words of text in lines of at most width characters
function screen.wrap(text, width)
  local lines, line = {}, ""
  for word in string.gmatch(text or "", "%S+") do
    local n = len(word)
    if line == "" then line = word
    elseif len(line) + 1 + n <= width then line = line .. " " .. word
    else lines[#lines + 1] = line; line = word end
    while len(line) > width do
      local cs = screen.chars(line)
      lines[#lines + 1] = table.concat(cs, "", 1, width)
      line = table.concat(cs, "", width + 1)
    end
  end
  if line ~= "" then lines[#lines + 1] = line end
  return lines
end

local function clip(text, width)
  if len(text) <= width then return text end
  return table.concat(screen.chars(text), "", 1, width)
end

local function frame(g, x, y, w, h, color, G)
  local b = G.box
  for xx = x + 1, x + w - 2 do set(g, xx, y, b.h, color); set(g, xx, y + h - 1, b.h, color) end
  for yy = y + 1, y + h - 2 do set(g, x, yy, b.v, color); set(g, x + w - 1, yy, b.v, color) end
  set(g, x, y, b.tl, color); set(g, x + w - 1, y, b.tr, color)
  set(g, x, y + h - 1, b.bl, color); set(g, x + w - 1, y + h - 1, b.br, color)
end

function screen.box(g, x, y, w, h, title, lines, o)
  o = o or {}
  local G = o.ascii and GLYPHS.ascii or GLYPHS.unicode
  screen.fill(g, x, y, w, h, o.bg or 0x101020)
  frame(g, x, y, w, h, o.border or LABEL, G)
  if title then screen.put(g, x + floor((w - len(title)) / 2), y, " " .. title .. " ", 0xffffff, nil, true) end
  for i, line in ipairs(lines) do
    if i > h - 2 then break end
    local text, fg, bold = line, TEXT, false
    if type(line) == "table" then text, fg, bold = line[1], line[2] or TEXT, line[3] end
    screen.put(g, x + 2, y + i, text, fg, nil, bold)
  end
end

local function fmtScore(n)
  local s = tostring(floor(n + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

-- ----------------------------------------------------------------------------------------------
-- layout

-- the heights of the panels' parts at scale s, width w
local function parts(s, w, o)
  local p = {}
  p.big = s >= 2 and w >= font.width("999,999")
  p.score = p.big and 1 + font.height(o.ascii) or 1
  p.timer = o.timer and 2 or 0
  p.next = 3 * s
  p.stats = 1 + 6
  return p
end

local function tryScale(w, h, s, o)
  local cols, rows = o.cols, o.rows
  local BW, BH = cols * 2 * s + 2, rows * s + 2
  local reserve = (o.help and 1 or 0) + (o.status and 1 or 0)
  local availH = h - reserve
  local statusIn
  if BH > availH and o.status then availH, statusIn = availH + 1, true end
  if BW > w or BH > availH then return nil end
  local nextW = 7 + 2 * s
  local L = { scale = s, w = w, h = h, panels = {} }
  local function place(Wc, Hc)
    L.x0 = floor((w - Wc) / 2) + 1
    L.y0 = floor((availH - Hc) / 2) + 1
    L.Wc, L.Hc = Wc, Hc
  end
  local statusLines = statusIn and 2 or 0

  -- two panels
  local avail = w - BW - 2 * GAP
  local rmin = max(RIGHT_MIN, nextW)
  if avail >= LEFT_MIN + rmin then
    local R = max(rmin, min(RIGHT_MAX, floor(avail * 0.42)))
    local Lw = min(LEFT_MAX, avail - R)
    local pr = parts(s, R, o)
    local need = pr.score + pr.timer + 1 + pr.next
    if need <= BH and 2 + statusLines + 1 <= BH then
      L.kind = "two"
      place(Lw + GAP + BW + GAP + R, BH)
      L.frame = { x = L.x0 + Lw + GAP, y = L.y0, w = BW, h = BH }
      L.panels.left = { x = L.x0, y = L.y0, w = Lw, h = BH }
      L.panels.right = { x = L.frame.x + BW + GAP, y = L.y0, w = R, h = BH }
      L.parts = pr
    end
  end
  -- one panel
  if not L.kind then
    local P = min(SIDE_MAX, w - BW - GAP)
    if P >= max(SIDE_MIN, nextW) then
      local pr = parts(s, P, o)
      local need = 2 + statusLines + 1 + 1 + pr.score + pr.timer + 1 + pr.next
      if need <= BH then
        L.kind = "side"
        place(BW + GAP + P, BH)
        L.frame = { x = L.x0, y = L.y0, w = BW, h = BH }
        L.panels.right = { x = L.x0 + BW + GAP, y = L.y0, w = P, h = BH }
        L.parts = pr
      end
    end
  end
  -- stacked
  if not L.kind then
    local TW = min(w, max(BW, STACK_MIN, min(w, 44)))
    if w >= max(BW, STACK_MIN) then
      local msg = screen.wrap(o.message, TW)
      local top = 2 + statusLines + min(#msg, 4)
      local pr = parts(s, TW - nextW - 2, o)
      local base = max(pr.score + pr.timer, pr.next) + 1
      local bottom = base + max(1, min(4, availH - (top + 1 + BH + 1 + base)))
      local Hc = top + 1 + BH + 1 + bottom
      if Hc <= availH and TW - nextW - 2 >= 16 then
        L.kind = "stack"
        place(TW, Hc)
        L.panels.top = { x = L.x0, y = L.y0, w = TW, h = top }
        L.frame = { x = L.x0 + floor((TW - BW) / 2), y = L.y0 + top + 1, w = BW, h = BH }
        L.panels.bottom = { x = L.x0, y = L.frame.y + BH + 1, w = TW, h = bottom }
        L.parts = pr
      end
    end
  end
  if not L.kind then return nil end
  L.board = { x = L.frame.x + 1, y = L.frame.y + 1, w = cols * 2 * s, h = rows * s }
  L.statusRow = (o.status and not statusIn) and h - (o.help and 1 or 0) or nil
  L.helpRow = o.help and h or nil
  return L
end

function screen.layout(w, h, o)
  o.cols, o.rows = o.cols or 9, o.rows or 21
  local forced = tonumber(o.scale)
  if forced and forced < 1 then forced = nil end
  if forced then
    forced = floor(forced)
    local L = tryScale(w, h, forced, o)
    if L then return L end
  end
  local top = floor(h / o.rows)
  for s = top, 1, -1 do
    local L = tryScale(w, h, s, o)
    if L then
      if forced then L.note = string.format("scale %d does not fit %dx%d: scale %d", forced, w, h, s) end
      return L
    end
  end
  return nil
end

-- ----------------------------------------------------------------------------------------------
-- the board

local function vanish(cv, it, cx0, py0, s, ascii, G)
  local sc = it.scale or 0
  if sc >= 0.999 then
    local base = screen.gemColor(it.highlight or cell.color(it.cell))
    local st = stamps.get(it.cell, s, ascii, mix(base, 0xffffff, 0.55))
    if st then stamps.paint(cv, st, cx0, py0) end
    return
  end
  if sc <= 0.05 then return end
  local color = cell.color(it.cell) > 0 and screen.gemColor(cell.color(it.cell)) or 0xc0c0c0
  local cy0 = floor((py0 + 1) / 2)
  if s == 1 then
    local k = sc > 0.66 and 1 or sc > 0.33 and 2 or 3
    for dx = 0, 1 do
      stamps.mark(cv, cx0 + dx, cy0, G.shrink[k], color, nil, true)
      cv.occ[cy0 * cv.w + cx0 + dx + 1] = true
    end
    return
  end
  -- a core that shrinks and whitens, and a ring of shades going out to the cell's edge
  local cw, ph = 2 * s, 2 * s
  -- (as wide and tall as the cell less the same on both sides: centred)
  local iw = max(2, cw - 2 * floor((cw - cw * sc) / 2 + 0.5))
  local ih = max(2, ph - 2 * floor((ph - ph * sc) / 2 + 0.5))
  if ascii then ih = max(2, 2 * floor(ih / 2 + 0.5)) end
  local core = { w = iw, ph = ih, pix = {}, ov = {} }
  local cc = mix(color, 0xffffff, (1 - sc) * 0.6)
  for i = 1, iw * ih do core.pix[i] = cc end
  local ix, iy = cx0 + floor((cw - iw) / 2), py0 + floor((ph - ih) / 2)
  if ascii then iy = iy - iy % 2 end
  stamps.paint(cv, core, ix, iy)
  -- the ring: from half way out to the edge of the cell as the core goes (0 centre, 1 edge)
  local rp = 1 - sc * 0.5
  local shade = sc > 0.66 and G.shrink[1] or sc > 0.33 and G.shrink[2] or G.shrink[3]
  local rc = mix(color, BOARD_BG, (1 - sc) * 0.6)
  for k = 0, s - 1 do
    for dx = 0, cw - 1 do
      local ux = math.abs((dx + 0.5) - cw / 2) / (cw / 2)
      local uy = math.abs((k + 0.5) - s / 2) / (s / 2)
      local d = max(ux, uy)
      local cx, cy = cx0 + dx, cy0 + k
      if d >= rp - 0.2 and d <= rp + 0.2 and stamps.free(cv, cx, cy) then stamps.mark(cv, cx, cy, shade, rc, nil, false) end
    end
  end
end

local function ghost(cv, gh, s, hidden, ascii, G)
  local cw = 2 * s
  local cx0 = floor((gh.x - 1) * cw + 0.5)
  local cy0 = floor((gh.y - hidden - 1) * s + 0.5)
  local h = 3 * s
  local B = G.box
  if s == 1 and ascii then
    for r = 0, 2 do stamps.mark(cv, cx0, cy0 + r, "[", GHOST); stamps.mark(cv, cx0 + 1, cy0 + r, "]", GHOST) end
    return
  end
  for r = 0, h - 1 do
    for dx = 0, cw - 1 do
      local top, bottom, left, right = r == 0, r == h - 1, dx == 0, dx == cw - 1
      local ch
      if top and left then ch = B.tl elseif top and right then ch = B.tr
      elseif bottom and left then ch = B.bl elseif bottom and right then ch = B.br
      elseif top or bottom then ch = B.h elseif left or right then ch = B.v end
      if ch and stamps.free(cv, cx0 + dx, cy0 + r) then stamps.mark(cv, cx0 + dx, cy0 + r, ch, GHOST) end
    end
  end
end

local function drawBoard(g, data, L, o, G, hidden, colHeight, cols, rows)
  local s, ascii = L.scale, o.ascii
  local cw = 2 * s
  local zone = data.danger and ALARM_BG or DANGER_BG
  local rowBg = {}
  for p = 1, rows * 2 * s do
    local r = floor((p - 1) / (2 * s)) + 1
    rowBg[p] = (r + hidden <= colHeight) and zone or BOARD_BG
  end
  local cv = stamps.canvas(cols * cw, rows * s, rowBg)
  local function py(y)
    local v = (y - hidden - 1) * 2 * s
    if ascii then return 2 * floor(v / 2 + 0.5) end
    return floor(v + 0.5)
  end
  local function cx(x) return floor((x - 1) * cw + 0.5) end

  if data.ghost then ghost(cv, data.ghost, s, hidden, ascii, G) end
  for _, it in ipairs(data.gems) do
    if not it.hidden then
      local src = it.source
      local x0, y0 = cx(it.x), py(it.y)
      if src == "board" or src == "falling" then
        local st = stamps.get(it.cell, s, ascii)
        if st then stamps.paint(cv, st, x0, y0) end
      elseif src == "piece" then
        local st
        if not it.blink then st = stamps.get(it.cell, s, ascii)
        elseif it.blinkOn then st = stamps.get(it.cell, s, ascii, 0xd02020, 0xffffff) end
        if st then stamps.paint(cv, st, x0, y0) end
      elseif src == "vanishing" then
        vanish(cv, it, x0, y0, s, ascii, G)
      elseif src == "flash" then
        if (it.p or 1) < 0.5 then
          local st = stamps.get(it.cell, s, ascii, 0xffffff, 0x000000)
          if st then stamps.paint(cv, st, x0, y0) end
        end
      end
    end
  end

  -- particles: x, y in gem units from the board's top left corner; on empty cells only (no gem
  -- on the board, nothing written outside it on the border or on what is drawn)
  local bx, by = L.board.x + L.shift, L.board.y
  local P = data.particles
  local outside = {}
  if P then
    for i = 1, P.n or 0 do
      local alpha = P.alpha[i] or 0
      if alpha > 0.08 then
        local pcx = floor(P.x[i] * cw)
        local pcy = floor((P.y[i] - hidden) * s)
        local ch
        if s == 1 or ascii then ch = alpha > 0.66 and "*" or alpha > 0.33 and "+" or "."
        else ch = alpha > 0.85 and "✦" or alpha > 0.45 and "•" or "·" end
        local color = screen.gemColor(P.color[i])
        if s > 1 then color = mix(color, BOARD_BG, (1 - alpha) * 0.5) end
        if pcx >= 0 and pcx < cv.w and pcy >= 0 and pcy < cv.h then
          if stamps.free(cv, pcx, pcy) then stamps.mark(cv, pcx, pcy, ch, color, nil, alpha > 0.66) end
        else
          outside[#outside + 1] = { bx + pcx, by + pcy, ch, color, alpha > 0.66 }
        end
      end
    end
  end
  stamps.compose(cv, g, bx, by, ascii)
  return outside
end

-- ----------------------------------------------------------------------------------------------
-- the panels

local function pen(g, r)
  local p = { y = r.y }
  function p.line(text, fg, bold, x)
    if p.y < r.y + r.h then screen.put(g, (x or 0) + r.x, p.y, clip(text, r.w - (x or 0)), fg or TEXT, nil, bold) end
    p.y = p.y + 1
  end
  function p.left() return r.y + r.h - p.y end
  return p
end

local function drawHead(g, p, info, o, msgRoom, width)
  local number = info and info.number
  if o.statusInPanel and o.status then
    for i, l in ipairs(screen.wrap(o.status, width)) do if i <= 2 then p.line(l, 0xffd040, true) end end
  end
  p.line((o.title or "COLUMNS") .. (number and ("  level " .. tostring(number)) or ""), LABEL, true)
  p.line(info and info.name or "", 0xffffff, true)
  local msg = screen.wrap(info and info.message, width)
  for i, l in ipairs(msg) do
    if i > msgRoom then break end
    if i == msgRoom and #msg > msgRoom then l = clip(l, width - 1) .. (o.ascii and ">" or "…") end
    p.line(l, 0x60ff60)
  end
end

local function drawScore(g, p, r, data, pr, ascii)
  local text = fmtScore(data.score and data.score.shown or 0)
  local color = data.score and data.score.rolling and 0xffff80 or 0xffffff
  if pr.big then
    p.line("Score", LABEL)
    if font.width(text) <= r.w then
      font.draw(function(x, y, row) screen.put(g, x, y, row, color, nil, true) end, r.x, p.y, text, ascii)
    else
      screen.put(g, r.x, p.y, text, color, nil, true)
    end
    p.y = p.y + font.height(ascii)
  else
    screen.put(g, r.x, p.y, "Score", LABEL)
    screen.put(g, r.x + 7, p.y, clip(text, max(0, r.w - 7)), color, nil, true)
    p.y = p.y + 1
  end
end

local function drawTimer(g, p, r, data, ascii)
  if not data.timer then return end
  local shown = math.min(data.timer, 99.99)
  local critical = view.timerCritical(data.timer)
  screen.put(g, r.x, p.y, "Timer", LABEL)
  screen.put(g, r.x + 7, p.y, string.format("%05.2f", shown), critical and 0xff4040 or 0xffffff, nil, true)
  p.y = p.y + 1
  local segs = 17
  local lit = floor(shown / 99.99 * segs + 0.5)
  for i = 1, min(segs, r.w) do
    local color = i <= lit and mix(0xff2020, 0x20ff20, (i - 1) / (segs - 1)) or 0x303030
    set(g, r.x + i - 1, p.y, ascii and "=" or "▮", color)
  end
  p.y = p.y + 1
end

local function drawNext(g, x, y, data, s, ascii)
  screen.put(g, x, y, "Next", LABEL)
  if not data.next then return end
  local cv = stamps.canvas(2 * s, 3 * s, {})
  for i = 1, 3 do
    local st = data.next[i] and stamps.get(data.next[i], s, ascii)
    if st then stamps.paint(cv, st, 0, (i - 1) * 2 * s) end
  end
  stamps.compose(cv, g, x + 7, y, ascii)
end

local function drawStats(g, p, r, data, ascii)
  local st = data.stats
  if not st or #st == 0 then return end
  p.line("Colours", LABEL)
  local bw = max(1, min(20, r.w - 6))
  for i = 1, #st do
    local pct = st[i] or 0
    local n = floor(pct / 100 * bw + 0.5)
    local color = screen.gemColor(i)
    if p.y < r.y + r.h then
      for k = 1, bw do
        set(g, r.x + k - 1, p.y, k <= n and (ascii and "#" or "█") or (ascii and "." or "·"), k <= n and color or 0x303040)
      end
      screen.put(g, r.x + bw + 1, p.y, string.format("%3d%%", floor(pct + 0.5)), DIM)
    end
    p.y = p.y + 1
  end
end

local function drawInfo(g, p, r, data, room)
  local lines = data.info and data.info.lines or {}
  room = min(room or p.left(), p.left())
  local first = max(1, #lines - room + 1)
  for i = first, #lines do
    local fg = DIM
    if i == #lines then fg = mix(0xa0a0a0, 0xffffff, data.info.light or 0) end
    p.line(clip(lines[i], r.w), fg, i == #lines)
  end
end

-- ----------------------------------------------------------------------------------------------

function screen.game(g, data, info, o)
  o = o or {}
  local G = o.ascii and GLYPHS.ascii or GLYPHS.unicode
  local hidden, colHeight = o.hidden or 0, o.columnHeight or 3
  local cols, rows = 9, 21 - hidden
  for _, it in ipairs(data.gems) do
    if it.source == "board" then cols = max(cols, it.col or 0); rows = max(rows, (it.row or 0) - hidden) end
  end
  local L = screen.layout(g.w, g.h, { cols = cols, rows = rows, scale = o.scale ~= "auto" and o.scale or nil,
    help = o.help ~= nil, status = o.status, message = info and info.message, timer = data.timer ~= nil, ascii = o.ascii })
  if not L then
    local lines = { "Terminal too small:", g.w .. "x" .. g.h .. ", need " .. screen.MIN_W .. "x" .. screen.MIN_H, "q quits" }
    for i, line in ipairs(lines) do screen.put(g, 1, i, line, TEXT) end
    if o.status then screen.put(g, 1, #lines + 1, clip(o.status, g.w), 0xffd040) end
    return nil
  end
  local s = L.scale
  -- the shake: the board moves a column
  L.shift = data.shake and max(-1, min(1, floor(data.shake.x + 0.5))) or 0
  local F = L.frame
  local rewinding = data.indicator and data.indicator.rewinding
  local border = (data.thunder or 0) > 0.25 and BORDER_FLASH or (s > 1 and rewinding and BORDER_REWIND) or BORDER
  frame(g, F.x + L.shift, F.y, F.w, F.h, border, G)
  local outside = drawBoard(g, data, L, o, G, hidden, colHeight, cols, rows)
  local B = { x = L.board.x + L.shift, y = L.board.y, w = L.board.w, h = L.board.h }
  for _, q in ipairs(outside) do
    local x, y = q[1], q[2]
    local inFrame = x >= F.x - 1 and x <= F.x + F.w and y >= F.y and y < F.y + F.h
    if x >= 1 and y >= 1 and x <= g.w and y <= g.h and not inFrame then
      local i = (y - 1) * g.w + x
      if g.ch[i] == " " and g.bg[i] == nil then set(g, x, y, q[3], q[4], nil, q[5]) end
    end
  end

  -- the big message over the board: pos -1 above, 0 centred, 1 below
  if data.osd then
    local text = " " .. data.osd.text .. " "
    if s > 1 then text = "  " .. data.osd.text .. "  " end
    local n = len(text)
    local band = s > 1 and 1 or 0
    local yy = B.y + band + floor((B.h - 1 - 2 * band) * (data.osd.pos + 1) / 2 + 0.5)
    if yy >= B.y and yy < B.y + B.h then
      local x = B.x + max(0, floor((B.w - n) / 2))
      if band > 0 then
        screen.fill(g, x, yy - 1, min(n, B.w), 1, 0x000000)
        screen.fill(g, x, yy + 1, min(n, B.w), 1, 0x000000)
      end
      screen.put(g, x, yy, clip(text, B.w), 0xffff60, 0x000000, true)
    end
  end

  -- the rewind indicator on the board's top border
  if data.indicator then
    local r = math.abs(data.indicator.rate)
    local text = (rewinding and "<< " or "> ") .. (r >= 10 and string.format("%d", r) or string.format("%.1f", r)) .. "x"
    if s > 1 then text = " " .. text .. " " end
    screen.put(g, B.x + B.w - len(text), B.y - 1, text, rewinding and 0xffd040 or 0x80ff80, nil, true)
  end

  -- the panels
  local po = { title = o.title, ascii = o.ascii, status = o.status, statusInPanel = L.statusRow == nil }
  local pr = L.parts
  local timerH = data.timer and 2 or 0
  if L.kind == "two" then
    local r = L.panels.left
    local p = pen(g, r)
    drawHead(g, p, info, po, r.h - 4 - (po.statusInPanel and po.status and 2 or 0), r.w)
    p.y = p.y + 1
    drawInfo(g, p, r, data)
    r = L.panels.right
    p = pen(g, r)
    drawScore(g, p, r, data, pr, o.ascii)
    drawTimer(g, p, r, data, o.ascii)
    p.y = p.y + 1
    drawNext(g, r.x, p.y, data, s, o.ascii)
    p.y = p.y + pr.next + 1
    if p.left() >= pr.stats then drawStats(g, p, r, data, o.ascii) end
  elseif L.kind == "side" then
    local r = L.panels.right
    local p = pen(g, r)
    local fixed = 2 + 1 + pr.score + timerH + 1 + pr.next + 1 + (po.statusInPanel and po.status and 2 or 0)
    drawHead(g, p, info, po, max(1, r.h - fixed - 2), r.w)
    p.y = p.y + 1
    drawScore(g, p, r, data, pr, o.ascii)
    drawTimer(g, p, r, data, o.ascii)
    p.y = p.y + 1
    drawNext(g, r.x, p.y, data, s, o.ascii)
    p.y = p.y + pr.next + 1
    local lines = data.info and #data.info.lines or 0
    if p.left() >= pr.stats + 1 + min(lines, 4) and s > 1 then drawStats(g, p, r, data, o.ascii); p.y = p.y + 1 end
    drawInfo(g, p, r, data)
  else
    local r = L.panels.top
    local p = pen(g, r)
    drawHead(g, p, info, po, 4, r.w)
    r = L.panels.bottom
    p = pen(g, r)
    local nx = r.x + r.w - (7 + 2 * s)
    local sr = { x = r.x, y = r.y, w = nx - r.x - 2, h = r.h }
    drawScore(g, p, sr, data, pr, o.ascii)
    drawTimer(g, p, sr, data, o.ascii)
    drawNext(g, nx, r.y, data, s, o.ascii)
    p.y = r.y + max(pr.score + timerH, pr.next) + 1
    drawInfo(g, p, r, data)
  end

  -- the status line and the footer
  if L.statusRow then screen.put(g, 1, L.statusRow, clip(o.status, g.w), 0xffd040, nil, true) end
  local foot = o.help
  if L.note then
    if L.y0 > 1 then screen.put(g, max(1, floor((g.w - len(L.note)) / 2) + 1), 1, clip(L.note, g.w), 0xffd040)
    else foot = L.note end
  end
  if foot then
    foot = clip(foot, g.w)
    screen.put(g, max(1, floor((g.w - len(foot)) / 2) + 1), g.h, foot, L.note == foot and 0xffd040 or DIM)
  end
  return L
end

return screen
