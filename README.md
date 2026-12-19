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
    mise run test    # unit and property tests, a short fuzz run and every level played
                     # end to end headless, in parallel (about 15 s)
    mise run test-full   # the same at a larger scale, with 2 x 3 minutes of fuzzing
    mise run fuzz    # fuzz the game headless for 20 s, see below
    mise run replay -- <recording>   # replay a recorded game headless, see below
    mise run golden  # fingerprints of 320 fixed games (about a minute), see below
    mise run run     # start the game
    mise run tui     # play in the terminal, see below
    mise run smoke   # smoke test, see below

Front ends. The game in a level is game/app.lua: the loop every front end drives,
and the contract between them (its header): a front end gives it time (a dt per
update), the presses and releases of the game's actions (left, right, rotateUp,
rotateDown, softDrop, hardDrop, rewind, mark, pause) and a table of callbacks:
present(frame, level info), sound(name, pitch, volume), rewindSound(speed),
save(recording) and reach(level). Everything in that path is plain Lua with no
love (core/, game/app, session, frame, input, recording, recordings, progress,
levelLoader, files, scoreKeeper, view, frontends/): tests/lovefree_test.lua fails
if one of them names the love global or loads a LÖVE-only module. Files go through
game/files.lua (plain io; main.lua installs love.filesystem for the LÖVE game), so
there is one level loader. The front ends:

* LÖVE: game/single.lua, an adapter from LÖVE's callbacks to game.app; menus,
  intros and settings stay LÖVE code, and a game is drawn by a skin (below).
* headless: frontends/headless.lua, simulated time, input from a script or a
  policy, frames kept and checked, sounds collected in a list. The fuzzer, the
  replayer and tests/e2e/levels_test.lua (every level played to its end with
  rewinds, checking every step, every frame presented, every sound and every key
  press) drive the game through it.
* terminal: mise run tui [-- --level N --seed S --ascii --scale N --replay FILE]. Arrows move
  and rotate (z / x rotate too), space drops, backspace or r rewinds while held, m
  marks, p pauses, q quits; recordings go to ~/.local/share/columns-tui/recordings
  (or --data DIR) in the game's format, so mise run replay reads them. --replay
  FILE is a replay viewer (space pause, left / right one tick, up / down speed in
  both directions, n / N marks, [ ] branches, home / end); the fuzzer writes a
  .rec next to a failure on a real level for it. The screen fills the terminal: a
  board cell is 2N characters wide and N rows tall at the largest scale N that fits
  (46x24 for scale 1, about 45 rows for 2, 66 for 3, 87 for 4), chosen again when
  the terminal is resized, the whole centred; a wide terminal gets a panel on each
  side (the level on the left, score, timer, next piece and colours on the right),
  a narrow tall one has them above and below the board. --scale N forces a scale
  (one that does not fit falls back, with a note). From scale 2 gems have shaded
  edges and rounded corners, arrows across the cell and big counters; with Unicode
  things move by half rows (half blocks), in ASCII (--ascii) by whole rows.
  frontends/tui/screen.lua and stamps.lua have the details; lua tools/tui.lua
  --bench 1500 [--size 250x70] times drawing at each scale. It needs only stty and perl
  (perl times the frames and reads the keys; without it a coarser shell clock is
  used); see frontends/tui/term.lua for how and what that costs. If a crash ever
  leaves your terminal without echo, type  stty sane  and press Enter. When stdin
  is not a terminal it needs --script FILE (keys with times, played as fast as
  possible; --realtime at the clock's speed; --size COLSxROWS the terminal's size),
  and lua tools/ansi2text.lua FILE COLSxROWS turns what it wrote into plain text.

Skins. A game in the LÖVE front end is drawn by a skin: game/skins/<name>/init.lua,
found by its directory, chosen in Options > Visuals > Skin (applied at once, also
in the middle of a game, and saved). Classic (game/skins/classic/) is the original
look and the fallback; Classic+ (game/skins/classicplus/) refines it; Chill
(game/skins/chill/) is a calm one: soft pebble gems in a glass tray under a dusk sky,
with its own layout (game/skins/chill/layout.lua). The interface
and its rules are in the header of game/skins/init.lua: a skin gets game.frame's
data, the level's info, a layout (game/skins/layout.lua, plain Lua), the player's
settings and a few services (fonts, files in its directory, a deterministic hash
and noise, the animated backdrop), and draws everything a game shows; every
animation of a game object is a function of the frame's T, so it runs backwards in
a rewind. game/skins/host.lua runs the chosen one; a skin that raises an error is
replaced by Classic with a note on screen. game/skins/kit/ has shared pieces (a
window, text helpers, a particle batch, the palette, tweener cycles as functions of
time). mise run test:skins draws every installed skin headless (a recording fake
of love.graphics, tests/support/fakelove.lua) on ~110 frames of real games on five
layouts and fails if a gem gets no draw call near it, if a frame leaves graphics
state behind (a push, a canvas, a shader, a scissor, the colour, the blend mode) or
if drawing the same frame twice issues different calls.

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
  real levels, variants of them and synthetic levels through game.app (what
  every front end drives) with play-like inputs, the rewind key held for random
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
