// vanta-chat page. Messages from vanta-chat's server are plain text (always escaped); messages through the
// default chat API (chat:addMessage) may use HTML templates from other resources, whose arguments are escaped.
(() => {
    const IN_GAME = typeof GetParentResourceName === 'function';
    const $ = (id) => document.getElementById(id);
    const esc = (t) => String(t ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const post = (name, data) => IN_GAME
        ? fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}) }).then((r) => r.json()).catch(() => ({}))
        : Promise.resolve(window.ChatPreview ? window.ChatPreview(name, data) : {});

    const ICONS = {
        gear: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1Z"/>',
        megaphone: '<path d="m3 11 18-5v12L3 13v-2Z"/><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"/>',
    };
    const icon = (n) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${ICONS[n]}</svg>`;

    // ── settings and state ────────────────────────────────────────────────────
    let cfg = {
        colors: { ooc: '#94a3b8', gooc: '#a78bfa', me: '#f9a8d4', do: '#fcd34d', staff: '#f87171', announce: '#fbbf24', job: '#60a5fa', system: '#a6a6b0' },
        labels: { ooc: 'OOC', gooc: 'Global OOC', me: 'Me', do: 'Do', staff: 'Staff', announce: 'Announcement', job: 'Job', system: 'System' },
        fade: 12, max: 150, maxLength: 256, plainText: 'local',
    };
    const DEFAULTS = { size: 'M', opacity: 55, timestamps: false, show: 'auto' };
    const settings = Object.assign({}, DEFAULTS, JSON.parse(localStorage.getItem('vanta-chat:settings') || '{}'));
    const history = JSON.parse(localStorage.getItem('vanta-chat:history') || '[]');
    let historyIndex = -1;

    const TABS = [['all', 'All'], ['local', 'Local'], ['ooc', 'OOC'], ['job', 'Job'], ['staff', 'Staff']];
    // which tabs show each kind of message (system lines, other resources' messages and announcements show everywhere)
    const KIND_TABS = { ooc: ['local', 'ooc'], gooc: ['ooc'], me: ['local'], do: ['local'], job: ['job'], staff: ['staff'] };
    const everywhere = (kind) => !KIND_TABS[kind];
    let tab = localStorage.getItem('vanta-chat:tab') || 'all';
    let staffTab = false;
    const unread = new Set();

    const messages = []; // { kind, html }
    const templates = { default: '<b>{0}</b>: {1}', defaultAlt: '{0}', print: '<pre>{0}</pre>' };
    const suggestions = new Map(); // name -> { name, help, params }

    let open = false;
    let lastMessageAt = 0;
    let fadeTimer = null;
    let sugIndex = 0;

    // ── colour codes (^0-^9) from the default chat ────────────────────────────
    const CODE_COLORS = ['#ffffff', '#f44336', '#4caf50', '#ffeb3b', '#42a5f5', '#03a9f4', '#9c27b0', '#ffffff', '#ff5722', '#9e9e9e'];
    function colorize(html) {
        let open = 0;
        const out = html.replace(/\^([0-9*_~=r])/g, (_, c) => {
            if (c === 'r') { const close = '</span>'.repeat(open); open = 0; return close; }
            open += 1;
            if (c === '*') return '<span style="font-weight:700">';
            if (c === '_') return '<span style="text-decoration:underline">';
            if (c === '~') return '<span style="text-decoration:line-through">';
            if (c === '=') return '<span style="text-decoration:underline line-through">';
            return `<span style="color:${CODE_COLORS[Number(c)]}">`;
        });
        return out + '</span>'.repeat(open);
    }

    const timeText = () => new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    const timeHtml = () => `<span class="msg__time">${timeText()}</span>`;

    // ── adding messages ───────────────────────────────────────────────────────
    function push(kind, html) {
        messages.push({ kind, html });
        while (messages.length > cfg.max) messages.shift();
        const shows = everywhere(kind) || tab === 'all' || KIND_TABS[kind].includes(tab);
        // on All you already see everything; elsewhere, flag the tabs this message went to
        if (tab !== 'all' && !everywhere(kind)) KIND_TABS[kind].forEach((t) => { if (t !== tab) unread.add(t); });
        if (shows) {
            const list = $('messages');
            const atBottom = list.scrollHeight - list.scrollTop - list.clientHeight < 40;
            list.insertAdjacentHTML('beforeend', html);
            while (list.children.length > cfg.max) list.firstElementChild.remove();
            if (atBottom || !open) list.scrollTop = list.scrollHeight;
        }
        if (open) renderTabs();
        lastMessageAt = Date.now();
        refreshFade();
    }

    // a message from vanta-chat's server: { kind, author, text, tag }
    function addMessage(m) {
        const kind = m.kind in cfg.colors ? m.kind : 'system';
        const color = cfg.colors[kind];
        const label = kind === 'system' ? '' : `<span class="msg__label">${esc(cfg.labels[kind] || kind)}</span>`;
        const tag = m.tag ? `<span class="msg__tag">${esc(m.tag)}</span>` : '';
        const author = m.author ? `<span class="msg__author">${esc(m.author)}</span>` : '';
        push(kind, `<div class="msg msg--${kind}" style="--c:${color}">${timeHtml()}${label}${tag}${author}<span class="msg__text">${esc(m.text)}</span></div>`);
    }

    // a message through the default chat's API
    function addLegacy(m) {
        const args = Array.isArray(m.args) ? m.args : [m.args ?? ''];
        const template = m.template || templates[m.templateId] || (args.length > 1 ? templates.default : templates.defaultAlt);
        let html = template.replace(/\{(\d+)\}/g, (_, i) => esc(args[Number(i)] ?? ''));
        html = colorize(html);
        const color = Array.isArray(m.color) && m.color.length >= 3 ? `rgb(${m.color.slice(0, 3).map((n) => Math.max(0, Math.min(255, Number(n) || 0))).join(',')})` : '';
        push('legacy', `<div class="msg msg--legacy"${color ? ` style="color:${color}"` : ''}>${timeHtml()}${m.multiline === false ? html.replace(/\n/g, ' ') : html.replace(/\n/g, '<br>')}</div>`);
    }

    function rerenderMessages() {
        const list = $('messages');
        list.innerHTML = messages.filter((m) => everywhere(m.kind) || tab === 'all' || KIND_TABS[m.kind].includes(tab)).map((m) => m.html).join('');
        list.scrollTop = list.scrollHeight;
    }

    // ── fading ────────────────────────────────────────────────────────────────
    function refreshFade() {
        const chat = $('chat');
        chat.classList.toggle('is-gone', settings.show === 'never' && !open);
        clearTimeout(fadeTimer);
        if (open || settings.show === 'always') return chat.classList.remove('is-faded');
        const left = cfg.fade * 1000 - (Date.now() - lastMessageAt);
        if (left <= 0) return chat.classList.add('is-faded');
        chat.classList.remove('is-faded');
        fadeTimer = setTimeout(refreshFade, left + 20);
    }

    // ── tabs and the channel pill ─────────────────────────────────────────────
    function renderTabs() {
        $('tabs').innerHTML = TABS.filter(([id]) => id !== 'staff' || staffTab).map(([id, label]) =>
            `<button type="button" data-tab="${id}" class="${id === tab ? 'is-active' : ''}${unread.has(id) ? ' has-new' : ''}">${label}</button>`).join('');
    }

    function setTab(id) {
        tab = id;
        unread.delete(id);
        localStorage.setItem('vanta-chat:tab', id);
        renderTabs();
        rerenderMessages();
        renderChannel();
        $('input').focus();
    }

    function renderChannel() {
        const text = $('input').value;
        const pill = $('channel');
        let label;
        let color;
        if (text.startsWith('/')) { label = 'Command'; color = 'var(--v-accent-hi)'; }
        else if (tab === 'staff') { label = cfg.labels.staff; color = cfg.colors.staff; }
        else if (tab === 'job') { label = cfg.labels.job; color = cfg.colors.job; }
        else if (cfg.plainText === 'global') { label = cfg.labels.gooc; color = cfg.colors.gooc; }
        else if (cfg.plainText === 'off') { label = 'Commands only'; color = cfg.colors.system; }
        else { label = 'Local OOC'; color = cfg.colors.ooc; }
        pill.textContent = label;
        pill.style.setProperty('--c', color);
        $('input').placeholder = text ? '' : (cfg.plainText === 'off' && tab !== 'staff' && tab !== 'job' ? 'Type / for commands' : 'Say something, or / for commands');
    }

    // ── command suggestions ───────────────────────────────────────────────────
    function renderSuggest() {
        const box = $('suggest');
        const text = $('input').value;
        if (!text.startsWith('/')) { box.classList.add('is-hidden'); return []; }
        const words = text.slice(1).split(' ');
        const typed = '/' + words[0].toLowerCase();
        let list;
        let paramIndex = -1;
        if (words.length > 1) {
            const exact = suggestions.get(typed);
            list = exact ? [exact] : [];
            paramIndex = words.length - 2;
        } else {
            list = [...suggestions.values()].filter((s) => s.name.toLowerCase().startsWith(typed)).sort((a, b) => a.name.length - b.name.length || a.name.localeCompare(b.name)).slice(0, 8);
        }
        if (!list.length) { box.classList.add('is-hidden'); return list; }
        sugIndex = Math.min(sugIndex, list.length - 1);
        box.innerHTML = list.map((s, i) => `
            <div class="sug${i === sugIndex && paramIndex < 0 ? ' is-active' : ''}" data-sug="${esc(s.name)}">
                <div class="sug__line"><span class="sug__name">${esc(s.name)}</span>${(s.params || []).map((p, pi) => `<span class="sug__param${pi === paramIndex ? ' is-current' : ''}">[${esc(p.name)}]</span>`).join('')}</div>
                ${(paramIndex >= 0 && s.params && s.params[paramIndex] && s.params[paramIndex].help) ? `<div class="sug__help">${esc(s.params[paramIndex].help)}</div>` : (s.help ? `<div class="sug__help">${esc(s.help)}</div>` : '')}
            </div>`).join('');
        box.classList.remove('is-hidden');
        return list;
    }

    function addSuggestions(list) {
        for (const s of list || []) {
            if (!s || typeof s.name !== 'string') continue;
            const name = (s.name.startsWith('/') ? s.name : '/' + s.name).toLowerCase();
            const had = suggestions.get(name);
            const params = Array.isArray(s.params) ? s.params.filter((p) => p && p.name).map((p) => ({ name: String(p.name), help: String(p.help || '') })) : [];
            // a bare suggestion (no help) never replaces a detailed one
            if (had && !s.help && !params.length) continue;
            suggestions.set(name, { name, help: String(s.help || ''), params });
        }
        if (open) renderSuggest();
    }

    // ── settings panel ────────────────────────────────────────────────────────
    function applySettings() {
        const chat = $('chat');
        const sizes = { S: ['420px', '13px'], M: ['520px', '14px'], L: ['640px', '15.5px'] };
        const [w, f] = sizes[settings.size] || sizes.M;
        chat.style.setProperty('--chat-w', w);
        chat.style.setProperty('--chat-font', f);
        chat.style.setProperty('--chat-alpha', (settings.opacity / 100).toFixed(2));
        chat.classList.toggle('show-time', settings.timestamps === true);
        localStorage.setItem('vanta-chat:settings', JSON.stringify(settings));
        refreshFade();
    }

    function renderSettings() {
        const seg = (key, options) => `<div class="seg">${options.map(([v, l]) => `<button type="button" data-set="${key}" data-value="${v}" class="${String(settings[key]) === String(v) ? 'is-active' : ''}">${l}</button>`).join('')}</div>`;
        $('settings').innerHTML = `
            <label class="set"><span>Size</span>${seg('size', [['S', 'Small'], ['M', 'Medium'], ['L', 'Large']])}</label>
            <label class="set"><span>Background</span><input type="range" min="0" max="90" value="${settings.opacity}" data-range="opacity"></label>
            <label class="set"><span>Timestamps</span>${seg('timestamps', [[true, 'On'], [false, 'Off']])}</label>
            <label class="set"><span>Show chat</span>${seg('show', [['auto', 'Fade when idle'], ['always', 'Always'], ['never', 'Only when open']])}</label>`;
    }

    // ── open, close, send ─────────────────────────────────────────────────────
    function openChat() {
        open = true;
        historyIndex = -1;
        sugIndex = 0;
        $('chat').classList.add('is-open');
        $('bar').classList.remove('is-hidden');
        unread.delete(tab);
        renderTabs();
        renderChannel();
        refreshFade();
        const list = $('messages');
        list.scrollTop = list.scrollHeight;
        setTimeout(() => $('input').focus(), 0);
    }

    function closeChat() {
        open = false;
        $('chat').classList.remove('is-open');
        $('bar').classList.add('is-hidden');
        $('settings').classList.add('is-hidden');
        $('suggest').classList.add('is-hidden');
        $('input').value = '';
        $('input').blur();
        refreshFade();
    }

    function submit() {
        const text = $('input').value.trim().slice(0, cfg.maxLength * 2);
        if (text) {
            if (history[0] !== text) history.unshift(text);
            history.length = Math.min(history.length, 50);
            localStorage.setItem('vanta-chat:history', JSON.stringify(history));
        }
        closeChat();
        post('send', { text, tab });
    }

    $('form').addEventListener('submit', (e) => { e.preventDefault(); submit(); });

    $('input').addEventListener('input', () => { sugIndex = 0; historyIndex = -1; renderChannel(); renderSuggest(); });

    $('input').addEventListener('keydown', (e) => {
        const input = $('input');
        const list = input.value.startsWith('/') && !input.value.includes(' ') ? renderSuggest() : [];
        if (e.key === 'Escape') { e.preventDefault(); closeChat(); post('close'); return; }
        if (e.key === 'Tab') {
            e.preventDefault();
            if (list.length) { input.value = list[sugIndex].name + ' '; renderChannel(); renderSuggest(); }
            return;
        }
        if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
            e.preventDefault();
            const up = e.key === 'ArrowUp';
            if (list.length > 1) { sugIndex = (sugIndex + (up ? -1 : 1) + list.length) % list.length; renderSuggest(); return; }
            if (!history.length) return;
            historyIndex = Math.max(-1, Math.min(history.length - 1, historyIndex + (up ? 1 : -1)));
            input.value = historyIndex < 0 ? '' : history[historyIndex];
            renderChannel(); renderSuggest();
            return;
        }
        if (e.key === 'PageUp' || e.key === 'PageDown') {
            e.preventDefault();
            const m = $('messages');
            m.scrollTop += (e.key === 'PageUp' ? -1 : 1) * m.clientHeight * 0.8;
        }
    });

    document.addEventListener('mousedown', (e) => {
        const t = e.target.closest('[data-tab],[data-sug],[data-set],#gear');
        if (!t) return;
        e.preventDefault();
        if (t.dataset.tab) return setTab(t.dataset.tab);
        if (t.dataset.sug) { $('input').value = t.dataset.sug + ' '; renderChannel(); renderSuggest(); $('input').focus(); return; }
        if (t.dataset.set) {
            const v = t.dataset.value;
            settings[t.dataset.set] = v === 'true' ? true : v === 'false' ? false : v;
            applySettings(); renderSettings(); rerenderMessages(); return;
        }
        if (t.id === 'gear') { renderSettings(); $('settings').classList.toggle('is-hidden'); }
    });
    document.addEventListener('input', (e) => {
        if (e.target.dataset && e.target.dataset.range) { settings[e.target.dataset.range] = Number(e.target.value); applySettings(); }
    });
    document.addEventListener('mouseup', () => { if (open) setTimeout(() => $('input').focus(), 0); });

    // ── announcements ─────────────────────────────────────────────────────────
    let annTimer = null;
    function announce(a) {
        const box = $('announce');
        const seconds = Math.max(3, Math.min(30, Number(a.seconds) || 10));
        box.style.setProperty('--c', cfg.colors.announce);
        box.innerHTML = `<span class="announce__icon">${icon('megaphone')}</span><div><small>${esc(cfg.labels.announce)} · ${esc(a.author || 'Staff')}</small><p>${esc(a.text)}</p></div><i class="announce__bar" style="animation-duration:${seconds}s"></i>`;
        box.classList.remove('is-hidden');
        clearTimeout(annTimer);
        annTimer = setTimeout(() => box.classList.add('is-hidden'), seconds * 1000);
    }

    // ── messages from the game ────────────────────────────────────────────────
    window.addEventListener('message', (e) => {
        const d = e.data || {};
        switch (d.action) {
            case 'open': return openChat();
            case 'close': return closeChat();
            case 'hidden': return $('chat').classList.toggle('is-gone', !!d.hidden || (settings.show === 'never' && !open));
            case 'message': return d.message && addMessage(d.message);
            case 'legacy': return d.message && addLegacy(d.message);
            case 'template': if (typeof d.id === 'string' && typeof d.html === 'string') templates[d.id] = d.html; return;
            case 'clear': messages.length = 0; $('messages').innerHTML = ''; return;
            case 'announce': return d.announce && announce(d.announce);
            case 'tabs':
                staffTab = !!(d.tabs && d.tabs.staff);
                if (!staffTab && tab === 'staff') setTab('all');
                return renderTabs();
            case 'suggestions': return addSuggestions(d.list);
            case 'removeSuggestion': suggestions.delete(String(d.name || '').toLowerCase()); return;
            default:
        }
    });

    $('gear').innerHTML = icon('gear');
    applySettings();
    renderTabs();

    post('ready').then((c) => {
        if (c && c.colors) cfg = Object.assign(cfg, c);
        if (c && /^#[0-9a-f]{3,8}$/i.test(c.accent || '')) document.documentElement.style.setProperty('--v-accent', c.accent);
        renderChannel();
    });

    // ══ browser preview: sample messages ═════════════════════════════════════
    if (!IN_GAME) {
        document.body.style.background = 'radial-gradient(ellipse at 70% 30%, #64748b, #1e293b 60%, #0f172a)';
        window.ChatPreview = (name, data) => {
            if (name === 'send' && data.text && !data.text.startsWith('/')) {
                setTimeout(() => addMessage({ kind: data.tab === 'staff' ? 'staff' : data.tab === 'job' ? 'job' : 'ooc', author: 'JustCole [1]', text: data.text, tag: data.tab === 'job' ? 'EMS' : undefined }), 50);
            }
            return {};
        };
        staffTab = true;
        addSuggestions([
            { name: '/me', help: 'Describe what your character does', params: [{ name: 'message', help: 'What to say' }] },
            { name: '/do', help: 'Describe the scene or the result of an action', params: [{ name: 'message', help: 'What to say' }] },
            { name: '/ooc', help: 'Out of character, to players near you', params: [{ name: 'message', help: 'What to say' }] },
            { name: '/mute', help: 'Stop a player from chatting', params: [{ name: 'id', help: 'Player ID' }, { name: 'minutes', help: 'How long (1 to 10080)' }, { name: 'reason', help: 'Why (optional)' }] },
            { name: '/me2' }, { name: '/envmenu', help: 'Open the time and weather menu' }, { name: '/emote' },
        ]);
        addLegacy({ color: [255, 151, 133], multiline: true, args: ['OOC | Sam', 'anyone selling a car?'] });
        addMessage({ kind: 'me', author: 'Jordan Vale', text: 'pulls out a phone and checks the time' });
        addMessage({ kind: 'do', author: 'Jordan Vale', text: 'The phone screen is cracked.' });
        addMessage({ kind: 'ooc', author: 'Sam [4]', text: 'brb 2 min' });
        addMessage({ kind: 'gooc', author: 'Alex [7]', text: 'Server restart in 10 minutes?' });
        addMessage({ kind: 'job', author: 'Dana Cruz', tag: 'EMS', text: 'En route to Pillbox, ETA 2' });
        addMessage({ kind: 'staff', author: 'JustCole', text: 'Watching the guy at Legion.' });
        addLegacy({ args: ['^1System', 'You do not have access to this command.'] });
        if (!location.search.includes('closed')) post('noop').then(() => openChat());
        if (location.search.includes('announce')) announce({ author: 'JustCole', text: 'Server restart in 10 minutes. Find somewhere safe to log off.', seconds: 30 });
    }
})();
