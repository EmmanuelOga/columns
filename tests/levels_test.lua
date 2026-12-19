-- Every level file, loaded the way the game loads it (through game.levelLoader's sandbox),
-- but read with io and loadstring so love.filesystem is not needed.
local loader = require("game.levelLoader")
local sim    = require("core.sim")
local cell   = require("core.cell")
local board  = require("core.board")

local NUMBERS = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, "endless" }

local function load(number)
  local path = loader.path(number)
  local f = assert(io.open(path, "r"))
  local source = f:read("*a")
  f:close()
  return loader.compile(assert(loadstring(source, "@" .. path)))
end

-- the pieces newPiece makes for a given seed, through the sim's own generator.
local function pieces(level, seed, count)
  local s = sim.new(level, { seed = seed, w = 9, h = 21 })
  local out = { s.piece.cells, s.next }
  local ctxSeed = s.seed
  -- keep drawing the way the sim does, with a ctx built on the same generator.
  local rng = require("core.rng")
  for i = 3, count do
    local cells = {}
    for k = 1, 3 do
      local color
      ctxSeed, color = rng.int(ctxSeed, 6)
      cells[k] = cell.normal{ color = color }
    end
    local ctx = { index = i, cells = cells, random = function(n)
      local v
      ctxSeed, v = rng.int(ctxSeed, n)
      return v
    end }
    out[#out + 1] = level.newPiece and level.newPiece(ctx) or ctx.cells
  end
  return out
end

local function freshView(state)
  local s = state.score
  return { levelMatches = s.levelMatches, matches = s.matches, score = s.score,
           pieces = state.pieces, selectedCount = board.selectedCount(state.board),
           board = board.copy(state.board) }
end

context("levels", function()
  for _, number in ipairs(NUMBERS) do
    context(tostring(number), function()
      test("loads and has its presentation fields", function()
        local level = load(number)
        assert_type(level, "table")
        assert_equal(level.number, number)
        assert_type(level.name, "string")
        assert_type(level.message, "string")
        assert_type(level.music, "string")
        assert_type(level.background, "string")
        assert_type(level.mins, "table")
      end)

      test("its map parses to a 9 wide board and sim.new accepts it", function()
        local level = load(number)
        if level.map then
          local b = board.parse(level.map, level.legend, 21)
          assert_equal(b.w, 9)
        end
        local s = sim.new(level, { seed = 7, w = 9, h = 21 })
        assert_equal(s.board.w, 9)
        assert_equal(s.board.h, 21)
      end)

      test("newPiece gives three cells for 200 pieces, the same for the same seed", function()
        local level = load(number)
        local a, b = pieces(level, 42, 200), pieces(level, 42, 200)
        assert_equal(#a, 200)
        for i = 1, 200 do
          for k = 1, 3 do
            assert_type(a[i][k], "number")
            assert_not_equal(cell.kind(a[i][k]), "invalid")
            assert_equal(a[i][k], b[i][k])
          end
        end
      end)

      test("checkObjectives returns a boolean for a fresh state", function()
        local level = load(number)
        local s = sim.new(level, { seed = 3, w = 9, h = 21 })
        if level.checkObjectives then
          assert_type(level.checkObjectives(freshView(s)), "boolean")
          assert_false(level.checkObjectives(freshView(s)))
        end
      end)

      test("runs 600 ticks with no input", function()
        local level = load(number)
        local s = sim.new(level, { seed = 5, w = 9, h = 21 })
        for _ = 1, 600 do sim.step(s) end
        assert_greater_than(s.tick, 0)
      end)

      test("runs 600 ticks of hard drops into a clear without error", function()
        local level = load(number)
        local s = sim.new(level, { seed = 11, w = 9, h = 21 })
        for t = 1, 600 do
          sim.step(s, { hardDrop = t % 5 == 0, left = t % 7 == 0, right = t % 11 == 0 })
        end
        assert_greater_than(s.tick, 0)
      end)
    end)
  end

  -- core.sim applies no gravity and no clear to a level map: a map with a floating gem, a run
  -- or a burn gem would be on the board while the first piece falls (tests/support/invariants.lua
  -- requires a settled board with nothing to clear whenever a piece spawns).
  test("every level map is settled and has nothing to clear", function()
    local gravity, match = require("core.gravity"), require("core.match")
    for _, number in ipairs(NUMBERS) do
      local level = load(number)
      if level.map then
        local b = board.parse(level.map, level.legend, 21)
        local moved = gravity.apply(board.copy(b))
        assert_equal(#moved, 0)
        assert_equal(match.find(b, level.mins).count, 0)
        for i = 1, b.w * b.h do assert_not_equal(cell.kind(b[i]), "burn") end
      end
    end
  end)

  test("levels cannot reach math.random", function()
    local env = loader.env()
    assert_nil(env.math.random)
    assert_nil(env.math.randomseed)
    assert_nil(env.love)
  end)

  test("chance runs only the first entry that hits", function()
    local draws, asked = { 2, 1, 1 }, {}
    local ctx = { random = function(n) asked[#asked + 1] = n; return table.remove(draws, 1) end }
    local piece = { cell.wild(), cell.normal{ color = 1 }, cell.normal{ color = 2 } }
    local hits = {}
    loader.chance(ctx, piece, {
      "1 in 2",  "normal", function(k) hits[#hits + 1] = "a" .. k end,
      "1 in 10", "normal", function(k) hits[#hits + 1] = "b" .. k end,
      "1 in 10", "any",    function(k) hits[#hits + 1] = "c" .. k end,
    })
    assert_equal(table.concat(hits, ","), "b2")
    assert_equal(table.concat(asked, ","), "2,10")
  end)

  test("odds are integers: 'n in m' hits when random(m) <= n; anything else is an error", function()
    local function hits(odds, draw)
      local hit = false
      loader.chance({ random = function() return draw end }, { cell.normal{ color = 1 } }, { odds, "any", function() hit = true end })
      return hit
    end
    assert_true(hits("1 in 10", 1))
    assert_false(hits("1 in 10", 2))
    assert_true(hits("3 in 4", 3))
    assert_false(hits("3 in 4", 4))
    for _, bad in ipairs{ 0.1, "1/10", "0 in 3", "4 in 3", "1 in" } do
      assert_error(function() hits(bad, 1) end)
    end
  end)

  -- The level files used chance(ctx, piece, { 1/10, ... }) with ctx.random() < p, a float. The
  -- integer odds take the same draw and must decide the same for every generator state, so every
  -- level deals exactly the pieces it dealt before. Checked on the states where the decision
  -- flips (the only places a float could round differently) and on random ones.
  test("integer odds decide exactly as the old float comparison did", function()
    local rng = require("core.rng")
    local M = 2147483647
    -- the state before s (s = rng.next(prev)): s times the inverse of 48271, mod M, exactly
    local function prev(s)
      local inv = 1899818559
      local hi, lo = (inv - inv % 65536) / 65536, inv % 65536
      return ((s * hi % M) * 65536 + s * lo) % M
    end
    local checked = 0
    for _, m in ipairs{ 2, 3, 6, 10, 15, 50, 100 } do
      for n = 1, math.min(m, 3) do
        local edge = math.floor(n * (M - 1) / m) + 1 -- s - 1 around n / m of the range
        local states = {}
        for d = -3, 3 do states[#states + 1] = edge + d end
        local g = rng.seed(m * 7 + n)
        for _ = 1, 300 do g = rng.next(g); states[#states + 1] = g end
        for _, s in ipairs(states) do
          if s >= 1 and s < M then
            local p = prev(s)
            assert_equal(rng.next(p), s)
            local _, x = rng.float(p)
            local _, k = rng.int(p, m)
            assert_equal(x < n / m, k <= n)
            checked = checked + 1
          end
        end
      end
    end
    assert_greater_than(checked, 4000)
  end)
end)
