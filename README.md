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

Development
-----------

Dev tools (Lua 5.1, luacheck, telescope) are pinned with mise in mise.toml:

    mise run lint    # luacheck . (configuration in .luacheckrc)
    mise run test    # tsc --load=tests/helper.lua tests/*_test.lua
    mise run run     # start the game
    mise run smoke   # smoke test, see below

The smoke test (tools/smoke.lua) runs the real game with COLUMNS_SMOKE=1: it
plays through every screen on a fixed timeline with audio muted and real input
ignored, takes screenshots, and exits 0 on success or 1 with a traceback on any
Lua error. Games use a fixed seed in smoke mode; level 1 is played with scripted
key presses until gems clear and fall, and the run fails if the sim reported no
'cleared', 'fell', 'locked' or 'over' event, if the pause screen shows no stats,
or if the countdown of a timer level does not move. It also rewinds level 1 with
the rewind key (the piece count and board must match the checkpoint, and the same
pieces must come again), with the pause menu's Rewind, and from the game over
menu (the game must be back in play). It uses its own save directory, so your settings are not touched;
the screenshots land there, on macOS in
~/Library/Application Support/LOVE/lovely-columns-smoke.
It also resizes the window to 1024x600 and back during play and in the pause menu
(the sim state must stay the same), toggles fullscreen on and off once (logged as
SKIPPED if the window manager does not switch within 5 s), sends synthetic mouse
hover, wheel and click events to a long menu, and checks that a clear emitted
particles, that every background was drawn through its texture and that love.quit
writes the settings. With each screenshot it logs love.graphics.getStats().
