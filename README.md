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
Lua error. It uses its own save directory, so your settings are not touched;
the screenshots land there, on macOS in
~/Library/Application Support/LOVE/lovely-columns-smoke.
