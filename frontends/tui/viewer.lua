-- frontends.tui.viewer: the replay viewer of the terminal front end (mise run tui -- --replay
-- <recording>): a game.recording played back with a playhead that can pause, step one tick,
-- run at any speed in both directions and jump to the marks. Pure Lua; the loop
-- (frontends/tui/loop.lua) feeds it keys and time and draws its frames.
--
-- A recording is a journal: when the player went back in time (released the rewind key) the
-- future after that tick was forgotten and play went on from there. Each stretch between two
-- trips back is a branch; the viewer shows one branch at a time (the last one first, the game as
-- it ended) built by frontends.headless.playRecording up to that trip, and a mark switches to
-- the branch it was made in.
--
--   local v = viewer.new(data, loadLevel, o)    o.options: game.frame options
--   viewer.key(v, name) -> "quit" | nil         space pause / play, left / right one tick back /
--                                               forward (paused), up / down faster / slower (and
--                                               through zero, backwards), n / N (or p) next /
--                                               previous mark, [ / ] previous / next branch,
--                                               home / end start / end, q quit
--   viewer.update(v, dt)                         dt seconds of real time
--   viewer.frame(v) -> data, info, status        game.frame data at the playhead, the level's
--                                                info, a status line

local session  = require("game.session")
local timeline = require("core.timeline")
local recording = require("game.recording")
local headless = require("frontends.headless")

local floor, max, min = math.floor, math.max, math.min

local viewer = {}

viewer.SPEEDS = { -16, -8, -4, -2, -1, -0.5, -0.25, 0.25, 0.5, 1, 2, 4, 8, 16 }

function viewer.new(data, loadLevel, o)
  o = o or {}
  local v = { data = data, loadLevel = loadLevel, options = o.options or {}, speed = 1, paused = false,
              marks = {}, branches = 1, cache = {} }
  -- branches and marks from the journal
  for _, e in ipairs(recording.entries(data)) do
    if e.kind == "travel" or e.kind == "rewind" then
      v.branches = v.branches + 1
    elseif e.kind == "mark" then
      v.marks[#v.marks + 1] = { tick = e.tick, branch = v.branches }
    end
  end
  table.sort(v.marks, function(a, b)
    if a.branch ~= b.branch then return a.branch < b.branch end
    return a.tick < b.tick
  end)
  viewer.branch(v, v.branches)
  v.T = 0
  return v
end

-- the session of branch b: the journal played up to the b-th trip back
function viewer.branch(v, b)
  b = max(1, min(v.branches, b))
  if not v.cache[b] then
    local trips = 0
    v.cache[b] = headless.playRecording(v.data, v.loadLevel, {
      stop = function(e)
        if e.kind == "travel" or e.kind == "rewind" then
          trips = trips + 1
          return trips >= b
        end
        return false
      end,
    })
    v.cache[b].rate = 1
  end
  v.b, v.s = b, v.cache[b]
  v.level = v.s.level
  v.T = min(v.T or 0, viewer.last(v))
  return v.s
end

-- the last time worth showing: the head, or the end's message after a game over or a win
function viewer.last(v)
  local s = v.s
  local head = timeline.head(s.timeline)
  if timeline.final(s.timeline) then return head + 300 end
  return head + 0.999
end

local function jumpMark(v, dir)
  local cur = { branch = v.b, tick = floor(v.T) }
  local function before(a, b) return a.branch < b.branch or (a.branch == b.branch and a.tick < b.tick) end
  local pick
  if dir > 0 then
    for _, m in ipairs(v.marks) do if before(cur, m) then pick = m; break end end
  else
    for i = #v.marks, 1, -1 do local m = v.marks[i]; if before(m, cur) then pick = m; break end end
  end
  if not pick then return end
  if pick.branch ~= v.b then viewer.branch(v, pick.branch) end
  v.T = min(pick.tick, viewer.last(v))
  v.paused = true
end

local function speedIndex(v)
  for i, sp in ipairs(viewer.SPEEDS) do if sp == v.speed then return i end end
  return 10
end

function viewer.key(v, name)
  if name == "q" or name == "ctrl-c" or name == "escape" then return "quit"
  elseif name == "space" or name == "enter" then v.paused = not v.paused
  elseif name == "right" then v.paused = true; v.T = min(floor(v.T) + 1, viewer.last(v))
  elseif name == "left" then v.paused = true; v.T = max(0, math.ceil(v.T) - 1)
  elseif name == "up" then v.speed = viewer.SPEEDS[min(#viewer.SPEEDS, speedIndex(v) + 1)]; v.paused = false
  elseif name == "down" then v.speed = viewer.SPEEDS[max(1, speedIndex(v) - 1)]; v.paused = false
  elseif name == "n" then jumpMark(v, 1)
  elseif name == "N" or name == "p" then jumpMark(v, -1)
  elseif name == "[" then viewer.branch(v, v.b - 1)
  elseif name == "]" then viewer.branch(v, v.b + 1)
  elseif name == "home" or name == "0" then v.T = 0
  elseif name == "end" or name == "$" then v.T = timeline.head(v.s.timeline)
  end
  return nil
end

function viewer.update(v, dt)
  if v.paused then return end
  v.T = max(0, min(viewer.last(v), v.T + dt * 60 * v.speed))
  if v.T == 0 and v.speed < 0 then v.paused = true end
end

function viewer.frame(v)
  local s = v.s
  s.T, s.rate, s.isRewinding = v.T, v.paused and 0 or v.speed, false
  local data = session.frame(s, v.options)
  if v.paused or v.speed == 1 then data.indicator = nil end
  local level = v.level
  local info = { number = v.data.level, name = level.name, message = level.message, timer = level.timer }
  local head = timeline.head(s.timeline)
  local markText = #v.marks > 0 and string.format("  marks %d", #v.marks) or ""
  local status = string.format("REPLAY tick %d/%d  %s %sx  branch %d/%d%s", min(floor(v.T), head), head,
    v.paused and "paused" or "playing", tostring(v.speed), v.b, v.branches, markText)
  return data, info, status
end

return viewer
