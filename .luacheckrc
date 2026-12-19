-- luacheck configuration (https://luacheck.readthedocs.io)
std = "luajit"
max_line_length = false        -- long lines are not reformatted
ignore = {
  "212",                       -- unused argument (LÖVE callbacks, state handlers)
  "213",                       -- unused loop variable
  "421", "422", "423",         -- shadowing a local / argument / loop variable
  "431", "432", "433",         -- shadowing an upvalue
  "542",                       -- empty if branch (used as "-- do nothing" markers)
  "6..",                       -- whitespace
}

exclude_files = {
  -- deleted in a later phase
  "utils/profiler.lua",
  "utils/tracer.lua",
  "utils/color.lua",
}

-- intentional globals
globals = {
  "love",
  "SCREEN_WIDTH", "SCREEN_HEIGHT", "SCREEN_FULLSCREEN", "SCREEN_VSYNC", "SCREEN_MSAA",
  "COLUMNS_VERSION", "FADING_TIME",
  math = { fields = { "phi", "gcd", "lcm", "log2" } },
}

-- telescope test DSL
files["tests"] = {
  read_globals = {
    "context", "describe", "spec", "test", "it", "should_pass", "before", "after",
    "assert_true", "assert_false", "assert_equal", "assert_not_equal", "assert_nil", "assert_not_nil",
    "assert_type", "assert_error", "assert_match", "assert_blank", "assert_empty",
    "assert_less_than", "assert_greater_than", "assert_gte", "assert_lte",
  },
}

-- names game/levelLoader.lua puts in a level's environment (besides the standard ones)
files["levels"] = {
  read_globals = { "K", "gems", "columns", "probability", "mapParser", "random", "board" },
}
