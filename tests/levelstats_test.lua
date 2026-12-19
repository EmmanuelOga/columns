-- The level audit's instruments (tools/levelstats.lua, tools/levelstats/): the players are
-- deterministic and see what the game does, the measurements add up on small synthetic data,
-- the checks read goals and maps, the search finds a short line. Kept small: a few short games.

local cell      = require("core.cell")
local board     = require("core.board")
local match     = require("core.match")
local resolve   = require("core.resolve")
local gravity   = require("core.gravity")
local prop      = require("tests.support.prop")
local players   = require("tools.levelstats.players")
local play      = require("tools.levelstats.play")
local aggregate = require("tools.levelstats.aggregate")
local checks    = require("tools.levelstats.checks")
local search    = require("tools.levelstats.search")

local MINS = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }

-- a tiny level: 12 gems to clear, plain pieces
local tiny = { mins = MINS, checkObjectives = function(v) return v.levelMatches >= 12 end }

context("tools.levelstats: players and games", function()
  test("every player is deterministic for a seed", function()
    for _, name in ipairs(players.NAMES) do
      local a = play.game(tiny, { seed = 5, player = name, maxPieces = 60 })
      local b = play.game(tiny, { seed = 5, player = name, maxPieces = 60 })
      assert_equal(a.ticks, b.ticks)
      assert_equal(a.pieces, b.pieces)
      assert_equal(a.score, b.score)
      assert_true(board.equals(a.board, b.board))
    end
  end)

  test("the planner wins the tiny level, in fewer pieces than random play", function()
    local p = play.game(tiny, { seed = 3, player = "planner", maxPieces = 200 })
    local r = play.game(tiny, { seed = 3, player = "random", maxPieces = 200 })
    assert_true(p.won)
    assert_true(not r.won or r.pieces >= p.pieces)
  end)

  test("a resting place under an overhang is reachable by sliding, as in the game", function()
    local b = board.parse([[
      | . . . |
      | . . . |
      | . . . |
      | F F . |
      | . . . |
      | . . . |
      | . . . |
    ]])
    local rests = players.reachable(b, 1, 1)
    local under = false
    for _, r in ipairs(rests) do if r.x == 1 and r.y == 5 then under = true end end
    assert_true(under)
  end)

  test("runAt finds exactly the runs core.match finds through a cell", function()
    assert_nil(prop.check{
      name = "runAt agrees with core.match", cases = 150,
      gen = function(g)
        local b = board.new(5, 5)
        for i = 1, 25 do
          local r = g:int(1, 10)
          b[i] = r <= 6 and cell.normal{ color = g:int(1, 3) } or r == 7 and cell.wild() or r == 8 and cell.wall() or cell.HOLE
        end
        return { b = b, x = g:int(1, 5), y = g:int(1, 5) }
      end,
      prop = function(v)
        local found = match.find(v.b, MINS)
        local expected = found.matched[board.index(v.b, v.x, v.y)] == true
        if players.runAt(v.b, MINS, v.x, v.y) ~= expected then return "runAt says " .. tostring(not expected) end
      end,
    })
  end)

  test("place resolves like core.resolve and core.gravity", function()
    local b = board.parse([[
      | . . . . . |
      | . . . . . |
      | . . . . . |
      | 1 1 . 2 2 |
    ]])
    local p = cell.normal{ color = 2 }
    local one = cell.normal{ color = 1 }
    local nb, o = players.place(b, MINS, 3, 2, { p, p, one })
    local ref = board.copy(b)
    for i = 1, 3 do board.set(ref, 3, 1 + i, ({ p, p, one })[i]) end
    local cells = 0
    while true do
      local r = resolve.round(ref, MINS)
      if not r then break end
      cells = cells + #r.cleared - r.burns
      gravity.apply(ref)
    end
    assert_true(board.equals(nb, ref))
    assert_equal(o.cells, cells)
    assert_equal(o.rounds, 2) -- 1 1 1 clears, then the 2 2 2 row the fall makes
  end)
end)

