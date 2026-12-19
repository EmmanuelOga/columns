-- game.session (the love-free part of the game screen: the playhead) and game.recording. The
-- rewind key's behaviours are in tests/rewind_test.lua, what is drawn in tests/frame_test.lua.
local sim       = require("core.sim")
local timeline  = require("core.timeline")
local input     = require("game.input")
local session   = require("game.session")
local recording = require("game.recording")
local serialize = require("utils.serialize")
local sandbox   = require("utils.sandbox")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }
local function level()
  return { mins = ALL3, timer = false, newPiece = function(ctx) return ctx.cells end }
end

context("game.recording", function()
  test("idle steps are run-length encoded, actions are letters", function()
    local rec = recording.new{ level = 3, seed = 7, w = 9, h = 21, version = "x" }
    recording.step(rec, {})
    recording.step(rec, nil)
    recording.step(rec, { left = true, hardDrop = true })
    recording.step(rec, {})
    recording.travel(rec, 4)
    recording.mark(rec, 2)
    local data = recording.export(rec)
    assert_equal(data.format, 2)
    assert_equal(data.log, "2 lh 1 ^4 #2")
    assert_equal(data.ticks, 4)
    local entries = recording.entries(data)
    assert_equal(#entries, 6)
    assert_equal(entries[3].kind, "step")
    assert_true(entries[3].input.left and entries[3].input.hardDrop)
    assert_equal(entries[5].kind, "travel"); assert_equal(entries[5].tick, 4)
    assert_equal(entries[6].kind, "mark"); assert_equal(entries[6].tick, 2)
  end)

  test("format 1 (before core.timeline): '<t' is a rewind; a newer format is an error", function()
    local entries = recording.entries{ format = 1, log = "3 <3 1" }
    assert_equal(#entries, 5)
    assert_equal(entries[4].kind, "rewind"); assert_equal(entries[4].tick, 3)
    assert_equal(recording.entries{ log = "<5" }[1].kind, "rewind") -- no format field: format 1
    assert_error(function() recording.entries{ format = 2, log = "<5" } end)
    assert_error(function() recording.entries{ format = recording.FORMAT + 1, log = "1" } end)
  end)

  test("a format 1 recording (with 136 rewinds) still replays to the fingerprint it saved", function()
    local f = assert(io.open("tests/fixtures/format1-level2.rec", "r"))
    local data = sandbox(f:read("*a"))
    f:close()
    assert_equal(data.format, 1)
    local summary = require("tests.support.replayer").run(data, { loadLevel = require("tests.support.levels").load })
    assert_nil(summary.violation)
    assert_nil(summary.desync)
    assert_equal(summary.rewinds, 136)
    assert_true(summary.same)
  end)

  test("a recording with rewinds and trips back to any tick replays to the same game", function()
    local s = session.new(level(), { seed = 9, w = 6, h = 12, levelNumber = 1 })
    local keys = input.new()
    local hooks = { actions = function(t) return { hardDrop = t % 37 == 0, left = t % 5 == 0, rotateUp = t % 7 == 0 } end }
    for f = 1, 900 do
      session.advance(s, 1, keys, hooks)
      if f % 150 == 0 then -- 6 rewinds of about 25 ticks
        session.startRewind(s)
        session.advance(s, 40 + f % 7, keys)
        session.mark(s) -- (a mark while rewinding: the playhead's tick)
        session.stopRewind(s, keys)
      end
      if f % 220 == 0 then session.travel(s, math.max(0, s.state.tick - 77)) end -- 4 trips back
    end
    local data = sandbox("return " .. serialize(recording.export(s.recording, s.state)))
    local summary = require("tests.support.replayer").run(data, { loadLevel = function() return level() end })
    assert_nil(summary.violation)
    assert_nil(summary.desync)
    assert_equal(summary.rewinds, 10)
    assert_equal(summary.marks, 6)
    assert_true(summary.same)
  end)

  test("an exported recording survives the save format and the sandboxed loader", function()
    local s = session.new(level(), { seed = 11, w = 6, h = 10, levelNumber = 2, version = "2.0.0" })
    for t = 1, 200 do session.step(s, { hardDrop = t % 50 == 0, left = t % 7 == 0 }) end
    local data = recording.export(s.recording, s.state)
    local back = sandbox("return " .. serialize(data))
    assert_equal(back.log, data.log)
    assert_equal(back.final, recording.fingerprint(s.state))
    assert_equal(back.level, 2)
    assert_equal(back.seed, 11)
  end)

  test("the fingerprint changes with the state", function()
    local state = sim.new(level(), { seed = 3, w = 6, h = 10 })
    local before = recording.fingerprint(state)
    assert_equal(before, recording.fingerprint(sim.restore(sim.snapshot(state))))
    sim.step(state, {})
    assert_not_equal(before, recording.fingerprint(state))
  end)
end)

context("game.session", function()
  test("the playhead steps the sim once per tick boundary it crosses at the head", function()
    local s = session.new(level(), { seed = 5, w = 6, h = 10 })
    local keys = input.new()
    input.press(keys, "right")
    local steps = session.advance(s, 2.5, keys)
    assert_equal(#steps, 2)
    assert_true(steps[1].actions.right)
    assert_equal(steps[1].events[1].type, "moved")
    assert_equal(s.state.tick, 2)
    assert_equal(s.T, 2.5)
    assert_equal(#session.advance(s, 0.25, keys), 0)
    assert_equal(#session.advance(s, 0.25, keys), 1)
    assert_equal(s.state.tick, 3)
    assert_equal(recording.export(s.recording).log, "r 2")
  end)

  test("slow and fast forward step the right number of ticks; a negative rate plays the past back", function()
    local s = session.new(level(), { seed = 5, w = 6, h = 10 })
    session.setRate(s, 0.25)
    for _ = 1, 8 do session.advance(s, 1) end
    assert_equal(s.state.tick, 2)
    assert_equal(s.rate, 0.25)
    session.setRate(s, 3)
    session.advance(s, 10)
    assert_equal(s.state.tick, 32)
    assert_equal(s.T, 32)
    session.setRate(s, -2)
    assert_equal(#session.advance(s, 5), 0)
    assert_equal(s.T, 22)
    assert_equal(timeline.head(s.timeline), 32) -- nothing forgotten
    session.setRate(s, 1)
    assert_equal(#session.advance(s, 10), 0) -- the past plays again up to the head
    assert_equal(#session.advance(s, 1), 1)
    assert_equal(s.state.tick, 33)
  end)

  test("game actions are not accepted while rewinding, after game over or after a win", function()
    local s = session.new(level(), { seed = 5, w = 6, h = 10 })
    assert_true(session.accepts(s, "left"))
    assert_false(session.accepts(s, nil))
    session.advance(s, 3)
    assert_true(session.startRewind(s))
    assert_false(session.accepts(s, "left"))
    session.stopRewind(s)
    assert_true(session.accepts(s, "left"))
    s.state.phase = "over"
    assert_false(session.accepts(s, "left"))
    assert_true(session.canRewind(s))
    s.state.phase = "won"
    assert_false(session.canRewind(s))
    assert_false(session.startRewind(s))
  end)
end)
