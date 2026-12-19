-- game.skins.kit.cycle: a looping animation as a pure function of time. Pure Lua (no love).
--
--   cycle.of(tw) -> at        tw: a tweener.base tweener in mode "loopforward", already set up
--                             (its tweens added, and moved to its starting phase by update calls
--                             if wanted). It is read once and not used again.
--   at(t) -> props            the tweener's properties t seconds after that starting phase (t may
--                             be any real number, negative too): exactly what
--                             tw.getCurrentProperties() gave after updates adding up to t, but
--                             without the frame-sized overshoot the tweener accumulates at each
--                             change of tween. The table returned is shared by calls with the
--                             same t: do not change it.
--
-- So an animation driven by the playhead (t = T / 60) runs backwards when T does, and the same T
-- always draws the same thing (no clock, no accumulated dt).

local cycle = {}

function cycle.of(tw)
  assert(tw.getMode() == "loopforward", "game.skins.kit.cycle: only loopforward tweeners")
  local list = {}
  for i, t in tw.eachTween() do list[i] = { d = t.d, f = t.f, p = t.p } end
  local n = #list
  local _, i0 = tw.getCurrent()
  local e0 = tw.getElapsed()
  local period = 0
  for _, t in ipairs(list) do period = period + t.d end
  local lastT, last

  return function(t)
    if t == lastT then return last end
    local i, e = i0, e0 + t
    if n > 1 and period > 0 then
      e = e % period
      -- (the segments from i0 repeat with the period: walk to the one e falls in)
      while true do
        local d = list[i % n + 1].d
        if e < d then break end
        e = e - d
        i = i % n + 1
      end
    end
    local p = {}
    if i then
      for k, v in pairs(list[i].p) do p[k] = v end
      local nx = list[i % n + 1]
      if n > 1 and e > 0 then
        for k, v in pairs(nx.p) do
          local b = p[k]
          if type(b) == "number" and type(v) == "number" then p[k] = nx.f(e, b, v - b, nx.d) end
        end
      end
    end
    lastT, last = t, p
    return p
  end
end

return cycle
