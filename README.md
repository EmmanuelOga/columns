      ____ ___  _    _   _ __  __ _   _ ____  _
     / ___/ _ \| |  | | | |  \/  | \ | / ___|| |
    | |  | | | | |  | | | | |\/| |  \| \___ \| |
    | |__| |_| | |__| |_| | |  | | |\  |___) |_|
     \____\___/|_____\___/|_|  |_|_| \_|____/(_)

            a Game made in Buenos Aires

Made by Emmanuel Oga (http://emmanueloga.com), powered by löve (http://love2d.org)

I wrote this in Buenos Aires around 2011, for LÖVE 0.7. In 2026 it finally got
updated to LÖVE 11.5, and while at it it grew a few new tricks: time can be
rewound, it has skins, and it also plays in a terminal.

![Classic+ skin](docs/screenshots/classicplus.png)

Please inspect the CREDITS file for information about the game assets.
Please inspect the LICENSE file for license information.
Please inspect the CHANGELOG.md file for what changed and when.

Running
-------

Download LÖVE 11.5 for your platform from http://love2d.org, then cd to the game
directory and run "love ." (on macOS, if love is not on your PATH:
"/Applications/love.app/Contents/MacOS/love .")

The window can be resized; F11 or alt+return toggle fullscreen on any screen.

Playing
-------

Pieces of three gems fall into the board. Match at least 3 gems of the same color
in any direction (diagonals count!) to destroy them; whatever was on top falls and
may match again. Each level has its own goal and its own surprises: wildcards,
obstacles, walls, arrow blocks that destroy a whole line, pinned gems, timers...
There are 15 levels and an endless mode.

    left / right    move the piece
    up              rotate the gems up
    left ctrl       rotate the gems down
    down            fall faster
    space           drop
    backspace       rewind (hold it)
    F2              mark the moment ("that looked wrong", see docs/development.md)

All of them can be changed in Options > Change Keys.

Rewind
------

Hold BACKSPACE and time runs backwards: the pieces go back up, clears come back,
the score rolls down. It starts at half speed, reaches normal speed after a second
and doubles every second after that (up to 64x), so a whole level can be taken back
to its first tick. Let go and the game goes on from that moment, with the same
pieces coming as before. It works from the game over screen too (not after a level
is won).

Skins
-----

Choose one in Options > Visuals > Skin. It is applied at once, also in the middle
of a game.

Classic, the original look:

![Classic skin](docs/screenshots/classic.png)

Classic+, the same idea with a bit more care:

![Classic+ skin](docs/screenshots/classicplus.png)

Chill, a calm one: soft pebble gems in a glass tray under a dusk sky.

![Chill skin](docs/screenshots/chill.png)

In the terminal
---------------

The game also runs in a terminal, no LÖVE needed (just Lua 5.1, stty and perl):

    mise run tui                      # or: lua tools/tui.lua
    mise run tui -- --level 5 --ascii

Arrows move and rotate (z / x rotate too), space drops, backspace or r rewinds
while held, p pauses, q quits. It grows to fill the terminal. If a crash ever
leaves your terminal without echo, type "stty sane" and press Enter.

Development
-----------

Dev tools (Lua 5.1, luacheck, telescope) are pinned with mise in mise.toml:

    mise run lint    # luacheck
    mise run test    # unit and property tests, a short fuzz run, every level played headless
    mise run run     # start the game
    mise run tui     # play in the terminal
    mise run smoke   # run the real game through every screen, scripted

The simulation (core/) is plain deterministic Lua with no LÖVE in it, so the game
can be played, fuzzed, recorded and replayed headless. The details are in
docs/development.md: the front ends, how skins are written, the fuzzer, recordings
and replays, and the smoke test.

docs/level-audit.md is an audit of every level played by scripted players, with
proposed changes (in levels-proposed/, not in the game yet).
