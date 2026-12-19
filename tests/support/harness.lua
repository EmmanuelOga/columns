-- tests.support.harness: plays one game headless through game.app, the loop every front end
-- drives (frontends.headless applies the frame events: game.input, the playhead and its rate,
-- the rewind key, core.timeline and core.sim, game.frame, the sounds, the recording), frame by
-- frame, and checks it:
--   * tests.support.invariants after every sim step;
--   * a release of the rewind key truncates the timeline at the playhead's tick and restores
--     the state the harness saw at that tick, keeps the playhead's fraction, resets game.input;
--     a trip back ("<n": session.travel) restores the state seen at that tick;
--   * the timeline against the harness's own snapshots: timeline.at and timeline.events of a
--     random recent tick, a spawn tick or a sampled older tick every few frames, and now and
--     then a backwards scrub over up to RING ticks;
--   * what game.frame draws at the playhead against the state and the events
--     (tests.support.drawcheck), every frame;
--   * purity and reversal symmetry: the frame at sampled playhead times of the forward pass is
--     kept (tests.support.framecheck.digest); while the playhead runs backwards every sample it
--     passes is drawn again by the game's own frame cache and must be identical; now and then
--     the samples are drawn again by a second cache in a random order and by a fresh cache;
--     after a release, the harness may play the forgotten future's inputs again ("replay"):
--     the samples up to the old head must come out identical;
--   * continuity: between consecutive playhead times (some frames), nothing drawn jumps but at
--     a spawn, a rotation, game over or the new bottom row of a rising floor
--     (framecheck.continuity);
--   * the sounds game.app played in each update are exactly game.frame.cues of the update (drawn
--     again by another cache) and the frame's own, none while rewinding (the rewind loop instead,
--     at the rewind speed, silenced by the release), and include the crackers of every clear
--     stepped and the crash of every clearing phase that ended;
--   * every key press the game accepted acts on the first tick stepped after it;
--   * the frame checked is the one game.app presented;
--   * on some ticks, a snapshot restored and stepped with the same inputs stays identical to
--     the game for a while (snapshot / restore / replay).
--
--   harness.run(o) -> result
--     o = { level = level table, opts = session opts (seed, w, h, config),
--           driver = function(f, session) -> frame events | false (stop)   -- a policy, or
--           input  = array of frame events (a recorded or shrunk game),
--           maxTicks = frames at most, stats = coverage table to add to (optional), checkSeed = n }
--     frame events: array of "+a" (key of action a pressed) and "-a" (released), a one of the
--     letters below (w is the rewind key), "<n": go back n ticks at once (session.travel),
--     "~x": this frame lasts x ticks (default 1), "*x": the playback rate is x from now on.
--     They are applied before the frame advances, as love's key callbacks are.
--     result = { failure = nil | { tick (the frame), kind, message, before, after, events, actions },
--                inputs = the frame events used, ticks = frames played, state = final state }
--   harness.encode(frames) / harness.decode(text)   "3 +l -l +h-h +w 40 -w ~0.5 ..." (numbers:
--                                                   idle frames)
--   harness.RING          how many recent ticks the harness keeps snapshots of
--   harness.LETTERS       action -> letter (l r u d s h, w = rewind)

local sim        = require("core.sim")
local cell       = require("core.cell")
local input      = require("game.input")
local timeline   = require("core.timeline")
local frame      = require("game.frame")
local view       = require("game.view")
local headless   = require("frontends.headless")
local invariants = require("tests.support.invariants")
local drawcheck  = require("tests.support.drawcheck")
local framecheck = require("tests.support.framecheck")

local harness = {}

harness.RING = 300
local SAMPLE = 97 -- besides the ring, the state of one tick in SAMPLE is kept for the whole game

