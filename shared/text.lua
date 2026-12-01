-- Message text helpers shared by the server and the tests (no natives).
ChatText = {}

--- Cleans what a player typed: no control characters, no FiveM ^colour or ~GTA~ codes, no leading or
--- trailing spaces, runs of spaces collapsed. Returns nil for nothing left.
function ChatText.Clean(text)
    if type(text) ~= 'string' then return nil end
    text = text:gsub('[%c]', ' ')
        :gsub('%^%d', '')
        :gsub('~[%a_]+~', '')
        :gsub('%s+', ' ')
        :gsub('^%s+', ''):gsub('%s+$', '')
    return text ~= '' and text or nil
end

--- Replaces filtered words (whole words, any case) with asterisks.
function ChatText.Filter(text, words)
    if not words or #words == 0 then return text end
    for _, word in ipairs(words) do
        local pattern = word:lower():gsub('%p', '%%%0'):gsub('%a', function(c) return '[' .. c .. c:upper() .. ']' end)
        text = (' ' .. text .. ' '):gsub('(%W)(' .. pattern .. ')(%W)', function(a, w, b) return a .. ('*'):rep(#w) .. b end):sub(2, -2)
    end
    return text
end

--- "5 minutes", "1 hour 30 minutes", "2 days".
function ChatText.Duration(seconds)
    seconds = math.max(0, math.floor(seconds))
    local d, h, m = seconds // 86400, (seconds % 86400) // 3600, math.max(1, math.ceil((seconds % 3600) / 60))
    if seconds % 3600 == 0 and seconds > 0 then m = 0 end
    local parts = {}
    if d > 0 then parts[#parts + 1] = d .. (d == 1 and ' day' or ' days') end
    if h > 0 then parts[#parts + 1] = h .. (h == 1 and ' hour' or ' hours') end
    if m > 0 and d == 0 then parts[#parts + 1] = m .. (m == 1 and ' minute' or ' minutes') end
    return table.concat(parts, ' ')
end

--- A sliding-window rate limit: `times` is the player's recent send times (ms), changed in place.
--- Returns true if another message is allowed now.
function ChatText.Allow(times, now, max, windowMs)
    local keep = {}
    for _, t in ipairs(times) do if now - t < windowMs then keep[#keep + 1] = t end end
    for i = #times, 1, -1 do times[i] = nil end
    for i, t in ipairs(keep) do times[i] = t end
    if #times >= max then return false end
    times[#times + 1] = now
    return true
end
