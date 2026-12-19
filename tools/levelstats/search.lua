-- tools.levelstats.search: is a level's objective reachable? A beam search over the pieces a seed
-- deals (they do not depend on where pieces go, so this is what a person with unlimited rewind
-- can explore), placing each piece at every resting place it can reach in every rotation.
--
--   search.solve(level, o) -> result
--     o = { seed = n, beam = width (default 60), maxPieces = n (default 300) }
--     result = { won = bool, pieces = n, line = { { x, y, r }, ... } (one per piece), explored,
--                best = { progress, pieces } (the furthest it got when not won) }
--   search.verify(level, seed, line) -> record of tools.levelstats.play.game, the line played
--     through core.sim with the same per-tick inputs as the players (so a line that only works
--     in the search's model shows up as not won)
--
-- Model: the search applies placements and every resolve round to the board directly (the
-- rules of core.resolve and core.gravity, the same functions), but not the timer: on a timer
-- level a line it finds must still be checked with verify (which plays the real clock at the
-- players' pace).

local players = require("tools.levelstats.players")
local checks  = require("tools.levelstats.checks")
local play    = require("tools.levelstats.play")
local sim     = require("core.sim")

local search = {}

local function hash(b)
  local h1, h2 = 0, 0
  for i = 1, b.w * b.h do
    local c = b[i]
    h1 = (h1 * 31 + c) % 2147483647
    h2 = (h2 * 37 + c + i) % 1000000007
  end
  return h1 .. ":" .. h2
end

function search.solve(level, o)
  local beamWidth, maxPieces = o.beam or 60, o.maxPieces or 300
  local state = sim.new(level, { seed = o.seed })
  local goal = play.goal(level, state.board.w, state.board.h)
  local dealt = checks.deal(level, o.seed, maxPieces + 2)
  local mins = level.mins
  local sel0 = play.selectedStays(state.board)

  local function progress(n)
    local parts, k = 0, 0
    if goal.matches then parts = parts + math.min(1, n.matches / goal.matches); k = k + 1 end
    if goal.selected and sel0 > 0 then parts = parts + (sel0 - n.sel) / sel0; k = k + 1 end
    return k > 0 and parts / k or 0
  end
  local function done(n)
    if goal.never then return false end
    return (not goal.matches or n.matches >= goal.matches) and (not goal.selected or n.sel == 0)
  end

  local beam = { { board = state.board, spawnX = state.spawnX, matches = 0, sel = sel0, line = nil } }
  local explored = 0
  local best = { progress = 0, pieces = 0 }
  for index = 1, maxPieces do
    local cells = dealt[index]
    local children, seen = {}, {}
    for _, node in ipairs(beam) do
      local opts = players.options(node.board, mins, node.spawnX, 1, cells, index == 1)
      for _, op in ipairs(opts) do
        explored = explored + 1
        local s = players.summary(op.board, mins)
        if s.maxDepth >= 3 then
          local child = { board = op.board, spawnX = op.x, matches = node.matches + op.o.cells,
                          sel = s.sel, line = { x = op.x, y = op.y, r = op.r, prev = node.line } }
          child.progress = progress(child)
          if done(child) then
            local line, l = {}, child.line
            while l do table.insert(line, 1, { x = l.x, y = l.y, r = l.r }); l = l.prev end
            return { won = true, pieces = index, line = line, explored = explored }
          end
          -- progress first, then the planner's view of the board
          child.value = child.progress * 100000 + 10 * op.o.cells + (-6 * s.danger + 3 * s.pairs - s.gems
                        - 4 * s.buried + 10 * s.near - 40 * s.need + s.depthSum)
          local k = hash(op.board)
          if not seen[k] or seen[k].value < child.value then
            if not seen[k] then children[#children + 1] = child end
            seen[k] = child
          end
        end
      end
    end
    if #children == 0 then return { won = false, pieces = index, explored = explored, best = best, dead = true } end
    local unique = {}
    for _, c in pairs(seen) do unique[#unique + 1] = c end
    table.sort(unique, function(a, b) return a.value > b.value end)
    beam = {}
    for i = 1, math.min(beamWidth, #unique) do beam[i] = unique[i] end
    if beam[1].progress > best.progress then best = { progress = beam[1].progress, pieces = index, board = beam[1].board } end
  end
  return { won = false, pieces = maxPieces, explored = explored, best = best }
end

function search.verify(level, seed, line, pace)
  return play.game(level, { seed = seed, player = "script", script = line, pace = pace or 40,
                            maxPieces = #line + 5 })
end

return search
