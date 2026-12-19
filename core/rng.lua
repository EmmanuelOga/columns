-- core.rng: a tiny deterministic generator whose whole state is one integer.
--
-- Park-Miller "minimal standard": seed' = (seed * 48271) % 2147483647.
-- (The product stays below 2^53, so it is exact in Lua 5.1 doubles.)
--
--   rng.seed(n)        -> a valid seed in 1..2147483646 derived from any integer n
--                         (rng.seed(1) == 1; 0 and multiples of the modulus must not map to 0)
--   rng.next(seed)     -> seed'
--   rng.float(seed)    -> seed', x        with 0 <= x < 1, x = (seed' - 1) / 2147483646
--                         (not used by the simulation: no rule may depend on a float)
--   rng.int(seed, n)   -> seed', k        with k an integer in 1..n, n an integer in 1..2^21:
--                         k = floor((seed' - 1) * n / 2147483646) + 1, computed with integers
--                         only (the same k as floor(x * n) + 1 with x from rng.float)
--
-- As implemented, rng.seed floors n and takes it modulo 2147483647; a result of 0 becomes 1.
--
-- The simulation keeps the seed in its state (state.seed), which is what makes rewind and
-- replay exact. Nothing in core/ may call math.random.

local rng = {}

local M = 2147483647
local A = 48271

function rng.seed(n)
  if type(n) ~= "number" then error("core.rng: seed must be a number", 2) end
  local s = math.floor(n) % M
  if s == 0 then s = 1 end -- 0 is the generator's fixed point
  return s
end

function rng.next(seed)
  return (seed * A) % M
end

function rng.float(seed)
  local s = rng.next(seed)
  return s, (s - 1) / (M - 1)
end

local MAX_N = 2 ^ 21 -- (seed' - 1) * n stays below 2^53: exact

function rng.int(seed, n)
  if type(n) ~= "number" or n < 1 or n > MAX_N or n % 1 ~= 0 then
    error("core.rng: int needs an integer n in 1.." .. MAX_N .. ", got " .. tostring(n), 2)
  end
  local s = rng.next(seed)
  local a = (s - 1) * n
  return s, (a - a % (M - 1)) / (M - 1) + 1
end

return rng
