-- The terminal front end: mise run tui [-- options], or lua tools/tui.lua [options] from the
-- repository root (the program is frontends/tui/loop.lua). Plain Lua 5.1; see frontends/tui/term.lua for how a terminal is
-- driven without libraries (stty, and perl for the clock when it is there).
--
--   --level N | endless   play level N at once (any level), else choose one from a menu
--   --seed S              the game's seed (default: the clock)
--   --replay FILE         the replay viewer for a recording (the game's, the TUI's, a fuzz failure's)
--   --data DIR            where recordings (DIR/recordings) and progress (DIR/mlr.dat) are kept
--                         (default $COLUMNS_TUI_DATA, else $XDG_DATA_HOME/columns-tui, else
--                         ~/.local/share/columns-tui)
--   --all                 every level can be chosen in the menu
--   --ascii               ASCII glyphs only
--   --scale N | auto      the size of a board cell: N x 2N characters wide, N rows tall (default auto:
--                         the largest that fits the terminal, chosen again when it is resized; a
--                         forced scale that does not fit falls back to that, with a note)
--   --colors truecolor|256|16    (default from COLORTERM and TERM)
--   --fps N               redraws per second (default 30)
--   --script FILE         keys from a file instead of the keyboard ("seconds key key ...", see
--                         term.parseScript), played as fast as possible; needed when stdin is
--                         not a terminal. --realtime plays it at the speed of the clock.
--   --size COLSxROWS      the terminal size to assume (scripts)
--   --stats               print the number of redraws and bytes written at the end
--   --bench N             no terminal: N updates of a game played by a policy (tests.support.policy)
--                         drawn at 30 frames a second at --size (default 250x70) at every scale that
--                         fits (or --scale N), printing the time to build a grid, to diff it and
--                         the bytes written per frame
-- If the terminal is ever left in raw mode (no echo, keys not working): type  stty sane  and
-- press Enter (or run reset).

package.path = "./?.lua;" .. package.path

local term = require("frontends.tui.term")
local keys = require("frontends.tui.keys")
local loop = require("frontends.tui.loop")
local files = require("game.files")
local recordings = require("game.recordings")
local progress = require("game.progress")
local sandbox = require("utils.sandbox")

local function usage(msg)
  io.stderr:write("tui: " .. msg .. "\nusage: mise run tui -- [--level N] [--seed S] [--replay FILE] [--data DIR] [--all] [--ascii] [--scale N|auto] [--colors MODE] [--fps N] [--script FILE [--realtime] [--size COLSxROWS]] [--stats]\n")
  os.exit(2)
end

local args, i = {}, 1
while arg[i] do
  local a = arg[i]
  local function value() i = i + 1; if not arg[i] then usage(a .. " needs a value") end; return arg[i] end
  if a == "--level" then local v = value(); args.level = tonumber(v) or v
  elseif a == "--seed" then args.seed = tonumber(value())
  elseif a == "--replay" then args.replay = value()
  elseif a == "--data" then args.data = value()
  elseif a == "--all" then args.all = true
  elseif a == "--ascii" then args.ascii = true
  elseif a == "--scale" then
    local v = value()
    if v ~= "auto" and not (tonumber(v) and tonumber(v) >= 1) then usage("--scale takes a number from 1 up, or auto") end
    args.scale = v ~= "auto" and math.floor(tonumber(v)) or nil
  elseif a == "--colors" then args.colors = value()
  elseif a == "--fps" then args.fps = tonumber(value())
  elseif a == "--script" then args.script = value()
  elseif a == "--realtime" then args.realtime = true
  elseif a == "--size" then
    local c, r = string.match(value(), "^(%d+)x(%d+)$")
    if not c then usage("--size takes COLSxROWS") end
    args.size = { tonumber(c), tonumber(r) }
  elseif a == "--stats" then args.stats = true
  elseif a == "--bench" then args.bench = tonumber(value())
  elseif a == "--help" or a == "-h" then usage("help")
  else usage("unknown option " .. a) end
  i = i + 1
end

if args.bench then
  local headless = require("frontends.headless")
  local policy = require("tests.support.policy")
  local prop = require("tests.support.prop")
  local loader = require("game.levelLoader")
  local screen = require("frontends.tui.screen")
  local ansi = require("frontends.tui.ansi")
  local w, h = (args.size or {})[1] or 250, (args.size or {})[2] or 70
  local top = 1
  while screen.layout(w, h, { help = true, scale = top + 1 }).scale == top + 1 do top = top + 1 end
  local scales = {}
  if args.scale then scales[1] = args.scale else for s = 1, top do scales[#scales + 1] = s end end
  print(string.format("%dx%d, %d updates, a redraw every 2 (30 a second)", w, h, args.bench))
  print("scale  layout  build ms (mean / max)  diff ms (mean / max)  bytes/frame (mean / max)  max redraws/s")
  for _, s in ipairs(scales) do
    local hl = headless.new(loader(args.level or 1), { seed = args.seed or 3 })
    local drv = policy.driver(prop.gen(11), "player")
    local prev
    local tb, td, mb, md, bytes, mbytes, n, kind = 0, 0, 0, 0, 0, 0, 0, "?"
    for i = 1, args.bench do
      local evs = drv(i, hl.game.session)
      if evs == false then break end
      headless.frame(hl, evs or {})
      if i % 2 == 0 and hl.last then
        local t0 = os.clock()
        local g = screen.new(w, h)
        local L = screen.game(g, hl.last, hl.game.info, { help = "keys", scale = s, ascii = args.ascii })
        local t1 = os.clock()
        local out = ansi.diff(prev, g, args.colors or "truecolor")
        local t2 = os.clock()
        kind = L and L.kind or "none"
        if prev then
          tb, td, bytes, n = tb + (t1 - t0), td + (t2 - t1), bytes + #out, n + 1
          mb, md, mbytes = math.max(mb, t1 - t0), math.max(md, t2 - t1), math.max(mbytes, #out)
        end
        prev = g
      end
    end
    print(string.format("%5d  %-6s  %8.2f / %6.2f       %8.2f / %6.2f      %8.0f / %7d        %6.0f",
      s, kind, tb / n * 1000, mb * 1000, td / n * 1000, md * 1000, bytes / n, mbytes, n / (tb + td)))
  end
  os.exit(0)
end

local version
do
  local m = io.open("main.lua", "r")
  if m then version = string.match(m:read("*a"), 'COLUMNS_VERSION%s*=%s*"([^"]+)"'); m:close() end
end

local dataDir = args.data or os.getenv("COLUMNS_TUI_DATA")
if not dataDir then
  local xdg = os.getenv("XDG_DATA_HOME")
  dataDir = (xdg and xdg ~= "" and xdg or ((os.getenv("HOME") or ".") .. "/.local/share")) .. "/columns-tui"
end
files.mkdir(dataDir)
recordings.DIR = dataDir .. "/recordings"
progress.FILE = dataDir .. "/mlr.dat"

local o = { level = args.level, seed = args.seed, all = args.all or args.level ~= nil, ascii = args.ascii, scale = args.scale,
            colors = args.colors, fps = args.fps, version = version }

if args.replay then
  local text = files.read(args.replay)
  if not text then usage("cannot read " .. args.replay) end
  local data = sandbox(text, "@" .. args.replay)
  if type(data) ~= "table" or not data.log then usage(args.replay .. " is not a recording") end
  o.replay = data
end

local topts = { fps = args.fps, realtime = args.realtime, size = args.size }
if args.script then
  local text = files.read(args.script)
  if not text then usage("cannot read " .. args.script) end
  topts.script = term.parseScript(text, keys.bytes)
elseif not term.isatty() then
  io.stderr:write("tui: stdin is not a terminal: run it in a terminal, or give the keys with --script FILE\n")
  os.exit(2)
end

local t, err = term.open(topts)
if not t then io.stderr:write("tui: " .. tostring(err) .. "\n"); os.exit(1) end
local ok, result = xpcall(function() return loop.run(t, o) end, debug.traceback)
-- every way out restores the terminal
if not ok then t.write(require("frontends.tui.ansi").LEAVE) end
t.close()
if not ok then
  io.stderr:write("tui: " .. tostring(result) .. "\n")
  os.exit(1)
end
if args.stats then
  io.stderr:write(string.format("tui: %d iterations, %d redraws, %d updates, %d bytes in %.1f s of %s time (%.1f redraws/s, %.0f bytes/redraw)\n",
    result.iterations, result.draws, result.updates, result.bytes, result.seconds, t.clock,
    result.draws / math.max(result.seconds, 1e-6), result.bytes / math.max(result.draws, 1)))
end
if not args.script then print("recordings are in " .. recordings.DIR) end
