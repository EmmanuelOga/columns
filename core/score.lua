-- core.score: scoring, a deterministic function of what the simulation did.
-- The numbers follow the old score keeper where it was well defined.
--
--   score.new() -> { score = 0, matches = 0, levelMatches = 0, combo = 0,
--                    longMatches = 0, multiple = 0, combos = {}, softDrops = 0, hardDrops = 0 }
--
--   score.softDrop(s)             a soft drop moved the piece one row: score + 1
--   score.lock(s, hard, h)        a piece locked. First the running combo is filed:
--                                 if combo > 0 then combos[combo] = (combos[combo] or 0) + 1;
--                                 combo = 0. Then, if hard (it was hard dropped): score + h
--                                 (h = board height).
--   score.round(s, result, mins)  a resolve round happened (result from core.resolve):
--       cells   = #result.cleared - result.burns      (consumed burn gems score nothing)
--       matches, levelMatches += cells;  score += 13 * cells
--       streaks = #result.runs + result.chains
--       combo  += streaks;  if streaks > 0 then score += 39 * combo
--       dirs    = number of distinct directions among result.runs
--       if dirs > 1 then multiple += dirs; score += 26 * dirs
--       longMatches += number of runs with len > mins[run.dir]
--
-- All functions mutate and return s. Play time and keys pressed are presentation concerns
-- and are not kept here.


local score = {}

function score.new()
  return { score = 0, matches = 0, levelMatches = 0, combo = 0,
           longMatches = 0, multiple = 0, combos = {}, softDrops = 0, hardDrops = 0 }
end

function score.softDrop(s)
  s.softDrops = s.softDrops + 1
  s.score = s.score + 1
  return s
end

function score.lock(s, hard, h)
  if s.combo > 0 then
    s.combos[s.combo] = (s.combos[s.combo] or 0) + 1
    s.combo = 0
  end
  if hard then
    s.hardDrops = s.hardDrops + 1
    s.score = s.score + h
  end
  return s
end

function score.round(s, result, mins)
  local cells = #result.cleared - result.burns
  s.matches = s.matches + cells
  s.levelMatches = s.levelMatches + cells
  s.score = s.score + 13 * cells

  local streaks = #result.runs + result.chains
  s.combo = s.combo + streaks
  if streaks > 0 then s.score = s.score + 39 * s.combo end

  local dirs, seen = 0, {}
  for _, run in ipairs(result.runs) do
    if not seen[run.dir] then seen[run.dir] = true; dirs = dirs + 1 end
    if run.len > mins[run.dir] then s.longMatches = s.longMatches + 1 end
  end
  if dirs > 1 then
    s.multiple = s.multiple + dirs
    s.score = s.score + 26 * dirs
  end
  return s
end

return score
