-- frontends.tui.screen: a pure function from game.frame data to a grid of styled character cells
-- (the terminal front end draws the grid with frontends.tui.ansi). No IO, no clock: the same
-- frame always gives the same grid, so clears, falls and rewinds animate exactly as the frames
-- do, backwards too.
--
--   local grid = screen.new(w, h)              w x h cells, blank
--   screen.put(grid, x, y, text, fg, bg, bold) text (UTF-8) from column x of row y, clipped
--   screen.fill(grid, x, y, w, h, bg)
--   screen.game(grid, data, info, o) -> layout   the game screen for a frame: o = { ascii = true
--                                     (ASCII glyphs only), help = footer line, title,
--                                     hidden = rows not shown (0), columnHeight (3) }; layout =
--                                     { board = { x, y, w, h } } or nil when the terminal is
--                                     too small (a message says so)
--   screen.box(grid, x, y, w, h, title, lines, o)   a framed box of text lines (menus, pause)
--   screen.text(grid) -> { line, ... }          the characters only (tests)
--   screen.MIN_W, screen.MIN_H                   the smallest terminal the game screen needs
--   screen.gemColor(color) -> 0xRRGGBB           the LÖVE game's gem colours
--
-- A cell is a character (one column wide), a foreground and a background colour (0xRRGGBB, nil =
-- the terminal's default) and bold. Gems are two cells wide; glyphs (see GLYPHS):
--   normal gem      two cells of its colour; left: selected "◆" (ASCII "*") or pinned "▪" ("=");
--                   right: the stays counter ("2".."9", "+" above) or the bomb's arrows
--                   ("↑↓←→↖↗↙↘", several: "✛" / ASCII "^v<>" "\\/" "+")
--   wild "✦✦" ("**"), burn "▒▒" ("%%"), obstacle "░░" ("::"), wall "▓▓" ("##")
--   cleared gems going away: their highlight, then "▓▓" "▒▒" "░░" ("@@" "%%" "..") as they shrink
--   particles "*" "+" "." by brightness, in their colour; the piece blinks when it overlaps

local cell = require("core.cell")
local view = require("game.view")

local floor, max, min = math.floor, math.max, math.min

local screen = {}

screen.MIN_W, screen.MIN_H = 48, 24

local BOARD_BG, DANGER_BG, ALARM_BG = 0x0c0c16, 0x101034, 0x3a0c0c
local BORDER, BORDER_FLASH = 0x8080a0, 0xffffff
local TEXT, DIM, LABEL = 0xd8d8d8, 0x808080, 0x80c0ff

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
function screen.gemColor(c) return GEMS[c] or 0xc0c0c0 end

local function mix(a, b, t) -- colours a and b mixed, t = 0 .. 1 of b
  local function ch(c, s) return floor(c / s) % 256 end
  local out = 0
  for _, s in ipairs{ 65536, 256, 1 } do
    out = out + floor(ch(a, s) + (ch(b, s) - ch(a, s)) * t + 0.5) * s
  end
  return out
end
screen.mix = mix

local GLYPHS = {
  unicode = { selected = "◆", pinned = "▪", wild = "✦", burn = "▒", obstacle = "░", wall = "▓",
              shrink = { "▓", "▒", "░" }, multi = "✛",
              arrows = { u = "↑", d = "↓", l = "←", r = "→", ["1"] = "↖", ["2"] = "↗", ["3"] = "↙", ["4"] = "↘" },
              box = { h = "─", v = "│", tl = "┌", tr = "┐", bl = "└", br = "┘" } },
  ascii   = { selected = "*", pinned = "=", wild = "*", burn = "%", obstacle = ":", wall = "#",
              shrink = { "@", "%", "." }, multi = "+",
              arrows = { u = "^", d = "v", l = "<", r = ">", ["1"] = "\\", ["2"] = "/", ["3"] = "/", ["4"] = "\\" },
              box = { h = "-", v = "|", tl = "+", tr = "+", bl = "+", br = "+" } },
}
screen.GLYPHS = GLYPHS

function screen.new(w, h)
  local g = { w = w, h = h, ch = {}, fg = {}, bg = {}, bold = {} }
  for i = 1, w * h do g.ch[i] = " "; g.bold[i] = false end
  return g
end

local function set(g, x, y, ch, fg, bg, bold)
  if x < 1 or y < 1 or x > g.w or y > g.h then return end
  local i = (y - 1) * g.w + x
  g.ch[i], g.fg[i], g.bold[i] = ch, fg, bold or false
  if bg ~= nil then g.bg[i] = bg end
end
screen.set = set

local function bgAt(g, x, y)
  if x < 1 or y < 1 or x > g.w or y > g.h then return nil end
  return g.bg[(y - 1) * g.w + x]
end

local UTF8 = "[%z\1-\127\194-\244][\128-\191]*"
function screen.chars(text)
  local out = {}
  for c in string.gmatch(text, UTF8) do out[#out + 1] = c end
  return out
end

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
    local n = #screen.chars(word)
    if line == "" then line = word
    elseif #screen.chars(line) + 1 + n <= width then line = line .. " " .. word
    else lines[#lines + 1] = line; line = word end
    while #screen.chars(line) > width do
      local cs = screen.chars(line)
      lines[#lines + 1] = table.concat(cs, "", 1, width)
      line = table.concat(cs, "", width + 1)
    end
  end
  if line ~= "" then lines[#lines + 1] = line end
  return lines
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
  if title then screen.put(g, x + floor((w - #screen.chars(title)) / 2), y, " " .. title .. " ", 0xffffff, nil, true) end
  for i, line in ipairs(lines) do
    if i > h - 2 then break end
    local text, fg, bold = line, TEXT, false
    if type(line) == "table" then text, fg, bold = line[1], line[2] or TEXT, line[3] end
    screen.put(g, x + 2, y + i, text, fg, nil, bold)
  end
end

-- the two glyphs of cell c: left, right, fg, bg
local function glyphs(c, G)
  local kind = cell.kind(c)
  if kind == "normal" then
    local color = screen.gemColor(cell.color(c))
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
screen.glyphs = glyphs

local function gem(g, bx, by, col, row, c, G, alter)
  local left, right, fg, bg = glyphs(c, G)
  if not left then return end
  if alter then left, right, fg, bg = alter(left, right, fg, bg) end
  local x, y = bx + (col - 1) * 2, by + row - 1
  set(g, x, y, left, fg, bg, true)
  set(g, x + 1, y, right, fg, bg, true)
  if g.occupied then g.occupied[(y - 1) * g.w + x], g.occupied[(y - 1) * g.w + x + 1] = true, true end
end

local function fmtScore(n)
  local s = tostring(floor(n + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

function screen.game(g, data, info, o)
  o = o or {}
  local G = o.ascii and GLYPHS.ascii or GLYPHS.unicode
  local hidden, colHeight = o.hidden or 0, o.columnHeight or 3
  screen.fill(g, 1, 1, g.w, g.h, nil)
  if g.w < screen.MIN_W or g.h < screen.MIN_H then
    local lines = { "Terminal too small:", g.w .. "x" .. g.h .. ", need " .. screen.MIN_W .. "x" .. screen.MIN_H, "q quits" }
    for i, line in ipairs(lines) do screen.put(g, 1, i, line, TEXT) end
    return nil
  end
  local cols, rows = 9, 21 - hidden
  for _, it in ipairs(data.gems) do
    if it.source == "board" then cols = max(cols, it.col or 0); rows = max(rows, (it.row or 0) - hidden) end
  end
  local bw, bh = cols * 2 + 2, rows + 2
  local panelW = min(40, g.w - bw - 3)
  local total = bw + 2 + panelW
  local x0 = max(1, floor((g.w - total) / 2) + 1)
  local y0 = max(1, floor((g.h - 1 - bh) / 2) + 1)
  -- the shake: the board moves a column
  local sx = data.shake and floor(data.shake.x + 0.5) or 0
  local bx, by = x0 + 1 + sx, y0 + 1 -- the board's top left cell

  -- the board: background, danger zone, frame (white in a thunder flash)
  local zone = data.danger and ALARM_BG or DANGER_BG
  for r = 1, rows do
    local bgc = (r + hidden <= colHeight) and zone or BOARD_BG
    for c = 1, cols * 2 do set(g, bx + c - 1, by + r - 1, " ", nil, bgc) end
  end
  local border = (data.thunder or 0) > 0.25 and BORDER_FLASH or BORDER
  frame(g, bx - 1, by - 1, bw, bh, border, G)

  -- the gems, in drawing order (occupied: the cells a gem was drawn on)
  g.occupied = {}
  for _, it in ipairs(data.gems) do
    local src = it.source
    local row = floor(it.y - hidden + 0.5)
    local col = floor(it.x + 0.5)
    if row >= 1 and row <= rows and col >= 1 and col <= cols and not it.hidden then
      if src == "board" or src == "falling" then
        gem(g, bx, by, col, row, it.cell, G)
      elseif src == "piece" then
        if not it.blink then
          gem(g, bx, by, col, row, it.cell, G)
        elseif it.blinkOn then
          gem(g, bx, by, col, row, it.cell, G, function(l, r) return l, r, 0xffffff, 0xd02020 end)
        end
      elseif src == "vanishing" then
        local s = it.scale or 0
        if s >= 0.999 then
          local base = screen.gemColor(it.highlight or cell.color(it.cell))
          gem(g, bx, by, col, row, it.cell, G, function(l, r, fg) return l, r, fg, mix(base, 0xffffff, 0.55) end)
        elseif s > 0.05 then
          local k = s > 0.66 and 1 or s > 0.33 and 2 or 3
          local color = cell.color(it.cell) > 0 and screen.gemColor(cell.color(it.cell)) or 0xc0c0c0
          local ch = G.shrink[k]
          local x, y = bx + (col - 1) * 2, by + row - 1
          set(g, x, y, ch, color, nil, true); set(g, x + 1, y, ch, color, nil, true)
          g.occupied[(y - 1) * g.w + x], g.occupied[(y - 1) * g.w + x + 1] = true, true
        end
      elseif src == "flash" then
        if (it.p or 1) < 0.5 then
          gem(g, bx, by, col, row, it.cell, G, function(l, r) return l, r, 0x000000, 0xffffff end)
        end
      end
    end
  end

  -- particles: x, y in gem units from the board's top left corner; on empty cells only (no gem
  -- on the board, nothing written outside it)
  local P = data.particles
  if P then
    for i = 1, P.n or 0 do
      local alpha = P.alpha[i] or 0
      if alpha > 0.08 then
        local col = floor(P.x[i]) + 1
        local row = floor(P.y[i] - hidden) + 1
        local half = (P.x[i] - floor(P.x[i])) < 0.5 and 0 or 1
        local x, y = bx + (col - 1) * 2 + half, by + row - 1
        local inside = col >= 1 and col <= cols and row >= 1 and row <= rows
        local i0 = (y - 1) * g.w + x
        local free = inside and not g.occupied[i0] or (not inside and g.ch[i0] == " " and g.bg[i0] == nil)
        if x >= 1 and y >= 1 and x <= g.w and y <= g.h and free and not (x == bx - 1 or x == bx + cols * 2) then
          local ch = alpha > 0.66 and "*" or alpha > 0.33 and "+" or "."
          set(g, x, y, ch, screen.gemColor(P.color[i]), bgAt(g, x, y), alpha > 0.66)
        end
      end
    end
  end

  g.occupied = nil

  -- the big message over the board: pos -1 above, 0 centred, 1 below
  if data.osd then
    local text = " " .. data.osd.text .. " "
    local n = #screen.chars(text)
    local yy = by + floor((rows - 1) * (data.osd.pos + 1) / 2 + 0.5)
    if yy >= by and yy < by + rows then
      screen.put(g, bx + max(0, floor((cols * 2 - n) / 2)), yy, text, 0xffff60, 0x000000, true)
    end
  end

  -- the rewind indicator on the board's top border
  if data.indicator then
    local r = math.abs(data.indicator.rate)
    local text = (data.indicator.rewinding and "<< " or "> ") .. (r >= 10 and string.format("%d", r) or string.format("%.1f", r)) .. "x"
    screen.put(g, bx + cols * 2 - #text, by - 1, text, data.indicator.rewinding and 0xffd040 or 0x80ff80, nil, true)
  end

  -- the panel
  local px, py = bx + cols * 2 + 3 - sx, y0
  local function line(text, fg, bold) screen.put(g, px, py, text, fg or TEXT, nil, bold); py = py + 1 end
  local number = info and info.number
  line((o.title or "COLUMNS") .. (number and ("  level " .. tostring(number)) or ""), LABEL, true)
  line(info and info.name or "", 0xffffff, true)
  for i, l in ipairs(screen.wrap(info and info.message, panelW)) do
    if i > 3 then break end
    line(l, 0x60ff60)
  end
  py = py + 1
  screen.put(g, px, py, "Score", LABEL)
  screen.put(g, px + 7, py, fmtScore(data.score and data.score.shown or 0), data.score and data.score.rolling and 0xffff80 or 0xffffff, nil, true)
  py = py + 1
  if data.timer then
    local shown = math.min(data.timer, 99.99)
    local critical = view.timerCritical(data.timer)
    screen.put(g, px, py, "Timer", LABEL)
    screen.put(g, px + 7, py, string.format("%05.2f", shown), critical and 0xff4040 or 0xffffff, nil, true)
    py = py + 1
    local segs = 17
    local lit = floor(shown / 99.99 * segs + 0.5)
    for i = 1, min(segs, panelW) do
      local color = i <= lit and mix(0xff2020, 0x20ff20, (i - 1) / (segs - 1)) or 0x303030
      set(g, px + i - 1, py, o.ascii and "=" or "▮", color)
    end
    py = py + 1
  end
  py = py + 1
  screen.put(g, px, py, "Next", LABEL)
  if data.next then
    for i = 1, 3 do
      if data.next[i] then gem(g, px + 7, py, 1, i, data.next[i], G) end
    end
  end
  py = py + 4
  -- the info lines, oldest first; the newest one lit
  local lines = data.info and data.info.lines or {}
  local room = by + rows - py
  local first = max(1, #lines - room + 1)
  for i = first, #lines do
    local text = lines[i]
    if #screen.chars(text) > panelW then text = table.concat(screen.chars(text), "", 1, panelW) end
    local fg = DIM
    if i == #lines then fg = mix(0xa0a0a0, 0xffffff, data.info.light or 0) end
    screen.put(g, px, py, text, fg, nil, i == #lines)
    py = py + 1
  end

  -- the footer
  if o.help then
    local help = o.help
    if #screen.chars(help) > g.w then help = table.concat(screen.chars(help), "", 1, g.w) end
    screen.put(g, max(1, floor((g.w - #screen.chars(help)) / 2) + 1), g.h, help, DIM)
  end
  return { board = { x = bx, y = by, w = cols * 2, h = rows } }
end

return screen
