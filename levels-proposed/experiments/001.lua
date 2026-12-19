-- Combo experiments of the level audit (docs/level-audit.md, "the combo question"): level 1's rules
-- (six colours, plain pieces, no map) with no objective of its own; tools/levelstats.lua --goal
-- states the objective (gems:N, cascades:N, chain:N). Not a level to ship.
return {
  number = 1,
  name = "Experiment: plain, six colours",
  message = "",
  timer = false,
  mins = { vert = 3, horz = 3, upDiag = 3, downDiag = 3 },
}