-- the frame events are frontends.headless's (it applies them through game.app)
harness.LETTERS = headless.LETTERS
harness.ACTION = headless.ACTION
harness.encode = headless.encode
harness.decode = headless.decode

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
local function tally(stats, events)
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
      for _, c in ipairs(r.cleared) do
        local b = c.before
        if cell.bomb(b) ~= "" then count(stats, "bombsFired") end
        if cell.selected(b) and c.after == cell.HOLE then count(stats, "selectedCleared") end
        if cell.pinned(b) then count(stats, "pinnedCleared") end
        if c.after ~= cell.HOLE then count(stats, "staysLost") end
        if cell.kind(b) == "wild" then count(stats, "wildsCleared") end
        if cell.kind(b) == "obstacle" then count(stats, "obstaclesCleared") end
      end
    end
  end
end

local function fail(result, f, kind, message, extra)
  extra = extra or {}
  result.failure = { tick = f, kind = kind, message = message, before = extra.before, after = extra.after,
                     events = extra.events, actions = extra.actions }
  return result
end

local function keyOf(T) return string.format("%.17g", T) end

function harness.run(o)
  local stats = o.stats
  local hopts = {}
  for k, v in pairs(o.opts or {}) do hopts[k] = v end
  hopts.options = {}
  local h = headless.new(o.level, hopts) -- the game, through game.app's loop
  local g = h.game
  local s = g.session
  local tl = s.timeline
  local keys = g.keys
  local pressed = {} -- game actions pressed (and accepted) since the last tick stepped
  local dc = drawcheck.new(0)
  local cacheB = frame.new() -- the checker's own frame cache: random orders
  local result = { inputs = {}, ticks = 0, session = s }
  local maxFrames = o.maxTicks or 20000
  local checkSeed = o.checkSeed or (o.opts and o.opts.seed) or 1
  local spawns = { sim.snapshot(s.state) } -- snapshots at each spawn (piece 1: tick 0)
  local known, knownEvents = { [0] = spawns[1] }, {} -- the last RING ticks, and one in SAMPLE
  local inputs = {} -- the actions of every tick of the current timeline
  local samples, sampleList = {}, {} -- digests of the frame at playhead times of the forward pass
  local ghost
  local replay -- after a release: play the forgotten future's inputs again, up to this tick
  local oldInputs
  count(stats, "games")
  local OPTS = {} -- frames compared with the same options

  local e0 = invariants.checkState(s.state)
  if e0 then return fail(result, 0, "invariant", e0, { after = sim.snapshot(s.state) }) end

  local function stateAt(n) if n == timeline.head(tl) then return s.state end return timeline.at(tl, n) end

  local function drawn(T, why)
    local data = h.last -- the frame the game presented
    local n = data.tick
    local d = drawcheck.check(dc, stateAt(n), data, T)
    if d then return string.format("%s, drawn at T = %.4f (tick %d): %s", why, T, n, d) end
    return nil
  end

  -- the harness's knowledge of the game after it went back to tick to: the future is gone.
  local function forget(to)
    for k in pairs(known) do if k > to then known[k] = nil end end
    for k in pairs(knownEvents) do if k > to then knownEvents[k] = nil end end
    while spawns[#spawns].tick > to do spawns[#spawns] = nil end
    drawcheck.truncate(dc, to)
    ghost = nil
  end

  local function dropSamples(after)
    while #sampleList > 0 and sampleList[#sampleList] >= after do
      samples[keyOf(sampleList[#sampleList])] = nil
      sampleList[#sampleList] = nil
    end
  end
  -- the first index of a sample >= T
  local function firstAtLeast(T)
    local lo, hi = 1, #sampleList + 1
    while lo < hi do
      local mid = math.floor((lo + hi) / 2)
      if sampleList[mid] < T then lo = mid + 1 else hi = mid end
    end
    return lo
  end
  -- FRAMEDEBUG=1 keeps the frames themselves: a purity failure shows where they differ
  local debugFrames = os.getenv("FRAMEDEBUG") and {}
  local function addSample(T, digest)
    if debugFrames then debugFrames[keyOf(T)] = framecheck.serialize(frame.at(frame.new(), tl, T, OPTS)) end
    samples[keyOf(T)] = digest
    table.insert(sampleList, firstAtLeast(T), T)
  end

  -- the checks every trip back must pass
  local function afterTrip(kind, f, before, want)
    local state = s.state
    if want and not invariants.deepEqual(state, want) then
      local diff = "?"
      for k, v in pairs(want) do if not invariants.deepEqual(v, state[k]) then diff = k; break end end
      return fail(result, f, kind, string.format("going back to tick %d did not restore the state seen then (piece %d; differs in %s)",
        want.tick, want.pieces, diff), { before = before, after = sim.snapshot(state) })
    end
    local e = invariants.checkState(state)
    if e then return fail(result, f, kind, "after going back to tick " .. state.tick .. ": " .. e, { before = before, after = sim.snapshot(state) }) end
    if state.level ~= o.level then return fail(result, f, kind, "the restored state has another level") end
    if timeline.head(tl) ~= state.tick then return fail(result, f, kind, "the timeline's head is not the live tick") end
    if timeline.pieces(tl) ~= #spawns then
      return fail(result, f, kind, timeline.pieces(tl) .. " pieces in the timeline after going back, expected " .. #spawns)
    end
    if timeline.spawnTick(tl, #spawns) ~= spawns[#spawns].tick then
      return fail(result, f, kind, "the timeline has piece " .. #spawns .. " spawning at another tick")
    end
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

  local function samePast(T, cache, why)
    local want = samples[keyOf(T)]
    if not want then return nil end
    local got = framecheck.digest(frame.at(cache, tl, T, OPTS))
    if got ~= want then
      local extra = ""
      if debugFrames and debugFrames[keyOf(T)] then
        local a, b = debugFrames[keyOf(T)], framecheck.serialize(frame.at(cache, tl, T, OPTS))
        local i = 1
        while i <= #a and a:sub(i, i) == b:sub(i, i) do i = i + 1 end
        extra = "\n  then: " .. a:sub(math.max(1, i - 150), i + 150) .. "\n  now:  " .. b:sub(math.max(1, i - 150), i + 150)
      end
      return string.format("%s: the frame at T = %.17g differs from the one drawn there on the way forward", why, T) .. extra
    end
    return nil
  end

  -- the discrete moments: at a spawn, a rotation, game over (the piece), the new bottom row of a
  -- rising floor (a gem appears); a piece waiting for the lock's gems after its spawn appears
  -- within frame.MOTION.HARD + HANDOFF ticks of it
  local allowedJump = function(T, kind)
    local k = math.floor(T + 0.5)
    local head = timeline.head(tl)
    if math.abs(T - k) < 1e-4 and k >= 1 and k <= head then
      for _, e in ipairs(timeline.events(tl, k)) do
        if kind == "piece" and (e.type == "spawned" or e.type == "rotated" or e.type == "over") then return true end
        if kind == "appear" and e.type == "floorRose" then return true end
        if kind == "appear" and e.type == "locked" then
          -- the gems of a piece that was still waiting (never drawn) appear on the lock's slide
          for j = math.max(1, k - frame.MOTION.HARD - frame.MOTION.HANDOFF), k - 1 do
            for _, e2 in ipairs(timeline.events(tl, j)) do if e2.type == "locked" then return true end end
          end
        end
      end
    end
    if kind == "piece" then
      local ks = timeline.spawnTick(tl, timeline.pieceAt(tl, math.min(head, math.floor(T))))
      if ks and ks >= 1 and T - ks <= frame.MOTION.SIDE + frame.MOTION.HARD + frame.MOTION.HANDOFF then
        for _, e in ipairs(timeline.events(tl, ks)) do if e.type == "locked" then return true end end
      end
    end
    return false
  end

  -- the sounds game.app played in the last update: exactly game.frame.cues of (T0, T] (computed
  -- again by another cache) and the frame's own (the rolling score, an overlapping piece, the
  -- timer's alarm), none while rewinding (the rewind loop instead, at the rewind speed), and
  -- the crackers of every clear stepped and the crash of every clearing phase that ended
  local function cuesCheck(T0, T, steps, head)
    local played = {}
    for i = #h.cues, 1, -1 do
      local c = h.cues[i]
      if c.update ~= h.updates then break end
      table.insert(played, 1, c)
    end
    if s.isRewinding then
      if #played > 0 then return #played .. " sounds played while rewinding (" .. played[1].name .. ")" end
      if h.rewindSound ~= -s.rate then return "the rewind sound is at " .. tostring(h.rewindSound) .. ", the rewind speed is " .. -s.rate end
      return nil
    end
    if h.rewindSound ~= nil then return "the rewind sound plays while not rewinding" end
    if T <= T0 then
      if #played > 0 then return #played .. " sounds played in an update that did not go forward" end
      return nil
    end
    local want = frame.cues(cacheB, tl, T0, T, g.options)
    local data = h.last
    if data.score.rolling then want[#want + 1] = { name = "score" } end
    if data.piece and data.piece.blink then want[#want + 1] = { name = "nonfit" } end
    if o.level.timer and data.timer and view.timerCritical(data.timer) then want[#want + 1] = { name = "alarm" } end
    local function show(list)
      local out = {}
      for _, c in ipairs(list) do out[#out + 1] = c.name end
      return table.concat(out, ",")
    end
    local same = #want == #played
    for i = 1, #want do
      local a, b = want[i], played[i]
      if not b or a.name ~= b.name or a.pitch ~= b.pitch or a.volume ~= b.volume then same = false; break end
    end
    if not same then
      return string.format("for (%.4f, %.4f] the game played [%s], expected [%s]", T0, T, show(played), show(want))
    end
    local have = {}
    for _, c in ipairs(played) do have[c.name] = (have[c.name] or 0) + 1 end
    local need = {}
    for _, st in ipairs(steps) do
      for _, e in ipairs(st.events) do if e.type == "cleared" then need.crackers = (need.crackers or 0) + 1 end end
    end
    for _, r in ipairs(dc.recs) do
      local e = r.kind == "clear" and r.tick + s.state.config.clearTicks
      if e and e > T0 and e <= T and e <= head then need.destroy = (need.destroy or 0) + 1 end
    end
    for name, nWant in pairs(need) do
      if (have[name] or 0) < nWant then
        return string.format("%d %s sounds for (%.4f, %.4f], expected %d", have[name] or 0, name, T0, T, nWant)
      end
    end
    return nil
  end

  local hooks = {}
  local before, stepFailure
  hooks.actions = function(tick, actions)
    if replay and tick <= replay then return copy(oldInputs[tick] or {}) end
    return actions
  end
  hooks.before = function(state) before = sim.snapshot(state) end
  hooks.after = function(state, actions, events)
    if stepFailure then return end
    local e = invariants.check(before, actions, events, state)
    if e then stepFailure = { "invariant", e, before, events, actions }; return end
    drawcheck.events(dc, events, state.tick, state.config, before)
    tally(stats, events)
    inputs[state.tick] = copy(actions)
    known[state.tick] = sim.snapshot(state)
    knownEvents[state.tick] = copy(events)
    local old = state.tick - harness.RING
    if old >= 0 then
      knownEvents[old] = nil
      if old % SAMPLE ~= checkSeed % SAMPLE then known[old] = nil end
    end
    for _, ev in ipairs(events) do
      if ev.type == "spawned" then spawns[#spawns + 1] = known[state.tick] end
    end
    if ghost then
      sim.step(ghost.state, actions)
      ghost.left = ghost.left - 1
      if ghost.left == 0 then
        if not invariants.deepEqual(ghost.state, state) then
          stepFailure = { "snapshot", "a state restored from a snapshot at tick " .. ghost.from
            .. " and given the same inputs differs from the game", before, events, actions }
          return
        end
        ghost = nil
        count(stats, "snapshotChecks")
      end
    end
    if not ghost and (state.tick * 7 + checkSeed) % 61 == 0 then
      ghost = { state = sim.restore(sim.snapshot(state)), left = 20 + (state.tick + checkSeed) % 200, from = state.tick }
    end
  end

  local lastT = s.T
  local d0 = drawn(0, "at level start")
  if d0 then return fail(result, 0, "draw", d0, { after = sim.snapshot(s.state) }) end

  for f = 1, maxFrames do
    local evs
    if o.driver then evs = o.driver(f, s) else evs = o.input[f] end
    if not evs then break end
    result.inputs[f] = evs
    result.ticks = f

    local beforeFrame = sim.snapshot(s.state)
    local ok, err = pcall(function()
      local on = {}
      on.travel = function(to)
        count(stats, "travels")
        forget(to)
        dropSamples(to + 1)
        replay = nil
        local want = known[to] or (spawns[#spawns].tick == to and spawns[#spawns]) or nil
        local fl = afterTrip("travel", f, beforeFrame, want)
        if fl then return fl end
        lastT = s.T
        return nil
      end
      on.rate = function() count(stats, "rates") end
      on.press = function(action, res, accepted, phase)
        if action == "rewind" then
          if res == "rewind" then
            count(stats, "rewinds")
            if phase ~= "falling" then count(stats, "rewinds_" .. phase) end
          end
        elseif accepted then
          pressed[#pressed + 1] = action
        end
        return nil
      end
      on.release = function(action, t, T, head)
        if action ~= "rewind" or t == nil then return nil end
        pressed = {} -- (game.input is reset: the presses before it are forgotten)
        if T < head and t ~= math.floor(T) then
          return fail(result, f, "rewind", string.format("released at T = %.4f, the timeline was truncated at %d", T, t))
        end
        if s.T ~= T then return fail(result, f, "rewind", "the release moved the playhead") end
        for _, a in ipairs(input.ACTIONS) do
          if input.held(keys, a) then return fail(result, f, "rewind", "the key of " .. a .. " is still held after the release") end
        end
        if h.rewindSound ~= nil then return fail(result, f, "cues", "the rewind sound plays on after the release") end
        if t < head then
          count(stats, "releases")
          count(stats, "rewound", head - t)
          forget(t)
          local want = known[t] or (spawns[#spawns].tick == t and spawns[#spawns]) or nil
          local fl = afterTrip("rewind", f, beforeFrame, want)
          if fl then return fl end
          -- play the forgotten future again with the same inputs, or forget its frames
          if (f + checkSeed) % 3 == 0 then
            -- (a release during a replay keeps the replay's end: the inputs up to it are
            -- still those of the samples' pass)
            if not replay then oldInputs = {} end
            for k = t + 1, head do oldInputs[k] = inputs[k] end
            replay = math.max(replay or 0, head)
            count(stats, "replays")
          else
            replay = nil
            oldInputs = {}
            dropSamples(t + 1)
          end
        end
        return nil
      end

      local replaying = replay -- (the ticks up to it take the forgotten future's inputs)
      local stop, _, steps = headless.frame(h, evs, on, hooks)
      if stop then return stop end
      local T0 = h.T0 -- the playhead after the frame's events, before the update
      if stepFailure then
        local sf = stepFailure
        stepFailure = nil
        return fail(result, f, sf[1], sf[2], { before = sf[3], after = sim.snapshot(s.state), events = sf[4], actions = sf[5] })
      end
      local T = s.T
      if replay and timeline.head(tl) >= replay then replay = nil end
      count(stats, "ticks", #steps)
      count(stats, "frames")

      -- every key press the game accepted acts on the first tick stepped after it (game.input:
      -- presses are queued; a replay of a forgotten future replaces the inputs)
      if #steps > 0 then
        if not (replaying and steps[1].tick <= replaying) then
          for _, a in ipairs(pressed) do
            if not steps[1].actions[a] then
              return fail(result, f, "input", "the press of " .. a .. " did not act on tick " .. steps[1].tick,
                { after = sim.snapshot(s.state), actions = steps[1].actions })
            end
          end
        end
        pressed = {}
      end

      -- the timeline against the harness's own snapshots: a tick now and then, a scrub rarely
      local head = timeline.head(tl)
      if (f * 31 + checkSeed) % 11 == 0 then
        local r = (f * 7919 + checkSeed * 104729) % 1000003
        local k
        if r % 3 == 0 then k = spawns[1 + r % #spawns].tick
        elseif r % 3 == 1 then k = head - r % math.min(harness.RING, head + 1)
        else k = (r % (head + 1)) - (r % (head + 1)) % SAMPLE + checkSeed % SAMPLE end
        if k >= 0 and k <= head and known[k] then
          local e = sameAsSeen(k, "a random tick")
          if e then return fail(result, f, "timeline", e, { after = sim.snapshot(s.state) }) end
          count(stats, "atChecks")
        end
      end
      if (f * 17 + checkSeed) % 397 == 0 then
        local stride = 1 + (f + checkSeed) % 3
        for k = head, math.max(0, head - harness.RING + 1), -stride do
          local e = sameAsSeen(k, "scrubbing back from tick " .. head)
          if e then return fail(result, f, "timeline", e, { after = sim.snapshot(s.state) }) end
        end
        count(stats, "scrubChecks")
      end

      -- what the game presented at the playhead
      local d = drawn(T, "frame " .. f)
      if d then
        local lastStep = steps[#steps]
        return fail(result, f, "draw", d, { after = sim.snapshot(s.state), events = lastStep and lastStep.events, actions = lastStep and lastStep.actions })
      end

      -- the sounds the game played in this update
      local e = cuesCheck(T0, T, steps, head)
      if e then return fail(result, f, "cues", e) end

      -- purity: keep the forward pass's frames; compare them when passed again
      if T > lastT then
        -- samples passed again (after a release whose future is replayed with the same inputs)
        for i = firstAtLeast(lastT), #sampleList do
          local S = sampleList[i]
          if S > T then break end
          if S > lastT and S < head + 1 then
            local e = samePast(S, s.frames, replay and "replaying the same inputs after a rewind" or "passing again")
            if e then return fail(result, f, "purity", e) end
            if replay then count(stats, "replayChecks") end
          end
        end
        if not replay and ((f * 13 + checkSeed) % 5 == 0 or T == math.floor(T)) and not samples[keyOf(T)] then
          addSample(T, framecheck.digest(frame.at(s.frames, tl, T, OPTS)))
        end
      elseif T < lastT then
        -- running backwards: every sample passed is drawn again by the game's own cache
        for i = firstAtLeast(T), #sampleList do
          local S = sampleList[i]
          if S >= lastT then break end
          local e = samePast(S, s.frames, "running backwards")
          if e then return fail(result, f, "symmetry", e) end
          count(stats, "symmetryChecks")
        end
      end
      -- and in a random order by a second cache; now and then by a fresh one
      if #sampleList > 0 and (f * 19 + checkSeed) % 23 == 0 then
        for j = 1, 4 do
          local S = sampleList[1 + (f * 7 + j * 101 + checkSeed) % #sampleList]
          if S < head + 1 or s.state.phase == "won" or s.state.phase == "over" then
            local e = samePast(S, cacheB, "drawn by another cache in a random order")
            if e then return fail(result, f, "purity", e) end
            count(stats, "purityChecks")
          end
        end
      end
      if #sampleList > 0 and (f * 3 + checkSeed) % 1499 == 0 then
        local S = sampleList[1 + (f + checkSeed) % #sampleList]
        if S < head + 1 then
          local e = samePast(S, frame.new(), "drawn by a fresh cache")
          if e then return fail(result, f, "purity", e) end
          count(stats, "freshChecks")
        end
      end

      -- continuity between the previous playhead and this one
      if T ~= lastT and math.abs(T - lastT) <= 2 and (f * 5 + checkSeed) % 4 == 0 then
        local a, b = math.min(T, lastT), math.max(T, lastT)
        local e = framecheck.continuity(function(x) return frame.at(cacheB, tl, x, OPTS) end, a, b, allowedJump, { budget = 60 })
        if e then return fail(result, f, "continuity", string.format("between T = %.5f and %.5f: %s", a, b, e), { after = sim.snapshot(s.state) }) end
        count(stats, "continuityChecks")
      end
      lastT = T
    end)
    if not ok then return fail(result, f, "error", tostring(err), { before = beforeFrame, after = sim.snapshot(s.state) }) end
    if err then return err end
    if result.failure then return result end
  end
  result.state = s.state
  result.session = s
  return result
end

return harness