context("tools.levelstats: measurements", function()
  local function s(seed, won, pieces)
    return { seed = seed, won = won, lost = 1 - won, timeout = 0, floorLoss = 0, pieces = pieces, ticks = pieces * 60,
             rewinds = 0, rewoundTicks = 0, floorRises = 0, score = 0, comboScore = 1, cellScore = 3, multiScore = 0,
             finalProgress = 1, locks = pieces, clearingLocks = 1, cells = pieces, casc1 = 1, casc2 = 0, casc3 = 0,
             maxRounds = 1, nearDeath = 0, meaningful = pieces, stackSum = pieces, longestStall = 2,
             at25 = 1, at50 = 2, at75 = 3, at100 = pieces, sp_wildSeen = 2,
             cascadeLocks = 0, maxChain = 1, cascadeScore = 0 }
  end

  test("win rate, medians and shares", function()
    local m = aggregate.combine{ s(1, 1, 10), s(2, 1, 20), s(3, 1, 30), s(4, 0, 99) }
    assert_equal(m.n, 4)
    assert_equal(m.win, 0.75)
    assert_equal(m.piecesMed, 20)
    assert_equal(m.piecesP25, 15)
    assert_equal(m.comboShare, 0.25)
    assert_equal(m.cellsPerPiece, 1)
    assert_equal(m.special.wildSeen, 2)
  end)

  test("luck: all of the variation from the player when every seed plays alike", function()
    local by = { a = { s(1, 1, 10), s(2, 1, 10) }, b = { s(1, 1, 40), s(2, 1, 40) } }
    local l = aggregate.luck(by, 100)
    assert_equal(l.n, 2)
    assert_true(math.abs(l.player - 1) < 1e-9)
    assert_true(math.abs(l.seed) < 1e-9)
    local by2 = { a = { s(1, 1, 10), s(2, 1, 40) }, b = { s(1, 1, 10), s(2, 1, 40) } }
    local l2 = aggregate.luck(by2, 100)
    assert_true(math.abs(l2.seed - 1) < 1e-9)
  end)

  test("a game's summary counts its pieces and progress", function()
    local rec = play.game(tiny, { seed = 2, player = "greedy", maxPieces = 100 })
    local sm = aggregate.summary(rec)
    assert_equal(sm.won, 1)
    assert_equal(sm.locks, rec.pieces)
    assert_true(sm.cells >= 12)
    assert_true(sm.at100 >= 1 and sm.at50 <= sm.at100)
  end)
end)

context("tools.levelstats: checks and search", function()
  local puzzle = {
    message = "Complete 10 matches.",
    mins = MINS,
    map = [[
      | . . . . . . . . . |
      | . . . . . . . . A |
    ]],
    legend = { A = cell.normal{ color = 1, selected = true }, Z = cell.wall() },
    newPiece = function(ctx) return { cell.normal{ color = 1 }, cell.normal{ color = 1 }, cell.normal{ color = 2 } } end,
    checkObjectives = function(v) return v.selectedCount == 0 end,
  }

  test("the goal comes from checkObjectives; the message and legend are checked", function()
    local r = checks.run(puzzle, 0)
    assert_true(r.goal.selected)
    assert_nil(r.goal.matches)
    assert_equal(r.legend[1], "Z")
    assert_equal(r.selected.count, 1)
    assert_true(#r.message.problems >= 1) -- selected gems are required, the message does not say
  end)

  test("goals in gems", function()
    local g = play.goal({ checkObjectives = function(v) return v.levelMatches >= 37 end })
    assert_equal(g.matches, 37)
  end)

  test("the search finds a one-piece line and the game confirms it", function()
    local r = search.solve(puzzle, { seed = 1, beam = 5, maxPieces = 5 })
    assert_true(r.won)
    assert_equal(r.pieces, 1)
    local v = search.verify(puzzle, 1, r.line)
    assert_true(v.won)
  end)
end)
