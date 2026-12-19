local scoreKeeper = require("game.scoreKeeper")
local sim   = require("core.sim")
local cell  = require("core.cell")

local ALL3 = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }

-- a resolve result with the given runs ({ dir, len }) and nothing else special.
local function result(runs, extra)
  local r = { runs = {}, burns = 0, chains = 0, cleared = {} }
  local index = 0
  for _, run in ipairs(runs) do
    local cells = {}
    for _ = 1, run[2] do
      index = index + 1
      cells[#cells + 1] = index
      r.cleared[#r.cleared + 1] = { x = 1, y = 1, before = cell.normal{ color = 1 }, after = cell.HOLE, cause = "run" }
    end
    r.runs[#r.runs + 1] = { dir = run[1], color = 1, len = run[2], cells = cells }
  end
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

local function texts(messages)
  local out = {}
  for _, m in ipairs(messages) do out[#out + 1] = m.text .. (m.high and "!" or "") end
  return table.concat(out, "|")
end

-- a level whose pieces are always the given cells; a sim with small timings.
local function level(cells, more)
  local l = { mins = ALL3, timer = false, newPiece = function() return { cells[1], cells[2], cells[3] } end }
  for k, v in pairs(more or {}) do l[k] = v end
  return l
end

local function n(color, o)
  local t = { color = color }
  for k, v in pairs(o or {}) do t[k] = v end
  return cell.normal(t)
end

context("game.scoreKeeper", function()
  context("messagesFor", function()
    test("names the direction and the total", function()
      local msgs = scoreKeeper.messagesFor(result{ { "vert", 3 } }, ALL3, 1, 3, 0, 0)
      assert_equal(texts(msgs), "3 Vertical!|3 total gems matched.")
    end)

    test("adds the two diagonals together", function()
      local msgs = scoreKeeper.messagesFor(result{ { "upDiag", 3 }, { "downDiag", 4 } }, ALL3, 2, 7, 0, 0)
      assert_match("^Long Down Diagonal Match!!|7 Diagonal!|COMBO 2X !!!!|Cross!!|", texts(msgs))
    end)

    test("reports long runs, combos and several directions", function()
      local msgs, effects = scoreKeeper.messagesFor(result{ { "vert", 4 }, { "horz", 3 } }, ALL3, 3, 20, 0, 0)
      assert_equal(texts(msgs),
        "Long Vertical Match!!|4 Vertical!|3 Horizontal!|COMBO 3X !!!!|Cross!!|20 total gems matched.")
      assert_true(effects.stripes)
    end)

    test("long is relative to the level's minimum", function()
      local mins = { vert = 4, horz = 4, upDiag = 4, downDiag = 4 }
      local msgs = scoreKeeper.messagesFor(result{ { "horz", 4 } }, mins, 1, 4, 0, 0)
      assert_equal(texts(msgs), "4 Horizontal!|4 total gems matched.")
    end)

    test("tells the selected gems left", function()
      assert_match("1 selected gems left%.", texts(scoreKeeper.messagesFor(result{ { "vert", 3 } }, ALL3, 1, 3, 2, 1)))
      assert_match("no selected gems left!", texts(scoreKeeper.messagesFor(result{ { "vert", 3 } }, ALL3, 1, 3, 1, 0)))
    end)

    test("a round of only consumed burn gems says nothing about matches", function()
      local r = { runs = {}, burns = 1, chains = 0,
                  cleared = { { x = 1, y = 1, before = cell.burn(), after = cell.HOLE, cause = "burn" } } }
      assert_equal(texts(scoreKeeper.messagesFor(r, ALL3, 0, 0, 0, 0)), "")
    end)
  end)

  context("stats", function()
    local function stat(rows, name)
      for _, row in ipairs(rows) do if row[2] == name then return row[3] end end
    end

    test("formats time from ticks and keys per second", function()
      local rows = scoreKeeper.statsRows{ score = 10, matches = 3, levelMatches = 3, levelTicks = 150,
        totalTicks = 150 + 60 * 61, keys = 5, combos = { [1] = 2, [3] = 1 }, multiple = 2, longMatches = 0,
        levelRewinds = 0, rewinds = 0, levelRewound = 0, rewound = 0 }
      assert_equal(stat(rows, "Level Play Time"), "00:02")
      assert_equal(stat(rows, "Total Play Time"), "01:03")
      assert_equal(stat(rows, "Keys Pressed"), "5 (0.08 K.P.S.)")
      assert_equal(stat(rows, "   * Normal"), 2)
      assert_equal(stat(rows, "   * Combo3X"), 1)
      assert_equal(stat(rows, "   * Simultaneous"), 2)
      assert_nil(stat(rows, "   * Long Matches"))
      assert_equal(stat(rows, "TOTAL SCORE"), 10)
      assert_nil(stat(rows, "Level Rewinds"))
      assert_nil(stat(rows, "Rewinds"))
      assert_nil(stat(rows, "Time Rewound"))
    end)

    test("shows rewinds and the time they went back when there were some", function()
      local rows = scoreKeeper.statsRows{ score = 0, matches = 0, levelMatches = 0, levelTicks = 0,
        totalTicks = 0, keys = 0, combos = {}, multiple = 0, longMatches = 0, levelRewinds = 2, rewinds = 5,
        levelRewound = 90, rewound = 60 * 75 }
      assert_equal(stat(rows, "Level Rewinds"), "2 (00:01)")
      assert_equal(stat(rows, "Rewinds"), 5)
      assert_equal(stat(rows, "Time Rewound"), "01:15")
    end)

    test("shows 0 K.P.S. before any time has passed", function()
      local keeper = scoreKeeper()
      keeper.attach(sim.new(level{ n(1), n(2), n(3) }, { w = 5, h = 8 }))
      keeper.keyPress()
      local rows = keeper.stats()
      assert_equal(stat(rows, "Total Play Time"), "00:00")
      assert_equal(stat(rows, "Keys Pressed"), "1 (0 K.P.S.)")
    end)

    test("timeString", function()
      assert_equal(scoreKeeper.timeString(nil), "00:00")
      assert_equal(scoreKeeper.timeString(59.9), "00:59")
      assert_equal(scoreKeeper.timeString(3600), "60:00")
    end)
  end)

  context("with the sim", function()
    local CONFIG = { fallTicks = 10, lockTicks = 2, softLockTicks = 2, clearTicks = 3, settleTicks = 2, countdownStart = 100 }

    -- plays until a "cleared" event, returns it.
    local function playToClear(state)
      for _ = 1, 500 do
        for _, e in ipairs(sim.step(state, { hardDrop = true })) do
          if e.type == "cleared" then return e end
        end
      end
    end

    test("derives the messages of a real clear and counts play time in ticks", function()
      local lvl = level({ n(1), n(1), n(1) }, { map = "| . . 2 . . |", legend = {} })
      local state = sim.new(lvl, { seed = 1, w = 5, h = 8, config = CONFIG })
      local keeper = scoreKeeper()
      keeper.attach(state)
      local e = playToClear(state)
      assert_not_nil(e)
      local msgs = keeper.clearedMessages(e)
      assert_equal(texts(msgs), "3 Vertical!|3 total gems matched.")
      assert_equal(keeper.totals().levelTicks, state.tick)
    end)

    test("counts the selected gems a clear removed", function()
      local lvl = level({ n(1), n(1), n(1) }, { map = "| . . A . . |", legend = { A = n(1, { selected = true }) } })
      local state = sim.new(lvl, { seed = 1, w = 5, h = 8, config = CONFIG })
      local keeper = scoreKeeper()
      keeper.attach(state)
      assert_equal(texts(keeper.startMessages()), "1 selected gems left.")
      local msgs = keeper.clearedMessages(playToClear(state))
      assert_match("no selected gems left!", texts(msgs))
    end)

    test("carries the totals over to the next level", function()
      local lvl = level({ n(1), n(1), n(1) })
      local first = sim.new(lvl, { seed = 1, w = 5, h = 8, config = CONFIG })
      local keeper = scoreKeeper()
      keeper.attach(first)
      playToClear(first)
      for _ = 1, 20 do sim.step(first) end
      keeper.keyPress()
      local score, matches, ticks = first.score.score, first.score.matches, first.tick
      assert_greater_than(score, 0)

      local second = sim.new(level({ n(1), n(1), n(1) }), { seed = 2, w = 5, h = 8, config = CONFIG }) -- the next level
      keeper.attach(second)
      for _ = 1, 5 do sim.step(second) end
      local t = keeper.totals()
      assert_equal(t.score, score + second.score.score)
      assert_equal(t.matches, matches + second.score.matches)
      assert_equal(t.levelMatches, second.score.levelMatches)
      assert_equal(t.totalTicks, ticks + 5)
      assert_equal(t.levelTicks, 5)
      assert_equal(t.keys, 1)
    end)

    test("a state of the same level replaces the attached one", function()
      local lvl = level({ n(1), n(1), n(1) })
      local state = sim.new(lvl, { seed = 1, w = 5, h = 8, config = CONFIG })
      local keeper = scoreKeeper()
      keeper.attach(state)
      local snapshot = sim.snapshot(state)
      playToClear(state)
      assert_greater_than(keeper.totalScore(), 0)
      keeper.attach(sim.restore(snapshot))
      assert_equal(keeper.totalScore(), 0)
    end)

    test("across rewinds and levels: totals are neither double counted nor lost; play time keeps growing", function()
      local session = require("game.session")
      local lvl = level({ n(1), n(1), n(1) }, { map = "| . . . 2 . |", legend = {} })
      local keeper = scoreKeeper()
      local s = session.new(lvl, { seed = 1, w = 5, h = 8, config = CONFIG })
      keeper.attach(s.state)
      local played = 0
      local function play(ticks, input)
        for _ = 1, ticks do
          local steps = session.advance(s, 1, nil, { actions = function() return input or {} end })
          played = played + #steps -- (after a rewind the rate ramps up again)
          keeper.keyPress()
        end
      end
      local back = 0
      local function rewind(held)
        local lost, rewound = s.lost, s.rewound
        assert_true(session.startRewind(s))
        session.advance(s, held)
        session.stopRewind(s)
        keeper.attach(s.state)
        keeper.rewound(s.rewound - rewound, s.lost - lost)
        back = back + s.rewound - rewound
      end

      play(200, { hardDrop = true })   -- pieces lock, gems clear
      local before = keeper.totals()
      assert_greater_than(before.score, 0)
      assert_equal(before.totalTicks, played)

      rewind(60); rewind(30); rewind(90)
      local state = s.state
      local t = keeper.totals()
      assert_equal(t.score, state.score.score)      -- the restored level's score, once
      assert_equal(t.matches, state.score.matches)
      assert_equal(t.levelTicks, played)            -- time and keys do not go back
      assert_equal(t.totalTicks, played)
      assert_equal(t.keys, 200)
      assert_equal(t.levelRewinds, 3)
      assert_equal(t.rewinds, 3)
      assert_greater_than(back, 60)
      assert_equal(t.levelRewound, back)
      assert_equal(t.rewound, back)

      play(50)
      t = keeper.totals()
      assert_equal(t.levelTicks, played)
      local scoreOfFirst, matchesOfFirst = s.state.score.score, s.state.score.matches
      assert_equal(keeper.baseScore(), 0)

      -- the next level: the first level's totals are carried over once, its rewinds too.
      local s2 = session.new(level({ n(1), n(2), n(3) }), { seed = 2, w = 5, h = 8, config = CONFIG })
      keeper.attach(s2.state)
      assert_equal(keeper.baseScore(), scoreOfFirst)
      session.advance(s2, 7)
      t = keeper.totals()
      assert_equal(t.score, scoreOfFirst + s2.state.score.score)
      assert_equal(t.matches, matchesOfFirst + s2.state.score.matches)
      assert_equal(t.totalTicks, played + 7)
      assert_equal(t.levelTicks, 7)
      assert_equal(t.levelRewinds, 0)
      assert_equal(t.rewinds, 3)
      assert_equal(t.rewound, back)

      -- a rewind in the second level does not fold the first one again.
      s = s2
      rewind(200)
      t = keeper.totals()
      assert_equal(s2.state.tick, 0)
      assert_equal(t.score, scoreOfFirst)
      assert_equal(t.matches, matchesOfFirst)
      assert_equal(t.totalTicks, played + 7)
      assert_equal(t.levelRewinds, 1)
      assert_equal(t.rewinds, 4)
    end)
  end)
end)
