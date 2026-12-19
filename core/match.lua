-- core.match: find the runs that clear. Pure: it never changes the board.
--
--   match.find(b, mins) -> { runs = { run, ... }, matched = { [index] = true, ... }, count = n }
--
-- mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }: the minimum run length per
-- direction; false or nil disables that direction. Directions:
--   horz      left to right
--   vert      top to bottom
--   downDiag  x + 1, y + 1
--   upDiag    x + 1, y - 1
--
-- Rule, applied to every line of every enabled direction:
--   1. Split the line into maximal segments of consecutive matchable cells (normal or wild).
--      Holes, burn gems, obstacles and walls end a segment. Pinned normal gems are matchable.
--   2. A segment with no normal gem at all (only wilds) is ONE run of colour 0.
--   3. Otherwise, for each colour c present in the segment, every maximal stretch of cells
--      that are "colour c or wild" and that contains at least one gem of colour c is a run
--      of colour c. (So "1 1 W 2 2" has two runs, both through the wild; "1 W 2" has none
--      of length 3; "1 W W W 2" has two runs and no separate all-wild run.)
--   4. A run counts when its length >= the minimum of its direction.
--
-- run = { dir = "horz"|"vert"|"upDiag"|"downDiag", color = c, len = n, cells = { index, ... } }
-- matched is the union of the cells of all counted runs, count its size.
-- The order of runs is unspecified. When nothing matches: runs = {}, matched = {}, count = 0.


local cell  = require("core.cell")
local board = require("core.board")

local match = {}

-- in a fixed order so the result is deterministic.
local DIRECTIONS = {
  { name = "horz",     dx = 1, dy = 0 },
  { name = "vert",     dx = 0, dy = 1 },
  { name = "downDiag", dx = 1, dy = 1 },
  { name = "upDiag",   dx = 1, dy = -1 },
}

-- every line of a direction, as arrays of indices, in board order.
local function lines(b, dx, dy)
  local out = {}
  for y = 1, b.h do
    for x = 1, b.w do
      if not board.index(b, x - dx, y - dy) then -- (x, y) starts a line
        local line, cx, cy = {}, x, y
        while board.index(b, cx, cy) do
          line[#line + 1] = board.index(b, cx, cy)
          cx, cy = cx + dx, cy + dy
        end
        out[#out + 1] = line
      end
    end
  end
  return out
end

-- maximal segments of consecutive matchable cells of a line.
local function segments(b, line)
  local out, current = {}, nil
  for _, i in ipairs(line) do
    if cell.matchable(b[i]) then
      current = current or {}
      current[#current + 1] = i
    else
      current = nil
    end
    if current and #current == 1 then out[#out + 1] = current end
  end
  return out
end

-- the runs of one segment (rules 2 and 3), before the length check.
local function segmentRuns(b, segment)
  local colors, seen = {}, {}
  for _, i in ipairs(segment) do
    local c = cell.color(b[i])
    if c > 0 and not seen[c] then seen[c] = true; colors[#colors + 1] = c end
  end
  if #colors == 0 then return { { color = 0, cells = segment } } end
  table.sort(colors)

  local runs = {}
  for _, color in ipairs(colors) do
    local stretch, hasColor = {}, false
    local function close()
      if hasColor then runs[#runs + 1] = { color = color, cells = stretch } end
      stretch, hasColor = {}, false
    end
    for _, i in ipairs(segment) do
      local c = cell.color(b[i])
      if c == color or c == 0 then -- c == 0 inside a segment means a wild
        stretch[#stretch + 1] = i
        hasColor = hasColor or c == color
      else
        close()
      end
    end
    close()
  end
  return runs
end

function match.find(b, mins)
  local result = { runs = {}, matched = {}, count = 0 }
  for _, d in ipairs(DIRECTIONS) do
    local min = mins[d.name]
    if min then
      for _, line in ipairs(lines(b, d.dx, d.dy)) do
        for _, segment in ipairs(segments(b, line)) do
          for _, run in ipairs(segmentRuns(b, segment)) do
            if #run.cells >= min then
              result.runs[#result.runs + 1] = { dir = d.name, color = run.color, len = #run.cells, cells = run.cells }
              for _, i in ipairs(run.cells) do
                if not result.matched[i] then
                  result.matched[i] = true
                  result.count = result.count + 1
                end
              end
            end
          end
        end
      end
    end
  end
  return result
end

return match
