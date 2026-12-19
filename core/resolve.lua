-- core.resolve: one round of clearing. Mutates the board; does NOT apply gravity.
--
--   resolve.round(b, mins) -> result, or nil when nothing happens (board untouched)
--
-- A round, in this order:
--   1. Runs:  r = core.match.find(b, mins); every matched cell is marked, cause "run".
--   2. Burn:  every burn gem on the board is consumed (cause "burn"). It looks at the cell
--             directly below it:
--               wild      -> every wild on the board is marked
--               obstacle  -> every obstacle on the board is marked
--               normal    -> every normal gem of that colour on the board is marked
--               anything else, or the floor -> nothing more
--             Cells with cell.selected are never marked by a burn gem. Cells marked here
--             that were not already marked get cause "burn".
--   3. Bombs: every marked cell with a bomb marks every matchable cell (normal or wild)
--             on its lines, from the bomb to the edge of the board, passing through
--             anything; newly marked cells get cause "bomb". Repeat until a pass marks
--             nothing new. chains = the number of passes that marked at least one cell.
--   4. Apply: a marked normal gem with stays > 1 stays on the board with stays - 1 (all
--             its other attributes kept); every other marked cell becomes a hole.
--
-- result = {
--   runs    = the runs from step 1 (possibly empty),
--   burns   = number of burn gems consumed,
--   chains  = see step 3,
--   cleared = { { x = x, y = y, before = cell, after = cell, cause = "run"|"burn"|"bomb" }, ... }
--             one entry per marked cell (including consumed burn gems and gems that only
--             lost a stay), in unspecified order,
-- }
--
-- The caller (core.sim) applies gravity and calls round again until it returns nil.
--
-- As implemented: every marked bomb fires, including a persistent gem that only loses a
-- stay (it keeps its bomb and will fire again the next time it is marked). Each pass of
-- step 3 fires all marked bombs; cells it marks fire from the next pass on. cleared is in
-- board order.

local cell  = require("core.cell")
local board = require("core.board")
local match = require("core.match")

local resolve = {}

-- the column and row of board index i (exact integer arithmetic).
local function xy(b, i)
  local x = (i - 1) % b.w + 1
  return x, (i - x) / b.w + 1
end

local BOMB_STEPS = {
  u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 },
  ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 },
}

-- the cells a burn gem at (x, y) targets, as a predicate; nil when it targets nothing.
local function burnTarget(b, x, y)
  local below = board.get(b, x, y + 1)
  local kind = below and cell.kind(below)
  if kind == "wild" or kind == "obstacle" then
    return function(c) return cell.kind(c) == kind end
  elseif kind == "normal" then
    local color = cell.color(below)
    return function(c) return cell.kind(c) == "normal" and cell.color(c) == color end
  end
  return nil
end

-- the indices a bomb at (x, y) with directions dirs marks.
local function bombTargets(b, x, y, dirs, out)
  for i = 1, #dirs do
    local step = BOMB_STEPS[string.sub(dirs, i, i)]
    local cx, cy = x + step[1], y + step[2]
    while board.index(b, cx, cy) do
      if cell.matchable(board.get(b, cx, cy)) then out[#out + 1] = board.index(b, cx, cy) end
      cx, cy = cx + step[1], cy + step[2]
    end
  end
end

function resolve.round(b, mins)
  local size = b.w * b.h
  local cause = {} -- index -> "run" | "burn" | "bomb"

  -- 1. runs
  local found = match.find(b, mins)
  for i in pairs(found.matched) do cause[i] = "run" end

  -- 2. burn gems
  local burns = 0
  for i = 1, size do
    if cell.kind(b[i]) == "burn" then
      burns = burns + 1
      cause[i] = cause[i] or "burn"
      local target = burnTarget(b, xy(b, i))
      if target then
        for j = 1, size do
          if target(b[j]) and not cell.selected(b[j]) then cause[j] = cause[j] or "burn" end
        end
      end
    end
  end

  -- 3. bombs: every pass fires every marked bomb; marks found in a pass apply after it.
  local chains = 0
  repeat
    local targets = {}
    for i = 1, size do
      if cause[i] and cell.bomb(b[i]) ~= "" then
        local x, y = xy(b, i)
        bombTargets(b, x, y, cell.bomb(b[i]), targets)
      end
    end
    local marked = false
    for _, j in ipairs(targets) do
      if not cause[j] then cause[j] = "bomb"; marked = true end
    end
    if marked then chains = chains + 1 end
  until not marked

  -- 4. apply, in board order
  local cleared = {}
  for i = 1, size do
    if cause[i] then
      local before = b[i]
      local after = cell.HOLE
      if cell.stays(before) > 1 then after = cell.withStays(before, cell.stays(before) - 1) end
      b[i] = after
      local x, y = xy(b, i)
      cleared[#cleared + 1] = { x = x, y = y, before = before, after = after, cause = cause[i] }
    end
  end
  if #cleared == 0 then return nil end
  return { runs = found.runs, burns = burns, chains = chains, cleared = cleared }
end

return resolve
