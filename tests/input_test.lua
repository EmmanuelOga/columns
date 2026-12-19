local input = require("game.input")

-- the ticks (1-based) on which action fired over count ticks.
local function firing(keys, action, count)
  local out = {}
  for t = 1, count do
    if input.tick(keys)[action] then out[#out + 1] = t end
  end
  return table.concat(out, ",")
end

context("game.input", function()
  local keys
  before(function() keys = input.new() end)

  test("does nothing without presses", function()
    local actions = input.tick(keys)
    assert_nil(next(actions))
  end)

  test("a press and release inside one tick still acts once", function()
    input.press(keys, "left")
    input.release(keys, "left")
    assert_equal(firing(keys, "left", 30), "1")

    input.press(keys, "hardDrop")
    input.release(keys, "hardDrop")
    assert_equal(firing(keys, "hardDrop", 30), "1")
  end)

  test("two presses between ticks act on two ticks", function()
    input.press(keys, "rotateUp"); input.release(keys, "rotateUp")
    input.press(keys, "rotateUp"); input.release(keys, "rotateUp")
    assert_equal(firing(keys, "rotateUp", 10), "1,2")
  end)

  test("left repeats after the delay at its rate while held", function()
    input.press(keys, "left")
    local d, r = input.REPEAT_DELAY, input.REPEAT_RATE.left
    local want = { 1 }
    for t = d + 1, 30, r do want[#want + 1] = t end
    assert_equal(firing(keys, "left", 30), table.concat(want, ","))
  end)

  test("soft drop repeats at its own rate", function()
    input.press(keys, "softDrop")
    local d, r = input.REPEAT_DELAY, input.REPEAT_RATE.softDrop
    local want = { 1 }
    for t = d + 1, 20, r do want[#want + 1] = t end
    assert_equal(firing(keys, "softDrop", 20), table.concat(want, ","))
  end)

  test("stops repeating on release", function()
    input.press(keys, "right")
    firing(keys, "right", 5)
    input.release(keys, "right")
    assert_equal(firing(keys, "right", 30), "")
  end)

  test("rotate and hard drop do not repeat", function()
    input.press(keys, "rotateUp")
    input.press(keys, "rotateDown")
    input.press(keys, "hardDrop")
    local fired = { rotateUp = 0, rotateDown = 0, hardDrop = 0 }
    for _ = 1, 60 do
      for action in pairs(input.tick(keys)) do fired[action] = fired[action] + 1 end
    end
    assert_equal(fired.rotateUp, 1)
    assert_equal(fired.rotateDown, 1)
    assert_equal(fired.hardDrop, 1)
  end)

  test("with left and right held, the latest pressed wins", function()
    input.press(keys, "left")
    firing(keys, "left", 3)
    input.press(keys, "right")
    local lefts, rights = 0, 0
    for _ = 1, 40 do
      local a = input.tick(keys)
      if a.left then lefts = lefts + 1 end
      if a.right then rights = rights + 1 end
    end
    assert_equal(lefts, 0)
    assert_greater_than(rights, 5)
  end)

  test("releasing the winner hands the repeat back after a new delay", function()
    input.press(keys, "left")
    input.press(keys, "right")
    firing(keys, "right", 20)
    input.release(keys, "right")
    local d = input.REPEAT_DELAY
    assert_equal(string.match(firing(keys, "left", d + 1), "^[%d]+"), tostring(d + 1))
  end)

  test("reset forgets held keys and queued presses", function()
    input.press(keys, "left")
    input.press(keys, "hardDrop")
    input.reset(keys)
    assert_equal(firing(keys, "left", 30), "")
    assert_equal(firing(keys, "hardDrop", 30), "")
  end)

  test("rewind acts once per press and repeats while held after its own delay", function()
    input.press(keys, "rewind")
    assert_true(input.held(keys, "rewind"))
    local d, r = input.REPEAT_DELAYS.rewind, input.REPEAT_RATE.rewind
    assert_greater_than(d, input.REPEAT_DELAY)
    local want = { 1 }
    for t = d + 1, 60, r do want[#want + 1] = t end
    assert_equal(firing(keys, "rewind", 60), table.concat(want, ","))
    input.release(keys, "rewind")
    assert_false(input.held(keys, "rewind"))
    assert_equal(firing(keys, "rewind", 60), "")

    input.press(keys, "rewind"); input.release(keys, "rewind")
    assert_equal(firing(keys, "rewind", 60), "1")
  end)

  test("rejects unknown actions", function()
    assert_error(function() input.press(keys, "jump") end)
  end)
end)
