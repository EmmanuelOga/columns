local LG = love.graphics
local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")
local PI = math.pi

local pairs, ipairs = pairs, ipairs
local match = string.match

local hsl = require("utils.hsl")

local unit = 16
local arrow = { {8, 7, 10, 7, 10, 9, 8, 9}, {10, 6, 12, 8, 10, 10} }


local function render(x, y, kind, high, colIdx)
  local scale
  if high then scale = 4 else scale = 1.5 end
  if type(colIdx) ~= "number" or colIdx < 1 or colIdx > E.ncolors then colIdx = 1 end
  local color = E.colors[colIdx]

  local polis = {}

  local offset = anim.arrowOffset(E.sec)

  -- displace by offset and save in the polis table
  for _, current in ipairs(arrow) do
    local poly = {}
    for i, v in ipairs(current) do
      if i % 2 == 0 then poly[i] = v else poly[i] = v + offset end -- only translate x coordinate
    end
    polis[#polis + 1] = poly
  end

  LG.push()
  LG.setLineWidth(3 * unit / (E.cell * scale)); LG.setLineStyle("smooth") -- 3 pixels, whatever the scale.
  LG.translate(x + (E.cell * (1 - scale) / 2), y + (E.cell * (1 - scale) / 2))
  LG.scale(E.cell / unit * scale, E.cell / unit * scale)

  local function doArrow(draw)
    if draw then
      LG.setBlendMode("subtract")
      LG.setColor(1, 1, 1, 1); for _, poly in ipairs(polis) do LG.polygon("line", poly) end
      LG.setBlendMode("add")
      if high then LG.setColor(hsl(color[1], color[2], color[3])) else LG.setColor(1, 1, 1, 1) end
      for _, poly in ipairs(polis) do LG.polygon("fill", poly) end
    end

    LG.translate(unit / 2, unit / 2)
    LG.rotate(PI / 4)
    LG.translate(-unit / 2, -unit / 2)
  end

  for _, direction in pairs{ "r", "4", "d", "3", "l", "1", "u", "2" } do
    doArrow(match(kind, direction))
  end

  LG.setBlendMode("alpha")
  LG.pop()
end

return {
  render = render
}
