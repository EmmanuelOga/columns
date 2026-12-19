local loader = require("utils.loader")

context("utils.loader saving", function()
  local fs, realWrite, realReport, printed = love.filesystem, nil, nil, nil
  before(function()
    realWrite, realReport, printed = fs.write, loader.report, {}
    loader.report = function(s) printed[#printed + 1] = s end
  end)
  after(function() fs.write, loader.report = realWrite, realReport end)

  test("a successful write returns true", function()
    local got
    fs.write = function(name, text) got = { name, text }; return true end
    assert_true(loader.saveTable("x.dat", { a = 1 }))
    assert_equal(got[1], "x.dat")
    assert_match("^return ", got[2])
    assert_equal(#printed, 0)
  end)

  test("a write that fails is reported, not raised", function()
    fs.write = function() return false, "disk full" end
    local ok, err = loader.saveTable("settings.dat", {})
    assert_false(ok)
    assert_equal(err, "disk full")
    assert_match("Could not save settings.dat: disk full", printed[1])
  end)

  test("a write that raises an error is reported, not raised", function()
    fs.write = function() error("no save directory") end
    local ok, err = loader.writeFile("mlr.dat", "3")
    assert_false(ok)
    assert_match("no save directory", err)
    assert_match("Could not save mlr.dat", printed[1])
  end)
end)
