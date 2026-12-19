-- Shared helpers for the core tests. Run from the repository root:
--   tsc tests/core/*_test.lua
-- (no --load: the core must not need the fake love table).
local cell  = require("core.cell")
local board = require("core.board")

local U = {}

-- NOTE(impl): telescope gives the assert_* functions only to the test bodies (it sets their
-- environment when it runs them), so file-level helpers could not see them. U.helper(fn)
-- runs fn in the environment of the test that calls it.
function U.helper(fn)
  return function(...)
    setfenv(fn, getfenv(2))
    return fn(...)
  end
end

-- n(2) is a plain gem of colour 2; n(2, {stays = 2}) adds attributes.
function U.n(color, opts)
  local o = { color = color }
  for k, v in pairs(opts or {}) do o[k] = v end
  return cell.normal(o)
end

-- parse a map with W = wild and B = burn on top of the built-in characters.
function U.parse(map, extra, h)
  local legend = { W = cell.wild(), B = cell.burn() }
  for k, v in pairs(extra or {}) do legend[k] = v end
  return board.parse(map, legend, h)
end

-- the "|...|" rows of a map as strings without spaces (independent of board.parse).
function U.rows(map)
  local rows = {}
  for row in string.gmatch(string.gsub(map, " ", ""), "(%b||)") do
    rows[#rows + 1] = string.sub(row, 2, #row - 1)
  end
  return rows
end

-- nil when the two boards are equal, else a description of the first difference.
function U.diff(actual, expected)
  if actual.w ~= expected.w or actual.h ~= expected.h then
    return string.format("size %dx%d, expected %dx%d", actual.w, actual.h, expected.w, expected.h)
  end
  for y = 1, expected.h do
    for x = 1, expected.w do
      local a, e = board.get(actual, x, y), board.get(expected, x, y)
      if a ~= e then
        return string.format("at x=%d y=%d: got %s, expected %s", x, y, cell.describe(a), cell.describe(e))
      end
    end
  end
  return nil
end

-- nil when the set { [index] = true } covers exactly the "x" cells of the mask map
-- (same number of rows and columns as the board), else a description.
function U.maskDiff(set, mask)
  local rows = U.rows(mask)
  local w = #rows[1]
  for y, row in ipairs(rows) do
    for x = 1, w do
      local want = string.sub(row, x, x) == "x"
      local got = set[(y - 1) * w + x] == true
      if want ~= got then
        return string.format("at x=%d y=%d: %s", x, y, got and "matched but should not be" or "should be matched")
      end
    end
  end
  return nil
end

-- everything that must be identical between two runs of the same game.
function U.fingerprint(state)
  local parts = { state.tick, state.phase, state.seed, state.pieces, state.score.score,
                  state.score.levelMatches, tostring(state.countdown) }
  for i = 1, state.board.w * state.board.h do parts[#parts + 1] = state.board[i] end
  if state.piece then
    parts[#parts + 1] = "p" .. state.piece.x .. "," .. state.piece.y
    for i = 1, 3 do parts[#parts + 1] = state.piece.cells[i] end
  end
  for i = 1, 3 do parts[#parts + 1] = state.next[i] end
  return table.concat(parts, " ")
end

function U.hasEvent(events, kind)
  for _, e in ipairs(events) do if e.type == kind then return e end end
  return nil
end

return U
