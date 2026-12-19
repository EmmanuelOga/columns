-- tests.support.reference: a deliberately slow and obviously correct re-implementation of
-- core.match, core.gravity and core.resolve, written from their header comments (not from
-- their code), for the property tests to compare against. Tests only.
--
--   reference.match(b, mins)    -> { runs = {...}, matched = { [index] = true }, count = n }
--   reference.gravity(b)        -> board', moves      (b is not changed)
--   reference.round(b, mins)    -> board', result or nil   (b is not changed)
--
-- Cells are read through core.cell's accessors (the shared vocabulary of the game).

local cell = require("core.cell")

local reference = {}

local DIRS = {
  { name = "horz", dx = 1, dy = 0 }, { name = "vert", dx = 0, dy = 1 },
  { name = "downDiag", dx = 1, dy = 1 }, { name = "upDiag", dx = 1, dy = -1 },
}

local function at(b, x, y)
  if x < 1 or x > b.w or y < 1 or y > b.h then return nil end
  return b[(y - 1) * b.w + x]
end

local function isWild(c) return c ~= nil and cell.kind(c) == "wild" end
local function isNormal(c) return c ~= nil and cell.kind(c) == "normal" end
local function matchable(c) return isWild(c) or isNormal(c) end
-- "colour c or wild"
local function fits(c, color) return isWild(c) or (isNormal(c) and cell.color(c) == color) end

local function copyBoard(b)
  local out = { w = b.w, h = b.h }
  for i = 1, b.w * b.h do out[i] = b[i] end
  return out
end

