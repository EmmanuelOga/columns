-- The fuzzer: plays many games headless (plain Lua, no love) through game.session, exactly as
-- the game screen drives it, with input policies that resemble play (holding the rewind key for
-- random lengths, frames of other lengths, other playback rates, trips back), and checks every
-- frame (tests/support/harness.lua: the invariants, the release of the rewind key, the
-- timeline's at() and events() against what was played, backwards scrubs, what game.frame
-- draws, its purity, reversal symmetry and continuity, the sounds of clears, snapshots).
-- On a violation it shrinks the game's input, writes a reproduction and exits 1.
--
--   mise run fuzz                          20 seconds from seed 1
--   mise run fuzz -- --seconds 600 --seed 7 --level 5 --verbose
--   lua tools/fuzz.lua --games 30 --seed 1 (a fixed number of games instead of a duration)
--
-- Options:
--   --seconds N     how long to run (default 20)       --games N    stop after N games
--   --seed N        starting seed (default 1)          --level L    only level L (a number,
--   --verbose, -v   one line per game                                endless or synth)
--   --out DIR       where reproductions go (default $FUZZ_OUT, else $TMPDIR/columns-fuzz-failures)
--   --max-ticks N   frames per game at most (default 15000)
--   --shrink N      seconds spent shrinking a failure at most (default 120)
--   --quiet         no coverage table
--
-- Games: the 16 real levels with their own pieces; "variants" (labelled v<level>): a real level's
-- map, run lengths and timer with a generous piece generator, so its special content is reached
-- often; synthetic levels (random maps, tiny boards, short phases, fast timers).
--
-- Deterministic: game i of a run started at seed S is always the same game (level, seed, style
-- and inputs); only how many games fit in the time depends on the machine.

package.path = "./?.lua;" .. package.path

local prop    = require("tests.support.prop")
local levels  = require("tests.support.levels")
local synth   = require("tests.support.synth")
local policy  = require("tests.support.policy")
local harness = require("tests.support.harness")
local report  = require("tests.support.report")
local recording = require("game.recording")
local serialize = require("utils.serialize")

local args = { seconds = 20, seed = 1, maxTicks = 15000, shrink = 120 }
do
  local i = 1
  while arg[i] do
    local a = arg[i]
    local function value() i = i + 1; return arg[i] end
    if a == "--seconds" then args.seconds = tonumber(value())
    elseif a == "--games" then args.games = tonumber(value())
    elseif a == "--seed" then args.seed = tonumber(value())
    elseif a == "--level" then local v = value(); args.level = tonumber(v) or v
    elseif a == "--out" then args.out = value()
    elseif a == "--max-ticks" then args.maxTicks = tonumber(value())
    elseif a == "--shrink" then args.shrink = tonumber(value())
    elseif a == "--verbose" or a == "-v" then args.verbose = true
    elseif a == "--quiet" then args.quiet = true
    else io.stderr:write("fuzz: unknown option " .. a .. "\n"); os.exit(2) end
    i = i + 1
  end
end
args.out = args.out or os.getenv("FUZZ_OUT") or ((os.getenv("TMPDIR") or "/tmp") .. "/columns-fuzz-failures")

local function say(...) io.stdout:write(string.format(...), "\n"); io.stdout:flush() end

-- game i of the run: what to play and how
local function setup(i)
  local seed = prop.caseSeed(args.seed, i)
  local g = prop.gen(seed)
  local choice = args.level
  if not choice then
    local r = g:int(1, 20)
    choice = r <= 6 and "synth" or r <= 9 and "variant" or g:pick(levels.NUMBERS)
  elseif choice ~= "synth" and g:oneIn(4) then
    choice = "variant"
  end
  local gameSeed = g:seed()
  local game = { index = i, seed = gameSeed, style = g:pick(policy.STYLES), g = prop.gen(g:seed()) }
  if choice == "variant" then
    local base = args.level or g:pick(levels.NUMBERS)
    game.spec = synth.variant(g, levels.load(base), base)
    game.level = synth.build(game.spec)
    game.opts = synth.opts(game.spec, gameSeed)
    game.label = "v" .. tostring(base)
  elseif choice == "synth" then
    game.spec = synth.spec(g)
    game.level = synth.build(game.spec)
    game.opts = synth.opts(game.spec, gameSeed)
    game.label = "synth"
  else
    game.number = choice
    game.level = levels.load(choice)
    game.opts = { seed = gameSeed, w = 9, h = 21 }
    game.label = tostring(choice)
  end
  return game
