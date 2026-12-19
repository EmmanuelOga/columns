-- Some helpers around löve functions.
local LG = love.graphics

-- rotates the scene around the given x,y point.
local function rotateAround(x, y, angle)
  if angle and angle ~= 0 then
    LG.translate(x, y)
    LG.rotate(angle)
    LG.translate(-x, -y)
  end
end

-- scale around the given x,y point.
local function scaleAround(x, y, scale)
  if scale and scale ~= 1 then
    LG.translate(x, y)
    LG.scale(scale)
    LG.translate(-x, -y)
  end
end

-- this prints a text on the y coordinate centered across the screen.
-- for some reason I cannot get the same results with love.graphics.printf
local function printCenter(text, y)
  local f = LG.getFont()
  local x = ( SCREEN_WIDTH - f:getWidth(text) ) / 2

  local offset = f:getWidth("X") / 10
  local r, g, b, a = love.graphics.getColor()

  LG.setColor(0, 0, 0)
  LG.print(text, x + offset, y + offset)

  LG.setColor(r, g, b, a)
  LG.print(text, x, y)
end

-- draws a dashed polyline through points {x1, y1, x2, y2, ...}: `dash` units on,
-- `dash` units off. phase shifts the pattern along the line.
-- (löve no longer has line stippling, this replaces love.graphics.setLineStipple)
local function dashedLine(points, dash, phase)
  local period = 2 * dash
  local pos = (phase or 0) % period -- position inside the current on/off period.

  for i = 1, #points - 3, 2 do
    local x1, y1, x2, y2 = points[i], points[i + 1], points[i + 2], points[i + 3]
    local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)

    if len > 0 then
      local dx, dy, t = (x2 - x1) / len, (y2 - y1) / len, 0

      while t < len do
        local on = pos < dash
        local step = math.min((on and dash or period) - pos, len - t)
        if on then LG.line(x1 + dx * t, y1 + dy * t, x1 + dx * (t + step), y1 + dy * (t + step)) end
        t, pos = t + step, (pos + step) % period
      end
    end
  end
end

local function dashedRectangle(x, y, w, h, dash, phase)
  dashedLine({x, y, x + w, y, x + w, y + h, x, y + h, x, y}, dash, phase)
end

return {
  dashedLine = dashedLine,
  dashedRectangle = dashedRectangle,
  rotateAround = rotateAround,
  scaleAround = scaleAround,
  printCenter = printCenter,
}
