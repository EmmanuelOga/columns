-- core.timeline: unit tests, and property tests against straight play (tests/support/prop.lua;
-- PROP_SEED and PROP_SCALE pick other or more cases).
local sim      = require("core.sim")
local cell     = require("core.cell")
local pack     = require("core.pack")
local timeline = require("core.timeline")
local prop     = require("tests.support.prop")
local synth    = require("tests.support.synth")
local levels   = require("tests.support.levels")
local invariants = require("tests.support.invariants")
local U        = require("tests.core.util")

local deepEqual = invariants.deepEqual
local ACTIONS = { "left", "right", "rotateUp", "rotateDown", "softDrop", "hardDrop" }

-- a random game: a level (synthetic, a variant or a real one), opts with a small keyframe
-- spacing (so block edges are crossed often) and a list of inputs, one per tick.
local function game(g, ticks)
  local spec, level, opts
  local r = g:int(1, 3)
  if r == 1 then
    spec = synth.spec(g)
  elseif r == 2 then
    local base = g:pick(levels.NUMBERS)
    spec = synth.variant(g, levels.load(base), base)
  end
  local seed = g:seed()
  if spec then
    level, opts = synth.build(spec), synth.opts(spec, seed)
  else
    level, opts = levels.load(g:pick(levels.NUMBERS)), { seed = seed, w = 9, h = 21 }
  end
  opts.keyframeTicks = g:pick{ 1, 2, 3, 7, 16, 60 }
  opts.cacheBlocks = g:int(1, 3)
  local inputs, busy = {}, g:int(2, 6)
  for t = 1, ticks or g:int(1, 700) do
    local input = {}
    if g:oneIn(busy) then
      for _, a in ipairs(ACTIONS) do if g:oneIn(a == "hardDrop" and 12 or 4) then input[a] = true end end
    end
    inputs[t] = input
  end
  return { level = level, opts = opts, inputs = inputs, spec = spec, seed = seed }
end

-- plays inputs straight through core.sim: snapshots[t] and events[t] of every tick.
local function straight(gm, inputs)
  local state = sim.new(gm.level, gm.opts)
  local snaps, evs = { [0] = sim.snapshot(state) }, {}
  for t = 1, #inputs do
    if state.phase == "won" or state.phase == "over" then break end
    evs[t] = sim.step(state, inputs[t])
    snaps[t] = sim.snapshot(state)
  end
  return snaps, evs
end

local function build(gm, inputs)
  local tl = timeline.new(gm.level, gm.opts)
  for t = 1, #inputs do
    if timeline.final(tl) then break end
    timeline.step(tl, inputs[t])
  end
  return tl
end