end

local function play(game, stats, inputs)
  return harness.run{ level = game.level, opts = game.opts, checkSeed = game.seed, stats = stats,
                      maxTicks = args.maxTicks, input = inputs,
                      driver = not inputs and policy.driver(game.g, game.style, { timeTravel = true }) or nil }
end

local function kindOf(f) return f.kind .. ":" .. (string.match(f.message, "^([%w%-]+):") or "") end

local function reproduction(game, failure, inputs, shrunkFrom, runs)
  local levelExpr
  if game.spec then
    levelExpr = "synth.build(spec)"
  else
    levelExpr = "levels.load(" .. (type(game.number) == "string" and string.format("%q", game.number) or game.number) .. ")"
  end
  local lines = {
    "-- fuzz failure (" .. failure.kind .. "): " .. string.gsub(failure.message, "\n", "\n-- "),
    string.format("-- fuzz seed %d, game %d, level %s, style %s; fails at frame %d of %d (shrunk from %d frames in %d runs)",
      args.seed, game.index, game.label, game.style, failure.tick, #inputs, shrunkFrom, runs),
    "-- reproduce: lua <this file> from the repository root, or paste into a test.",
    'package.path = "./?.lua;" .. package.path',
    'local harness = require("tests.support.harness")',
    'local levels  = require("tests.support.levels")',
    'local synth   = require("tests.support.synth")',
    'local _ = levels, synth',
  }
  if game.spec then lines[#lines + 1] = "local spec\n" .. synth.describe(game.spec) end
  lines[#lines + 1] = string.format("local result = harness.run{ level = %s, opts = %s, checkSeed = %d,\n  input = harness.decode(%q) }",
    levelExpr, require("tests.support.show").value(game.opts), game.seed, harness.encode(inputs))
  lines[#lines + 1] = 'print(result.failure and ("FAILS at tick " .. result.failure.tick .. ": " .. result.failure.message) or "passes")'
  lines[#lines + 1] = "--[[ the tick that fails\nbefore:\n" .. report.state(failure.before) .. "\ninput: " .. report.input(failure.actions)
    .. "\nevents:\n" .. report.events(failure.events) .. "\nafter:\n" .. report.state(failure.after) .. "\n]]"
  return table.concat(lines, "\n") .. "\n"
end

local started

local function onFailure(game, result, ticksBefore)
  local f = result.failure
  say("found after %.1f s, in game %d, after %d frames of fuzzing", os.clock() - started, game.index, ticksBefore + f.tick)
  say("FAILURE in game %d (level %s, seed %d, style %s) at frame %d: [%s] %s", game.index, game.label, game.seed,
    game.style, f.tick, f.kind, f.message)
  local inputs = {}
  for t = 1, f.tick do inputs[t] = result.inputs[t] end
  local kind = kindOf(f)
  say("shrinking %d frames (at most %d s) ...", #inputs, args.shrink)
  local shrunk, runs = prop.shrinkSequence(inputs, function(candidate)
    local r = play(game, nil, candidate)
    return r.failure ~= nil and kindOf(r.failure) == kind
  end, { deadline = os.clock() + args.shrink })
  local final = play(game, nil, shrunk)
  if not final.failure then final, shrunk = result, inputs end
  local text = reproduction(game, final.failure, shrunk, #inputs, runs)
  os.execute("mkdir -p '" .. args.out .. "'")
  local path = string.format("%s/seed%d-game%d-%s.lua", args.out, args.seed, game.index, final.failure.kind)
  local fh = io.open(path, "w")
  if fh then fh:write(text); fh:close() end
  say("%s", text)
  say("shrunk to %d frames in %d runs; reproduction written to %s", #shrunk, runs, path)
  -- a real level: the game's recording too, for the terminal's replay viewer
  if game.number and final.session then
    local rec = string.gsub(path, "%.lua$", ".rec")
    local data = recording.export(final.session.recording, final.session.state)
    local rh = io.open(rec, "w")
    if rh then
      rh:write("return " .. serialize(data))
      rh:close()
      say("recording written to %s (mise run tui -- --replay %s; mise run replay -- %s)", rec, rec, rec)
    end
  end
end

local COLUMNS = {
  { "games", "games" }, { "frames", "frames" }, { "ticks", "ticks" }, { "pieces", "pieces" }, { "clears", "clears" },
  { "cascades", "cascades" }, { "bombChains", "bombchain" }, { "bombsFired", "bombs" }, { "burns", "burns" },
  { "floorRises", "floorrise" }, { "rewinds", "rewinds" }, { "rewinds_clearing", "rw-clear" },
  { "rewinds_settling", "rw-settl" }, { "rewinds_over", "rw-over" }, { "releases", "releases" },
  { "rewound", "rewound" }, { "replays", "replays" }, { "rates", "rates" }, { "over_lock", "over-lock" },
  { "over_floor", "over-flr" }, { "wins", "wins" }, { "selectedCleared", "selected" }, { "pinnedCleared", "pinned" },
  { "staysLost", "stays" }, { "wildsCleared", "wilds" }, { "obstaclesCleared", "obstacles" },
  { "multiDir", "multidir" }, { "snapshotChecks", "snapshots" }, { "travels", "travels" },
  { "atChecks", "at-checks" }, { "scrubChecks", "scrubs" }, { "symmetryChecks", "symmetry" },
  { "replayChecks", "replay-chk" }, { "purityChecks", "purity" }, { "freshChecks", "fresh" },
  { "continuityChecks", "continuity" },
}

local stats, labels = {}, {}
for _, n in ipairs(levels.NUMBERS) do labels[#labels + 1] = tostring(n) end
for _, n in ipairs(levels.NUMBERS) do labels[#labels + 1] = "v" .. tostring(n) end
labels[#labels + 1] = "synth"
local total = {}

started = os.clock()
local games, ticks = 0, 0
local i = 0
while true do
  if args.games and games >= args.games then break end
  if not args.games and os.clock() - started >= args.seconds then break end
  i = i + 1
  local game = setup(i)
  stats[game.label] = stats[game.label] or {}
  local t0 = stats[game.label].ticks or 0
  local result = play(game, stats[game.label])
  local ticksBefore = ticks
  games = games + 1
  ticks = ticks + result.ticks
  if args.verbose then
    local st = result.state
    say("game %d: level %s, seed %d, style %s: %d ticks, phase %s, pieces %d, score %d", i, game.label, game.seed,
      game.style, (stats[game.label].ticks or 0) - t0, st and st.phase or "?", st and st.pieces or 0, st and st.score.score or 0)
  end
  if result.failure then
    onFailure(game, result, ticksBefore)
    os.exit(1)
  end
end
local elapsed = math.max(os.clock() - started, 1e-6)
for _, label in ipairs(labels) do
  for k, v in pairs(stats[label] or {}) do total[k] = (total[k] or 0) + v end
end
stats.all = total
labels[#labels + 1] = "all"
if not args.quiet then say("%s", report.coverage(stats, labels, COLUMNS)) end
say("fuzz OK: seed %d, %d games, %d frames in %.1f s (%.1f games/s, %.0f frames/s), no violation", args.seed, games, ticks,
  elapsed, games / elapsed, ticks / elapsed)
