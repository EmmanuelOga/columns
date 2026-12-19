-- game.anim: presentation-only animations started by core.sim events. Pure (no love).
--
-- Time is measured in ticks (state.tick plus the elapsed part of the next tick), so the
-- animations line up with the sim's phases exactly. Nothing here is read by the sim, and
-- anim.reset forgets everything: after it the board is drawn from the state alone (used at
-- level start, and what a rewind would call after restoring a snapshot).
--
--   anim.new() -> a
--   anim.reset(a)
--   anim.cleared(a, event, tick, duration)   a "cleared" event emitted on tick; duration is
--                                            the clearing phase (config.clearTicks)
--   anim.fell(a, event, tick, duration)      a "fell" event; duration = config.settleTicks
--   anim.vanishing(a, now) -> { { x, y, cell, stays, p }, ... }   p in [0, 1)
--   anim.slideFrom(a, x, y, now) -> the row (fractional) to draw the cell at (x, y) on, or
--                                   nil when it is not sliding
--   anim.prune(a, now)                       drops finished animations

local cell = require("core.cell")

local anim = {}

function anim.new()
  return { vanish = {}, slides = {} }
end

function anim.reset(a)
  a.vanish, a.slides = {}, {}
end

local function progress(e, now)
  return (now - e.start) / e.duration
end

function anim.cleared(a, event, tick, duration)
  for _, c in ipairs(event.result.cleared) do
    a.vanish[#a.vanish + 1] = {
      x = c.x, y = c.y, cell = c.before,
      stays = c.after ~= cell.HOLE, -- only lost a stay: it flashes instead of vanishing
      start = tick, duration = duration,
    }
  end
end

function anim.fell(a, event, tick, duration)
  for _, m in ipairs(event.moves) do
    a.slides[m.x .. ":" .. m.to] = { from = m.from, to = m.to, start = tick, duration = duration }
  end
end

function anim.vanishing(a, now)
  local out = {}
  for _, e in ipairs(a.vanish) do
    local p = progress(e, now)
    if p >= 0 and p < 1 then
      out[#out + 1] = { x = e.x, y = e.y, cell = e.cell, stays = e.stays, p = p }
    end
  end
  return out
end

-- falling cells accelerate: the slide eases in.
function anim.slideFrom(a, x, y, now)
  local e = a.slides[x .. ":" .. y]
  if not e then return nil end
  local p = progress(e, now)
  if p >= 1 then return nil end
  if p < 0 then p = 0 end
  return e.from + (e.to - e.from) * p * p
end

function anim.prune(a, now)
  local keep = {}
  for _, e in ipairs(a.vanish) do
    if progress(e, now) < 1 then keep[#keep + 1] = e end
  end
  a.vanish = keep
  for k, e in pairs(a.slides) do
    if progress(e, now) >= 1 then a.slides[k] = nil end
  end
end

function anim.busy(a)
  return #a.vanish > 0 or next(a.slides) ~= nil
end

return anim
