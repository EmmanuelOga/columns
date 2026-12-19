-- The love-free modules (tests/support/lovefree.lua lists them) never reference the love
-- global and load only love-free modules. Checked in a process of its own: this one has the
-- telescope helper's fake love.

local function run(script)
  local p = io.popen("lua " .. script .. " 2>&1")
  local out = p:read("*a")
  p:close()
  return out
end

context("love-free modules", function()
  test("no love-free module names love or loads a LÖVE-only module", function()
    local out = run("tests/support/lovefree.lua")
    assert_match("^OK %d+ love%-free modules", out)
  end)

  test("the check bites: a module that reads love.graphics is caught", function()
    local lovefree = require("tests.support.lovefree")
    local dir = os.getenv("TMPDIR") or "/tmp"
    local path = dir .. "/columns-lovefree-probe.lua"
    local f = assert(io.open(path, "w"))
    f:write("local LG = love.graphics\nlocal x = _G['love']\nreturn { LG, x }\n")
    f:close()
    local bad = lovefree.static(path)
    os.remove(path)
    assert_equal(#bad, 2)
  end)
end)
