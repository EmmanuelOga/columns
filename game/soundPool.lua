-- game.soundPool: the voices of one sound effect. The effect is loaded once (a 'static'
-- source); every play uses a clone of it, so plays can overlap. Clones that finished are used
-- again, and there are at most max of them: when all are playing, the one started longest ago
-- is stopped and used. Pure bookkeeping over the Source methods clone, isPlaying and stop.
local pool = {}

function pool.new(source, max)
  return { source = source, max = max or 8, voices = {}, oldest = 1 }
end

-- a voice ready to be set up and played (stopped, so it starts from the beginning).
function pool.acquire(p)
  for _, voice in ipairs(p.voices) do
    if not voice:isPlaying() then
      voice:stop()
      return voice
    end
  end

  if #p.voices < p.max then
    local voice = p.source:clone()
    p.voices[#p.voices + 1] = voice
    return voice
  end

  -- all busy: voices are taken in turn, so this one was started before the others.
  local voice = p.voices[p.oldest]
  p.oldest = p.oldest % p.max + 1
  voice:stop()
  return voice
end

-- voices made so far (never more than max).
function pool.size(p)
  return #p.voices
end

return pool
