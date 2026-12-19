-- Property tests: core.match, core.gravity and core.resolve against the slow reference model
-- (tests/support/reference.lua) on random boards: sizes down to 1 x 1, every cell kind,
-- pinned and selected flags, bombs in all directions, stays above 1, minimum run lengths 1..5
-- with directions switched off. Set PROP_SCALE=20 for a long run, PROP_SEED=n for other boards.
local cell      = require("core.cell")
local board     = require("core.board")
local match     = require("core.match")
local gravity   = require("core.gravity")
local resolve   = require("core.resolve")
local prop      = require("tests.support.prop")
local gen       = require("tests.support.gen")
local show      = require("tests.support.show")
local reference = require("tests.support.reference")

local CASES = 800

local function runKey(r)
  local cells = {}
  for i, c in ipairs(r.cells) do cells[i] = c end
  table.sort(cells)
  return r.dir .. "/" .. r.color .. "/" .. r.len .. "/" .. table.concat(cells, ",")
end

local function sameRuns(a, b)
  local keys = {}
  for _, r in ipairs(a) do local k = runKey(r); keys[k] = (keys[k] or 0) + 1 end
  for _, r in ipairs(b) do
    local k = runKey(r)
    if not keys[k] then return "run " .. k .. " only in the reference" end
    keys[k] = keys[k] - 1
    if keys[k] == 0 then keys[k] = nil end
  end
  local k = next(keys)
  if k then return "run " .. k .. " only in core" end
  return nil
end

local function boardAndMins(g)
  return { b = gen.board(g), mins = gen.mins(g) }
end

local function shrinkBoardAndMins(v)
  local out = {}
  for _, b in ipairs(gen.shrinkBoard(v.b)) do out[#out + 1] = { b = b, mins = v.mins } end
  return out
end

local function showBoardAndMins(v)
  return "local b = " .. show.board(v.b) .. "\nlocal mins = " .. show.mins(v.mins)
end

local function sameMoves(a, b)
  local keys = {}
  for _, m in ipairs(a) do keys[m.x .. ":" .. m.from .. ":" .. m.to .. ":" .. m.cell] = true end
  if #a ~= #b then return string.format("%d moves, the reference has %d", #a, #b) end
  for _, m in ipairs(b) do
    if not keys[m.x .. ":" .. m.from .. ":" .. m.to .. ":" .. m.cell] then
      return string.format("missing move x=%d %d->%d", m.x, m.from, m.to)
    end
  end
  return nil
end

local function diffBoards(a, b)
  for i = 1, a.w * a.h do
    if a[i] ~= b[i] then
      local y = math.ceil(i / a.w)
      return string.format("at x=%d y=%d core has %s, the reference %s", i - (y - 1) * a.w, y,
        cell.describe(a[i]), cell.describe(b[i]))
    end
  end
  return nil
end

local function sameRound(b, mins)
  local mine = board.copy(b)
  local got = resolve.round(mine, mins)
  local want, expected = reference.round(b, mins)
  if (got == nil) ~= (expected == nil) then
    return got and "core cleared, the reference found nothing" or "the reference cleared, core found nothing"
  end
  local d = diffBoards(mine, want)
  if d then return "board after the round: " .. d end
  if not got then return nil end
  if got.burns ~= expected.burns then return "burns " .. got.burns .. " vs " .. expected.burns end
  if got.chains ~= expected.chains then return "chains " .. got.chains .. " vs " .. expected.chains end
  local r = sameRuns(got.runs, expected.runs)
  if r then return r end
  if #got.cleared ~= #expected.cleared then return "#cleared " .. #got.cleared .. " vs " .. #expected.cleared end
  for i, c in ipairs(got.cleared) do
    local e = expected.cleared[i]
    if c.x ~= e.x or c.y ~= e.y or c.before ~= e.before or c.after ~= e.after or c.cause ~= e.cause then
      return string.format("cleared[%d]: core (%d,%d,%s) reference (%d,%d,%s)", i, c.x, c.y, c.cause, e.x, e.y, e.cause)
    end
  end
  return nil
end

context("core against the reference model", function()
  test("core.match finds the same runs as the brute-force matcher", function()
    prop.assert{
      name = "match", seed = 101, cases = CASES, gen = boardAndMins, shrink = shrinkBoardAndMins, show = showBoardAndMins,
      prop = function(v)
        local copy = board.copy(v.b)
        local got, want = match.find(v.b, v.mins), reference.match(v.b, v.mins)
        if not board.equals(copy, v.b) then return "match.find changed the board" end
        if got.count ~= want.count then return "count " .. got.count .. ", reference " .. want.count end
        for i in pairs(want.matched) do if not got.matched[i] then return "cell " .. i .. " not matched" end end
        return sameRuns(got.runs, want.runs)
      end,
    }
    assert_true(true)
  end)

  test("core.gravity moves the same cells as dropping one row at a time", function()
    prop.assert{
      name = "gravity", seed = 202, cases = CASES, gen = boardAndMins, shrink = shrinkBoardAndMins, show = showBoardAndMins,
      prop = function(v)
        local mine = board.copy(v.b)
        local moves = gravity.apply(mine)
        local want, wantMoves = reference.gravity(v.b)
        local d = diffBoards(mine, want)
        if d then return d end
        for _, m in ipairs(moves) do
          if m.to <= m.from then return "a move that does not go down" end
        end
        return sameMoves(moves, wantMoves)
      end,
    }
    assert_true(true)
  end)

  test("core.resolve.round does what its header says", function()
    prop.assert{
      name = "resolve", seed = 303, cases = CASES, gen = boardAndMins, shrink = shrinkBoardAndMins, show = showBoardAndMins,
      prop = function(v) return sameRound(v.b, v.mins) end,
    }
    assert_true(true)
  end)

  test("whole resolutions (round, gravity, round ...) agree to the end", function()
    prop.assert{
      name = "resolution", seed = 404, cases = math.floor(CASES / 3), gen = boardAndMins, shrink = shrinkBoardAndMins,
      show = showBoardAndMins,
      prop = function(v)
        local mine, want = board.copy(v.b), board.copy(v.b)
        for round = 1, 50 do
          local d = sameRound(mine, v.mins)
          if d then return "round " .. round .. ": " .. d end
          local result = resolve.round(mine, v.mins)
          want = reference.round(want, v.mins)
          if not result then return nil end
          gravity.apply(mine)
          want = reference.gravity(want)
          d = diffBoards(mine, want)
          if d then return "gravity after round " .. round .. ": " .. d end
        end
        return nil
      end,
    }
    assert_true(true)
  end)
end)
