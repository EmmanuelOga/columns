local cell  = require("core.cell")
local board = require("core.board")
local sim   = require("core.sim")
local U     = require("tests.core.util")

local n = U.n
local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }

-- small numbers so the tests can count ticks.
local CONFIG = { fallTicks = 10, lockTicks = 5, softLockTicks = 2, clearTicks = 4, settleTicks = 2, countdownStart = 100 }
local SLOW   = { fallTicks = 100000, lockTicks = 100000, softLockTicks = 2, clearTicks = 4, settleTicks = 2, countdownStart = 100 }

-- a level whose pieces are always the given cells, top to bottom.
local function level(cells, more)
  local l = {
    mins = ALL3,
    timer = false,
    newPiece = function() return { cells[1], cells[2], cells[3] } end,
  }
  for k, v in pairs(more or {}) do l[k] = v end
  return l
end

local function new(lvl, config, w, h)
  return sim.new(lvl, { seed = 1, w = w or 5, h = h or 8, config = config or CONFIG })
end

local function steps(state, count, input)
  local last
  for _ = 1, count do last = sim.step(state, input) end
  return last
end

-- step with no input until the predicate holds; fails after max ticks.
local function stepUntil(state, predicate, max)
  for _ = 1, max or 1000 do
    if predicate(state) then return true end
    sim.step(state)
  end
  return predicate(state)
end

local function falling(state) return state.phase == "falling" end

