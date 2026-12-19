-- tests.support.harness: plays one game headless through game.session (exactly what the game
-- screen drives: game.input, core.sim, game.history, game.anim, the finale, the recording) and
-- checks it at every tick:
--   * tests.support.invariants after every sim step;
--   * a rewind restores exactly the checkpoint the header of game.history names, taken from the
--     harness's own snapshots at each spawn, and leaves no animation or finale behind;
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
--     letters below. They are applied before the tick, as love's key callbacks are.
--     result = { failure = nil | { tick, kind, message, before, after, events, actions },
--                inputs = the tick events used, ticks = ticks played, state = final state }
--   harness.encode(ticks) / harness.decode(text)   "3 +l -l +h-h ..." (numbers: idle ticks)
--   harness.LETTERS      action -> letter (l r u d s h, w = rewind)

local sim        = require("core.sim")
local cell       = require("core.cell")
local board      = require("core.board")
local input      = require("game.input")
local anim       = require("game.anim")
local history    = require("game.history")
local session    = require("game.session")
local invariants = require("tests.support.invariants")
local drawcheck  = require("tests.support.drawcheck")

local harness = {}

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
      for ev in string.gmatch(token, "[%+%-]%a") do evs[#evs + 1] = ev end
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
  local keys = input.new()
  local dc = drawcheck.new(0)
  local result = { inputs = {}, ticks = 0 }
  local maxTicks = o.maxTicks or 20000
  local checkSeed = o.checkSeed or (o.opts and o.opts.seed) or 1
  local marks = { sim.snapshot(s.state) } -- the harness's own checkpoints: start, then each spawn
  local clearEnds, ghost = {}, nil -- clearEnds[tick] = true: a clearing phase ends on that tick
  count(stats, "games")

  local e0 = invariants.checkState(s.state)
  if e0 then return fail(result, 0, "invariant", e0, { after = sim.snapshot(s.state) }) end
  local items = session.drawList(s, 0, 0)
  local d0 = drawcheck.check(dc, s.state, items, s.state.tick)
  if d0 then return fail(result, 0, "draw", "at level start: " .. d0, { after = sim.snapshot(s.state) }) end

  for t = 1, maxTicks do
    local evs
    if o.driver then evs = o.driver(t, s) else evs = o.input[t] end
    if not evs then break end
    result.inputs[t] = evs
    result.ticks = t

    local before = sim.snapshot(s.state)
    local ok, err = pcall(function()
      for _, ev in ipairs(evs) do
        local action = ACTION[string.sub(ev, 2, 2)]
        if string.sub(ev, 1, 1) == "+" then
          if session.accepts(s, action) then input.press(keys, action) end
        else
          input.release(keys, action)
        end
      end

      local events, rewound, actions = session.tick(s, keys)
      local state = s.state
      if rewound then
        count(stats, "rewinds")
        count(stats, "rewinds_" .. before.phase)
        -- the checkpoint game.history's header names, from the harness's own snapshots
        local fresh = before.phase == "falling" and before.tick - marks[#marks].tick <= history.GRACE_TICKS
        if fresh and #marks > 1 then marks[#marks] = nil end
        if before.phase == "over" and #marks > 1 and buried(marks[#marks]) then marks[#marks] = nil end
        local want = marks[#marks]
        if not invariants.deepEqual(state, want) then
          local diff = "?"
          for k, v in pairs(want) do if not invariants.deepEqual(v, state[k]) then diff = k; break end end
          return fail(result, t, "rewind", "the rewind did not restore the checkpoint of piece " .. want.pieces
            .. " (differs in " .. diff .. ")", { before = before, after = sim.snapshot(state) })
        end
        if state.level ~= o.level then return fail(result, t, "rewind", "the restored state has another level") end
        if history.count(s.checkpoints) ~= #marks then
          return fail(result, t, "rewind", history.count(s.checkpoints) .. " checkpoints after the rewind, expected " .. #marks)
        end
        if anim.busy(s.fx) or #s.finales > 0 then return fail(result, t, "rewind", "animations or the finale survived the rewind") end
        drawcheck.reset(dc)
        clearEnds, ghost = {}, nil
      elseif events then
        local e = invariants.check(before, actions, events, state)
        if e then return fail(result, t, "invariant", e, { before = before, after = sim.snapshot(state), events = events, actions = actions }) end
        drawcheck.events(dc, events, state.tick, state.config)
        tally(stats, events, before)
        for _, ev in ipairs(events) do
          if ev.type == "spawned" then marks[#marks + 1] = sim.snapshot(state) end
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
