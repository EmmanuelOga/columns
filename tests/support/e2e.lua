-- tests.support.e2e: a whole level played end to end through game.app, the loop every front end
-- drives, by frontends.headless: a policy presses and releases keys like a player (rewinds
-- included: taps, holds, out of game over), updates last 1 tick or sometimes half or two (30
-- and 120 frames per second), until the level is won or lost and the policy is done. Checked on
-- every update:
--   * every sim step: tests.support.invariants, and what is drawn against it (drawcheck)
--   * the frame presented is the one game.frame gives for the playhead (drawn again by another
--     cache every third update, by a fresh one now and then): no state outside the timeline
--   * the sounds played are exactly game.frame.cues for the update plus the frame's own (score,
--     nonfit, alarm), a crackers per clear stepped, none while rewinding (the rewind loop at the
--     rewind speed instead), silence after a release
--   * every accepted key press acts on the first tick stepped after it
--   * a release of the rewind key resumes at floor(T), with the keys reset
--   * the end is reported ("over" / "won") exactly when the level ended and its message left the
--     screen, never while rewinding; a win saves the progress (the next level)
--   * the recording saved when the level is left replays (tests.support.replayer) to the same
--     final state with no violation
--
--   e2e.play(level, o) -> report { failure = nil | message, ended = { over = n, won = n },
--                                  updates, ticks, clears, rewinds, cues }
--     o = { seed, style (tests.support.policy), maxUpdates = updates of the policy (default 600:
--           then hard drops until the level ends), number }

local sim        = require("core.sim")
local timeline   = require("core.timeline")
local input      = require("game.input")
local frame      = require("game.frame")
local view       = require("game.view")
local app        = require("game.app")
local loader     = require("game.levelLoader")
local headless   = require("frontends.headless")
local invariants = require("tests.support.invariants")
local drawcheck  = require("tests.support.drawcheck")
local framecheck = require("tests.support.framecheck")
local policy     = require("tests.support.policy")
local prop       = require("tests.support.prop")

local e2e = {}

local function sessionOptions(g)
  local s, o = g.session, {}
  for k, v in pairs(g.options) do o[k] = v end
  o.rate, o.rewinding, o.notes = s.rate, s.isRewinding, s.notes
  return o
end

