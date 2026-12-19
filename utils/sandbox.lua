-- http://lua-users.org/wiki/SandBoxes

-- This environment is empty because it will be used to load
-- settings, which do not need to access the lua runtime in any way,
-- only the basic language primitives.
local env = {}

-- Compiles text-only source (never bytecode) into a function that runs in env.
-- LuaJIT (used by LÖVE) has the Lua 5.2 style load(chunk, chunkname, mode, env).
-- Plain Lua 5.1 (used by the test runner) only accepts a function in load, so
-- there we fall back to loadstring plus setfenv and reject bytecode by hand.
local compile
if pcall(load, "return", "=probe", "t", env) then
  compile = function(code, chunkname)
    return load(code, chunkname, "t", env)
  end
else
  compile = function(code, chunkname)
    if code:byte(1) == 27 then return nil, "attempt to load a binary chunk" end
    local fn, message = loadstring(code, chunkname)
    if fn then setfenv(fn, env) end
    return fn, message
  end
end

-- Example:
-- run [[ functionf(x) return x^2 end; t={2}; t[1] = f(t[1]) ]]
local function run(untrusted_code, chunkname)
  local untrusted_function, message = compile(untrusted_code, chunkname or "=sandbox")
  if not untrusted_function then return nil, message end
  local results = {pcall(untrusted_function)}
  if results[1] then
    return select(2, unpack(results))
  else
    print("Error running sandboxed code:")
    print(results[2])
    return false
  end
end

return run
