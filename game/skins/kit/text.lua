-- game.skins.kit.text: text helpers (LÖVE drawing, no state of its own).
--
--   text.shadowed(s, x, y, o)    s printed at (x, y) over a shadow. o = { font, color, shadow
--                                (colour), offset (units; default a tenth of an X), limit, align }
--                                (limit and align: printf). Leaves the colour set to o.color.
--   text.centered(s, y, width, o) the same, centred across 0 .. width
--   text.fit(font, s, width) -> s, or s cut with "..." to fit width

local LG = love.graphics

local text = {}

local BLACK = { 0, 0, 0, 1 }
local WHITE = { 1, 1, 1, 1 }

function text.shadowed(s, x, y, o)
  local font = o.font or LG.getFont()
  local off = o.offset or font:getWidth("X") / 10
  LG.setFont(font)
  LG.setColor(o.shadow or BLACK)
  if o.limit then LG.printf(s, x + off, y + off, o.limit, o.align or "left") else LG.print(s, x + off, y + off) end
  LG.setColor(o.color or WHITE)
  if o.limit then LG.printf(s, x, y, o.limit, o.align or "left") else LG.print(s, x, y) end
end

function text.centered(s, y, width, o)
  local copy = {}
  for k, v in pairs(o) do copy[k] = v end
  copy.limit, copy.align = width, "center"
  text.shadowed(s, 0, y, copy)
end

function text.fit(font, s, width)
  if font:getWidth(s) <= width then return s end
  local n = #s
  while n > 0 and font:getWidth(string.sub(s, 1, n) .. "...") > width do n = n - 1 end
  return string.sub(s, 1, n) .. "..."
end

return text
