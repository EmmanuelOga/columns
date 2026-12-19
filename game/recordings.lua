-- game.recordings: where game.recording logs are written: DIR, through game.files. In LÖVE the
-- save directory's recordings/ (on macOS ~/Library/Application Support/LOVE/lovely-columns/
-- recordings); the terminal front end sets DIR to a directory of its own. Only the newest KEEP
-- files are kept. A failed write is printed and otherwise ignored: it never stops the game.
-- Pure Lua (no love).
--
--   recordings.save(rec, state, name) -> the file name used (name, or a new timestamped one when
--                                        name is nil), or nil when the write failed
--   recordings.setActive(fn)          the function love.quit calls to save the game being played
--   recordings.saveActive()           called from love.quit
--   recordings.list()                 -> the recording file names, oldest first
--   recordings.DIR, recordings.KEEP

local recording = require("game.recording")
local serialize = require("utils.serialize")
local files = require("game.files")

local recordings = { DIR = "recordings", KEEP = 100 }

local active

function recordings.setActive(fn) active = fn end

function recordings.saveActive()
  if active then return active() end
end

local function isRecording(name) return name:match("^%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-.+%.rec$") ~= nil end

function recordings.list()
  local out = {}
  for _, name in ipairs(files.list(recordings.DIR)) do
    if isRecording(name) then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local function newName(rec)
  local base = os.date("%Y%m%d-%H%M%S") .. "-level-" .. tostring(rec.level)
  local name, n = base .. ".rec", 1
  while files.exists(recordings.DIR .. "/" .. name) do
    n = n + 1
    name = base .. "-" .. n .. ".rec"
  end
  return name
end

local function prune()
  local names = recordings.list()
  for i = 1, #names - recordings.KEEP do files.remove(recordings.DIR .. "/" .. names[i]) end
end

function recordings.save(rec, state, name)
  local data = recording.export(rec, state)
  data.savedAt = os.date("%Y-%m-%d %H:%M:%S")
  files.mkdir(recordings.DIR)
  name = name or newName(rec)
  local ok, err = files.write(recordings.DIR .. "/" .. name, "return " .. serialize(data))
  if not ok then
    print("Could not save the recording " .. name .. ": " .. tostring(err))
    return nil
  end
  prune()
  return name
end

return recordings
