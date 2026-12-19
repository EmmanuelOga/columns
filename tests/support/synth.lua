-- tests.support.synth: synthetic levels for the fuzzer: random maps (every cell kind, pinned
-- gems, selected gems, bombs, stays), tiny boards, odd minimum run lengths, fast timers and
-- short phases, so corners are reached quickly. A level is described by a spec (plain data, so
-- it can be printed in a reproduction) and built from it.
--
--   synth.spec(g)       -> spec
--   synth.build(spec)   -> a core.sim level
--   synth.opts(spec, seed) -> the opts for sim.new / game.session.new
--   synth.describe(spec) -> Lua source assigning the spec to the variable spec, its map in
--                           core.board.format's layout

local cell    = require("core.cell")
local board   = require("core.board")
local match   = require("core.match")
local gravity = require("core.gravity")
local gen     = require("tests.support.gen")
local show    = require("tests.support.show")

local synth = {}

-- a settled map with nothing to clear (like the real levels), in the bottom rows of a w x h board.
local function randomMap(g, w, h, mins)
  local b = board.new(w, h)
  local rows = g:int(0, math.max(0, h - 4))
  if rows == 0 then return nil end
  local holes = g:int(2, 4)
  for y = h - rows + 1, h do
    for x = 1, w do b[(y - 1) * w + x] = gen.cell(g, { holes = holes, colors = g:int(3, 6) }) end
  end
  -- nothing to clear: no burn gems, no runs; settled.
  for i = 1, w * h do if cell.kind(b[i]) == "burn" then b[i] = cell.HOLE end end
  for _ = 1, 20 do
    gravity.apply(b)
    local found = match.find(b, mins)
    if found.count == 0 then break end
    for i in pairs(found.matched) do b[i] = cell.obstacle() end
  end
  gravity.apply(b)
  if match.find(b, mins).count > 0 then return nil end
  local empty = true
  for i = 1, w * h do if b[i] ~= cell.HOLE then empty = false end end
  if empty then return nil end
  return b
end

function synth.spec(g)
  local tiny = g:oneIn(3)
  local w = tiny and g:int(1, 4) or g:int(3, 9)
  local h = tiny and g:int(3, 7) or g:int(6, 21)
  local mins = {}
  for _, d in ipairs{ "vert", "horz", "upDiag", "downDiag" } do
    mins[d] = g:oneIn(5) and false or g:pick{ 2, 3, 3, 3, 4 }
  end
  local spec = { w = w, h = h, mins = mins, timer = g:oneIn(2),
                 odds = { wild = g:pick{ 0, 4, 10 }, burn = g:pick{ 0, 6, 15 }, obstacle = g:pick{ 0, 10, 30 },
                          bomb = g:pick{ 0, 5, 12 }, stays = g:pick{ 0, 6, 15 }, colors = g:pick{ 3, 4, 6, 6 } },
                 config = { fallTicks = g:pick{ 1, 3, 10, 45 }, lockTicks = g:pick{ 0, 2, 10, 42 },
                            softLockTicks = g:pick{ 1, 6 }, clearTicks = g:pick{ 1, 2, 7, 30 },
                            settleTicks = g:pick{ 1, 3, 12 }, countdownStart = g:pick{ 60, 300, 1000 } } }
  if spec.timer then spec.countDownSpeed = g:pick{ 1, 5, 15 } end
  local b = (not g:oneIn(3)) and randomMap(g, w, h, mins) or nil
  if b then
    local map, legendSource = show.map(b)
    spec.map, spec.legendSource = map, legendSource
    spec.legend = synth.legend(legendSource)
  end
  local selected = false
  if b then for i = 1, w * h do if cell.selected(b[i]) then selected = true end end end
  spec.objective = selected and g:pick{ "selected", "never" } or g:pick{ "matches", "never" }
  spec.matchesNeeded = g:pick{ 10, 30, 100 }
  return spec
end

function synth.legend(source)
  return assert(loadstring("local cell = ...; return " .. source))(cell)
end

-- a real level's map, run lengths and timer with a generous piece generator (wilds, burn gems,
-- bombs, stays), so the special content of its map (boxed bombs, pinned gems, selected gems)
-- is reached far more often than with its own pieces.
function synth.variant(g, level, number)
  local b = board.parse(level.map or "|.........|", level.legend, 21)
  if not level.map then b = board.new(9, 21) end
  local map, legendSource = show.map(b)
  local selected = board.selectedCount(b) > 0
  local spec = { w = 9, h = 21, base = number, mins = level.mins, timer = level.timer, countDownSpeed = level.countDownSpeed,
                 map = map, legendSource = legendSource,
                 odds = { wild = g:pick{ 4, 8 }, burn = g:pick{ 5, 10 }, obstacle = 30, bomb = g:pick{ 4, 8 },
                          stays = g:pick{ 0, 10 }, colors = 6 },
                 objective = selected and "selected" or "matches", matchesNeeded = g:pick{ 50, 100 } }
  if not level.map then spec.map, spec.legendSource = nil, nil end
  spec.legend = spec.legendSource and synth.legend(spec.legendSource) or nil
  return spec
end

local function oneIn(ctx, n) return n > 0 and ctx.random(n) == 1 end

function synth.build(spec)
  local odds, colors = spec.odds, spec.odds.colors or 6
  local level = { mins = spec.mins, timer = spec.timer, countDownSpeed = spec.countDownSpeed,
                  map = spec.map, number = "synthetic",
                  legend = spec.legend or (spec.legendSource and synth.legend(spec.legendSource)) }
  level.newPiece = function(ctx)
    local piece = {}
    for i = 1, 3 do piece[i] = cell.normal{ color = (cell.color(ctx.cells[i]) - 1) % colors + 1 } end
    for i = 1, 3 do
      if oneIn(ctx, odds.wild) then piece[i] = cell.wild()
      elseif oneIn(ctx, odds.burn) then piece[i] = cell.burn()
      elseif oneIn(ctx, odds.obstacle) then piece[i] = cell.obstacle()
      else
        if oneIn(ctx, odds.bomb) then
          local dirs = "udlr1234"
          local k = ctx.random(8)
          piece[i] = cell.withBomb(piece[i], string.sub(dirs, k, k))
        end
        if oneIn(ctx, odds.stays) then piece[i] = cell.withStays(piece[i], ctx.random(3) + 1) end
      end
    end
    return piece
  end
  if spec.objective == "selected" then
    level.checkObjectives = function(view) return view.selectedCount == 0 end
  elseif spec.objective == "matches" then
    local needed = spec.matchesNeeded
    level.checkObjectives = function(view) return view.levelMatches >= needed end
  end
  return level
end

function synth.opts(spec, seed)
  return { seed = seed, w = spec.w, h = spec.h, config = spec.config }
end

function synth.describe(spec)
  local copy = {}
  for k, v in pairs(spec) do if k ~= "legend" and k ~= "map" and k ~= "legendSource" then copy[k] = v end end
  local text = "spec = " .. show.value(copy)
  if spec.map then
    text = text .. "\nspec.map = [[\n" .. spec.map .. "\n]]\nspec.legendSource = " .. string.format("%q", spec.legendSource)
  end
  return text
end

return synth
