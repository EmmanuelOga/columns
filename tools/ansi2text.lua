-- Renders what the terminal front end wrote (a file of escape sequences) as plain text: the
-- screen as it was last shown. Gems are drawn by their background colour, so in plain text a
-- blank cell of a gem colour shows as the colour's letter: Y(ellow) G(reen) C(yan) B(lue)
-- M(agenta) R(ed), and a highlighted (clearing) gem as *.
--   lua tools/ansi2text.lua FILE [COLSxROWS] [MODE]   (default 80x24; truecolor and 256 colours
--   are recognised, MODE 16 for a run with --colors 16)
package.path = "./?.lua;" .. package.path
local vt = require("tests.support.vt")
local screen = require("frontends.tui.screen")
local ansi = require("frontends.tui.ansi")
local path, size, mode = arg[1], arg[2] or "80x24", arg[3] or "256"
if not path then io.stderr:write("usage: lua tools/ansi2text.lua FILE [COLSxROWS] [truecolor|256|16]\n"); os.exit(2) end
local cols, rows = size:match("^(%d+)x(%d+)$")
local f = assert(io.open(path, "rb"))
local v = vt.new(tonumber(cols), tonumber(rows))
vt.feed(v, f:read("*a"))
f:close()
local bg = {}
for _, m in ipairs{ mode, "truecolor", "256" } do
  for i, letter in ipairs{ "Y", "G", "C", "B", "M", "R" } do
    bg[ansi.color(screen.gemColor(i), m, true)] = letter
    bg[ansi.color(screen.mix(screen.gemColor(i), 0xffffff, 0.55), m, true)] = "*"
  end
end
for _, line in ipairs(vt.text(v, { bg = bg })) do print(line) end
