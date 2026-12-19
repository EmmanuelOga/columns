      ____ ___  _    _   _ __  __ _   _ ____  _
     / ___/ _ \| |  | | | |  \/  | \ | / ___|| |
    | |  | | | | |  | | | | |\/| |  \| \___ \| |
    | |__| |_| | |__| |_| | |  | | |\  |___) |_|
     \____\___/|_____\___/|_|  |_|_| \_|____/(_)

            a Game made in Buenos Aires

Made by Emmanuel Oga (http://emmanueloga.com), powered by löve (http://love2d.org)

Please inspect the CREDITS file for information about the game assets.
Please inspect the LICENSE file for license information.

To run the game, download LÖVE 11.5 for your platform from http://love2d.org,
then cd to the game directory and run "love ." (on macOS, if love is not on your
PATH: "/Applications/love.app/Contents/MacOS/love .")

The window can be resized; F11 or alt+return toggle fullscreen on any screen.

Rewind. Hold BACKSPACE (rebindable in Change Keys) and time runs backwards: the
pieces go back up, clears come back, the score rolls down. It starts at half
speed, reaches normal speed after a second and doubles every second after that
(up to 64x), so a whole level can be taken back to its first tick. Let go and the
game goes on from that moment, with the same pieces coming as before. It works
from the game over screen too (not after a level is won).

Development
-----------

Dev tools (Lua 5.1, luacheck, telescope) are pinned with mise in mise.toml:

    mise run lint    # luacheck . (configuration in .luacheckrc)
    mise run test    # the telescope tests, the property tests and a short fuzz run
    mise run fuzz    # fuzz the game headless for 20 s, see below
    mise run replay -- <recording>   # replay a recorded game headless, see below
    mise run golden  # fingerprints of 320 fixed games (about a minute), see below
    mise run run     # start the game
    mise run smoke   # smoke test, see below

Catching rare bugs. The simulation (core/) is deterministic and plain Lua, so the
game can be played and checked headless:

* tests/support/reference.lua is a slow, obviously correct model of matching,
  gravity and clearing written from the headers of core/; the property tests in
  tests/core/reference_test.lua compare them on random boards
  (PROP_SCALE=20 mise run test for a long run).
* tests/support/invariants.lua checks every tick from outside (integer state,
  valid cells, events that explain the board exactly, the rules of the core.sim
  header, score, countdown, phases); tests/support/drawcheck.lua checks that what
  is drawn (game/frame.lua) matches the state and the events of the ticks before.
* Everything on screen is game.frame's data for a time T (a real number of ticks):
  a pure function of the timeline and T, with no clock, global or math.random, so
  the renderers only draw it and rewinding is moving T backwards. The harness
  (tests/support/harness.lua) checks it is the same frame whatever was drawn before
  (scrubbing, a fresh cache, a rewind and the same inputs), that frames going back
  are the ones drawn going forward, and that nothing jumps between two frames
  except at a spawn, a rotation, game over or a new row of the rising floor
  (tests/support/framecheck.lua bisects the time between frames to find a jump).
* core/timeline.lua keeps a game's whole history (the inputs and a keyframe every
  60 ticks) and gives back the exact state and events of any past tick; the game
  (game/session.lua) moves its playhead over it and a release of the rewind key
  truncates it. Its property tests are
  in tests/core/timeline_test.lua; lua tools/timeline_bench.lua measures scrubbing,
  random access and memory per minute of play.
* mise run fuzz -- [--seconds N] [--seed N] [--level L|synth] [--verbose] plays
  real levels, variants of them and synthetic levels through game.session (what
  the game screen drives) with play-like inputs, the rewind key held for random
  lengths, frames of other lengths, slow and fast motion and trips back to any
  tick, compares the timeline's past states with what was played, checks every
  frame (FRAMEDEBUG=1 shows where two frames that should be equal differ),
  shrinks a failure and writes a reproduction (default
  $TMPDIR/columns-fuzz-failures, or --out DIR). It ends with a coverage table.
* The game records every level it plays (game/recording.lua) into the save
  directory's recordings/ (the newest 100 are kept). When something looks wrong,
  press F2 (MARK, rebindable in Change Keys): the tick is marked and the recording
  saved. mise run replay -- <file> replays it with every check and prints the
  boards, inputs and events around each mark (--from T --to T for any range,
  --verify to compare the final state with the one the game saved). Recordings
  made before the timeline (format 1) still replay.
* A refactor of core/ that must not change behaviour: lua tools/golden.lua >
  before.txt on the commit before, again after, and cmp the two files (320 games
  on every level, fingerprints every 50 ticks and a hash of all events).

The smoke test (tools/smoke.lua) runs the real game with COLUMNS_SMOKE=1: it
plays through every screen on a fixed timeline with audio muted and real input
ignored, takes screenshots, and exits 0 on success or 1 with a traceback on any
Lua error. Games use a fixed seed in smoke mode; level 1 is played with scripted
key presses until gems clear and fall, and the run fails if the sim reported no
'cleared', 'fell', 'locked' or 'over' event, if the pause screen shows no stats,
or if the countdown of a timer level does not move. It also holds the rewind key
in level 1 (T must go back faster and faster, the frames drawn going back must be
the ones drawn going forward, the release must resume at the playhead and the same
pieces must come again), holds it back to the level's first tick, presses MARK
while rewinding, checks the pause and game over menus have no Rewind entry and
rewinds out of game over. It logs the cost of every game.frame call (while
playing and while rewinding) and the frame rate. It uses its own save directory, so your settings are not touched;
the screenshots land there, on macOS in
~/Library/Application Support/LOVE/lovely-columns-smoke.
It presses the MARK key and replays the saved recording headless (same final
state, no invariant violated, both marks there). It also resizes the window to 1024x600 and back during play and in the pause menu
(the sim state must stay the same), toggles fullscreen on and off once (logged as
SKIPPED if the window manager does not switch within 5 s), sends synthetic mouse
hover, wheel and click events to a long menu, and checks that a clear drew
particles, that every background was drawn through its texture and that love.quit
writes the settings. With each screenshot it logs love.graphics.getStats().
