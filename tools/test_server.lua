-- Tests for vanta-chat's server, run with stock Lua 5.4 against fake natives and a fake Vanta Core.
-- Usage (from the repo root): lua tools/test_server.lua
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function loadFile(path)
    local f = assert(io.open(path, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    f:close()
    assert(load(src, '@' .. path, 't', _G))()
end

-- ── natives ──
local V = {}
V.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, V) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function joaat(s) return #s end
local now = 0
function GetGameTimer() return now end
function CreateThread() end
function SetTimeout(_, fn) fn() end
function GetConvar(_, d) return d end
json = { encode = function(t) return string.format('%d|%s|%s', t.untilTime, t.reason or '', t.by or '') end,
    decode = function(s) local u, r, b = s:match('^(%d+)|(.-)|(.*)$') return { untilTime = tonumber(u), reason = r, by = b } end }

local online, names, positions, licenses = {}, {}, {}, {}
function GetPlayers() local l = {} for id in pairs(online) do l[#l + 1] = tostring(id) end table.sort(l) return l end
function GetPlayerName(id) id = tonumber(id) return online[id] and names[id] or nil end
function GetPlayerPed(id) return online[id] and id or 0 end
function GetEntityCoords(ped) return positions[ped] end
function GetPlayerIdentifierByType(id) return licenses[id] end
local kvp = {}
function GetResourceKvpString(k) return kvp[k] end
function SetResourceKvp(k, v) kvp[k] = v end
function DeleteResourceKvp(k) kvp[k] = nil end

local sent = {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
local handlers, net, logs = {}, {}, {}
local canceled = false
function AddEventHandler(name, fn) handlers[name] = handlers[name] or {} table.insert(handlers[name], fn) end
function TriggerEvent(name, ...)
    if name == 'qb-log:server:CreateLog' then logs[#logs + 1] = { ... } return end
    canceled = false
    for _, fn in ipairs(handlers[name] or {}) do fn(...) end
end
function CancelEvent() canceled = true end
function WasEventCanceled() return canceled end
function RegisterNetEvent(name, fn) net[name] = fn end
local aces = {}
function IsPlayerAceAllowed(id, ace) id = tonumber(id) return aces[id] and aces[id][ace] or false end
local registered = { { name = 'emote' }, { name = 'envmenu' }, { name = '+vantachat' }, { name = 'secretadmin' } }
function GetRegisteredCommands() return registered end

local playersData, notes, commands = {}, {}, {}
local refreshed = {}
local Core = { Functions = {}, Commands = {}, Config = { Integrations = { LogEvent = 'qb-log:server:CreateLog' } } }
function Core.Functions.GetPlayer(id) return playersData[id] end
function Core.Functions.HasPermission(id, perm)
    for _, p in ipairs(type(perm) == 'table' and perm or { perm }) do if IsPlayerAceAllowed(id, p) then return true end end
    return false
end
function Core.Functions.IsOptin(id) return playersData[id] and playersData[id].optin == true end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.GetIdentifier(id) return licenses[id] end
function Core.Commands.Add(name, _, _, _, fn, perm) commands[name] = { fn = fn, perm = perm } end
function Core.Commands.Refresh(id) refreshed[id] = true end
exports = setmetatable({}, {
    __call = function(_, name, fn) _G['export_' .. name] = fn end,
    __index = function(_, name) if name == 'vanta-core' then return { GetCoreObject = function() return Core end } end end,
})

local function join(id, name, pos, opts)
    opts = opts or {}
    online[id], names[id], positions[id], licenses[id] = true, name, pos, 'license:' .. id
    playersData[id] = { optin = opts.optin, PlayerData = { citizenid = 'C' .. id, charinfo = { firstname = name, lastname = 'Test' },
        job = opts.job or { name = 'unemployed', onduty = false } } }
    aces[id] = opts.aces or {}
end

local function from(id, event, ...) _G.source = id net[event](...) _G.source = nil end
local function say(id, text, tab) now = now + 2000 from(id, 'vanta-chat:server:Send', text, tab) end
local function messagesTo(id, kind)
    local list = {}
    for _, s in ipairs(sent) do
        if s.name == 'vanta-chat:client:Message' and s.target == id and (not kind or s.args[1].kind == kind) then list[#list + 1] = s.args[1] end
    end
    return list
end
local function got(id, kind, text)
    for _, m in ipairs(messagesTo(id, kind)) do if not text or m.text == text then return true end end
    return false
end
local function lastNote(id) for i = #notes, 1, -1 do if notes[i].id == id then return notes[i] end end end
local function cmd(name, id, ...) now = now + 2000 commands[name].fn(id, { ... }) end

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config.lua')
loadFile('shared/text.lua')
loadFile('server/main.lua')

-- ── text helpers ──
check('colour codes are removed', ChatText.Clean('^1red ^7text') == 'red text')
check('GTA codes are removed', ChatText.Clean('~r~red~s~ text') == 'red text')
check('control characters and runs of spaces', ChatText.Clean('a\n\tb    c ') == 'a b c')
check('blank text is nothing', ChatText.Clean('   ') == nil and ChatText.Clean(5) == nil)
check('filter replaces whole words in any case', ChatText.Filter('You BadWord there', { 'badword' }) == 'You ******* there')
check('filter leaves words that only contain it', ChatText.Filter('badwords', { 'badword' }) == 'badwords')
check('filter with symbols in the word', ChatText.Filter('a f.o.o b', { 'f.o.o' }) == 'a ***** b')
check('durations', ChatText.Duration(300) == '5 minutes' and ChatText.Duration(5400) == '1 hour 30 minutes' and ChatText.Duration(172800) == '2 days')
local times = {}
check('rate limit allows the first three', ChatText.Allow(times, 0, 3, 5000) and ChatText.Allow(times, 1, 3, 5000) and ChatText.Allow(times, 2, 3, 5000))
check('then refuses', not ChatText.Allow(times, 3, 3, 5000))
check('then allows again later', ChatText.Allow(times, 6000, 3, 5000))

-- ── players ──
join(1, 'Cole', vector3(0, 0, 0), { aces = { god = true, admin = true, mod = true } })
join(2, 'Sam', vector3(5, 0, 0))
join(3, 'Far', vector3(500, 0, 0))
join(4, 'Medic', vector3(900, 0, 0), { job = { name = 'ambulance', label = 'EMS', onduty = true } })
join(5, 'Cop', vector3(-900, 0, 0), { job = { name = 'police', label = 'LSPD', onduty = true } })
join(6, 'OffDuty', vector3(0, 900, 0), { job = { name = 'police', label = 'LSPD', onduty = false } })
join(7, 'Watcher', vector3(0, -900, 0), { aces = { admin = true }, optin = true })

-- ── plain text is local OOC ──
sent = {}
say(2, 'hello there')
check('plain text reaches players nearby', got(1, 'ooc', 'hello there') and got(2, 'ooc', 'hello there'))
check('but not players far away', not got(3, 'ooc'))
check('staff who opted in see it from anywhere', got(7, 'ooc', 'hello there'))
check('it\'s logged', logs[#logs][1] == 'ooc')
sent = {}
say(2, '/me hacks')
check('commands typed in the box are left to the client', #sent == 0)

-- other resources can still cancel messages
AddEventHandler('chatMessage', function(_, _, text) if text == 'cancel me' then CancelEvent() end end)
sent = {}
say(2, 'cancel me')
check('chatMessage can cancel a message', #sent == 0)

Config.PlainText = 'global'
sent = {}
say(2, 'everyone')
check('plain text can go to everyone', got(3, 'gooc', 'everyone'))
Config.PlainText = 'off'
say(2, 'nobody')
check('or be turned off', lastNote(2).text == Lang:t('error.plain_off'))
Config.PlainText = 'local'

-- ── limits ──
sent = {}
from(2, 'vanta-chat:server:Send', ('x'):rep(Config.MaxLength + 1))
check('long messages are refused', #sent == 0 and lastNote(2).text:find('too long') ~= nil)
now = now + 60000
from(2, 'vanta-chat:server:Send', 'one')
from(2, 'vanta-chat:server:Send', 'two')
from(2, 'vanta-chat:server:Send', 'three')
sent = {}
from(2, 'vanta-chat:server:Send', 'four')
check('spam is slowed down', #sent == 0 and lastNote(2).text == Lang:t('error.slow'))
now = now + 60000
from(2, 'vanta-chat:server:Send', 'same thing')
sent = {}
now = now + 2000
from(2, 'vanta-chat:server:Send', 'Same Thing')
check('the same message twice is blocked', #sent == 0 and lastNote(2).text == Lang:t('error.repeat_msg'))
now = now + 60000
Config.Filter = { 'heck' }
sent = {}
say(2, 'what the heck')
check('filtered words are hidden', got(1, 'ooc', 'what the ****'))
Config.Filter = {}

-- ── /me and /do ──
sent = {}
cmd('me', 2, 'waves')
check('/me in chat for players nearby, with the character name', got(1, 'me', 'waves') and messagesTo(1, 'me')[1].author == 'Sam Test' and not got(3, 'me'))
local threeD = 0
for _, s in ipairs(sent) do if s.name == 'vanta-chat:client:ThreeD' and s.args[1] == 2 and s.args[2] == 'me' then threeD = threeD + 1 end end
check('/me above the head for players nearby', threeD == 2)
cmd('do', 2, 'The door is locked.')
check('/do', got(1, 'do', 'The door is locked.'))
check('/me is logged', logs[#logs][1] == 'me')

-- ── global OOC ──
sent = {}
cmd('gooc', 2, 'hi all')
check('/gooc reaches everyone', got(3, 'gooc', 'hi all') and got(6, 'gooc', 'hi all'))
cmd('togglegooc', 1)
sent = {}
cmd('gooc', 2, 'still there?')
check('players can\'t use /gooc when it\'s off', #messagesTo(3, 'gooc') == 0 and lastNote(2).text == Lang:t('error.gooc_off'))
cmd('gooc', 1, 'staff can')
check('staff still can', got(3, 'gooc', 'staff can'))
cmd('togglegooc', 1)

-- ── job chat ──
sent = {}
cmd('j', 4, 'need backup')
check('job chat reaches the job group on duty (police and EMS share one)', got(4, 'job', 'need backup') and got(5, 'job', 'need backup'))
check('off-duty players don\'t get it', not got(6, 'job'))
check('other players don\'t either', not got(2, 'job') and not got(1, 'job'))
check('job chat is tagged with the job', messagesTo(5, 'job')[1].tag == 'EMS')
cmd('j', 6, 'hello?')
check('off duty can\'t send job chat', lastNote(6).text == Lang:t('error.off_duty'))
cmd('j', 2, 'hello?')
check('jobs without job chat get told', lastNote(2).text == Lang:t('error.no_job_chat'))
sent = {}
say(5, 'from the job tab', 'job')
check('typing in the Job tab sends job chat', got(4, 'job', 'from the job tab'))

-- ── staff ──
sent = {}
say(2, 'let me in', 'staff')
check('players can\'t send staff chat from the Staff tab', #messagesTo(1, 'staff') == 0 and lastNote(2).text == Lang:t('error.not_staff'))
say(1, 'staff only', 'staff')
check('staff chat reaches staff only', got(1, 'staff', 'staff only') and got(7, 'staff', 'staff only') and not got(2, 'staff'))
check('staff commands need staff permission', commands['staff'].perm == 'mod' and commands['mute'].perm == 'mod' and commands['announce'].perm == 'admin' and commands['clearchat'].perm == 'admin' and commands['togglegooc'].perm == 'admin')
check('chat commands are for everyone', commands['ooc'].perm == 'user' and commands['me'].perm == 'user' and commands['do'].perm == 'user' and commands['j'].perm == 'user' and commands['gooc'].perm == 'user')

sent = {}
cmd('announce', 1, 'Restart', 'soon')
local banner
for _, s in ipairs(sent) do if s.name == 'vanta-chat:client:Announce' then banner = s end end
check('/announce shows a banner to everyone', banner and banner.target == -1 and banner.args[1].text == 'Restart soon')
check('and a chat line', got(3, 'announce', 'Restart soon'))
sent = {}
cmd('clearchat', 1)
check('/clearchat clears everyone', sent[1] and sent[1].name == 'vanta-chat:client:Clear' and sent[1].target == -1)

-- ── mutes ──
cmd('mute', 1, '2', 'ten', 'spam')
check('minutes must be a number', lastNote(1).text == Lang:t('error.bad_minutes'))
cmd('mute', 1, '99', '10')
check('the player must be online', lastNote(1).text == Lang:t('error.no_player'))
cmd('mute', 1, '2', '10', 'spamming', 'chat')
check('muting tells the player', lastNote(2).text:find('10 minutes') ~= nil)
sent = {}
say(2, 'can I talk?')
check('muted players can\'t chat', #sent == 0 and lastNote(2).text:find('spamming chat') ~= nil)
cmd('me', 2, 'tries')
check('or use /me', #messagesTo(1, 'me') == 0)
check('the mute is kept by license (survives a restart)', kvp['mute:license:2'] ~= nil)
check('export IsMuted', _G.export_IsMuted(2) == true)
cmd('unmute', 1, '2')
say(2, 'free again')
check('unmuted players can chat', got(1, 'ooc', 'free again'))
cmd('mute', 1, '2', '1')
local realTime = os.time
os.time = function() return realTime() + 120 end
say(2, 'expired')
check('mutes run out', got(1, 'ooc', 'expired') and kvp['mute:license:2'] == nil)
os.time = realTime

-- ── suggestions ──
aces[2]['command.emote'] = true
aces[2]['command.envmenu'] = false
sent = {}
from(2, 'vanta-chat:server:Ready')
local sug
for _, s in ipairs(sent) do if s.name == 'chat:addSuggestions' then sug = s.args[1] end end
local names = {}
for _, s in ipairs(sug or {}) do names[s.name] = true end
check('suggestions list commands the player may use', names['/emote'] and not names['/envmenu'] and not names['/secretadmin'])
check('key-mapping commands are left out', not names['/+vantachat'])
check('vanta-core adds its detailed suggestions', refreshed[2] == true)
local tabs
for _, s in ipairs(sent) do if s.name == 'vanta-chat:client:Tabs' then tabs = s.args[1] end end
check('players don\'t get the Staff tab', tabs and tabs.staff == false)
sent = {}
from(1, 'vanta-chat:server:Ready')
for _, s in ipairs(sent) do if s.name == 'vanta-chat:client:Tabs' then tabs = s.args[1] end end
check('staff do', tabs.staff == true)

-- ── every text key exists ──
for _, file in ipairs({ 'server/main.lua', 'client/main.lua' }) do
    local f = assert(io.open(file, 'rb'))
    local src = f:read('a')
    f:close()
    for key in src:gmatch("Lang:t%('([%w_%.]+)'") do
        if key:sub(-1) ~= '.' then check('English has ' .. key, Lang:t(key) ~= key) end
    end
end
for _, name in ipairs({ 'ooc', 'gooc', 'me', 'do', 'j', 'staff', 'announce', 'mute', 'unmute', 'clearchat', 'togglegooc' }) do
    check('English has help.' .. name, Lang:t('help.' .. name) ~= 'help.' .. name)
end

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
