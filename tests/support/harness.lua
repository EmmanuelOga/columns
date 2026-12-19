-- tests.support.harness: plays one game headless through game.session (exactly what the game
-- screen drives: game.input, core.timeline and core.sim, the rewind, game.anim, the finale, the
-- recording) and checks it at every tick:
--   * tests.support.invariants after every sim step;
--   * a rewind goes back to exactly the spawn the header of game.session names, taken from the
--     harness's own snapshots at each spawn, and leaves no animation or finale behind;
--   * a trip back to an arbitrary tick ("<n" below: session.travel, the timeline truncated
--     anywhere, not only at a spawn) restores the state the harness saw at that tick;
--   * the timeline against the harness's own snapshots: timeline.at and timeline.events of a
--     random recent tick, a spawn tick or a sampled older tick every few ticks, and now and
--     then a backwards scrub over up to RING ticks, tick by tick;
--   * the drawn list (game.view.drawList) against the state and the animations the events
--     started (tests.support.drawcheck), at the tick and at fractional times before the next;
--   * the finale (the end-of-clear effect) fires on the tick its clearing phase ends;
--   * on some ticks, a snapshot restored and stepped with the same inputs stays identical to
--     the game for a while (snapshot / restore / replay).
--
--   harness.run(o) -> result
--     o = { level = level table, opts = session opts (seed, w, h, config),
--           driver = function(t, session) -> tick events | false (stop)   -- a policy, or
--           input  = array of tick events (a recorded or shrunk game),
--           maxTicks = n, stats = coverage table to add to (optional), checkSeed = n }
--     tick events: array of "+a" (key of action a pressed) and "-a" (released), a one of the
--     letters below, and "<n": go back n ticks (session.travel to max(0, head - n); the harness
--     knows the state of the last RING ticks, so n < RING is checked exactly). They are applied
--     before the tick, as love's key callbacks are; a trip back comes first.
--     result = { failure = nil | { tick, kind, message, before, after, events, actions },
--                inputs = the tick events used, ticks = ticks played, state = final state }
--   harness.encode(ticks) / harness.decode(text)   "3 +l -l +h-h <40 ..." (numbers: idle ticks)
--   harness.RING          how many recent ticks the harness keeps snapshots of
--   harness.LETTERS      action -> letter (l r u d s h, w = rewind)

local sim        = require("core.sim")
local cell       = require("core.cell")
local board      = require("core.board")
local input      = require("game.input")
local anim       = require("game.anim")
local timeline   = require("core.timeline")
local session    = require("game.session")
local invariants = require("tests.support.invariants")
local drawcheck  = require("tests.support.drawcheck")

local harness = {}

harness.RING = 300
local SAMPLE = 97 -- besides the ring, the state of one tick in SAMPLE is kept for the whole game

harness.LETTERS = { left = "l", right = "r", rotateUp = "u", rotateDown = "d", softDrop = "s", hardDrop = "h", rewind = "w" }
local ACTION = {}
for a, l in pairs(harness.LETTERS) do ACTION[l] = a end
harness.ACTION = ACTION

