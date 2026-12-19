local loader = require("game.levelLoader")

context("game.levelLoader discovery", function()
  test("level files, numerically sorted", function()
    local n = loader.numbers{ "010.lua", "002.lua", "001.lua", "016.lua", "100.lua" }
    assert_equal(table.concat(n, ","), "1,2,10,16,100")
  end)

  test("other files are not levels", function()
    local n = loader.numbers{ "endless.lua", "003.lua", "README", "004.txt", "005.lua~", ".DS_Store", "x01.lua", "000.lua" }
    assert_equal(table.concat(n, ","), "3")
  end)

  test("only names the loader would load: three digits at least", function()
    local n = loader.numbers{ "7.lua", "07.lua", "007.lua", "1234.lua" }
    assert_equal(table.concat(n, ","), "7,1234")
  end)

  test("no files, no levels", function()
    assert_equal(#loader.numbers{}, 0)
  end)

  test("the level after one, with gaps", function()
    local list = { 1, 2, 3, 5, 16 }
    assert_equal(loader.after(1, list), 2)
    assert_equal(loader.after(3, list), 5)
    assert_equal(loader.after(5, list), 16)
    assert_nil(loader.after(16, list))
    assert_nil(loader.after("endless", list))
  end)

  test("the levels shipped are 1 to 15", function()
    local names = {}
    for i = 1, 15 do names[#names + 1] = string.format("%03d.lua", i) end
    names[#names + 1] = "endless.lua"
    local n = loader.numbers(names)
    assert_equal(#n, 15)
    for i = 1, 15 do
      local f = io.open(loader.path(n[i]))
      assert_not_nil(f)
      f:close()
    end
  end)
end)
