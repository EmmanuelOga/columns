-- tests.support.lovefree: the modules that must run without LÖVE, and the check that they do.
-- Run as a script from the repository root (a process of its own: the telescope helper defines
-- a fake love global): lua tests/support/lovefree.lua -> prints "OK" or the violations.
--
-- A love-free module may not name the global love (luac's listing: no GETGLOBAL / SETGLOBAL
-- love, no constant "love", so neither love.x nor _G.love nor _G["love"]), and requiring it
-- with every love-free module may load only love-free modules (no LÖVE-only module behind a
-- require), with love absent: reading the global love raises an error.

local files = require("game.files")

local lovefree = {}

-- the love-free modules: whole directories, and single files
lovefree.DIRS = { "core", "frontends", "frontends/tui" }
lovefree.FILES = {
  "game/app.lua", "game/session.lua", "game/frame.lua", "game/input.lua", "game/recording.lua",
  "game/recordings.lua", "game/progress.lua", "game/files.lua", "game/levelLoader.lua",
  "game/scoreKeeper.lua", "game/view.lua", "utils/serialize.lua", "utils/sandbox.lua",
  "game/skins/layout.lua", "game/skins/kit/palette.lua", "utils/hsl.lua",
}

function lovefree.list()
  local out = {}
  for _, dir in ipairs(lovefree.DIRS) do
    local names = files.list(dir)
    table.sort(names)
    for _, name in ipairs(names) do
      if name:match("%.lua$") then out[#out + 1] = dir .. "/" .. name end
    end
  end
  for _, f in ipairs(lovefree.FILES) do out[#out + 1] = f end
  return out
end

local function moduleName(path) return (path:gsub("%.lua$", ""):gsub("/", ".")) end

-- the lines of luac's listing of path that name love
function lovefree.static(path)
  local bad = {}
  local p = io.popen("luac -p -l -l '" .. path .. "' 2>&1")
  local text = p:read("*a")
  p:close()
  if not text:find("main <") then return { "luac could not list it: " .. text } end
  for line in text:gmatch("[^\n]+") do
    if line:match("GETGLOBAL.-;%s*love%s*$") or line:match("SETGLOBAL.-;%s*love%s*$") or line:match('^%s*%d+%s+"love"%s*$') then
      bad[#bad + 1] = line
    end
  end
  return bad
end

function lovefree.check()
  local problems = {}
  local list = lovefree.list()
  local allowed = {}
  for _, path in ipairs(list) do allowed[moduleName(path)] = true end
  for _, path in ipairs(list) do
    for _, line in ipairs(lovefree.static(path)) do problems[#problems + 1] = path .. " names love: " .. line end
  end
  -- every love-free module loads with love absent, and loads only love-free modules
  local before = {}
  for name in pairs(package.loaded) do before[name] = true end
  local mt = getmetatable(_G)
  setmetatable(_G, { __index = function(_, k)
    if k == "love" then error("the global love was read", 2) end
    return nil
  end })
  for _, path in ipairs(list) do
    local name = moduleName(path)
    local ok, err = pcall(require, name)
    if not ok then problems[#problems + 1] = "require " .. name .. " without love: " .. tostring(err) end
  end
  setmetatable(_G, mt)
  for name in pairs(package.loaded) do
    if not before[name] and not allowed[name] and name ~= "game.files" then
      problems[#problems + 1] = "a love-free module requires " .. name .. ", which is not in the love-free list"
    end
  end
  return problems, list
end

if arg and arg[0] and arg[0]:match("lovefree%.lua$") then
  package.path = "./?.lua;" .. package.path
  local problems, list = lovefree.check()
  if #problems == 0 then
    print("OK " .. #list .. " love-free modules")
  else
    for _, p in ipairs(problems) do print(p) end
    os.exit(1)
  end
end

return lovefree