local function show(gm)
  return string.format("level %s, seed %d, keyframeTicks %d, cacheBlocks %d, %d ticks of input",
    gm.spec and "synth" or "real", gm.seed, gm.opts.keyframeTicks, gm.opts.cacheBlocks, #gm.inputs)
end

local function sameAt(tl, t, want)
  local got = timeline.at(tl, t)
  if not deepEqual(got, want) then return "at(" .. t .. ") differs from straight play" end
  if U.fingerprint(got) ~= U.fingerprint(want) then return "at(" .. t .. "): another fingerprint" end
  if got.level ~= want.level then return "at(" .. t .. ") has another level" end
  return nil
end

context("core.pack", function()
  test("round trips plain data, with zero runs and sparse tables", function()
    local v = { 1, 0, 0, 0, 5, 0, -7, "x", true, false, { 0, 0 }, a = { [3] = 1, [1] = 2 }, ["b c"] = "s:1;", [20] = 0, n = 2^52 }
    assert_true(deepEqual(pack.decode(pack.encode(v)), v))
    local state = sim.new(levels.load(3), { seed = 4 })
    local back = pack.decode(pack.encode(state, "level"))
    assert_nil(back.level)
    back.level = state.level
    assert_true(deepEqual(back, state))
  end)

  test("refuses what it cannot bring back exactly", function()
    assert_error(function() pack.encode({ 0.5 }) end)
    assert_error(function() pack.encode({ f = print }) end)
  end)
end)

context("core.timeline", function()
  local LEVEL = { mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 }, timer = false }
  local CONFIG = { fallTicks = 5, lockTicks = 3, softLockTicks = 2, clearTicks = 4, settleTicks = 2, countdownStart = 100 }

  test("a new timeline is the game at tick 0", function()
    local tl = timeline.new(LEVEL, { seed = 3, w = 6, h = 10, config = CONFIG })
    assert_equal(timeline.head(tl), 0)
    assert_true(deepEqual(timeline.at(tl, 0), sim.new(LEVEL, { seed = 3, w = 6, h = 10, config = CONFIG })))
    assert_equal(timeline.pieces(tl), 1)
    assert_equal(timeline.spawnTick(tl, 1), 0)
    assert_equal(timeline.phaseAt(tl, 0), "falling")
    assert_error(function() timeline.at(tl, 1) end)
    assert_error(function() timeline.events(tl, 0) end)
  end)

  test("step records the input; input(t) gives it back", function()
    local tl = timeline.new(LEVEL, { seed = 3, w = 6, h = 10, config = CONFIG, keyframeTicks = 4 })
    local inputs = { {}, { left = true, hardDrop = true }, { rotateUp = true, rotateDown = true, softDrop = true, right = true }, {}, { left = true } }
    for _, i in ipairs(inputs) do timeline.step(tl, i) end
    for t, i in ipairs(inputs) do assert_true(deepEqual(timeline.input(tl, t), i)) end
    timeline.truncate(tl, 3)
    for t = 1, 3 do assert_true(deepEqual(timeline.input(tl, t), inputs[t])) end
    timeline.step(tl, { right = true })
    assert_true(deepEqual(timeline.input(tl, 4), { right = true }))
  end)

  test("revision and cutSince: what a truncate invalidated", function()
    local tl = timeline.new(LEVEL, { seed = 3, w = 6, h = 10, config = CONFIG })
    for _ = 1, 20 do timeline.step(tl, {}) end
    assert_equal(timeline.revision(tl), 0)
    assert_nil(timeline.cutSince(tl, 0))
    timeline.truncate(tl, 20) -- to the head: nothing changes, nothing counted
    assert_equal(timeline.revision(tl), 0)
    timeline.truncate(tl, 15)
    assert_equal(timeline.revision(tl), 1)
    assert_equal(timeline.cutSince(tl, 0), 15)
    assert_nil(timeline.cutSince(tl, 1))
    timeline.truncate(tl, 9)
    for _ = 1, 30 do timeline.step(tl, {}) end
    timeline.truncate(tl, 12)
    assert_equal(timeline.revision(tl), 3)
    assert_equal(timeline.cutSince(tl, 0), 9)
    assert_equal(timeline.cutSince(tl, 1), 9)
    assert_equal(timeline.cutSince(tl, 2), 12)
  end)

  test("in a final phase step changes nothing and the head stays", function()
    local tl = timeline.new({ mins = LEVEL.mins, timer = false, checkObjectives = function() return true end },
      { seed = 1, w = 5, h = 8, config = CONFIG })
    timeline.step(tl, { hardDrop = true })
    assert_equal(timeline.state(tl).phase, "won")
    assert_true(timeline.final(tl))
    assert_equal(#timeline.step(tl, { left = true }), 0)
    assert_equal(timeline.head(tl), 1)
    assert_equal(timeline.phaseAt(tl, 1), "won")
  end)

  test("returned states and events are copies: changing them changes nothing", function()
    local gm = game(prop.gen(42), 400)
    local tl = build(gm, gm.inputs)
    local snaps, evs = straight(gm, gm.inputs)
    local head = timeline.head(tl)
    for _, t in ipairs{ 0, 1, math.floor(head / 2), head - 1, head } do
      if t >= 0 then
        local s = timeline.at(tl, t)
        s.board[1] = cell.wall(); s.score.score = -1; s.tick = 999; s.next[1] = 0
        if s.piece then s.piece.cells[1] = 0; s.piece.x = 0 end
        assert_nil(sameAt(tl, t, snaps[t]))
        if t >= 1 then
          local e = timeline.events(tl, t)
          e[#e + 1] = { type = "bogus" }
          if e[1] and e[1].result then e[1].result.cleared = {} end
          assert_true(deepEqual(timeline.events(tl, t), evs[t]))
        end
      end
    end
    assert_true(deepEqual(timeline.state(tl), snaps[head]))
  end)

  test("spawn ticks, pieces and phase runs", function()
    local gm = game(prop.gen(7), 700)
    local tl = build(gm, gm.inputs)
    local snaps, evs = straight(gm, gm.inputs)
    local head = timeline.head(tl)
    for t = 0, head do
      local n = snaps[t].pieces
      assert_equal(timeline.pieceAt(tl, t), n)
      local spawned = t == 0 or U.hasEvent(evs[t], "spawned")
      if spawned then assert_equal(timeline.spawnTick(tl, n), t) end
      local phase, from, to = timeline.phaseAt(tl, t)
      assert_equal(phase, snaps[t].phase)
      assert_true(from <= t and t <= to and to <= head)
      for k = from, to do assert_equal(snaps[k].phase, phase) end
    end
    assert_equal(timeline.pieces(tl), snaps[head].pieces)
  end)

  test("property: at(t) and events(t) are exactly the states and events of straight play", function()
    assert_true(prop.assert{
      name = "at = straight play", cases = 25,
      gen = function(g) return { gm = game(g), g = prop.gen(g:seed()) } end,
      show = function(v) return show(v.gm) end,
      prop = function(v)
        local gm, g = v.gm, v.g
        local tl = build(gm, gm.inputs)
        local snaps, evs = straight(gm, gm.inputs)
        local head = timeline.head(tl)
        if not deepEqual(timeline.state(tl), snaps[head]) then return "the head differs" end
        -- random order, then a backwards scrub, then a forwards one
        for _ = 1, 30 do
          local t = g:int(0, head)
          local e = sameAt(tl, t, snaps[t])
          if e then return e end
          if t > 0 and not deepEqual(timeline.events(tl, t), evs[t]) then return "events(" .. t .. ") differ" end
        end
        for t = head, 0, -g:int(1, 5) do
          local e = sameAt(tl, t, snaps[t])
          if e then return "scrubbing back: " .. e end
          if t > 0 and not deepEqual(timeline.events(tl, t), evs[t]) then return "scrubbing back: events(" .. t .. ") differ" end
        end
        for t = 0, head, g:int(1, 9) do
          local e = sameAt(tl, t, snaps[t])
          if e then return "scrubbing forward: " .. e end
        end
      end,
    })
  end)

  test("property: truncate(t) and the same inputs again give the same game", function()
    assert_true(prop.assert{
      name = "truncate and replay", cases = 25,
      gen = function(g) local gm = game(g); return { gm = gm, cut = g:int(0, #gm.inputs), scrub = g:bool() } end,
      show = function(v) return show(v.gm) .. ", truncated at " .. v.cut end,
      prop = function(v)
        local gm = v.gm
        local tl = build(gm, gm.inputs)
        local snaps = straight(gm, gm.inputs)
        local head = timeline.head(tl)
        local cut = math.min(v.cut, head)
        if v.scrub then for t = head, cut, -1 do timeline.at(tl, t) end end -- blocks cached past the cut
        timeline.truncate(tl, cut)
        if timeline.head(tl) ~= cut then return "the head is not the truncation tick" end
        if not deepEqual(timeline.state(tl), snaps[cut]) then return "the live state after truncate differs" end
        for t = cut + 1, #gm.inputs do
          if timeline.final(tl) then break end
          timeline.step(tl, gm.inputs[t])
        end
        if timeline.head(tl) ~= head then return "replayed to tick " .. timeline.head(tl) .. ", not " .. head end
        if not deepEqual(timeline.state(tl), snaps[head]) then return "the head differs after the replay" end
        for t = 0, head, 3 do
          local e = sameAt(tl, t, snaps[t])
          if e then return "after the replay: " .. e end
        end
      end,
    })
  end)

  test("property: after truncate and other inputs the same pieces come", function()
    assert_true(prop.assert{
      name = "same pieces after truncate", cases = 25,
      gen = function(g)
        local gm = game(g)
        local other = {}
        for t = 1, 700 do other[t] = g:oneIn(3) and { hardDrop = true, left = g:bool(), right = g:oneIn(3) } or {} end
        return { gm = gm, cut = g:int(0, #gm.inputs), other = other }
      end,
      show = function(v) return show(v.gm) .. ", truncated at " .. v.cut end,
      prop = function(v)
        local gm = v.gm
        local tl = build(gm, gm.inputs)
        local cells = {}
        for t = 0, timeline.head(tl) do
          local s = timeline.at(tl, t)
          if s.piece and not cells[s.pieces] then cells[s.pieces] = s.piece.cells end
          cells["next" .. s.pieces] = s.next
        end
        timeline.truncate(tl, math.min(v.cut, timeline.head(tl)))
        for _, input in ipairs(v.other) do
          if timeline.final(tl) then break end
          for _, e in ipairs(timeline.step(tl, input)) do
            if e.type == "spawned" then
              local n = timeline.state(tl).pieces
              if cells[n] and not deepEqual(cells[n], e.piece.cells) then return "piece " .. n .. " is another piece" end
              local nx = cells["next" .. n]
              if nx and not deepEqual(nx, timeline.state(tl).next) then return "the next piece after piece " .. n .. " differs" end
            end
          end
        end
      end,
    })
  end)

  test("property: steps, at(), scrubs and truncations interleaved never change a surviving tick", function()
    assert_true(prop.assert{
      name = "interleaved", cases = 25,
      gen = function(g) return { gm = game(g, 0), g = prop.gen(g:seed()), ops = g:int(20, 120) } end,
      show = function(v) return show(v.gm) .. ", " .. v.ops .. " operations" end,
      prop = function(v)
        local gm, g = v.gm, v.g
        local tl = timeline.new(gm.level, gm.opts)
        local live = sim.new(gm.level, gm.opts)
        local snaps, evs = { [0] = sim.snapshot(live) }, {}
        for _ = 1, v.ops do
          local head = timeline.head(tl)
          local op = g:int(1, 10)
          if op <= 5 then
            for _ = 1, g:int(1, 40) do
              local input = {}
              for _, a in ipairs(ACTIONS) do if g:oneIn(a == "hardDrop" and 15 or 5) then input[a] = true end end
              local got = timeline.step(tl, input)
              if live.phase ~= "won" and live.phase ~= "over" then
                local want = sim.step(live, input)
                snaps[live.tick], evs[live.tick] = sim.snapshot(live), want
                if not deepEqual(got, want) then return "step returned other events at tick " .. live.tick end
              end
            end
            if timeline.head(tl) ~= live.tick then return "the head is " .. timeline.head(tl) .. ", the game is at " .. live.tick end
          elseif op <= 7 then
            for _ = 1, g:int(1, 5) do
              local t = g:int(0, head)
              local e = sameAt(tl, t, snaps[t])
              if e then return e end
              if t > 0 and not deepEqual(timeline.events(tl, t), evs[t]) then return "events(" .. t .. ") differ" end
              if timeline.pieceAt(tl, t) ~= snaps[t].pieces then return "pieceAt(" .. t .. ") is wrong" end
              if timeline.phaseAt(tl, t) ~= snaps[t].phase then return "phaseAt(" .. t .. ") is wrong" end
            end
          elseif op <= 8 then
            local from = g:int(0, head)
            for t = from, math.max(0, from - g:int(1, 150)), -g:int(1, 4) do
              local e = sameAt(tl, t, snaps[t])
              if e then return "scrubbing back: " .. e end
            end
          else
            local t = g:int(math.max(0, head - 200), head)
            timeline.truncate(tl, t)
            for k = t + 1, head do snaps[k], evs[k] = nil, nil end
            live = sim.restore(snaps[t])
            if not deepEqual(timeline.state(tl), live) then return "the live state after truncate(" .. t .. ") differs" end
          end
        end
      end,
    })
  end)
end)
