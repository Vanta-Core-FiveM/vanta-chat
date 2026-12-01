-- vanta-chat client: opens the chat (T), passes messages and suggestions to the page, runs commands, and
-- draws /me and /do above players' heads. It answers to the default chat's events (chat:addMessage,
-- chat:addSuggestion(s), chat:removeSuggestion, chat:addTemplate, chat:clear, chatMessage) so every other
-- resource keeps working.

local isOpen = false
local ready = false
local queue = {} -- messages that arrive before the page is ready

local function send(data)
    if ready then SendNUIMessage(data) else queue[#queue + 1] = data end
end

-- ── Opening and closing ────────────────────────────────────────────────────

local function open()
    if isOpen or IsPauseMenuActive() then return end
    isOpen = true
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
    send({ action = 'open' })
end

local function close()
    if not isOpen then return end
    isOpen = false
    SetNuiFocus(false, false)
    send({ action = 'close' })
end

RegisterCommand('+vantachat', open, false)
RegisterCommand('-vantachat', function() end, false)
RegisterKeyMapping('+vantachat', 'Open chat', 'keyboard', 't')

-- the pause menu hides the chat
CreateThread(function()
    local paused = false
    while true do
        Wait(250)
        local p = IsPauseMenuActive()
        if p ~= paused then
            paused = p
            if p and isOpen then close() end
            send({ action = 'hidden', hidden = p })
        end
    end
end)

-- ── The page ───────────────────────────────────────────────────────────────

RegisterNUICallback('ready', function(_, cb)
    ready = true
    local labels = {}
    for _, k in ipairs({ 'ooc', 'gooc', 'me', 'do', 'staff', 'announce', 'job', 'system' }) do labels[k] = Lang:t('label.' .. k) end
    cb({
        colors = Config.Colors, labels = labels, fade = Config.FadeSeconds, max = Config.MaxMessages,
        maxLength = Config.MaxLength, plainText = Config.PlainText,
        accent = exports['vanta-core']:GetUIAccent(),
    })
    for _, data in ipairs(queue) do SendNUIMessage(data) end
    queue = {}
    TriggerServerEvent('vanta-chat:server:Ready')
end)

RegisterNUICallback('send', function(data, cb)
    cb({})
    close()
    local text = type(data) == 'table' and type(data.text) == 'string' and data.text or ''
    text = text:sub(1, Config.MaxLength * 2):gsub('^%s+', ''):gsub('%s+$', '')
    if text == '' then return end
    if text:sub(1, 1) == '/' then
        ExecuteCommand(text:sub(2)) -- client commands run here; server commands go to the server
    else
        TriggerServerEvent('vanta-chat:server:Send', text, data.tab)
    end
end)

RegisterNUICallback('close', function(_, cb)
    close()
    cb({})
end)

-- ── Messages ───────────────────────────────────────────────────────────────

RegisterNetEvent('vanta-chat:client:Message', function(msg)
    if type(msg) == 'table' then send({ action = 'message', message = msg }) end
end)

-- the default chat's API: { color = {r,g,b}, args = {...}, template, templateId, multiline } or a string
local function legacy(msg)
    if type(msg) == 'string' then msg = { args = { msg } } end
    if type(msg) ~= 'table' then return end
    send({ action = 'legacy', message = msg })
end
RegisterNetEvent('chat:addMessage', legacy)

-- the oldest API: chatMessage(author, color, text)
RegisterNetEvent('chatMessage', function(author, color, text)
    local args = { text }
    if author and author ~= '' then args = { author, text } end
    legacy({ color = color, args = args, multiline = true })
end)

RegisterNetEvent('chat:addTemplate', function(id, html)
    if type(id) == 'string' and type(html) == 'string' then send({ action = 'template', id = id, html = html }) end
end)

RegisterNetEvent('chat:clear', function() send({ action = 'clear' }) end)
RegisterNetEvent('vanta-chat:client:Clear', function() send({ action = 'clear' }) end)

RegisterNetEvent('vanta-chat:client:Announce', function(data)
    if type(data) == 'table' then send({ action = 'announce', announce = data }) end
end)

RegisterNetEvent('vanta-chat:client:Tabs', function(tabs)
    if type(tabs) == 'table' then send({ action = 'tabs', tabs = tabs }) end
end)

-- chat modes (newer default chat) aren't used: channels are tabs here
RegisterNetEvent('chat:addMode', function() end)
RegisterNetEvent('chat:removeMode', function() end)

-- ── Suggestions ────────────────────────────────────────────────────────────

RegisterNetEvent('chat:addSuggestion', function(name, help, params)
    if type(name) == 'string' then send({ action = 'suggestions', list = { { name = name, help = help, params = params } } }) end
end)

RegisterNetEvent('chat:addSuggestions', function(list)
    if type(list) == 'table' then send({ action = 'suggestions', list = list }) end
end)

RegisterNetEvent('chat:removeSuggestion', function(name)
    if type(name) == 'string' then send({ action = 'removeSuggestion', name = name }) end
end)

-- ── /me and /do above heads ────────────────────────────────────────────────

local bubbles = {} -- { src, kind, text, untilTime }

RegisterNetEvent('vanta-chat:client:ThreeD', function(src, kind, text)
    if type(text) ~= 'string' or (kind ~= 'me' and kind ~= 'do') then return end
    bubbles[#bubbles + 1] = { src = src, kind = kind, text = text:sub(1, 120), untilTime = GetGameTimer() + Config.ThreeD.Seconds * 1000 }
end)

local function hexColor(hex)
    local r, g, b = tostring(hex):match('#(%x%x)(%x%x)(%x%x)')
    if not r then return 255, 255, 255 end
    return tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
end

local function draw3D(coords, text, color)
    local onScreen, x, y = World3dToScreen2d(coords.x, coords.y, coords.z)
    if not onScreen then return end
    local r, g, b = hexColor(color)
    SetTextScale(0.33, 0.33)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextColour(r, g, b, 235)
    SetTextOutline()
    SetTextCentre(true)
    SetTextWrap(x - 0.12, x + 0.12)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(x, y)
end

CreateThread(function()
    while true do
        if #bubbles == 0 then
            Wait(300)
        else
            Wait(0)
            local now = GetGameTimer()
            local me = GetEntityCoords(PlayerPedId())
            local stack = {} -- [src] = how many already drawn above that player
            for i = #bubbles, 1, -1 do
                local b = bubbles[i]
                if now > b.untilTime then
                    table.remove(bubbles, i)
                else
                    local player = GetPlayerFromServerId(b.src)
                    local ped = player ~= -1 and GetPlayerPed(player) or 0
                    if ped ~= 0 then
                        local head = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0)
                        if #(head - me) <= Config.ThreeD.Distance then
                            local n = stack[b.src] or 0
                            stack[b.src] = n + 1
                            local text = (b.kind == 'me' and '* ' or '') .. b.text .. (b.kind == 'do' and ' *' or '')
                            draw3D(vector3(head.x, head.y, head.z + 0.35 + n * 0.12), text, Config.Colors[b.kind])
                        end
                    end
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() and isOpen then SetNuiFocus(false, false) end
end)
