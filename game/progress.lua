-- game.progress: the highest level the player has reached, kept in FILE (mlr.dat in LÖVE's save
-- directory; the terminal front end points it elsewhere). Pure Lua, through game.files.
local files = require('game.files')

local progress = { FILE = "mlr.dat" }

-- the highest level number reached (1 when nothing was saved).
function progress.reached()
  return tonumber(files.read(progress.FILE) or "") or 1
end

-- level number was reached: saved at once, unless a higher one was reached before (replaying
-- an early level does not lose the progress). A failed write is printed, never raised.
function progress.reach(number)
  if number > progress.reached() then
    local ok, err = files.write(progress.FILE, tostring(number))
    if not ok then print("Could not save " .. progress.FILE .. ": " .. tostring(err)) end
  end
end

return progress