function harness.encode(ticks)
  local out = {}
  for _, evs in ipairs(ticks) do
    if #evs == 0 then
      if type(out[#out]) == "number" then out[#out] = out[#out] + 1 else out[#out + 1] = 1 end
    else
      out[#out + 1] = table.concat(evs)
    end
  end
  for i, v in ipairs(out) do out[i] = tostring(v) end
  return table.concat(out, " ")
end

function harness.decode(text)
  local ticks = {}
  for token in string.gmatch(text, "%S+") do
    local n = tonumber(token)
    if n then
      for _ = 1, n do ticks[#ticks + 1] = {} end
    else
      local evs = {}
      for ev in string.gmatch(token, "[%+%-<][^%+%-<]+") do evs[#evs + 1] = ev end
      ticks[#ticks + 1] = evs
    end
  end
  return ticks
end

local function buried(snapshot)
  local p = snapshot.piece
  for i = 0, 2 do if not board.isFree(snapshot.board, p.x, p.y + i) then return true end end
  return false
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

local function count(stats, key, n)
  if stats then stats[key] = (stats[key] or 0) + (n or 1) end
end

-- coverage from the events of one tick
local function tally(stats, events, before)
  if not stats then return end
  for _, e in ipairs(events) do
    local t = e.type
    if t == "spawned" then count(stats, "pieces")
    elseif t == "locked" then count(stats, "locks"); if e.hard then count(stats, "hardDrops") end
    elseif t == "floorRose" then count(stats, "floorRises")
    elseif t == "won" then count(stats, "wins")
    elseif t == "over" then count(stats, "over_" .. e.reason)
    elseif t == "fell" then count(stats, "falls")
    elseif t == "moved" and e.cause == "soft" then count(stats, "softDrops")
    elseif t == "cleared" then
      local r = e.result
      count(stats, "clears")
      if e.round > 1 then count(stats, "cascades") end
      if r.chains > 0 then count(stats, "bombChains") end
      count(stats, "burns", r.burns)
      local dirs = {}
      for _, run in ipairs(r.runs) do dirs[run.dir] = true end
      local n = 0
      for _ in pairs(dirs) do n = n + 1 end
      if n > 1 then count(stats, "multiDir") end
      local bombs = 0
      for _, c in ipairs(r.cleared) do
        local b = c.before
        if c.cause == "bomb" then bombs = bombs + 1 end
        if cell.bomb(b) ~= "" then count(stats, "bombsFired") end
        if cell.selected(b) and c.after == cell.HOLE then count(stats, "selectedCleared") end
        if cell.pinned(b) then count(stats, "pinnedCleared") end
        if c.after ~= cell.HOLE then count(stats, "staysLost") end
        if cell.kind(b) == "wild" then count(stats, "wildsCleared") end
        if cell.kind(b) == "obstacle" then count(stats, "obstaclesCleared") end
      end
      if bombs > 0 then count(stats, "bombClears") end
    end
  end
  local _ = before
end

local function fail(result, t, kind, message, extra)
  extra = extra or {}
  result.failure = { tick = t, kind = kind, message = message, before = extra.before, after = extra.after,
                     events = extra.events, actions = extra.actions }
  return result
end

function harness.run(o)
  local stats = o.stats
  local s = session.new(o.level, o.opts)
  local tl = s.timeline
  local keys = input.new()
  local dc = drawcheck.new(0)
  local result = { inputs = {}, ticks = 0 }
  local maxTicks = o.maxTicks or 20000
  local checkSeed = o.checkSeed or (o.opts and o.opts.seed) or 1
  local marks = { sim.snapshot(s.state) } -- the harness's own snapshots at each spawn (piece 1: tick 0)
  local known, knownEvents = { [0] = marks[1] }, {} -- the last RING ticks, and one in SAMPLE
  local clearEnds, ghost = {}, nil -- clearEnds[tick] = true: a clearing phase ends on that tick
  count(stats, "games")

  local e0 = invariants.checkState(s.state)
  if e0 then return fail(result, 0, "invariant", e0, { after = sim.snapshot(s.state) }) end
  local items = session.drawList(s, 0, 0)
  local d0 = drawcheck.check(dc, s.state, items, s.state.tick)
  if d0 then return fail(result, 0, "draw", "at level start: " .. d0, { after = sim.snapshot(s.state) }) end

  -- the harness's knowledge of the game after it went back to tick to: the future is gone.
  local function forget(to)
    for k in pairs(known) do if k > to then known[k] = nil end end
    for k in pairs(knownEvents) do if k > to then knownEvents[k] = nil end end
    while marks[#marks].tick > to do marks[#marks] = nil end
    drawcheck.reset(dc)
    clearEnds, ghost = {}, nil
  end

  -- the checks every trip back must pass (a rewind or a travel)
  local function afterTrip(kind, t, before, want)
    local state = s.state
    if want and not invariants.deepEqual(state, want) then
      local diff = "?"
      for k, v in pairs(want) do if not invariants.deepEqual(v, state[k]) then diff = k; break end end
      return fail(result, t, kind, string.format("going back to tick %d did not restore the state seen then (piece %d; differs in %s)",
        want.tick, want.pieces, diff), { before = before, after = sim.snapshot(state) })
    end
    local e = invariants.checkState(state)
    if e then return fail(result, t, kind, "after going back to tick " .. state.tick .. ": " .. e, { before = before, after = sim.snapshot(state) }) end
    if state.level ~= o.level then return fail(result, t, kind, "the restored state has another level") end
    if timeline.head(tl) ~= state.tick then return fail(result, t, kind, "the timeline's head is not the live tick") end
    if timeline.pieces(tl) ~= #marks then
      return fail(result, t, kind, timeline.pieces(tl) .. " pieces in the timeline after going back, expected " .. #marks)
    end
    if timeline.spawnTick(tl, #marks) ~= marks[#marks].tick then
      return fail(result, t, kind, "the timeline has piece " .. #marks .. " spawning at another tick")
    end
    if anim.busy(s.fx) or #s.finales > 0 then return fail(result, t, kind, "animations or the finale survived going back") end
    return nil
  end

  -- timeline.at (and events) of tick k against what the harness saw
  local function sameAsSeen(k, why)
    local want = known[k]
    if not want then return nil end
    local got = timeline.at(tl, k)
    if not invariants.deepEqual(got, want) then return why .. ": timeline.at(" .. k .. ") is not the state the game had at that tick" end
    local wantEvents = knownEvents[k]
    if k > 0 and wantEvents and not invariants.deepEqual(timeline.events(tl, k), wantEvents) then
      return why .. ": timeline.events(" .. k .. ") are not the events of that tick"
    end
    if timeline.pieceAt(tl, k) ~= want.pieces then return why .. ": timeline.pieceAt(" .. k .. ") is wrong" end
    local phase, from, to = timeline.phaseAt(tl, k)
    if phase ~= want.phase or from > k or to < k then return why .. ": timeline.phaseAt(" .. k .. ") is wrong" end
    return nil
  end

  for t = 1, maxTicks do
    local evs
    if o.driver then evs = o.driver(t, s) else evs = o.input[t] end
    if not evs then break end
    result.inputs[t] = evs
    result.ticks = t

    local before = sim.snapshot(s.state)
    local ok, err = pcall(function()
      -- trips back in time first
      for _, ev in ipairs(evs) do
        if string.sub(ev, 1, 1) == "<" then
          local to = math.max(0, timeline.head(tl) - tonumber(string.sub(ev, 2)))
          local from = before
          session.travel(s, to)
          count(stats, "travels")
          if from.phase ~= "falling" then count(stats, "travels_" .. from.phase) end
          forget(to)
          local want = known[to] or (marks[#marks].tick == to and marks[#marks]) or nil
          local f = afterTrip("travel", t, from, want)
          if f then return f end
          before = sim.snapshot(s.state)
        end
      end
      for _, ev in ipairs(evs) do
        local sign = string.sub(ev, 1, 1)
        local action = ACTION[string.sub(ev, 2, 2)]
        if sign == "+" then
          if session.accepts(s, action) then input.press(keys, action) end
        elseif sign == "-" then
          input.release(keys, action)
        end
      end

      local events, rewound, actions = session.tick(s, keys)
      local state = s.state
      if rewound then
        count(stats, "rewinds")
        count(stats, "rewinds_" .. before.phase)
        -- the spawn game.session's header names, from the harness's own snapshots
        local fresh = before.phase == "falling" and before.tick - marks[#marks].tick <= session.GRACE_TICKS
        if fresh and #marks > 1 then marks[#marks] = nil end
        if before.phase == "over" and #marks > 1 and buried(marks[#marks]) then marks[#marks] = nil end
        local want = marks[#marks]
        forget(want.tick)
        local f = afterTrip("rewind", t, before, want)
        if f then return f end
      elseif events then
        local e = invariants.check(before, actions, events, state)
        if e then return fail(result, t, "invariant", e, { before = before, after = sim.snapshot(state), events = events, actions = actions }) end
        drawcheck.events(dc, events, state.tick, state.config)
        tally(stats, events, before)
        if state.tick ~= before.tick then
          known[state.tick] = sim.snapshot(state)
          knownEvents[state.tick] = copy(events)
          local old = state.tick - harness.RING
          if old >= 0 then
            knownEvents[old] = nil
            if old % SAMPLE ~= checkSeed % SAMPLE then known[old] = nil end
          end
        end
        for _, ev in ipairs(events) do
          if ev.type == "spawned" then marks[#marks + 1] = known[state.tick] end
          if ev.type == "cleared" then clearEnds[state.tick + state.config.clearTicks] = true end
        end
        if ghost then
          sim.step(ghost.state, actions)
          ghost.left = ghost.left - 1
          if ghost.left == 0 then
            if not invariants.deepEqual(ghost.state, state) then
              return fail(result, t, "snapshot", "a state restored from a snapshot at tick " .. ghost.from
                .. " and given the same inputs differs from the game", { before = before, after = sim.snapshot(state) })
            end
            ghost = nil
            count(stats, "snapshotChecks")
          end
        end
        if not ghost and (t * 7 + checkSeed) % 61 == 0 then
          ghost = { state = sim.restore(sim.snapshot(state)), left = 20 + (t + checkSeed) % 200, from = state.tick }
        end
      end
      count(stats, "ticks")

      -- the timeline against the harness's own snapshots: a tick now and then, a scrub rarely
      local head = timeline.head(tl)
      if (t * 31 + checkSeed) % 11 == 0 then
        local r = (t * 7919 + checkSeed * 104729) % 1000003
        local k
        if r % 3 == 0 then k = marks[1 + r % #marks].tick                      -- a spawn, possibly long ago
        elseif r % 3 == 1 then k = head - r % math.min(harness.RING, head + 1)  -- a recent tick
        else k = (r % (head + 1)) - (r % (head + 1)) % SAMPLE + checkSeed % SAMPLE end -- a sampled one
        if k >= 0 and k <= head and known[k] then
          local e = sameAsSeen(k, "a random tick")
          if e then return fail(result, t, "timeline", e, { before = before, after = sim.snapshot(state) }) end
          count(stats, "atChecks")
        end
      end
      if (t * 17 + checkSeed) % 397 == 0 then
        local stride = 1 + (t + checkSeed) % 3
        for k = head, math.max(0, head - harness.RING + 1), -stride do
          local e = sameAsSeen(k, "scrubbing back from tick " .. head)
          if e then return fail(result, t, "timeline", e, { before = before, after = sim.snapshot(state) }) end
        end
        count(stats, "scrubChecks")
      end

      -- the finale: every clear's end-of-clear effect fires on the tick its clearing phase ends
      local f = session.takeFinale(s)
      if f and session.takeFinale(s) then
        return fail(result, t, "finale", "two end-of-clear effects fired on tick " .. state.tick)
      end
      local due = state.tick == before.tick + 1 and clearEnds[state.tick]
      if due then clearEnds[state.tick] = nil end
      if f and not due then
        return fail(result, t, "finale", "an end-of-clear effect fired at tick " .. state.tick
          .. " where no clearing phase ended", { before = before, after = sim.snapshot(state) })
      end
      if due and not (f and f.tick == state.tick) then
        return fail(result, t, "finale", "the clearing phase that ended at tick " .. state.tick
          .. " got no end-of-clear effect (crash sound, shake)", { before = before, after = sim.snapshot(state), events = events })
      end
      session.prune(s)

      for _, alpha in ipairs{ 0, ((t * 13 + checkSeed) % 97 + 1) / 99, 0.999 } do
        local list = session.drawList(s, alpha, 0)
        local d = drawcheck.check(dc, state, list, state.tick + alpha)
        if d then
          return fail(result, t, "draw", string.format("at tick %d + %.3f: %s", state.tick, alpha, d),
            { before = before, after = sim.snapshot(state), events = events, actions = actions })
        end
      end
    end)
    if not ok then return fail(result, t, "error", tostring(err), { before = before, after = sim.snapshot(s.state) }) end
    if result.failure then return result end
  end
  result.state = s.state
  result.session = s
  return result
end

return harness