function e2e.play(level, o)
  local gen = prop.gen(o.seed)
  local driver = policy.driver(prop.gen(gen:seed()), o.style or "chaos")
  local h = headless.new(level, { seed = o.seed, number = o.number })
  local g = h.game
  local s = g.session
  local tl = s.timeline
  local dc = drawcheck.new(0)
  local cacheB = frame.new()
  local report = { ended = { over = 0, won = 0 }, updates = 0, ticks = 0, clears = 0, rewinds = 0, cues = 0 }
  local maxUpdates = o.maxUpdates or 600
  local failure
  local function fail(msg)
    failure = failure or string.format("update %d (T = %.4f, tick %d): %s", report.updates, s.T, s.state.tick, msg)
    return failure
  end

  local before
  local hooks = {
    before = function(state) before = sim.snapshot(state) end,
    after = function(state, actions, events)
      if failure then return end
      local e = invariants.check(before, actions, events, state)
      if e then fail("invariant: " .. e) end
      drawcheck.events(dc, events, state.tick, state.config, before)
    end,
  }
  local pressed = {}
  local on = {
    press = function(action, res, accepted)
      if action == "rewind" then
        if res == "rewind" then report.rewinds = report.rewinds + 1 end
      elseif accepted then
        pressed[#pressed + 1] = action
      end
    end,
    release = function(action, t, T, head)
      if action ~= "rewind" or t == nil then return nil end
      pressed = {}
      if t ~= math.floor(math.min(T, head)) then return fail("the rewind key released at T = " .. T .. " resumed at tick " .. t) end
      if s.T ~= T then return fail("the release moved the playhead") end
      if s.state.tick ~= t or timeline.head(tl) ~= t then return fail("the release did not resume at tick " .. t) end
      for _, a in ipairs(input.ACTIONS) do
        if input.held(g.keys, a) then return fail("the key of " .. a .. " is still held after the release") end
      end
      if h.rewindSound ~= nil then return fail("the rewind sound plays on after the release") end
      local e = invariants.checkState(s.state)
      if e then return fail("after the release: " .. e) end
      drawcheck.truncate(dc, t)
      return nil
    end,
  }

  -- after the policy (or maxUpdates): hard drops until the level ends; after a game over the
  -- rewind key held for 90 updates (back to life) and hard drops until it ends again; then idle
  -- for a while (a game always ends)
  local finishing, finished, held = false, 0, nil
  local function finish(n)
    if held then
      held = held + 1
      if held < 90 then return {} end
      held = false
      return { "-w" }
    end
    if s.isRewinding then return { "-w" } end
    if h.result then
      if h.result == "over" and held == nil then held = 0; return { "+w" } end
      finished = finished + 1
      return finished <= 30 and {} or false
    end
    if s.state.phase == "falling" and n % 3 == 0 then return { "+h", "-h" } end
    return {}
  end

  local wasEnded
  for n = 1, maxUpdates + 6000 do
    local evs = not finishing and n <= maxUpdates and driver(n, s)
    if not evs then
      finishing = true
      evs = finish(n)
      if not evs then break end
    end
    local frameEvs = {}
    for i, ev in ipairs(evs) do frameEvs[i] = ev end
    local r = gen:int(1, 20)
    if r == 1 then frameEvs[#frameEvs + 1] = "~0.5" elseif r == 2 then frameEvs[#frameEvs + 1] = "~2" end
    local ncues = #h.cues
    local stop, result, steps = headless.frame(h, frameEvs, on, hooks)
    if stop or failure then break end
    report.updates = n
    report.ticks = report.ticks + #steps
    local T0, T = h.T0, s.T
    local head = timeline.head(tl)
    local data = h.last

    -- the presented frame: drawn against the state, and the same from another cache
    local stateAt = data.tick == head and s.state or timeline.at(tl, data.tick)
    local d = drawcheck.check(dc, stateAt, data, T)
    if d then fail("drawn: " .. d); break end
    if n % 3 == 0 and not invariants.deepEqual(data, frame.at(cacheB, tl, T, sessionOptions(g))) then
      fail("the presented frame is not the frame another cache draws at T"); break
    end
    if n % 101 == 0 and framecheck.digest(data) ~= framecheck.digest(frame.at(frame.new(), tl, T, sessionOptions(g))) then
      fail("the presented frame is not the frame a fresh cache draws at T"); break
    end

    -- the sounds of this update
    local played = {}
    for i = ncues + 1, #h.cues do played[#played + 1] = h.cues[i] end
    report.cues = report.cues + #played
    local cleared = 0
    for _, st in ipairs(steps) do
      for _, e in ipairs(st.events) do if e.type == "cleared" then cleared = cleared + 1 end end
    end
    report.clears = report.clears + cleared
    if s.isRewinding then
      if #played > 0 then fail(#played .. " sounds played while rewinding"); break end
      if h.rewindSound ~= -s.rate then fail("the rewind loop is not at the rewind speed"); break end
    else
      if h.rewindSound ~= nil then fail("the rewind loop plays while not rewinding"); break end
      local want = T > T0 and frame.cues(cacheB, tl, T0, T, g.options) or {}
      if T > T0 then
        if data.score.rolling then want[#want + 1] = { name = "score" } end
        if data.piece and data.piece.blink then want[#want + 1] = { name = "nonfit" } end
        if level.timer and data.timer and view.timerCritical(data.timer) then want[#want + 1] = { name = "alarm" } end
      end
      local ok = #want == #played
      for i = 1, #want do
        local a, b = want[i], played[i]
        if not b or a.name ~= b.name or a.pitch ~= b.pitch or a.volume ~= b.volume then ok = false; break end
      end
      local crackers = 0
      for _, c in ipairs(played) do if c.name == "crackers" then crackers = crackers + 1 end end
      if not ok then fail(string.format("played %d sounds, game.frame.cues gives %d", #played, #want)); break end
      if crackers ~= cleared then fail(string.format("%d clears stepped, %d crackers played", cleared, crackers)); break end
    end

    -- every accepted press acted on the first tick stepped after it
    if #steps > 0 then
      for _, a in ipairs(pressed) do
        if not steps[1].actions[a] then fail("the press of " .. a .. " did not act on tick " .. steps[1].tick); break end
      end
      pressed = {}
      if failure then break end
    end

    -- the end
    local ended = not s.isRewinding and T >= head + 1 and data.osd == nil and (data.phase == "over" or data.phase == "won")
    if (result ~= nil) ~= ended or (result and result ~= data.phase) then
      fail("the loop reported " .. tostring(result) .. ", the level " .. (ended and "ended" or "goes on")); break
    end
    if result and not wasEnded then
      report.ended[result] = report.ended[result] + 1
      if result == "won" and type(o.number) == "number" and h.reached ~= (loader.after(o.number) or o.number + 1) then
        fail("a win did not save the progress"); break
      end
    end
    wasEnded = result
  end

  if not failure then
    app.leave(g)
    local name, data = next(h.saved)
    if not data then
      fail("no recording was saved")
    else
      local summary = require("tests.support.replayer").run(data, { loadLevel = function() return level end })
      if summary.violation then fail("the recording " .. name .. " replays with a violation: " .. summary.violation.message)
      elseif summary.same ~= true then fail("the recording " .. name .. " replays to another state") end
    end
  end
  report.failure = failure
  report.state = s.state
  return report
end

return e2e
