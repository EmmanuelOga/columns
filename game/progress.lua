-- game.progress: the highest level the player has reached, kept in mlr.dat.
local LF = love.filesystem
local loader = require('utils.loader')

local progress = {}

-- the highest level number reached (1 when nothing was saved).
function progress.reached()
  local saved = LF.getInfo("mlr.dat", "file") and tonumber((LF.read("mlr.dat"))) -- (read also returns the size)
  return saved or 1
end

-- level number was reached: saved at once, unless a higher one was reached before (replaying
-- an early level does not lose the progress).
function progress.reach(number)
  if number > progress.reached() then loader.writeFile("mlr.dat", tostring(number)) end
end

return progress
