-- core.board: a w x h grid of cells (see core.cell) stored in one flat array.
--
-- A board is a plain table { w = w, h = h, [1] = cell, ..., [w * h] = cell }.
-- x runs 1..w left to right, y runs 1..h TOP to BOTTOM (y == h is the floor).
-- The index of (x, y) is (y - 1) * w + x. Nothing else may be stored in a board table.
--
--   board.new(w, h)            -> board full of holes
--   board.index(b, x, y)       -> integer index, or nil when out of range
--   board.get(b, x, y)         -> cell, or nil when out of range (never creates anything)
--   board.set(b, x, y, c)      -> error when out of range
--   board.isFree(b, x, y)      -> true only for an in-range hole
--   board.copy(b)              -> independent copy
--   board.equals(a, b)         -> same size and same cells
--   board.selectedCount(b)     -> number of cells with cell.selected
--
-- ASCII maps, the format the level files already use:
--   board.parse(map, legend, h) -> board
--     Rows are the "|...|" groups of the string, top row first; spaces are ignored; every
--     row must have the same number of cells and that number is the board width.
--     When h is given and larger than the number of rows, the rows are placed at the
--     BOTTOM of the board and the rest is holes (this is how levels describe a floor).
--     Built-in characters: "." hole, "1".."6" normal gem of that colour, "F"/"f" wall,
--     "O"/"o" obstacle. legend (optional) maps one character to a cell and wins over the
--     built-ins. Any other character is an error (the old parser silently made a hole).
--     As implemented, anything but whitespace outside the "|...|" rows, and empty rows, are
--     errors too.
--   board.format(b)             -> multi-line string for diagnostics, one "|...|" row per
--     line, using the built-in characters and "?" for anything they cannot express.

local cell = require("core.cell")

local board = {}

function board.new(w, h)
  local b = { w = w, h = h }
  for i = 1, w * h do b[i] = cell.HOLE end
  return b
end

function board.index(b, x, y)
  if x < 1 or x > b.w or y < 1 or y > b.h then return nil end
  return (y - 1) * b.w + x
end

function board.get(b, x, y)
  local i = board.index(b, x, y)
  return i and b[i]
end

function board.set(b, x, y, c)
  local i = board.index(b, x, y)
  if not i then error(string.format("core.board: (%s, %s) is outside the %dx%d board", x, y, b.w, b.h), 2) end
  if type(c) ~= "number" then error("core.board: a cell must be an integer, got " .. tostring(c), 2) end
  b[i] = c
end

function board.isFree(b, x, y)
  return board.get(b, x, y) == cell.HOLE
end

function board.copy(b)
  local out = { w = b.w, h = b.h }
  for i = 1, b.w * b.h do out[i] = b[i] end
  return out
end

function board.equals(a, b)
  if a.w ~= b.w or a.h ~= b.h then return false end
  for i = 1, a.w * a.h do
    if a[i] ~= b[i] then return false end
  end
  return true
end

function board.selectedCount(b)
  local count = 0
  for i = 1, b.w * b.h do
    if cell.selected(b[i]) then count = count + 1 end
  end
  return count
end

local BUILTIN = {
  ["."] = cell.HOLE, F = cell.wall(), f = cell.wall(), O = cell.obstacle(), o = cell.obstacle(),
}
for color = 1, 6 do BUILTIN[tostring(color)] = cell.normal{ color = color } end

-- the "|...|" rows of map, spaces removed; anything outside a row other than whitespace
-- is an error.
local function splitRows(map)
  local text = string.gsub(map, "[ \t]", "")
  local rows, pos = {}, 1
  while true do
    local start = string.find(text, "%S", pos)
    if not start then break end
    local open, close, row = string.find(text, "^|([^|\n]*)|", start)
    if not open then error("core.board: malformed map near '" .. string.sub(text, start, start + 10) .. "'", 3) end
    rows[#rows + 1] = row
    pos = close + 1
  end
  if #rows == 0 then error("core.board: the map has no rows", 3) end
  return rows
end

function board.parse(map, legend, h)
  local rows = splitRows(map)
  local w = #rows[1]
  if w == 0 then error("core.board: the map has empty rows", 2) end
  h = h or #rows
  if #rows > h then error(string.format("core.board: %d rows do not fit in height %d", #rows, h), 2) end
  local b = board.new(w, h)
  local top = h - #rows
  for r, row in ipairs(rows) do
    if #row ~= w then error(string.format("core.board: row %d has %d cells, expected %d", r, #row, w), 2) end
    for x = 1, w do
      local ch = string.sub(row, x, x)
      local c = (legend and legend[ch]) or BUILTIN[ch]
      if not c then error("core.board: unknown map character '" .. ch .. "'", 2) end
      b[(top + r - 1) * w + x] = c
    end
  end
  return b
end

local CHARS = { [cell.HOLE] = ".", [cell.wall()] = "F", [cell.obstacle()] = "O" }
for color = 1, 6 do CHARS[cell.normal{ color = color }] = tostring(color) end

function board.format(b)
  local lines = {}
  for y = 1, b.h do
    local row = {}
    for x = 1, b.w do row[x] = CHARS[b[(y - 1) * b.w + x]] or "?" end
    lines[y] = "| " .. table.concat(row, " ") .. " |"
  end
  return table.concat(lines, "\n")
end

return board
