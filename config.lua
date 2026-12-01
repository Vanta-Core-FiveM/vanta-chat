Config = {}

-- ── Where plain text goes ──────────────────────────────────────────────────
-- Typing without a slash: 'local' (local OOC, players near you), 'global' (everyone) or 'off' (commands only).
-- In the Staff or Job tab, plain text goes to that tab's chat instead.
Config.PlainText = 'local'

Config.LocalDistance = 20.0        -- metres for local OOC, /me and /do
Config.GlobalOOC = true            -- /gooc on at start (admins can switch it with /togglegooc)

-- ── /me and /do ────────────────────────────────────────────────────────────
Config.ThreeD = {
    Enabled = true,                -- text above the player's head as well as in chat
    Seconds = 7,
    Distance = 15.0,               -- how close you must be to see it
}

-- ── Chat limits (anti-spam) ────────────────────────────────────────────────
Config.MaxLength = 256             -- characters per message
Config.RateLimit = {
    Messages = 3,                  -- at most this many messages...
    Seconds = 5,                   -- ...in this many seconds
    RepeatSeconds = 15,            -- the same message again within this many seconds is blocked
}
Config.Filter = {                  -- words replaced with ***; matched case-insensitively, whole words only
    -- 'badword',
}

-- ── Staff ──────────────────────────────────────────────────────────────────
Config.StaffPermissions = { 'god', 'admin', 'mod' } -- who sees and uses /staff, /announce, /mute...
Config.AnnounceSeconds = 10

-- ── Job chat (/j and the Job tab) ──────────────────────────────────────────
Config.JobChat = {
    OnDutyOnly = true,             -- only on-duty players send and receive job chat
    Jobs = {                       -- jobs with a job chat; groups share one (e.g. police and EMS)
        police = 'emergency', ambulance = 'emergency',
        mechanic = 'mechanic', taxi = 'taxi', tow = 'tow', lawyer = 'lawyer',
        realestate = 'realestate', cardealer = 'cardealer', reporter = 'reporter',
    },
}

-- ── Logs (vanta-core's log event; these are the webhook names in vanta-smallresources) ──
Config.Logs = {
    ooc = 'ooc',                   -- local and global OOC
    rp = 'me',                     -- /me and /do
    staff = 'default',             -- staff chat, announcements, mutes, cleared chat
    job = 'default',
}

-- ── Look ───────────────────────────────────────────────────────────────────
Config.Colors = {                  -- the label colour of each kind of message
    ooc = '#94a3b8', gooc = '#a78bfa', me = '#f9a8d4', ['do'] = '#fcd34d',
    staff = '#f87171', announce = '#fbbf24', job = '#60a5fa', system = '#a6a6b0',
}
Config.FadeSeconds = 12            -- the chat fades out this long after the last message (player setting can change it)
Config.MaxMessages = 150           -- kept in the chat window
