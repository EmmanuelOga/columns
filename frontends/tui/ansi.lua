-- frontends.tui.ansi: pure functions from grids of styled cells (frontends.tui.screen) to the
-- escape sequences that draw them. Only what changed between two grids is written (cursor
-- addressing, colours set only when they change), on the alternate screen, so nothing flickers.
--
--   ansi.diff(prev, grid, mode) -> string   what turns the screen showing prev into grid; prev
--                                           nil or of another size: everything (screen cleared)
--   ansi.mode(env) -> "truecolor" | "256" | "16"   from COLORTERM and TERM (env: a function
--                                           name -> value, os.getenv by default)
--   ansi.color(rgb, mode, background) -> the SGR parameters of a colour ("38;2;r;g;b", ...)
--   ansi.ENTER, ansi.LEAVE                  alternate screen and hidden cursor, and back
--
-- Colours are 0xRRGGBB (nil: the terminal's default). 256 colours: the 6x6x6 cube or the grey
-- ramp, whichever is closer; 16: the nearest of the 16 standard colours.

local floor = math.floor

local ansi = {}

ansi.ENTER = "\27[?1049h\27[?25l\27[2J"
ansi.LEAVE = "\27[0m\27[?25h\27[?1049l"

function ansi.mode(env)
  env = env or os.getenv
  local ct = env("COLORTERM") or ""
  if ct:find("truecolor") or ct:find("24bit") then return "truecolor" end
  local term = env("TERM") or ""
  if term:find("256") or term:find("direct") then return "256" end
  return "16"
end

local function rgb(c) return floor(c / 65536) % 256, floor(c / 256) % 256, c % 256 end

local CUBE = { 0, 95, 135, 175, 215, 255 }
local function cubeIndex(v)
  local best, bd = 1, math.huge
  for i, x in ipairs(CUBE) do
    local d = math.abs(x - v)
    if d < bd then best, bd = i, d end
  end
  return best - 1
end

local BASIC = {
  { 0, 0, 0 }, { 205, 0, 0 }, { 0, 205, 0 }, { 205, 205, 0 }, { 0, 0, 238 }, { 205, 0, 205 }, { 0, 205, 205 }, { 229, 229, 229 },
  { 127, 127, 127 }, { 255, 0, 0 }, { 0, 255, 0 }, { 255, 255, 0 }, { 92, 92, 255 }, { 255, 0, 255 }, { 0, 255, 255 }, { 255, 255, 255 },
}

local cache = { truecolor = {}, ["256"] = {}, ["16"] = {} }

function ansi.color(c, mode, background)
  local key = background and -c - 1 or c
  local hit = cache[mode][key]
  if hit then return hit end
  local r, g, b = rgb(c)
  local out
  if mode == "truecolor" then
    out = string.format("%d;2;%d;%d;%d", background and 48 or 38, r, g, b)
  elseif mode == "256" then
    local ri, gi, bi = cubeIndex(r), cubeIndex(g), cubeIndex(b)
    local cr, cg, cb = CUBE[ri + 1], CUBE[gi + 1], CUBE[bi + 1]
    local dc = (cr - r) ^ 2 + (cg - g) ^ 2 + (cb - b) ^ 2
    local avg = (r + g + b) / 3
    local gray = math.max(0, math.min(23, floor((avg - 8) / 10 + 0.5)))
    local gv = 8 + gray * 10
    local dg = (gv - r) ^ 2 + (gv - g) ^ 2 + (gv - b) ^ 2
    local n = dg < dc and (232 + gray) or (16 + 36 * ri + 6 * gi + bi)
    out = string.format("%d;5;%d", background and 48 or 38, n)
  else
    local best, bd = 1, math.huge
    for i, p in ipairs(BASIC) do
      local d = (p[1] - r) ^ 2 + (p[2] - g) ^ 2 + (p[3] - b) ^ 2
      if d < bd then best, bd = i, d end
    end
    local i = best - 1
    if i < 8 then out = tostring((background and 40 or 30) + i) else out = tostring((background and 100 or 90) + i - 8) end
  end
  cache[mode][key] = out
  return out
end

local function sgr(fg, bg, bold, mode)
  local parts = { "0" }
  if bold then parts[#parts + 1] = "1" end
  if fg then parts[#parts + 1] = ansi.color(fg, mode, false) end
  if bg then parts[#parts + 1] = ansi.color(bg, mode, true) end
  return "\27[" .. table.concat(parts, ";") .. "m"
end

local function same(a, b, i)
  return a.ch[i] == b.ch[i] and a.fg[i] == b.fg[i] and a.bg[i] == b.bg[i] and a.bold[i] == b.bold[i]
end

function ansi.diff(prev, grid, mode)
  mode = mode or "256"
  local out = {}
  local full = not prev or prev.w ~= grid.w or prev.h ~= grid.h
  if full then out[#out + 1] = "\27[0m\27[2J" end
  local w = grid.w
  local curFg, curBg, curBold, styled = nil, nil, nil, false
  local cx, cy -- where the cursor is (after the last character written)
  for y = 1, grid.h do
    local x = 1
    while x <= w do
      local i = (y - 1) * w + x
      if full or not same(prev, grid, i) then
        -- a run of changed cells (gaps of up to 3 unchanged cells are rewritten: cheaper than a jump)
        local last = x
        local k = x + 1
        while k <= w do
          local j = (y - 1) * w + k
          if full or not same(prev, grid, j) then
            last = k
          elseif k - last > 3 then
            break
          end
          k = k + 1
        end
        if cx ~= x or cy ~= y then out[#out + 1] = string.format("\27[%d;%dH", y, x) end
        for xx = x, last do
          local j = (y - 1) * w + xx
          local fg, bg, bold = grid.fg[j], grid.bg[j], grid.bold[j]
          if not styled or fg ~= curFg or bg ~= curBg or bold ~= curBold then
            out[#out + 1] = sgr(fg, bg, bold, mode)
            curFg, curBg, curBold, styled = fg, bg, bold, true
          end
          out[#out + 1] = grid.ch[j]
        end
        cx, cy = last + 1, y
        x = last + 1
      else
        x = x + 1
      end
    end
  end
  if styled then out[#out + 1] = "\27[0m" end
  return table.concat(out)
end

return ansi
