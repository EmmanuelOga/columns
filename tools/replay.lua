-- Replays a game recording (game.recording; the game saves them in the save directory's
-- recordings/, on macOS ~/Library/Application Support/LOVE/lovely-columns/recordings) headless,
-- with every invariant and the drawn-versus-simulated check at every tick. Prints the first
-- violation, and for each mark (the MARK key, "that looked wrong") the boards, the piece, the
-- inputs and the events from 120 ticks before to 60 after (identical consecutive boards once).
--
--   mise run replay -- <file> [--before N] [--after N] [--from T --to T] [--verify]
--
--   --before N, --after N   the window around a mark (default 120 and 60)
--   --from T --to T         also print every pass through sim ticks T..T2
--   --verify                exit 1 unless the replay ends in the fingerprint the game saved
-- Exit status: 1 when an invariant is violated (or --verify fails), 2 on bad arguments.

package.path = "./?.lua;" .. package.path

local sandbox  = require("utils.sandbox")
local levels   = require("tests.support.levels")
local replayer = require("tests.support.replayer")
local recording = require("game.recording")

local args, i = {}, 1
while arg[i] do
  local a = arg[i]
  local function value() i = i + 1; return tonumber(arg[i]) end
  if a == "--before" then args.before = value()
  elseif a == "--after" then args.after = value()
  elseif a == "--from" then args.from = value()
  elseif a == "--to" then args.to = value()
  elseif a == "--verify" then args.verify = true
  elseif string.sub(a, 1, 2) == "--" then io.stderr:write("replay: unknown option " .. a .. "\n"); os.exit(2)
  else args.file = a end
  i = i + 1
end
if not args.file then io.stderr:write("usage: mise run replay -- <recording> [--before N] [--after N] [--from T --to T] [--verify]\n"); os.exit(2) end
if args.from and not args.to then args.to = args.from end

local function say(line) io.stdout:write(line, "\n") end

local f = io.open(args.file, "r")
if not f then io.stderr:write("replay: cannot read " .. args.file .. "\n"); os.exit(2) end
local text = f:read("*a")
f:close()
local data = sandbox(text, "@" .. args.file)
if type(data) ~= "table" or not data.log then io.stderr:write("replay: " .. args.file .. " is not a recording\n"); os.exit(2) end

local version
do
  local m = io.open("main.lua", "r")
  if m then version = string.match(m:read("*a"), 'COLUMNS_VERSION%s*=%s*"([^"]+)"'); m:close() end
end
say(string.format("recording: level %s, seed %s, %dx%d, version %s, %d steps logged, saved %s",
  tostring(data.level), tostring(data.seed), data.w or 0, data.h or 0, tostring(data.version), data.ticks or 0, tostring(data.savedAt)))
local format = data.format or 1
if format > recording.FORMAT then
  io.stderr:write(string.format("replay: %s is a recording in format %d, newer than this replayer's format %d: use a newer checkout\n",
    args.file, format, recording.FORMAT))
  os.exit(2)
elseif format < recording.FORMAT then
  say(string.format("recording format %d (older than %d): its rewinds are replayed with the rewind rule of game.session", format, recording.FORMAT))
end
if version and data.version ~= version then
  say(string.format("WARNING: recorded by version %s, this is %s; replaying anyway", tostring(data.version), version))
end

local summary = replayer.run(data, { loadLevel = levels.load, print = say, before = args.before, after = args.after,
                                     from = args.from, to = args.to })
say(string.format("replayed %d steps, %d rewinds, %d marks; final %s", summary.steps, summary.rewinds, summary.marks, summary.final))
if summary.expected then
  say(summary.same and "fingerprint: the same as when the game saved" or ("fingerprint: DIFFERENT, the game saved " .. summary.expected))
end
if summary.violation then
  say(string.format("first violation at step %d (tick %d): %s", summary.violation.step, summary.violation.tick, summary.violation.message))
  os.exit(1)
end
if args.verify and summary.same ~= true then os.exit(1) end
say("no violation")
