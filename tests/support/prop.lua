-- tests.support.prop: a small property-testing helper. Plain Lua 5.1, no dependencies, no love.
--
-- Every random choice comes from core.rng, so a failure reproduces from (seed, case) alone.
--
--   local g = prop.gen(seed)       a generator: g:int(lo, hi), g:oneIn(n), g:pick(list),
--                                  g:bool(), g:seed() (a fresh seed for a sub-generator)
--   prop.caseSeed(seed, case)      -> the seed of case number case of a run started at seed
--   prop.check(spec) -> nil when every case passed, or a failure table:
--     spec = {
--       name   = string,
--       seed   = integer (default 1; the environment variable PROP_SEED is added to it),
--       cases  = integer (default 100; multiplied by the environment variable PROP_SCALE),
--       gen    = function(g) -> value,
--       prop   = function(value) -> nil when it holds, or a string describing the violation.
--                A Lua error counts as a violation too.
--       shrink = optional function(value) -> array of smaller candidate values, most
--                aggressive first,
--       show   = optional function(value) -> string a person can paste into a test,
--       shrinkSteps = optional cap on accepted shrink steps (default 500),
--     }
--     failure = { name, seed, case, value, message, shrinks, report }  where report is a
--     printable text: the seed and case number, the shrunk value (show) and the message.
--   prop.assert(spec)              prop.check, raising an error with the report on failure
--   prop.shrinkSequence(list, fails, opts) -> the smallest failing list found. list is an array
--                                  of ticks, each an array of actions; fails(candidate) -> true
--                                  when the candidate still fails. Removes chunks of ticks
--                                  (halves, quarters, ... ), then single ticks, then single
--                                  actions. opts.deadline = os.clock() limit, opts.maxRuns.
--   prop.shrinkList(list, opts)    candidates for an array: chunks removed (halves, quarters,
--                                  ... down to single elements); opts.item(x) gives smaller
--                                  versions of one element (tried after the removals)

local rng = require("core.rng")

local prop = {}

local Gen = {}
Gen.__index = Gen

function prop.gen(seed)
  local s = rng.seed(seed)
  return setmetatable({ s = rng.next(rng.next(rng.next(s))) }, Gen)
end

-- an integer in lo..hi (inclusive).
function Gen:int(lo, hi)
  if hi < lo then error("prop: empty range " .. lo .. ".." .. hi, 2) end
  local k
  self.s, k = rng.int(self.s, hi - lo + 1)
  return lo + k - 1
end

-- true one time in n.
function Gen:oneIn(n) return self:int(1, n) == 1 end
function Gen:bool() return self:int(1, 2) == 1 end
function Gen:pick(list) return list[self:int(1, #list)] end
function Gen:seed()
  self.s = rng.next(self.s)
  return self.s
end

function prop.scale()
  local s = tonumber(os.getenv("PROP_SCALE") or "")
  return s and s > 0 and s or 1
end

-- Park-Miller seeds that differ by one give nearly the same first draws (the generator is
-- linear), so the case seed is moved on three steps: by then neighbouring cases are unrelated.
function prop.caseSeed(seed, case)
  local s = rng.seed((seed % 1000003) * 65537 + case)
  return rng.next(rng.next(rng.next(s)))
end

-- runs the property; returns nil or a message (Lua errors become messages).
local function run(property, value)
  local ok, result = pcall(property, value)
  if not ok then return "error: " .. tostring(result) end
  if result ~= nil and result ~= true then return tostring(result) end
  return nil
end

function prop.check(spec)
  local seed = (spec.seed or 1) + (tonumber(os.getenv("PROP_SEED") or "") or 0)
  local cases = math.floor((spec.cases or 100) * prop.scale())
  for case = 1, cases do
    local g = prop.gen(prop.caseSeed(seed, case))
    local value = spec.gen(g)
    local message = run(spec.prop, value)
    if message then
      local shrinks = 0
      if spec.shrink then
        local limit, progress = spec.shrinkSteps or 500, true
        while progress and shrinks < limit do
          progress = false
          for _, candidate in ipairs(spec.shrink(value)) do
            local m = run(spec.prop, candidate)
            if m then
              value, message, shrinks, progress = candidate, m, shrinks + 1, true
              break
            end
          end
        end
      end
      local shown = spec.show and spec.show(value) or tostring(value)
      local report = string.format("property '%s' failed: seed %d, case %d (shrunk %d times)\n%s\n-- violation: %s",
        spec.name or "?", seed, case, shrinks, shown, message)
      return { name = spec.name, seed = seed, case = case, value = value, message = message,
               shrinks = shrinks, report = report }
    end
  end
  return nil
end

function prop.assert(spec)
  local failure = prop.check(spec)
  if failure then error(failure.report, 2) end
  return true
end

-- smaller versions of an array: chunks of decreasing size removed, then each element shrunk.
function prop.shrinkList(list, opts)
  local out, n = {}, #list
  local size = math.floor(n / 2)
  while size >= 1 do
    for start = 1, n - size + 1, size do
      local c = {}
      for i = 1, n do if i < start or i >= start + size then c[#c + 1] = list[i] end end
      out[#out + 1] = c
    end
    size = math.floor(size / 2)
  end
  if opts and opts.item then
    for i = 1, n do
      for _, smaller in ipairs(opts.item(list[i])) do
        local c = {}
        for j = 1, n do c[j] = list[j] end
        c[i] = smaller
        out[#out + 1] = c
      end
    end
  end
  return out
end

function prop.shrinkSequence(list, fails, opts)
  opts = opts or {}
  local runs, maxRuns, deadline = 0, opts.maxRuns or 100000, opts.deadline
  local function out() return runs >= maxRuns or (deadline and os.clock() > deadline) end
  local function try(candidate)
    if out() then return false end
    runs = runs + 1
    return fails(candidate)
  end
  local function without(l, from, to)
    local c = {}
    for i = 1, #l do if i < from or i > to then c[#c + 1] = l[i] end end
    return c
  end
  -- chunks of ticks, then single ticks (size 1)
  local size = math.floor(#list / 2)
  while size >= 1 and not out() do
    local i, progressed = 1, false
    while i <= #list and not out() do
      local candidate = without(list, i, i + size - 1)
      if try(candidate) then list, progressed = candidate, true else i = i + size end
    end
    if not progressed then size = math.floor(size / 2) end
  end
  -- single actions
  local t = 1
  while t <= #list and not out() do
    local a = 1
    while list[t] and a <= #list[t] and not out() do
      local candidate = {}
      for i = 1, #list do candidate[i] = list[i] end
      candidate[t] = without(list[t], a, a)
      if try(candidate) then list = candidate else a = a + 1 end
    end
    t = t + 1
  end
  return list, runs
end

return prop
