-- vanta-chat server: every chat message comes here first. It checks mutes, spam and length, lets other
-- resources cancel it ('chatMessage', as with the default chat), then sends it only to the players who
-- should see it (nearby, staff, the job...). Commands (/...) are run by the client, as with the default chat.

Core = exports['vanta-core']:GetCoreObject()

local Chat = {}
VantaChat = Chat -- for the tests

local function now() return GetGameTimer() end

local function players()
    local list = {}
    for _, id in ipairs(GetPlayers()) do list[#list + 1] = tonumber(id) end
    return list
end

local function playerName(src)
    return (GetPlayerName(src) or ('Player ' .. src)):gsub('[<>]', '')
end

--- The character's name (for /me, /do and job chat), or the player's name before they pick a character.
local function characterName(src)
    local Player = Core.Functions.GetPlayer(src)
    local c = Player and Player.PlayerData.charinfo
    if c and c.firstname then return ('%s %s'):format(c.firstname, c.lastname or '') end
    return playerName(src)
end

local function coordsOf(src)
    local ped = GetPlayerPed(src)
    return ped and ped ~= 0 and GetEntityCoords(ped) or nil
end

--- Players within `distance` of src (always including src).
function Chat.Nearby(src, distance)
    local list, here = { src }, coordsOf(src)
    if not here then return list end
    for _, id in ipairs(players()) do
        if id ~= src then
            local there = coordsOf(id)
            if there and #(here - there) <= distance then list[#list + 1] = id end
        end
    end
    return list
end

function Chat.IsStaff(src)
    return Core.Functions.HasPermission(src, Config.StaffPermissions)
end

local function notify(src, text, kind)
    if src == 0 then return print('[vanta-chat] ' .. text) end
    Core.Functions.Notify(src, text, kind or 'error')
end

local function log(channel, title, color, text)
    local event = Core.Config and Core.Config.Integrations and Core.Config.Integrations.LogEvent or 'qb-log:server:CreateLog'
    TriggerEvent(event, Config.Logs[channel] or 'default', title, color, text)
end

local function who(src)
    local Player = Core.Functions.GetPlayer(src)
    return ('**%s** (ID %d%s)'):format(playerName(src), src, Player and (' | ' .. Player.PlayerData.citizenid) or '')
end

--- Sends a chat line to each of `targets`. msg = { kind, author, text, tag }
function Chat.Deliver(targets, msg)
    msg.at = os.time()
    for _, id in ipairs(targets) do
        TriggerClientEvent('vanta-chat:client:Message', id, msg)
    end
end

-- ── Mutes (kept across restarts, by license) ───────────────────────────────

local function licenseOf(src)
    return Core.Functions.GetIdentifier(src, 'license') or GetPlayerIdentifierByType(src, 'license')
end

--- The player's mute { untilTime, reason, by } if they are muted, else nil (expired mutes are cleared).
function Chat.MuteOf(src)
    local license = licenseOf(src)
    if not license then return nil end
    local raw = GetResourceKvpString('mute:' .. license)
    if not raw then return nil end
    local ok, mute = pcall(json.decode, raw)
    if not ok or type(mute) ~= 'table' or (tonumber(mute.untilTime) or 0) <= os.time() then
        DeleteResourceKvp('mute:' .. license)
        return nil
    end
    return mute
end

function Chat.Mute(target, minutes, reason, by)
    local license = licenseOf(target)
    if not license then return false end
    SetResourceKvp('mute:' .. license, json.encode({ untilTime = os.time() + minutes * 60, reason = reason, by = by }))
    return true
end

function Chat.Unmute(target)
    local license = licenseOf(target)
    if not license or not GetResourceKvpString('mute:' .. license) then return false end
    DeleteResourceKvp('mute:' .. license)
    return true
end

-- ── Checking a message ─────────────────────────────────────────────────────

local recent = {}   -- [src] = send times (ms)
local lastText = {} -- [src] = { text, at }

--- Returns the cleaned, filtered text, or nil and the error to show the player.
function Chat.Check(src, text)
    local raw = type(text) == 'string' and text or ''
    if #raw > Config.MaxLength * 4 then return nil, Lang:t('error.too_long', { max = Config.MaxLength }) end
    text = ChatText.Clean(raw)
    if not text then return nil, Lang:t('error.empty') end
    if #text > Config.MaxLength then return nil, Lang:t('error.too_long', { max = Config.MaxLength }) end
    local mute = Chat.MuteOf(src)
    if mute then
        local left = ChatText.Duration(mute.untilTime - os.time())
        if mute.reason and mute.reason ~= '' then return nil, Lang:t('error.muted_reason', { time = left, reason = mute.reason }) end
        return nil, Lang:t('error.muted', { time = left })
    end
    recent[src] = recent[src] or {}
    if not ChatText.Allow(recent[src], now(), Config.RateLimit.Messages, Config.RateLimit.Seconds * 1000) then
        return nil, Lang:t('error.slow')
    end
    local last = lastText[src]
    if last and last.text:lower() == text:lower() and now() - last.at < Config.RateLimit.RepeatSeconds * 1000 then
        return nil, Lang:t('error.repeat_msg')
    end
    lastText[src] = { text = text, at = now() }
    return ChatText.Filter(text, Config.Filter)
end

AddEventHandler('playerDropped', function()
    recent[source], lastText[source] = nil, nil
end)

-- ── Channels ───────────────────────────────────────────────────────────────

local globalOOC = Config.GlobalOOC ~= false

function Chat.LocalOOC(src, text)
    local targets = Chat.Nearby(src, Config.LocalDistance)
    local label = ('%s [%d]'):format(playerName(src), src)
    Chat.Deliver(targets, { kind = 'ooc', author = label, text = text })
    -- staff who opted in (vanta-core /optin) see local OOC from further away
    local seen = {}
    for _, id in ipairs(targets) do seen[id] = true end
    local staff = {}
    for _, id in ipairs(players()) do
        if not seen[id] and Core.Functions.IsOptin and Core.Functions.IsOptin(id) then staff[#staff + 1] = id end
    end
    if #staff > 0 then Chat.Deliver(staff, { kind = 'ooc', author = label, text = text, tag = Lang:t('label.nearby_staff') }) end
    log('ooc', 'OOC', 'white', ('%s: %s'):format(who(src), text))
end

function Chat.GlobalOOC(src, text)
    if not globalOOC and not Chat.IsStaff(src) then return notify(src, Lang:t('error.gooc_off')) end
    Chat.Deliver(players(), { kind = 'gooc', author = ('%s [%d]'):format(playerName(src), src), text = text })
    log('ooc', 'Global OOC', 'white', ('%s: %s'):format(who(src), text))
end

--- /me and /do: in chat and above the head for players nearby.
function Chat.Roleplay(src, kind, text)
    local targets = Chat.Nearby(src, Config.LocalDistance)
    Chat.Deliver(targets, { kind = kind, author = characterName(src), text = text })
    if Config.ThreeD.Enabled then
        for _, id in ipairs(targets) do TriggerClientEvent('vanta-chat:client:ThreeD', id, src, kind, text) end
    end
    log('rp', kind == 'me' and '/me' or '/do', 'white', ('%s: %s'):format(who(src), text))
end

local function jobGroup(src)
    local Player = Core.Functions.GetPlayer(src)
    local job = Player and Player.PlayerData.job
    if not job then return nil end
    return Config.JobChat.Jobs[job.name], job
end

function Chat.Job(src, text)
    local group, job = jobGroup(src)
    if not group then return notify(src, Lang:t('error.no_job_chat')) end
    if Config.JobChat.OnDutyOnly and not job.onduty then return notify(src, Lang:t('error.off_duty')) end
    local targets = {}
    for _, id in ipairs(players()) do
        local g, j = jobGroup(id)
        if g == group and (j.onduty or not Config.JobChat.OnDutyOnly) then targets[#targets + 1] = id end
    end
    Chat.Deliver(targets, { kind = 'job', author = characterName(src), text = text, tag = job.label or job.name })
    log('job', 'Job chat (' .. group .. ')', 'blue', ('%s: %s'):format(who(src), text))
end

function Chat.Staff(src, text)
    if not Chat.IsStaff(src) then return notify(src, Lang:t('error.not_staff')) end
    local targets = {}
    for _, id in ipairs(players()) do if Chat.IsStaff(id) then targets[#targets + 1] = id end end
    Chat.Deliver(targets, { kind = 'staff', author = playerName(src), text = text })
    log('staff', 'Staff chat', 'red', ('%s: %s'):format(who(src), text))
end

function Chat.Announce(src, text)
    local author = src == 0 and 'Server' or playerName(src)
    Chat.Deliver(players(), { kind = 'announce', author = author, text = text })
    TriggerClientEvent('vanta-chat:client:Announce', -1, { author = author, text = text, seconds = Config.AnnounceSeconds })
    log('staff', 'Announcement', 'orange', ('%s: %s'):format(src == 0 and 'Console' or who(src), text))
end

-- ── What the chat box sends ────────────────────────────────────────────────

-- tab: the tab the player is typing in ('staff' and 'job' send there; anything else is plain text)
RegisterNetEvent('vanta-chat:server:Send', function(text, tab)
    local src = source
    if type(text) ~= 'string' or text:sub(1, 1) == '/' then return end -- commands run on the client
    local clean, err = Chat.Check(src, text)
    if not clean then return notify(src, err) end

    -- other resources can still cancel a message, as with the default chat
    TriggerEvent('chatMessage', src, playerName(src), clean)
    if WasEventCanceled() then return end

    if tab == 'staff' then return Chat.Staff(src, clean) end
    if tab == 'job' then return Chat.Job(src, clean) end
    if Config.PlainText == 'global' then return Chat.GlobalOOC(src, clean) end
    if Config.PlainText == 'off' then return notify(src, Lang:t('error.plain_off')) end
    Chat.LocalOOC(src, clean)
end)

-- ── Commands ───────────────────────────────────────────────────────────────

local MESSAGE = { { name = Lang:t('help.message'), help = Lang:t('help.message_help') } }

--- A chat command: joins the arguments, checks the text like any message, then runs fn(src, text).
local function command(name, perm, fn)
    Core.Commands.Add(name, Lang:t('help.' .. name), MESSAGE, false, function(src, args)
        if src == 0 then
            local text = ChatText.Clean(table.concat(args, ' '))
            if text then fn(0, text) end
            return
        end
        local text, err = Chat.Check(src, table.concat(args, ' '))
        if not text then return notify(src, err) end
        fn(src, text)
    end, perm)
end

command('ooc', 'user', function(src, text) if src > 0 then Chat.LocalOOC(src, text) end end)
command('gooc', 'user', function(src, text) if src > 0 then Chat.GlobalOOC(src, text) end end)
command('me', 'user', function(src, text) if src > 0 then Chat.Roleplay(src, 'me', text) end end)
command('do', 'user', function(src, text) if src > 0 then Chat.Roleplay(src, 'do', text) end end)
command('j', 'user', function(src, text) if src > 0 then Chat.Job(src, text) end end)
command('staff', 'mod', function(src, text) if src > 0 then Chat.Staff(src, text) end end)
command('announce', 'admin', Chat.Announce)

Core.Commands.Add('mute', Lang:t('help.mute'), {
    { name = Lang:t('help.id'), help = Lang:t('help.id_help') },
    { name = Lang:t('help.minutes'), help = Lang:t('help.minutes_help') },
    { name = Lang:t('help.reason'), help = Lang:t('help.reason_help') },
}, true, function(src, args)
    local target = tonumber(args[1])
    if not target or not GetPlayerName(target) then return notify(src, Lang:t('error.no_player')) end
    local minutes = tonumber(args[2])
    if not minutes or minutes < 1 or minutes > 10080 or minutes % 1 ~= 0 then return notify(src, Lang:t('error.bad_minutes')) end
    local reason = ChatText.Clean(table.concat(args, ' ', 3)) or ''
    reason = reason:sub(1, 120)
    if not Chat.Mute(target, minutes, reason, src == 0 and 'Console' or playerName(src)) then return notify(src, Lang:t('error.no_player')) end
    local time = ChatText.Duration(minutes * 60)
    notify(target, Lang:t('info.muted_by', { name = src == 0 and 'Staff' or playerName(src), time = time }), 'error')
    notify(src, Lang:t('info.you_muted', { name = playerName(target), time = time }), 'success')
    log('staff', 'Muted', 'red', ('%s muted %s for %s: %s'):format(src == 0 and 'Console' or who(src), who(target), time, reason))
end, 'mod')

Core.Commands.Add('unmute', Lang:t('help.unmute'), { { name = Lang:t('help.id'), help = Lang:t('help.id_help') } }, true, function(src, args)
    local target = tonumber(args[1])
    if not target or not GetPlayerName(target) then return notify(src, Lang:t('error.no_player')) end
    if not Chat.Unmute(target) then return notify(src, Lang:t('info.not_muted', { name = playerName(target) })) end
    notify(target, Lang:t('info.unmuted'), 'success')
    notify(src, Lang:t('info.you_unmuted', { name = playerName(target) }), 'success')
    log('staff', 'Unmuted', 'green', ('%s unmuted %s'):format(src == 0 and 'Console' or who(src), who(target)))
end, 'mod')

Core.Commands.Add('clearchat', Lang:t('help.clearchat'), {}, false, function(src)
    TriggerClientEvent('vanta-chat:client:Clear', -1)
    Chat.Deliver(players(), { kind = 'system', text = Lang:t('info.cleared') })
    log('staff', 'Chat cleared', 'orange', src == 0 and 'Console' or who(src))
end, 'admin')

Core.Commands.Add('togglegooc', Lang:t('help.togglegooc'), {}, false, function(src)
    globalOOC = not globalOOC
    Chat.Deliver(players(), { kind = 'system', text = Lang:t(globalOOC and 'info.gooc_on' or 'info.gooc_off') })
end, 'admin')

-- ── Command suggestions ────────────────────────────────────────────────────
-- vanta-core sends its own commands (with help and arguments) when a character loads. This adds every
-- other command the player may use, as the default chat does, so those show up too.

function Chat.Suggestions(src)
    local list = {}
    for _, cmd in ipairs(GetRegisteredCommands()) do
        local name = cmd.name
        if name and not name:find('^[%+%-_]') and IsPlayerAceAllowed(src, 'command.' .. name) then
            list[#list + 1] = { name = '/' .. name, help = '' }
        end
    end
    TriggerClientEvent('chat:addSuggestions', src, list)
    if Core.Commands.Refresh and Core.Functions.GetPlayer(src) then Core.Commands.Refresh(src) end
end

RegisterNetEvent('vanta-chat:server:Ready', function()
    local src = source
    Chat.Suggestions(src)
    TriggerClientEvent('vanta-chat:client:Tabs', src, { staff = Chat.IsStaff(src) })
end)

AddEventHandler('onServerResourceStart', function()
    SetTimeout(1000, function()
        for _, id in ipairs(players()) do Chat.Suggestions(id) end
    end)
end)

-- Staff status can change (permissions given or taken); refresh the tabs when a character loads
RegisterNetEvent('Vanta:Server:OnPlayerLoaded', function()
    local src = source
    TriggerClientEvent('vanta-chat:client:Tabs', src, { staff = Chat.IsStaff(src) })
end)

-- ── Exports ────────────────────────────────────────────────────────────────

exports('IsMuted', function(src) return Chat.MuteOf(src) ~= nil end)
exports('Mute', function(src, minutes, reason) return Chat.Mute(src, tonumber(minutes) or 10, reason or '', 'Resource') end)
exports('Unmute', Chat.Unmute)
exports('Announce', function(text) local t = ChatText.Clean(text) if t then Chat.Announce(0, t) end end)
exports('SendSystem', function(target, text)
    local t = ChatText.Clean(text)
    if t then Chat.Deliver(target == -1 and players() or { target }, { kind = 'system', text = t }) end
end)