-- Every window of every line: a window (x, y) .. (x + (L-1) dx, y + (L-1) dy) is a run of
-- colour c >= 1 when all its cells are colour c or wild, at least one is colour c, and the cells
-- just outside both ends are not (it is maximal). It is a run of colour 0 when all its cells
-- are wild and the cells just outside are not matchable (the whole segment, which has no normal
-- gem). A run counts when L >= the direction's minimum.
function reference.match(b, mins)
  local result = { runs = {}, matched = {}, count = 0 }
  for _, d in ipairs(DIRS) do
    local min = mins[d.name]
    if min then
      for y = 1, b.h do
        for x = 1, b.w do
          -- windows starting at (x, y), longer and longer; a window with a cell that is not
          -- matchable is no run, and neither is any longer one, so the growing stops there.
          local L, cells, values = 1, {}, {}
          while matchable(at(b, x + (L - 1) * d.dx, y + (L - 1) * d.dy)) do
            local cx, cy = x + (L - 1) * d.dx, y + (L - 1) * d.dy
            local copyCells = {}
            for k, i in ipairs(cells) do copyCells[k] = i end
            copyCells[L] = (cy - 1) * b.w + cx
            cells = copyCells
            values[L] = at(b, cx, cy)
            local before = at(b, x - d.dx, y - d.dy)
            local after = at(b, x + L * d.dx, y + L * d.dy)
            for color = 0, 6 do
              local ok, has
              if color == 0 then
                ok = not matchable(before) and not matchable(after)
                for _, v in ipairs(values) do ok = ok and isWild(v) end
              else
                ok, has = not fits(before, color) and not fits(after, color), false
                for _, v in ipairs(values) do
                  ok = ok and fits(v, color)
                  has = has or (isNormal(v) and cell.color(v) == color)
                end
                ok = ok and has
              end
              if ok and L >= min then
                result.runs[#result.runs + 1] = { dir = d.name, color = color, len = L, cells = cells }
                for _, i in ipairs(cells) do
                  if not result.matched[i] then result.matched[i] = true; result.count = result.count + 1 end
                end
              end
            end
            L = L + 1
          end
        end
      end
    end
  end
  return result
end

-- Repeatedly drops any cell that falls (not a hole, not pinned) and has a hole directly below,
-- one row at a time, until nothing moves. moves: every cell whose row changed.
function reference.gravity(b)
  local out = copyBoard(b)
  local origin = {} -- index -> the row the cell there started on
  for i = 1, b.w * b.h do if out[i] ~= cell.HOLE then origin[i] = math.ceil(i / b.w) end end
  repeat
    local moved = false
    for y = 1, b.h - 1 do
      for x = 1, b.w do
        local i, below = (y - 1) * b.w + x, y * b.w + x
        local c = out[i]
        if c ~= cell.HOLE and not cell.pinned(c) and out[below] == cell.HOLE then
          out[below], out[i] = c, cell.HOLE
          origin[below], origin[i] = origin[i], nil
          moved = true
        end
      end
    end
  until not moved
  local moves = {}
  for i = 1, b.w * b.h do
    local y = math.ceil(i / b.w)
    if origin[i] and origin[i] ~= y then
      moves[#moves + 1] = { x = i - (y - 1) * b.w, from = origin[i], to = y, cell = out[i] }
    end
  end
  return out, moves
end

local BOMB_STEP = { u = { 0, -1 }, d = { 0, 1 }, l = { -1, 0 }, r = { 1, 0 },
                    ["1"] = { -1, -1 }, ["2"] = { 1, -1 }, ["3"] = { -1, 1 }, ["4"] = { 1, 1 } }

-- one round as the header of core.resolve describes it.
function reference.round(b, mins)
  local cause, n = {}, b.w * b.h
  local found = reference.match(b, mins)
  for i in pairs(found.matched) do cause[i] = "run" end

  local burns = 0
  for i = 1, n do
    if cell.kind(b[i]) == "burn" then
      burns = burns + 1
      if not cause[i] then cause[i] = "burn" end
      local x, y = i - (math.ceil(i / b.w) - 1) * b.w, math.ceil(i / b.w)
      local below = at(b, x, y + 1)
      for j = 1, n do
        local c, hit = b[j], false
        if below and cell.kind(below) == "wild" then hit = cell.kind(c) == "wild"
        elseif below and cell.kind(below) == "obstacle" then hit = cell.kind(c) == "obstacle"
        elseif isNormal(below) then hit = isNormal(c) and cell.color(c) == cell.color(below) end
        if hit and not cell.selected(c) and not cause[j] then cause[j] = "burn" end
      end
    end
  end

  -- every pass fires every bomb marked before the pass; what it marks fires from the next.
  local chains = 0
  while true do
    local new = {}
    for i = 1, n do
      local dirs = cause[i] and cell.bomb(b[i]) or ""
      for k = 1, #dirs do
        local step = BOMB_STEP[string.sub(dirs, k, k)]
        local x, y = i - (math.ceil(i / b.w) - 1) * b.w, math.ceil(i / b.w)
        x, y = x + step[1], y + step[2]
        while at(b, x, y) do
          local j = (y - 1) * b.w + x
          if matchable(b[j]) and not cause[j] then new[j] = true end
          x, y = x + step[1], y + step[2]
        end
      end
    end
    if next(new) == nil then break end
    for j in pairs(new) do cause[j] = "bomb" end
    chains = chains + 1
  end

  local out, cleared = copyBoard(b), {}
  for i = 1, n do
    if cause[i] then
      local before = b[i]
      local after = cell.HOLE
      if isNormal(before) and cell.stays(before) > 1 then
        after = cell.normal{ color = cell.color(before), stays = cell.stays(before) - 1, bomb = cell.bomb(before),
                             pinned = cell.pinned(before), selected = cell.selected(before) }
      end
      out[i] = after
      local y = math.ceil(i / b.w)
      cleared[#cleared + 1] = { x = i - (y - 1) * b.w, y = y, before = before, after = after, cause = cause[i] }
    end
  end
  if #cleared == 0 then return out, nil end
  return out, { runs = found.runs, burns = burns, chains = chains, cleared = cleared }
end

return reference
