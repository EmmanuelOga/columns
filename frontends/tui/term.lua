-- frontends.tui.term: the terminal's IO for the terminal front end, the only part of it that is not
-- pure (frontends/tui/loop.lua takes any object with these methods, so the tests use a fake):
--
--   local t = term.open(o)     o = { fps = redraws per second (30), script = parsed script (see
--                              term.parseScript; then the keyboard is not read), realtime =
--                              true (a script played at the speed of the clock, not as fast as
--                              possible), out = file to write to (io.stdout) }
--   t.read() -> bytes, now     waits for the next frame (or a key) and returns the bytes typed
--                              since the last read and the time (seconds); bytes = nil: the end
--                              (the script is over, or the keyboard is gone)
--   t.write(s), t.size() -> cols, rows, t.close()   (close restores the terminal)
--   term.isatty() -> boolean   whether stdin is a terminal
--
-- Plain Lua has no raw mode, no non-blocking read and no clock finer than a second of wall
-- time, so (no library is needed, only tools every macOS and Linux has):
--   * raw mode: stty -icanon -echo -isig -ixon (min 1 time 0 with perl, min 0 time 0 without:
--     reads that block or not), the settings saved with stty -g
--     and restored by close (main.lua calls it on every exit path, errors included; Ctrl-C
--     arrives as a key and quits). If the terminal is left raw: type  stty sane  and Enter.
--   * the clock and the keys: a small perl helper (perl is part of macOS and of nearly every
--     Linux) waits for a key on the terminal with select() and a timeout of one frame, and writes
--     a line "time hexbytes" for each frame or key: one blocking read of that line paces the
--     loop at the frame rate, wakes it at once for a key, and gives a microsecond clock
--     (Time::HiRes). The loop never sleeps or spins.
--   * without perl: a shell loop writes a line every frame (sleep 1/fps); the keys are read from
--     stdin without blocking (stty min 0 time 0); the clock counts frames and is corrected by
--     os.time() (whole seconds) every few seconds, so it is coarser and keys wait for the frame.

local term = {}

local PERL = [[
use strict; use Time::HiRes qw(time);
$| = 1;
$SIG{PIPE} = sub { exit 0 };  # the game went away (also when SIGPIPE was ignored by a parent)
my ($period, $keys) = @ARGV;
my $rin = ''; vec($rin, fileno(STDIN), 1) = 1 if $keys;
my $next = time + $period;
while (1) {
  my $wait = $next - time; $wait = 0 if $wait < 0;
  my $buf = '';
  if ($keys) {
    my $n = select(my $rout = $rin, undef, undef, $wait);
    if ($n > 0) {
      my $r = sysread(STDIN, $buf, 256);
      if (!defined($r) || $r == 0) { print "eof\n"; exit 0; }  # (blocking reads: 0 is the end)
    }
  } else {
    select(undef, undef, undef, $wait);
  }
  my $now = time;
  if ($now >= $next) { $next += $period; $next = $now + $period if $next < $now; }
  print(sprintf("%.6f %s\n", $now, unpack("H*", $buf))) or exit 0;
}
]]

local function sh(cmd)
  local r = os.execute(cmd)
  return r == 0 or r == true
end

local function quote(s) return "'" .. string.gsub(s, "'", "'\\''") .. "'" end

function term.isatty() return sh("test -t 0") end

local function popenRead(cmd)
  local p = io.popen(cmd)
  if not p then return nil end
  local out = p:read("*a")
  p:close()
  return out
end

local function hasPerl() return sh("command -v perl >/dev/null 2>&1 && perl -MTime::HiRes -e 1 >/dev/null 2>&1") end

local function unhex(h)
  return (string.gsub(h, "%x%x", function(x) return string.char(tonumber(x, 16)) end))
end

