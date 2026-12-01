fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-chat'
author 'Vanta Core'
description 'Chat for Vanta Core: tabs, local and global OOC, /me and /do above heads, job and staff chat, announcements, mutes, anti-spam and logs'
version '1.0.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-chat'

-- Replaces the default chat: every resource that sends chat:addMessage, chat:addSuggestion(s) or
-- listens for chatMessage keeps working. Turn off the built-in chat in server.cfg:
--   set resources_useSystemChat false
provide 'chat'

shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'locales/*.lua',
    'config.lua',
    'shared/text.lua',
}

server_script 'server/main.lua'
client_script 'client/main.lua'

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/vanta.css',
    'html/chat.css',
    'html/app.js',
}

dependency 'vanta-core'
