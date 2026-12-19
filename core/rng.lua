-- core.rng: a tiny deterministic generator whose whole state is one integer.
--
-- Park-Miller "minimal standard": seed' = (seed * 48271) % 2147483647.
-- (The product stays below 2^53, so it is exact in Lua 5.1 doubles.)
--
--   rng.seed(n)        -> a valid seed in 1..2147483646 derived from any integer n
--                         (rng.seed(1) == 1; 0 and multiples of the modulus must not map to 0)
--   rng.next(seed)     -> seed'
--   rng.float(seed)    -> seed', x        with 0 <= x < 1, x = (seed' - 1) / 2147483646
--   rng.int(seed, n)   -> seed', k        with k an integer in 1..n
--
-- The simulation keeps the seed in its state (state.seed), which is what makes rewind and
-- replay exact. Nothing in core/ may call math.random.

error("core.rng: not implemented yet (see the contract above and tests/core)")
