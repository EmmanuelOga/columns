-- scoreKeeper pulls in rendering and sound modules; stub them out.
package.loaded['game.render.chunky'] = { setMode = function() end }
package.loaded['game.sounds'] = { sfx = function() end }

local scoreKeeper = require("game.scoreKeeper")

context("scoreKeeper", function()
  local keeper, messages, selected

  before(function()
    messages, selected = {}, 2
    keeper = scoreKeeper()
    keeper.setGame{
      addMessage = function(msg) messages[#messages + 1] = msg end,
      board = {
        selectedCount = function() return selected end,
        findMatches = function() return 0, 0 end,
      },
      level = {},
    }
  end)

  test("reports the selected gems left when the count changes", function()
    assert_equal("2 selected gems left.", messages[#messages])
    local count = #messages

    keeper.findMatches()
    assert_equal(count, #messages) -- unchanged count, no new message

    selected = 1
    keeper.findMatches()
    assert_equal("1 selected gems left.", messages[#messages])

    selected = 0
    keeper.findMatches()
    assert_equal("no selected gems left!", messages[#messages])
  end)

  local function stat(name)
    for _, row in ipairs(keeper.stats()) do
      if row[2] == name then return row[3] end
    end
  end

  test("shows 0 K.P.S. before any time has elapsed", function()
    keeper.keyPress()
    assert_equal("00:00", stat("Total Play Time"))
    assert_equal("1 (0 K.P.S.)", stat("Keys Pressed"))
  end)

  test("measures play time with sub-second precision but shows whole seconds", function()
    love.timer.now = 100
    keeper.resume()
    for _ = 1, 5 do keeper.keyPress() end
    love.timer.now = 102.5
    keeper.pause()
    assert_equal("00:02", stat("Total Play Time"))
    assert_equal("5 (2 K.P.S.)", stat("Keys Pressed"))
  end)
end)
