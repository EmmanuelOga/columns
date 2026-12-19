-- game.skins.kit.palette: the six gem colours every skin starts from (a skin may use others).
-- Pure Lua (no love).
--
--   palette.count            6 (core.cell colours 1 .. 6)
--   palette.hsl(i)           -> h, s, l of colour i, each in 0 .. 1 (h: 0 .. 1, not degrees)
--   palette.rgb(i, l, a)     -> r, g, b, a of colour i with its lightness times l (default 1)
--   palette.HSL              { { h, s, l }, ... } a fresh copy on each call of palette.table()
--   palette.table()          -> a new { { h, s, l }, ... } (callers may change it)

local hsl = require("utils.hsl")

local palette = {}

-- hue in degrees, saturation, lightness (the colours of the original game)
local DEGREES = {
  { 60 + 360 / 6 * 0, 1.0, 0.55 },
  { 60 + 360 / 6 * 1, 1.0, 0.50 },
  { 60 + 360 / 6 * 2, 1.0, 0.50 },
  { 60 + 360 / 6 * 3, 1.0, 0.55 },
  { 60 + 360 / 6 * 4, 1.0, 0.50 },
  { 60 + 360 / 6 * 5, 1.0, 0.50 },
}

palette.count = #DEGREES

function palette.table()
  local out = {}
  for i, c in ipairs(DEGREES) do out[i] = { (c[1] % 360) / 360, c[2], c[3] } end
  return out
end

local HSL = palette.table()

function palette.hsl(i)
  local c = HSL[i]
  return c[1], c[2], c[3]
end

function palette.rgb(i, l, a)
  local c = HSL[i]
  return hsl(c[1], c[2], c[3] * (l or 1), a)
end

return palette
