-- game.files: the file access of the love-free modules (game.levelLoader, game.recordings,
-- game.progress), so one copy of their logic runs in LÖVE and in plain Lua. Pure Lua: the default
-- implementation is plain io / os on paths relative to the current directory (the repository
-- root for the levels); the LÖVE front end installs game.loveFiles (love.filesystem: levels from
-- the game's source, writes to the save directory) once, from main.lua.
--
--   files.read(path)          -> the file's text, or nil when there is no such file
--   files.write(path, text)   -> true, or nil and an error message (never raises)
--   files.exists(path)        -> boolean
--   files.list(dir)           -> the names in dir (any order; {} when there is no such dir)
--   files.mkdir(dir)          the directory and its parents
--   files.remove(path)
--   files.use(impl)           replaces the implementation (a table with the six functions above)
--   files.io                  the plain io implementation

local files = {}

local function quote(s) return "'" .. string.gsub(s, "'", "'\\''") .. "'" end

local plain = {}
files.io = plain

function plain.read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local text = f:read("*a") -- (nil for a directory)
  f:close()
  return text
end

function plain.write(path, text)
  local f, err = io.open(path, "wb")
  if not f then return nil, tostring(err) end
  local ok, werr = f:write(text)
  f:close()
  if not ok then return nil, tostring(werr) end
  return true
end

function plain.exists(path)
  local f = io.open(path, "rb")
  if f then f:close(); return true end
  return false
end

function plain.list(dir)
  local out = {}
  local p = io.popen("ls -1A " .. quote(dir) .. " 2>/dev/null")
  if not p then return out end
  for name in p:lines() do out[#out + 1] = name end
  p:close()
  return out
end

function plain.mkdir(dir) os.execute("mkdir -p " .. quote(dir)) end
function plain.remove(path) os.remove(path) end

local impl = plain

function files.use(new) impl = new or plain end
function files.read(path) return impl.read(path) end
function files.write(path, text) return impl.write(path, text) end
function files.exists(path) return impl.exists(path) end
function files.list(dir) return impl.list(dir) end
function files.mkdir(dir) return impl.mkdir(dir) end
function files.remove(path) return impl.remove(path) end

return files
