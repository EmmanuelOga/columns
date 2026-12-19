-- a skin that fails: it loads, then raises an error in draw. Not installed (it is not under
-- game/skins/): the smoke test and tests/skins/host_test.lua register it to check that a broken
-- skin falls back to Classic without taking the game down.
local skin = { title = "Broken (test)", order = 1000 }

skin.drawn = 0

function skin.load() end
function skin.unload() end
function skin.resize() end
function skin.update() end

function skin.draw()
  skin.drawn = skin.drawn + 1
  love.graphics.push()
  love.graphics.setCanvas(love.graphics.newCanvas(8, 8)) -- (a canvas left set: the host undoes it)
  error("the broken test skin breaks in draw, as it should")
end

return skin
