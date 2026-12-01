# vanta-chat

Chat for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core), replacing FiveM's default chat.

- **The Vanta look:** a clean chat window that fades when nothing is happening, command suggestions that
  show each argument and its help as you type, message history (up and down arrows), scrolling (Page Up/Down).
- **Tabs:** All, Local, OOC, Job and Staff (staff only). A dot marks tabs with new messages. Typing in the Job or
  Staff tab sends there.
- **Roleplay chat:** plain text is local OOC (players within 20 m). `/ooc` too, `/gooc` for everyone (admins
  can switch it off), and `/me` and `/do` show in chat and above your head for players nearby.
- **Job chat:** `/j` (or the Job tab) reaches everyone on duty in your job. Police and EMS share one.
- **Staff tools:** `/staff` chat, `/announce` banners, `/mute` and `/unmute` (kept across restarts),
  `/clearchat` and `/togglegooc`.
- **Anti-spam:** at most 3 messages in 5 seconds, no repeating the same message, a length limit and an optional
  word filter. Colour codes and GTA text codes are stripped from what players type.
- **Logs:** OOC, /me, /do, job chat, staff chat, announcements and mutes go to your log webhooks.
- **Settings per player:** chat size, background, timestamps, and whether the chat fades, always shows or only
  shows while open.

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core)

## Installation

1. Put this folder in your `resources` directory.
2. In `server.cfg`, turn off FiveM's built-in chat and remove the old chat resource:

   ```cfg
   set resources_useSystemChat false
   # ensure chat   <- remove this line
   ensure vanta-chat
   ```

It answers to the `chat` name, so resources that send `chat:addMessage`, `chat:addSuggestion(s)`,
`chat:removeSuggestion`, `chat:addTemplate`, `chat:clear` or the old `chatMessage` client event, or listen for
the `chatMessage` server event, keep working. When vanta-chat is installed, vanta-core leaves `/ooc` and `/me`
to it.

Settings are in `config.lua`: where plain text goes (`local`, `global` or `off`), distances, the /me and /do
text above heads, the spam limits and word filter, who counts as staff, which jobs have a job chat (and which
share one), the log webhook names and the colours.

## Commands

| Command | Who | What it does |
|---|---|---|
| `/ooc [message]` | everyone | Out of character, to players near you (same as plain text) |
| `/gooc [message]` | everyone | Out of character, to everyone |
| `/me [action]` | everyone | What your character does, in chat and above your head |
| `/do [description]` | everyone | The scene or the result of an action |
| `/j [message]` | on-duty jobs | Your job's chat |
| `/staff [message]` | mod and up | Staff chat |
| `/mute [id] [minutes] [reason]` | mod and up | Stops a player chatting (up to a week) |
| `/unmute [id]` | mod and up | Lets them chat again |
| `/announce [message]` | admin and up | A banner for everyone |
| `/clearchat` | admin and up | Clears everyone's chat |
| `/togglegooc` | admin and up | Turns global OOC on or off |

## For other resources

Everything from the default chat works. vanta-chat also has server exports:

```lua
exports['vanta-chat']:SendSystem(source, 'Your order is ready.')   -- -1 for everyone
exports['vanta-chat']:Announce('Server restart in 10 minutes.')
exports['vanta-chat']:Mute(source, 30, 'reason')                   -- minutes
exports['vanta-chat']:Unmute(source)
exports['vanta-chat']:IsMuted(source)
```

## Security

The server decides who sees each message. It checks mutes, spam and length before anything is sent, and
other resources can still cancel a message through the `chatMessage` event. Staff chat, announcements, mutes
and clearing the chat check the player's permission on the server. Text players type is always shown as
plain text, never HTML, and only messages from server resources through `chat:addMessage` can use HTML
templates (as with the default chat; their arguments are escaped).

## Testing

```sh
lua tools/test_server.lua
```

Runs the server code against fake natives (106 checks: text cleaning, the word filter, rate limits, local and
global OOC, /me and /do, job chat, staff chat, announcements, mutes and their expiry, plain text modes,
cancelling, command permissions, suggestions and every text key).

## License

    vanta-chat
    Copyright (C) 2026 Vanta Core contributors

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <https://www.gnu.org/licenses/>
