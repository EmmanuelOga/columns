local history = require("game.history")
local sim   = require("core.sim")
local board = require("core.board")
local cell  = require("core.cell")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }
local CONFIG = { fallTicks = 10, lockTicks = 2, softLockTicks = 2, clearTicks = 3, settleTicks = 2, countdownStart = 100 }

-- random pieces from the sim's generator (the default newPiece).
local LEVEL = { mins = ALL3, timer = false }

local function new() return sim.new(LEVEL, { seed = 7, w = 6, h = 21, config = CONFIG }) end

-- steps with input until a piece spawns (recording it), returns the state.
local function nextPiece(h, state, input)
  for _ = 1, 1000 do
    if history.observe(h, state, sim.step(state, input)) then return state end
    if state.phase == "over" then return state end
  end
  error("no piece spawned")
end

local function idle(state, ticks)
  for _ = 1, ticks do sim.step(state) end
end

context("game.history", function()
  test("checkpoints accumulate without a limit", function()
    local h, state = history.new(), new()
    for _ = 1, 5000 do history.record(h, state) end
    assert_equal(history.count(h), 5000)
    assert_equal(history.latest(h).tick, 0)
  end)

  test("records only after a step that spawned a piece", function()
    local h, state = history.new(), new()
    history.record(h, state)
    assert_false(history.observe(h, state, sim.step(state)))
    assert_equal(history.count(h), 1)
    nextPiece(h, state, { hardDrop = true })
    assert_equal(history.count(h), 2)
    assert_equal(history.latest(h).pieces, 2)
    assert_equal(history.latest(h).tick, state.tick)
  end)

  test("a piece in play for a while goes back to its own checkpoint, which is kept", function()
    local h, state = history.new(), new()
    history.record(h, state)
    nextPiece(h, state, { hardDrop = true })
    nextPiece(h, state, { hardDrop = true })
    local mark = history.latest(h)
    sim.step(state, { left = true })
    idle(state, history.GRACE_TICKS + 1)
    local back = history.rewind(h, state)
    assert_equal(history.count(h), 3)
    assert_equal(back.pieces, 3)
    assert_equal(back.tick, mark.tick)
    assert_equal(back.piece.x, mark.piece.x)
    assert_equal(back.piece.y, 1)
    assert_true(board.equals(back.board, mark.board))
  end)

  test("within the grace period it drops the latest checkpoint and goes to the one before", function()
    local h, state = history.new(), new()
    history.record(h, state)
    nextPiece(h, state, { hardDrop = true })
    local second = sim.snapshot(state)
    nextPiece(h, state, { hardDrop = true })
    idle(state, history.GRACE_TICKS) -- still within the grace period
    local back = history.rewind(h, state)
    assert_equal(history.count(h), 2)
    assert_equal(back.pieces, 2)
    assert_equal(back.tick, second.tick)
    assert_true(board.equals(back.board, second.board))
    -- right after a rewind, the next one goes back again
    back = history.rewind(h, back)
    assert_equal(history.count(h), 1)
    assert_equal(back.pieces, 1)
    assert_equal(back.tick, 0)
  end)

  test("clearing, settling and game over go back to the latest checkpoint", function()
    local lvl = { mins = ALL3, timer = false, newPiece = function() return { cell.normal{ color = 1 }, cell.normal{ color = 1 }, cell.normal{ color = 1 } } end }
    local h, state = history.new(), sim.new(lvl, { seed = 1, w = 5, h = 8, config = CONFIG })
    history.record(h, state)
    sim.step(state, { hardDrop = true }) -- three of a kind: clears at once
    assert_equal(state.phase, "clearing")
    local back = history.rewind(h, state)
    assert_equal(history.count(h), 1)
    assert_equal(back.phase, "falling")
    assert_equal(back.tick, 0)

    -- game over: pile pieces until the board is full.
    local h2, s2 = history.new(), new()
    history.record(h2, s2)
    while s2.phase ~= "over" do nextPiece(h2, s2, { hardDrop = true }) end
    local count = history.count(h2)
    back = history.rewind(h2, s2)
    assert_equal(history.count(h2), count)
    assert_equal(back.phase, "falling")
    assert_equal(back.pieces, history.latest(h2).pieces)
  end)

  test("at the first checkpoint it restarts the first piece", function()
    local h, state = history.new(), new()
    history.record(h, state)
    sim.step(state, { right = true })
    for _ = 1, 3 do
      state = history.rewind(h, state)
      assert_equal(history.count(h), 1)
      assert_equal(state.tick, 0)
      assert_equal(state.pieces, 1)
    end
  end)

  test("the future is discarded: new checkpoints follow the restored one", function()
    local h, state = history.new(), new()
    history.record(h, state)
    for _ = 1, 5 do nextPiece(h, state, { hardDrop = true }) end
    assert_equal(history.count(h), 6)
    state = history.rewind(h, state) -- within grace: back to piece 5
    state = history.rewind(h, state) -- piece 4
    assert_equal(history.count(h), 4)
    nextPiece(h, state, { hardDrop = true })
    assert_equal(history.count(h), 5)
    assert_equal(history.latest(h).pieces, 5)
    assert_equal(history.latest(h).tick, state.tick)
  end)

  test("stored checkpoints are not affected by the live state or the restored one", function()
    local h, state = history.new(), new()
    history.record(h, state)
    local mark = board.copy(history.latest(h).board)
    nextPiece(h, state, { hardDrop = true }) -- writes the piece to the live board
    state = history.rewind(h, state)
    state = history.rewind(h, state)         -- back at the first checkpoint
    board.set(state.board, 1, 1, cell.wall()) -- vandalise the restored state
    state.score.score = 999
    local again = history.rewind(h, state)
    assert_true(board.equals(again.board, mark))
    assert_true(board.equals(history.latest(h).board, mark))
    assert_equal(again.score.score, 0)
  end)

  test("nothing happens in a won game", function()
    local lvl = { mins = ALL3, timer = false, checkObjectives = function() return true end }
    local h, state = history.new(), sim.new(lvl, { seed = 1, w = 5, h = 8, config = CONFIG })
    history.record(h, state)
    sim.step(state, { hardDrop = true })
    assert_equal(state.phase, "won")
    assert_nil(history.rewind(h, state))
    assert_equal(history.count(h), 1)
  end)
end)
