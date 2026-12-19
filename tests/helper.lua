-- (modules may be directories with an init.lua, as LÖVE's require allows: game/skins/<name>/)
package.path = "./?.lua;./?/init.lua;" .. package.path

SCREEN_WIDTH, SCREEN_HEIGHT = 800, 600

local fakeFont = function(name, size)
  return {
    getWidth = function(self, text) return #text * size end,
    getHeight = function(self, text) return size end,
  }
end

-- define fake love functions
love = {
  graphics = {
    getWidth = function() return SCREEN_WIDTH end,
    getHeight = function() return SCREEN_HEIGHT end,
    newFont = fakeFont,
  },
  audio = {
    setVolume = function() end
  },
  -- tests replace the functions they need (tests/loader_test.lua).
  filesystem = {},
  timer = {
    -- tests can move the clock by assigning love.timer.now.
    now = 0,
    getTime = function() return love.timer.now end,
  },
}
