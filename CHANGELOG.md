# Changelog

## Unreleased

What is on master after 2.0.0.

### Added
- Time is reversible. Holding the rewind key (backspace) runs the game backwards,
  slowly at first and then faster and faster (up to 64x), down to the first tick of
  the level: pieces go back up, clears un-explode, the score rolls down.
- The falling piece moves smoothly instead of cell by cell.
- Skins, chosen in Options > Visuals > Skin: Classic (the original look), Classic+
  and Chill. Classic+ and Chill show where the piece will land.
- A terminal version (`mise run tui`) that needs no LÖVE, scales to the size of the
  terminal, and includes a replay viewer.
- Every game is recorded. F2 marks a moment that looked wrong, and
  `mise run replay` replays a recording headless with every check on.
- A fuzzer (`mise run fuzz`), property tests against a slow reference model of the
  rules, and invariants checked on every tick.
- A level audit (docs/level-audit.md) with proposed level changes and new levels
  in levels-proposed/. The levels in the game are unchanged.

### Changed
- Rewind is a key only: the Rewind entries in the pause and game over menus are
  gone.
- Everything on screen is computed from the game's history and a time, with no
  timers or globals behind the animations, so it plays the same forwards and
  backwards.
- The game inside a level no longer depends on LÖVE (game/app.lua); LÖVE, the
  terminal and the headless test runner are front ends of it.
- The tests run headless and in parallel, in about 12 seconds.
- The development notes moved from the README to docs/development.md.

### Fixed
- The crash sound and the screen shake were lost when a clear ended into another
  clear on the same tick.

## 2.0.0 - 2026-12-18

The first update since 2011.

### Added
- Rewind: a key (backspace) and menu entries take the game back piece by piece,
  also from game over.
- A resizable, high-DPI window and a fullscreen toggle (F11 or alt+return) instead
  of the resolution picker.
- Tests for the rules, a linter configuration, mise tasks (lint, test, run, smoke)
  and a scripted smoke test of the real game.

### Changed
- Ported from LÖVE 0.7 to LÖVE 11.5.
- The rules were rewritten as a deterministic simulation (core/) that runs on a
  fixed 60 Hz tick, separate from drawing. All 16 level files were ported to it.
- The level list comes from the files in levels/.
- Menus react to mouse events instead of polling the cursor.
- Sounds are loaded once and pooled; particles and the background are drawn in far
  fewer calls.
- Settings and the window size are saved on quit.

### Fixed
- The "selected gems left" message never updated.
- The Screen menu did not show the current vertical sync setting.
- The timer's alarm was played from drawing code.
- Assorted accidental globals, stray debug prints and unused files.

## Initial release - 2011-07-05

Initial release, for LÖVE 0.7. Made in Buenos Aires.