-- a script: lines "seconds key key ...", "#" comments; a key may be "hold:name:seconds" (the
-- key repeated as a keyboard does while held: after 0.5 s, every 0.033 s). -> sorted { t, bytes }
function term.parseScript(text, keyBytes)
  local events = {}
  for line in string.gmatch(text, "[^\n]+") do
    line = string.gsub(line, "#.*$", "")
    local t, rest = string.match(line, "^%s*([%d%.]+)%s+(.-)%s*$")
    if t then
      t = tonumber(t)
      for word in string.gmatch(rest, "%S+") do
        local name, secs = string.match(word, "^hold:([^:]+):([%d%.]+)$")
        if name then
          local b = keyBytes(name)
          events[#events + 1] = { t = t, bytes = b }
          local at = t + 0.5
          while at <= t + tonumber(secs) do
            events[#events + 1] = { t = at, bytes = b }
            at = at + 0.033
          end
        else
          events[#events + 1] = { t = t, bytes = keyBytes(word) }
        end
      end
    end
  end
  table.sort(events, function(a, b) return a.t < b.t end)
  return events
end

function term.open(o)
  o = o or {}
  local fps = o.fps or 30
  local period = 1 / fps
  local out = o.out or io.stdout
  local t = { fps = fps }
  local saved, helper, clockKind
  local interactive = not o.script

  function t.write(s) out:write(s); out:flush() end

  function t.size()
    if o.size then return o.size[1], o.size[2] end
    local s = interactive and popenRead("stty size 2>/dev/null") or nil
    local rows, cols = string.match(s or "", "(%d+)%s+(%d+)")
    if rows and tonumber(rows) > 0 and tonumber(cols) > 0 then return tonumber(cols), tonumber(rows) end
    return tonumber(os.getenv("COLUMNS") or "") or 80, tonumber(os.getenv("LINES") or "") or 24
  end

  if interactive then
    saved = (popenRead("stty -g 2>/dev/null") or ""):gsub("%s+$", "")
    if saved == "" then return nil, "stty -g failed: is stdin a terminal?" end
  end

  local script, si = o.script, 1
  local fakeNow = 0
  local function scriptBytes(now)
    local b = {}
    while script[si] and script[si].t <= now do b[#b + 1] = script[si].bytes; si = si + 1 end
    return table.concat(b)
  end
  local function scriptDone(now) return script[si] == nil and now >= (script[#script] and script[#script].t or 0) + (o.linger or 1) end

  if interactive or o.realtime then
    if hasPerl() then
      -- (perl waits with select: reads block, so a read of nothing is the end of the input)
      if interactive then sh("stty -icanon -echo -isig -ixon min 1 time 0") end
      clockKind = "perl"
      helper = io.popen("exec perl -e " .. quote(PERL) .. " " .. period .. " " .. (interactive and "1" or "0"))
    else
      -- (Lua reads the keys itself: reads must not block)
      if interactive then sh("stty -icanon -echo -isig -ixon min 0 time 0") end
      clockKind = "sleep"
      helper = io.popen("exec sh -c " .. quote("trap 'exit 0' PIPE; while :; do sleep " .. string.format("%.3f", period) .. " || exit; echo || exit; done") .. " 2>/dev/null")
    end
  else
    clockKind = "simulated"
  end
  t.clock = clockKind

  -- the fallback clock: frames counted, corrected by whole seconds of os.time()
  local beats, wall0, scale, last = 0, os.time(), 1, 0
  local started

  function t.read()
    if clockKind == "simulated" then
      fakeNow = fakeNow + period
      if scriptDone(fakeNow) then return nil, fakeNow end
      return scriptBytes(fakeNow), fakeNow
    end
    local line = helper:read("*l")
    if not line or line == "eof" then return nil, last end
    local now, bytes
    if clockKind == "perl" then
      local ts, hex = string.match(line, "^(%S+)%s*(%x*)$")
      started = started or tonumber(ts)
      now = tonumber(ts) - started
      bytes = unhex(hex or "")
    else
      beats = beats + 1
      local elapsed = os.time() - wall0
      if elapsed >= 3 then scale = math.max(0.5, math.min(2, elapsed / (beats * period))) end
      now = last + period * scale
      bytes = interactive and (io.stdin:read(256) or "") or ""
    end
    last = now
    if not interactive then
      if scriptDone(now) then return nil, now end
      bytes = scriptBytes(now)
    end
    return bytes, now
  end

  function t.close()
    if helper then pcall(helper.close, helper); helper = nil end
    if saved then sh("stty " .. saved); saved = nil end
  end

  return t
end

return term
