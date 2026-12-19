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
      if n then ctxSeed, v = rng.int(ctxSeed, n) else ctxSeed, v = rng.float(ctxSeed) end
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

  test("levels cannot reach math.random", function()
    local env = loader.env()
    assert_nil(env.math.random)
    assert_nil(env.math.randomseed)
    assert_nil(env.love)
  end)

  test("chance runs only the first entry that hits", function()
    local draws = { 0.9, 0.05, 0.01 }
    local i = 0
    local ctx = { random = function(n) if n then return 2 end i = i + 1; return draws[i] end }
    local piece = { cell.wild(), cell.normal{ color = 1 }, cell.normal{ color = 2 } }
    local hits = {}
    loader.chance(ctx, piece, {
      0.5, "normal", function(k) hits[#hits + 1] = "a" .. k end,
      0.1, "normal", function(k) hits[#hits + 1] = "b" .. k end,
      0.1, "any",    function(k) hits[#hits + 1] = "c" .. k end,
    })
    assert_equal(table.concat(hits, ","), "b2")
  end)
end)
