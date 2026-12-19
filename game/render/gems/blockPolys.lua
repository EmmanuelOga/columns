-- Polygons of the grey blocks drawn by fixed.lua and obstacle.lua.
-- Each entry is {lightness, alpha, polygon}.

-- one unit == width of bounding box of the gem as described by the coordinates below.
local unit = 16
local polys = {
-- borders
  {0.6, 0.50, {0, 2, 1.5, 3, 1.5, 13, 0, 14}},
  {0.8, 0.70, {2, 0, 14, 0, 13, 1.5, 3, 1.5}},
  {0.8, 0.70, {16, 2, 16, 14, 14.5, 13, 14.5, 3}},
  {0.6, 0.50, {3, 14.5, 13, 14.5, 14, 16, 2, 16}},

-- corners
  {0.65, 1.00, {2, 0, 3, 1.5, 1.5, 3, 0, 2}},
  {0.95, 1.00, {14, 0, 16, 2, 14.5, 3, 13, 1.5}},
  {0.65, 1.00, {14.5, 13, 16, 14, 14, 16, 13, 14.5}},
  {0.65, 1.00, {1.5, 13, 3, 14.5, 2, 16, 0, 14}},

-- pannels
  {0.1, 0.95, {1.5, 3, 3, 1.5, 6, 6, 10, 10, 14.5, 13, 13, 14.5, 3, 14.5, 1.5, 13, 1.5, 3}},
  {0.3, 0.95, {3, 1.5, 13, 1.5, 14.5, 3, 14.5, 13, 10, 10, 6, 6}},
}

return {
  unit = unit,
  polys = polys,
}