context("core.sim", function()
  context("a new game", function()
    test("starts falling from the top middle with a piece and a next piece", function()
      local s = new(level{ n(1), n(2), n(3) })
      assert_equal(s.tick, 0)
      assert_equal(s.phase, "falling")
      assert_equal(s.pieces, 1)
      assert_equal(s.piece.x, 3)
      assert_equal(s.piece.y, 1)
      assert_equal(s.piece.cells[1], n(1))
      assert_equal(s.piece.cells[2], n(2))
      assert_equal(s.piece.cells[3], n(3))
      assert_equal(s.next[1], n(1))
      assert_equal(s.board.w, 5)
      assert_equal(s.board.h, 8)
      assert_equal(s.score.score, 0)
      assert_nil(s.countdown)
    end)

    test("defaults to a 9 x 21 board and 60 Hz timings", function()
      local s = sim.new(level{ n(1), n(2), n(3) }, {})
      assert_equal(s.board.w, 9)
      assert_equal(s.board.h, 21)
      assert_equal(s.piece.x, 5)
      assert_equal(sim.defaults.fallTicks, 45)
      assert_equal(sim.defaults.lockTicks, 42)
      assert_equal(sim.defaults.countdownStart, 6600)
    end)

    test("takes its board from the level map, placed on the floor", function()
      local s = new(level({ n(1), n(2), n(3) }, { map = "| 4 . . . A |", legend = { A = cell.wall() } }))
      assert_equal(board.get(s.board, 1, 8), n(4))
      assert_equal(board.get(s.board, 5, 8), cell.wall())
      assert_equal(board.get(s.board, 1, 7), cell.HOLE)
    end)

    test("the default piece is three gems drawn from the seed", function()
      local a = sim.new({ mins = ALL3 }, { seed = 5 })
      local b = sim.new({ mins = ALL3 }, { seed = 5 })
      for i = 1, 3 do
        assert_equal(cell.kind(a.piece.cells[i]), "normal")
        assert_equal(a.piece.cells[i], b.piece.cells[i])
        assert_equal(a.next[i], b.next[i])
      end
    end)

    test("newPiece gets the piece number, the drawn cells and the generator", function()
      local seen = {}
      local lvl = { mins = ALL3, newPiece = function(ctx)
        seen[#seen + 1] = ctx.index
        assert_equal(#ctx.cells, 3)
        local k = ctx.random(4)
        assert_true(k >= 1 and k <= 4 and k == math.floor(k))
        assert_error(function() return ctx.random() end) -- no float form
        if ctx.index == 1 then return { cell.wild(), ctx.cells[2], ctx.cells[3] } end
        return ctx.cells
      end }
      local s = sim.new(lvl, { seed = 3 })
      assert_equal(seen[1], 1)
      assert_equal(seen[2], 2)
      assert_equal(s.piece.cells[1], cell.wild())
      assert_not_equal(s.next[1], cell.wild())
    end)
  end)

  context("falling", function()
    test("one row every fallTicks", function()
      local s = new(level{ n(1), n(2), n(3) })
      steps(s, 9)
      assert_equal(s.piece.y, 1)
      local events = sim.step(s)
      assert_equal(s.piece.y, 2)
      assert_equal(s.tick, 10)
      local moved = U.hasEvent(events, "moved")
      assert_equal(moved.dy, 1)
      assert_equal(moved.cause, "fall")
      steps(s, 10)
      assert_equal(s.piece.y, 3)
    end)

    test("sideways moves stop at the walls of the board", function()
      local s = new(level{ n(1), n(2), n(3) }, SLOW)
      sim.step(s, { left = true })
      assert_equal(s.piece.x, 2)
      steps(s, 3, { left = true })
      assert_equal(s.piece.x, 1)
      steps(s, 10, { right = true })
      assert_equal(s.piece.x, 5)
      sim.step(s)
      assert_equal(s.piece.x, 5) -- no input, no movement
    end)

    test("sideways moves are blocked by gems, except along the top row", function()
      local lvl = level({ n(1), n(2), n(3) }, { map = [[
        | . F . . . |
        | . F . . . |
        | . F . . . |
        | . F . . . |
        | . F . . . |
      ]] })
      local s = new(lvl, SLOW)                 -- column 2 is a wall from row 4 down
      steps(s, 2, { softDrop = true })         -- piece now covers rows 3..5
      assert_equal(s.piece.y, 3)
      sim.step(s, { left = true })
      assert_equal(s.piece.x, 3)

      local top = new(lvl, SLOW)               -- at y == 1 the piece covers rows 1..3: free anyway
      steps(top, 2, { left = true })
      assert_equal(top.piece.x, 1)

      local full = new(level({ n(1), n(2), n(3) }, { map = [[
        | . F . . . |
        | . F . . . |
        | . F . . . |
        | . F . . . |
        | . F . . . |
        | . F . . . |
        | . F . . . |
        | . F . . . |
      ]] }), SLOW)                             -- column 2 is a wall all the way up
      sim.step(full, { left = true })
      assert_equal(full.piece.x, 2)            -- the top row slides over anything
    end)

    test("rotation cycles the three gems", function()
      local s = new(level{ n(1), n(2), n(3) }, SLOW)
      local events = sim.step(s, { rotateUp = true })
      assert_equal(s.piece.cells[1], n(2))
      assert_equal(s.piece.cells[2], n(3))
      assert_equal(s.piece.cells[3], n(1))
      assert_equal(U.hasEvent(events, "rotated").dir, "up")
      sim.step(s, { rotateDown = true })
      assert_equal(s.piece.cells[1], n(1))
      sim.step(s, { rotateDown = true })
      assert_equal(s.piece.cells[1], n(3))
      assert_equal(s.piece.cells[2], n(1))
      assert_equal(s.piece.cells[3], n(2))
    end)

    test("a soft drop moves one row and scores one point", function()
      local s = new(level{ n(1), n(2), n(3) }, SLOW)
      sim.step(s, { softDrop = true })
      assert_equal(s.piece.y, 2)
      assert_equal(s.score.score, 1)
      steps(s, 4, { softDrop = true })
      assert_equal(s.piece.y, 6)               -- rows 6..8: on the floor
      assert_equal(s.score.score, 5)
      sim.step(s, { softDrop = true })
      assert_equal(s.piece.y, 6)
      assert_equal(s.score.score, 5)
    end)
  end)

  context("locking", function()
    test("a resting piece locks after lockTicks and the next one spawns in the same column", function()
      local s = new(level{ n(1), n(2), n(3) })
      steps(s, 2, { left = true })
      assert_true(stepUntil(s, function(st) return st.pieces == 2 end, 200))
      assert_equal(board.get(s.board, 1, 6), n(1))
      assert_equal(board.get(s.board, 1, 7), n(2))
      assert_equal(board.get(s.board, 1, 8), n(3))
      assert_equal(s.phase, "falling")
      assert_equal(s.piece.x, 1)
      assert_equal(s.piece.y, 1)
      assert_equal(s.score.score, 0)
    end)

    test("it does not lock while it can still fall", function()
      local s = new(level{ n(1), n(2), n(3) })
      steps(s, 49)                             -- 4 rows down, one tick short of the fifth
      assert_equal(s.piece.y, 5)
      assert_equal(s.pieces, 1)
    end)

    test("it rests for more than lockTicks before locking", function()
      local s = new(level{ n(1), n(2), n(3) }, { fallTicks = 100000, lockTicks = 5, softLockTicks = 2, clearTicks = 4, settleTicks = 2 })
      steps(s, 5, { softDrop = true })         -- on the floor after 5 ticks
      assert_equal(s.piece.y, 6)
      -- NOTE(impl): was steps(s, 5). Step 7 runs after the soft drop, so tick 5 (which landed
      -- it) already counts rest 1; ticks 6..9 make 2..5, not more than lockTicks yet.
      steps(s, 4)
      assert_equal(s.pieces, 1)
      sim.step(s)                              -- 6 > 5
      assert_equal(s.pieces, 2)
    end)

    test("a hard drop locks on the same tick and scores the board height", function()
      local s = new(level{ n(1), n(2), n(3) })
      local events = sim.step(s, { hardDrop = true })
      assert_equal(s.tick, 1)
      assert_equal(board.get(s.board, 3, 6), n(1))
      assert_equal(board.get(s.board, 3, 7), n(2))
      assert_equal(board.get(s.board, 3, 8), n(3))
      assert_equal(s.score.score, 8)
      assert_equal(s.pieces, 2)
      assert_equal(s.piece.y, 1)
      local locked = U.hasEvent(events, "locked")
      assert_equal(locked.x, 3)
      assert_equal(locked.y, 6)
      assert_true(locked.hard)
      assert_not_nil(U.hasEvent(events, "spawned"))
    end)

    test("pieces stack", function()
      local s = new(level{ n(1), n(2), n(3) })
      sim.step(s, { hardDrop = true })
      sim.step(s, { hardDrop = true })
      assert_equal(board.get(s.board, 3, 3), n(1))
      assert_equal(board.get(s.board, 3, 5), n(3))
      assert_equal(board.get(s.board, 3, 6), n(1))
      assert_equal(s.pieces, 3)
    end)
  end)

  context("clearing", function()
    -- The piece (2, 3, 1) lands in column 3: its bottom gem completes the run on the floor.
    local function runLevel(more)
      local l = level({ n(2), n(3), n(1) }, { map = "| 1 1 . . . |" })
      for k, v in pairs(more or {}) do l[k] = v end
      return l
    end

    test("the run clears at once, the rest falls after the clearing phase", function()
      local s = new(runLevel())
      local events = sim.step(s, { hardDrop = true })

      assert_equal(s.phase, "clearing")
      assert_nil(s.piece)
      assert_equal(s.pieces, 1)
      assert_nil(U.diff(s.board, U.parse([[
        | . . 2 . . |
        | . . 3 . . |
        | . . . . . |
      ]], nil, 8)))
      local cleared = U.hasEvent(events, "cleared")
      assert_equal(cleared.round, 1)
      assert_equal(#cleared.result.cleared, 3)
      assert_equal(s.score.score, 8 + 78)
      assert_equal(s.score.levelMatches, 3)

      steps(s, 3)
      assert_equal(s.phase, "clearing")        -- clearTicks = 4
      events = sim.step(s)
      assert_equal(s.phase, "settling")
      assert_equal(#U.hasEvent(events, "fell").moves, 2)
      assert_nil(U.diff(s.board, U.parse([[
        | . . 2 . . |
        | . . 3 . . |
      ]], nil, 8)))

      assert_true(stepUntil(s, falling, 10))
      assert_equal(s.pieces, 2)
      assert_equal(s.piece.x, 3)
      assert_equal(s.tick, 1 + 4 + 2)          -- lock tick, clearTicks, settleTicks
    end)

    test("input is ignored while the board resolves", function()
      local s = new(runLevel())
      sim.step(s, { hardDrop = true })
      local before = board.copy(s.board)
      sim.step(s, { left = true, hardDrop = true, rotateUp = true })
      assert_equal(s.phase, "clearing")
      assert_nil(U.diff(s.board, before))
    end)

    test("a cascade: the second round comes from what fell", function()
      local lvl = level({ n(4), n(5), n(1) }, { map = [[
        | 2 . . . . |
        | 1 1 . . . |
        | 2 3 6 . . |
        | 2 4 5 . . |
      ]] })
      local s = new(lvl)
      local rounds = {}
      local function collect(events)
        for _, e in ipairs(events) do if e.type == "cleared" then rounds[#rounds + 1] = e.round end end
      end
      collect(sim.step(s, { hardDrop = true }))
      for _ = 1, 100 do
        if s.phase == "falling" then break end
        collect(sim.step(s))
      end

      assert_equal(s.phase, "falling")
      assert_equal(#rounds, 2)
      assert_equal(rounds[1], 1)
      assert_equal(rounds[2], 2)
      assert_nil(U.diff(s.board, U.parse([[
        | . . 4 . . |
        | . . 5 . . |
        | . 3 6 . . |
        | . 4 5 . . |
      ]], nil, 8)))
      -- hard drop 8; round 1: 39 + 1 * 39; round 2: 39 + 2 * 39
      assert_equal(s.score.score, 8 + 78 + 117)
      assert_equal(s.score.levelMatches, 6)
      assert_equal(s.score.combo, 2)

      sim.step(s, { hardDrop = true })         -- the next lock files the combo
      assert_equal(s.score.combo, 0)
      assert_equal(s.score.combos[2], 1)
    end)

    test("the level is won when its objectives hold after resolving", function()
      local seenView
      local s = new(runLevel{ checkObjectives = function(view)
        seenView = view
        return view.levelMatches >= 3
      end })
      sim.step(s, { hardDrop = true })
      assert_equal(s.phase, "clearing")
      local won
      for _ = 1, 20 do
        local events = sim.step(s)
        won = won or U.hasEvent(events, "won")
        if s.phase == "won" then break end
      end
      assert_equal(s.phase, "won")
      assert_not_nil(won)
      assert_nil(s.piece)
      assert_equal(seenView.levelMatches, 3)
      assert_equal(seenView.selectedCount, 0)
      assert_equal(seenView.pieces, 1)
      assert_not_nil(seenView.board)

      local tick = s.tick
      assert_equal(#sim.step(s, { hardDrop = true }), 0)
      assert_equal(s.tick, tick)               -- final phases do not advance
    end)

    test("objectives are also checked when nothing clears", function()
      local s = new(level({ n(1), n(2), n(3) }, { checkObjectives = function(view) return view.pieces >= 1 end }))
      sim.step(s, { hardDrop = true })
      assert_equal(s.phase, "won")
    end)
  end)

  context("game over", function()
    test("a piece that cannot be placed ends the game", function()
      local lvl = level({ n(1), n(2), n(3) }, { map = [[
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
      ]] })                                    -- column 3 is a wall from row 2 down
      local s = new(lvl)
      local over
      for _ = 1, 200 do
        local events = sim.step(s)
        over = over or U.hasEvent(events, "over")
        if s.phase == "over" then break end
      end
      assert_equal(s.phase, "over")
      assert_equal(over.reason, "lock")
      assert_equal(board.get(s.board, 3, 1), cell.HOLE) -- nothing was written
      local tick = s.tick
      assert_equal(#sim.step(s, { left = true }), 0)
      assert_equal(s.tick, tick)
    end)

    test("sliding along the top row can still save it", function()
      local lvl = level({ n(1), n(2), n(3) }, { map = [[
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
        | . . F . . |
      ]] })
      local s = new(lvl)
      sim.step(s, { left = true })
      assert_equal(s.piece.x, 2)
      sim.step(s, { hardDrop = true })
      assert_equal(s.phase, "falling")
      assert_equal(board.get(s.board, 2, 8), n(3))
    end)
  end)

  context("timer levels", function()
    local function timed(more)
      local l = level({ n(1), n(2), n(3) }, { timer = true, countDownSpeed = 10, map = "| 4 . . . . |" })
      for k, v in pairs(more or {}) do l[k] = v end
      return l
    end

    test("the countdown runs while a piece falls", function()
      local s = new(timed(), SLOW)
      assert_equal(s.countdown, 100)
      steps(s, 3)
      assert_equal(s.countdown, 70)
    end)

    test("at zero the floor rises, everything moves up and the countdown restarts", function()
      local s = new(timed(), SLOW)
      steps(s, 3, { softDrop = true })         -- piece at y = 4
      steps(s, 6)
      assert_equal(board.get(s.board, 1, 8), n(4))
      local events = sim.step(s)               -- 10th tick: 100 - 10 * 10 = 0
      assert_not_nil(U.hasEvent(events, "floorRose"))
      assert_equal(s.countdown, 100)
      assert_equal(board.get(s.board, 1, 7), n(4))
      for x = 1, 5 do assert_equal(board.get(s.board, x, 8), cell.wall()) end
      assert_equal(s.piece.y, 3)
      assert_equal(s.phase, "falling")
    end)

    test("a piece on the top row stays there when the floor rises", function()
      local s = new(timed(), SLOW)
      steps(s, 10)
      assert_equal(s.piece.y, 1)
    end)

    test("the floor rising into a full top row ends the game", function()
      local s = new(timed{ map = [[
        | P . . . . |
        | . . . . . |
        | . . . . . |
        | . . . . . |
        | . . . . . |
        | . . . . . |
        | . . . . . |
        | . . . . . |
      ]], legend = { P = cell.normal{ color = 1, pinned = true } } }, SLOW)
      local events = steps(s, 10)
      assert_equal(s.phase, "over")
      assert_equal(U.hasEvent(events, "over").reason, "floor")
    end)

    test("clearing gems restarts the countdown", function()
      local s = new(level({ n(2), n(3), n(1) }, { timer = true, countDownSpeed = 10, map = "| 1 1 . . . |" }), SLOW)
      steps(s, 4)
      assert_equal(s.countdown, 60)
      sim.step(s, { hardDrop = true })
      assert_equal(s.phase, "clearing")
      assert_equal(s.countdown, 100)
    end)
  end)

  context("determinism and rewind", function()
    -- pieces from the seed, with the odd wild or bomb, like a real level.
    local lvl = {
      mins = ALL3,
      newPiece = function(ctx)
        local cells = { ctx.cells[1], ctx.cells[2], ctx.cells[3] }
        if ctx.random(5) == 1 then cells[ctx.random(3)] = cell.wild() end
        -- NOTE(impl): a wild drawn above can be in cells[3], and only normal gems carry bombs.
        if ctx.random(10) == 1 and cell.kind(cells[3]) == "normal" then cells[3] = cell.withBomb(cells[3], "lr") end
        return cells
      end,
    }

    -- a fixed script of inputs: a pure function of the tick.
    local function inputAt(tick)
      return {
        left     = tick % 7 == 0,
        right    = tick % 11 == 0,
        rotateUp = tick % 13 == 0,
        softDrop = tick % 5 == 0,
        hardDrop = tick % 53 == 0,
      }
    end

    local function run(state, from, to)
      for tick = from, to do sim.step(state, inputAt(tick)) end
      return state
    end

    local function fresh(seed)
      return sim.new(lvl, { seed = seed, w = 6, h = 12, config = CONFIG })
    end

    test("the same seed and inputs give the same game", function()
      local a = run(fresh(11), 1, 3000)
      local b = run(fresh(11), 1, 3000)
      assert_equal(U.fingerprint(a), U.fingerprint(b))
      assert_true(a.pieces > 5)
    end)

    test("a different seed gives a different game", function()
      local a = run(fresh(11), 1, 300)
      local b = run(fresh(12), 1, 300)
      assert_not_equal(U.fingerprint(a), U.fingerprint(b))
    end)

    test("a snapshot can be restored and replayed to the same result", function()
      -- NOTE(impl): was 400 / 401. The input script stacks pieces on the left and seed 11 is
      -- over at tick 192, so a snapshot at 400 never changed; at 100 a lock, a clear and the
      -- game over all happen after it.
      local a = run(fresh(11), 1, 100)
      local snap = sim.snapshot(a)
      local mark = U.fingerprint(a)

      run(a, 101, 1200)
      local finish = U.fingerprint(a)
      assert_not_equal(finish, mark)

      local b = sim.restore(snap)
      assert_equal(U.fingerprint(b), mark)     -- the snapshot was not touched by the original moving on
      run(b, 101, 1200)
      assert_equal(U.fingerprint(b), finish)

      local c = sim.restore(snap)              -- and it can be restored again
      assert_equal(U.fingerprint(c), mark)
    end)

    test("a snapshot is plain data", function()
      local s = run(fresh(11), 1, 123)
      local function plain(value, seen)
        local t = type(value)
        if t == "number" or t == "string" or t == "boolean" or t == "nil" then return true end
        if t ~= "table" then return false end
        if seen[value] then return true end
        seen[value] = true
        for k, v in pairs(value) do
          if k ~= "level" then                 -- the level is carried by reference, see core.sim
            if not plain(k, seen) or not plain(v, seen) then return false end
          end
        end
        return getmetatable(value) == nil
      end
      assert_true(plain(sim.snapshot(s), {}))
    end)
  end)

  context("details pinned down by the implementation", function()
    test("a soft drop on a resting piece adds softLockTicks to the rest counter", function()
      local s = new(level{ n(1), n(2), n(3) }, { fallTicks = 100000, lockTicks = 5, softLockTicks = 2, clearTicks = 4, settleTicks = 2 })
      steps(s, 5, { softDrop = true })         -- lands on tick 5: rest 1
      sim.step(s, { softDrop = true })         -- 1 + 2 + 1 = 4
      assert_equal(s.pieces, 1)
      sim.step(s, { softDrop = true })         -- 4 + 2 + 1 = 7 > 5
      assert_equal(s.pieces, 2)
      assert_equal(s.score.score, 5)           -- only the five moving soft drops scored
    end)

    test("the countdown stops while the board resolves", function()
      local s = new(level({ n(2), n(3), n(1) }, { timer = true, countDownSpeed = 10, map = "| 1 1 . . . |" }), SLOW)
      sim.step(s, { hardDrop = true })
      steps(s, 3)
      assert_equal(s.phase, "clearing")
      assert_equal(s.countdown, 100)
    end)

    test("a snapshot taken while clearing replays the cascade", function()
      local lvl = level({ n(4), n(5), n(1) }, { map = [[
        | 2 . . . . |
        | 1 1 . . . |
        | 2 3 6 . . |
        | 2 4 5 . . |
      ]] })
      local a = new(lvl)
      sim.step(a, { hardDrop = true })
      assert_equal(a.phase, "clearing")
      local snap = sim.snapshot(a)
      assert_true(stepUntil(a, falling, 100))
      local b = sim.restore(snap)
      assert_true(b.level == lvl)              -- carried by reference
      assert_true(stepUntil(b, falling, 100))
      assert_equal(U.fingerprint(b), U.fingerprint(a))
      assert_equal(b.score.combo, 2)
    end)

    test("events of a hard drop come in order", function()
      local s = new(level{ n(1), n(2), n(3) })
      local events = sim.step(s, { rotateUp = true, left = true, hardDrop = true })
      local kinds = {}
      for i, e in ipairs(events) do kinds[i] = e.type end
      assert_equal(table.concat(kinds, " "), "rotated moved moved locked spawned")
      assert_equal(events[2].cause, "input")
      assert_equal(events[3].cause, "hard")
      assert_equal(events[3].dy, 5)
      assert_equal(events[5].piece.x, 2)
    end)

    test("newPiece must return three cells", function()
      assert_error(function() sim.new({ mins = ALL3, newPiece = function() return { 1, 2 } end }, {}) end)
    end)

    test("the level map must be as wide as the board", function()
      assert_error(function() new(level({ n(1), n(2), n(3) }, { map = "| 1 . |" })) end)
    end)
  end)
end)
