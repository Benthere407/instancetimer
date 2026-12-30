-- instancetimer: the ??? of Dynamis, and how long until it is back after its NM is popped.
-- A ??? goes away when its NM is popped, whoever trades to it. When one near you goes away its countdown starts, named
-- after the monster that came up beside it, and it is listed in the timer box (menu.lua) until the ??? is back.
-- How long it really takes is measured too, from the pop and from the kill (the menu's "Dynamis ???" page).
--   /itimer pop [name]     start one by hand
--   /itimer pop clear      take them all away
--   /itimer pop status     what is being tracked
-- Settings are menu.lua's (the pop_ ones). Running countdowns are kept in pops_<name>.txt, so a reload carries on.

local HERE = ...;
local M = rawget(_G, 'BT_TIMERS');                                    -- (menu.lua: settings, look, the box)
if M == nil then error('menu.lua is not running'); end
local cfg, vc = M.cfg, M.vc;

local ZONES = M.DYNA_ZONES;
-- The popped NMs, from the CatsEyeXI Dynamis page on bg-wiki. Only used to pick the right name out of what stands near the ???.
local NMS = {};
for _, n in ipairs({
    "Gu'Dha Effigy", "Zo'Pha Forgesoul", "Ra'Gho Darkfount", "Va'Zhe Pummelsong", "Bu'Bho Truesteel", "Arch Gu'Dha Effigy",
    "Overlord's Tombstone", 'Bladeburner Rokgevok', 'Steelshank Kratzvatz', 'Bloodfist Voshgrosh', 'Spellspear Djokvukk',
    'Arch Overlord Tombstone', 'Tzee Xicu Idol', 'Xuu Bhoqa the Enigma', 'Fuu Tzapo the Blessed', 'Naa Yixo the Stillrage',
    'Tee Zaksa the Ceaseless', 'Arch Tzee Xicu Idol', 'Goblin Golem', 'Quicktrix Hexhands', 'Feralox Honeylips',
    'Scourquix Scaleskin', 'Wilywox Tenderpalm', 'Arch Goblin Golem', 'Angra Mainyu', 'Taquede', 'Pignonpausard', 'Hitaume',
    'Cavanneche', 'Arch Angra Mainyu', 'Baron Avnas', 'Duke Haures', 'Marquis Caim', 'Count Haagenti', 'Dynamis Lord',
    'Arch Dynamis Lord', 'Cirrate Christelle', "Lost Nant'ina", 'Lost Fairy Ring', 'Lost Stcemqestcint', 'Arch Christelle',
    'Apocalyptic Beast', 'Lost Stihi', 'Lost Barong', 'Lost Alklha', 'Lost Aitvaras', 'Arch Apocalyptic Beast', 'Antaeus',
    'Lost Stringes', 'Lost Scolopendra', 'Lost Suttung', 'Arch Antaeus', 'Diabolos Spade', 'Diabolos Heart',
    'Diabolos Diamond', 'Diabolos Club',
}) do NMS[n:lower():gsub('[^%a]', '')] = true; end

local SHOWN    = 0x200;     -- (render flag: the entity is there to be seen)
local RANGES   = { { 1, 0x3FF }, { 0x700, 0x8FF } };   -- (the zone's own NPCs and monsters; the ones CatsEyeXI adds. Players are between)
local SAME     = 3;         -- (a ??? this close to where one was is that one, whatever its index)
local NEAR     = 40;        -- (the server also takes things away 50 yalms out: past this, going away says nothing)
local FLICKER  = 5;         -- (back sooner than this: it was never popped)
local NM_RANGE = 20;        -- (how close to its ??? a new monster must be to be its NM)
local NM_WAIT  = 10;        -- (seconds to look for the NM after the pop)

local S = {
    name = nil, zone = nil,
    settle = 0,             -- os.clock() before which entities are still loading
    tick = 0,
    qms = {},               -- [index] = { x, y, shown, hidden_at }: the ??? of this zone
    since = {},             -- [index] = os.time() a monster came into view
    timers = {},            -- the countdowns, oldest first
    seen = {},              -- measured returns, newest first: { name, pop, kill }
    manual = 0,
};

local function say(t) print('[instancetimer] ' .. t); end
local function mm() return AshitaCore:GetMemoryManager(); end
local function who()
    local ok, n = pcall(function() return mm():GetParty():GetMemberName(0); end);
    return (ok and n and n ~= '') and n or nil;
end
local function clock(s)
    s = math.max(0, math.floor(s));
    return string.format('%d:%02d', math.floor(s / 60), s % 60);
end
local function log(t)
    if not cfg.pop_log then return; end
    local f = io.open(HERE .. 'pops_log.txt', 'a');
    if f then f:write(os.date('%Y-%m-%d %H:%M:%S '), t, '\n'); f:close(); end
end

-------------------------------------------------------------------------------- running countdowns, per character
local function file() return HERE .. 'pops_' .. S.name .. '.txt'; end
local function save_timers()                                          -- (so a reload carries on)
    if S.name == nil or S.zone == nil then return; end
    local f = io.open(file(), 'w');
    if f == nil then return; end
    for _, t in ipairs(S.timers) do
        if t.back == nil then
            f:write(string.format('%d|%d|%d|%d|%d|%.2f|%.2f|%s\n', S.zone, t.idx or -1, t.popped, t.killed or 0, t.nm or -1,
                t.x or 0, t.y or 0, t.name));
        end
    end
    f:close();
end
local function load_timers()
    local f = io.open(file(), 'r');
    if f == nil then return; end
    for line in f:lines() do
        local z, i, p, k, nm, x, y, name = line:match('^(%d+)|(%-?%d+)|(%d+)|(%d+)|(%-?%d+)|(%-?[%d.]+)|(%-?[%d.]+)|(.*)$');
        p, k, i, nm = tonumber(p), tonumber(k), tonumber(i), tonumber(nm);
        if tonumber(z) == S.zone and os.time() - p < 1800 then
            S.timers[#S.timers + 1] = { idx = i >= 0 and i or nil, name = name, popped = p, killed = k > 0 and k or nil,
                nm = nm >= 0 and nm or nil, x = tonumber(x), y = tonumber(y), watched = false, looked = true };
        end
    end
    f:close();
end

-------------------------------------------------------------------------------- the countdowns
local function due(t)                                                 -- (when the ??? should be back; nil until the NM falls, when counting from that)
    if cfg.pop_from_kill and t.idx ~= nil then return t.killed and (t.killed + cfg.pop_secs) or nil; end
    return t.popped + cfg.pop_secs;
end
local function popped(idx, q, at)
    for i = #S.timers, 1, -1 do if S.timers[i].idx == idx then table.remove(S.timers, i); end end
    S.timers[#S.timers + 1] = { idx = idx, name = '???', popped = at, x = q.x, y = q.y, watched = true };
    log(string.format('pop: ??? #%d gone in %s', idx, ZONES[S.zone] or '?'));
    save_timers();
end
-- Its Call: when it is seen up, or when it is due if we are not there to see it. Once, and not if it is not in the box.
local function ring(t, text)
    if t.rang then return; end
    t.rang = true;
    if cfg.pop_box and not t.gone then M.ring('pops', not cfg.pop_chat and text or nil); end   -- (the chat line says it otherwise)
end
local function returned(t, now)
    t.back = now;
    ring(t, t.name .. ': the ??? is up.');
    log(string.format('back: ??? #%d (%s), %d s after the pop, %s s after the kill, watched %s', t.idx, t.name, now - t.popped,
        t.killed and tostring(now - t.killed) or '?', tostring(t.watched)));
    if t.watched then
        table.insert(S.seen, 1, { name = t.name, pop = now - t.popped, kill = t.killed and (now - t.killed) or nil });
        S.seen[9] = nil;
    end
    if cfg.pop_chat then
        local after = t.watched and string.format(' (%s after the pop%s)', clock(now - t.popped),
            t.killed and (', ' .. clock(now - t.killed) .. ' after the kill') or '') or '';
        say(string.format('%s: the ??? is up%s.', t.name, after));
    end
    save_timers();
end
local function killed(t, now)
    t.killed = now;
    log(string.format('kill: %s, %d s after the pop', t.name, now - t.popped));
    save_timers();
end

local function dist(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2); end

local function find_nm(t, ent, now)                                   -- (a monster that came up by the ??? as it went away)
    local best, best_d, known;
    for i, at in pairs(S.since) do
        if at >= t.popped - 3 then
            local d = dist(ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), t.x, t.y);
            local k = NMS[(ent:GetName(i) or ''):lower():gsub('[^%a]', '')] == true;
            if d <= NM_RANGE and (k or i < 0x400) and (best == nil or (k and not known) or (k == (known or false) and d < best_d)) then
                best, best_d, known = i, d, k;
            end
        end
    end
    local late = now - t.popped >= NM_WAIT;
    if best and (known or late) then
        t.nm, t.name, t.looked = best, ent:GetName(best), true;
        log(string.format('nm: %s #%d%s', t.name, best, known and '' or ' (not in the list)'));
        save_timers();
    elseif late then
        t.looked = true;
        log('nm: none found by the ???');
    end
end

local function scan()
    local now, ent = os.time(), mm():GetEntity();
    local me = mm():GetParty():GetMemberTargetIndex(0) or 0;
    if me == 0 then return; end
    local px, py = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    if px == 0 and py == 0 then return; end

    local up = {};
    for _, r in ipairs(RANGES) do
        for i = r[1], r[2] do
            if bit.band(ent:GetRenderFlags0(i) or 0, SHOWN) ~= 0 then
                up[i] = true;
                if bit.band(ent:GetSpawnFlags(i) or 0, 0x10) ~= 0 then
                    S.since[i] = S.since[i] or now;
                elseif ent:GetName(i) == '???' then
                    local q = S.qms[i] or {};
                    S.qms[i] = q;
                    q.x, q.y, q.shown, q.hidden_at = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), true, nil;
                end
            else
                S.since[i] = nil;
            end
        end
    end

    for i, q in pairs(S.qms) do                                       -- (one that was here and is not any more, with us beside it)
        if q.shown and not up[i] then
            if dist(px, py, q.x, q.y) > NEAR then
                q.shown, q.hidden_at = false, nil;                    -- (we walked away from it)
            elseif q.hidden_at == nil then
                q.hidden_at = now;
            elseif now - q.hidden_at >= 1 then                        -- (gone on a second look too)
                q.shown = false;
                popped(i, q, q.hidden_at);
            end
        end
    end

    for n = #S.timers, 1, -1 do
        local t = S.timers[n];
        if t.idx and t.back == nil then
            if dist(px, py, t.x, t.y) > NEAR then t.watched = false; end
            local here = false;                                       -- (is a ??? standing there again?)
            for i, q in pairs(S.qms) do here = here or (up[i] and dist(q.x, q.y, t.x, t.y) <= SAME); end
            if here then
                if now - t.popped < FLICKER then
                    log(string.format('??? #%d came straight back: not a pop', t.idx));
                    table.remove(S.timers, n);
                    save_timers();
                else
                    returned(t, now);
                end
            elseif not t.looked then
                find_nm(t, ent, now);
            end
            if t.nm and t.killed == nil and t.back == nil then
                if up[t.nm] then
                    t.nx, t.ny = ent:GetLocalPositionX(t.nm), ent:GetLocalPositionY(t.nm);
                    if (ent:GetHPPercent(t.nm) or 0) > 0 then t.alive = true; elseif t.alive then killed(t, now); end
                elseif t.alive and t.nx and dist(px, py, t.nx, t.ny) <= NEAR then
                    killed(t, now);                                   -- (its body went before we saw it fall)
                end
            end
        end
    end
end

local function expire()                                               -- (what has been listed long enough)
    local now = os.time();
    for n = #S.timers, 1, -1 do
        local t = S.timers[n];
        local d = due(t);
        if d and now >= d and not t.told and t.back == nil then
            t.told = true;
            if not t.watched then ring(t, t.name .. ': the ??? should be back now.'); end
            if cfg.pop_chat then say(t.name .. ': the ??? should be back now.'); end
        end
        local old = t.back and now - t.back >= cfg.pop_keep
            or t.back == nil and t.idx == nil and now - d >= cfg.pop_keep
            or t.back == nil and now - math.max(d or 0, t.popped) >= 1800;
        if old then table.remove(S.timers, n); save_timers(); end
    end
end

local function start_manual(name)
    S.manual = S.manual + 1;
    S.timers[#S.timers + 1] = { name = (name and name ~= '') and name or ('Timer ' .. S.manual), popped = os.time() };
    save_timers();
end
local function clear_all() S.timers = {}; save_timers(); end

local function text_of(t)                                             -- (what a countdown says now, and its colour)
    local now = os.time();
    if t.back then return 'UP', M.col.ready; end
    local d = due(t);
    if d == nil then return 'Fighting ' .. clock(now - t.popped), M.col.label; end
    if now < d then return clock(d - now), (d - now <= cfg.pop_warn) and M.col.warn or M.col.count; end
    return 'Due +' .. clock(now - d), M.col.warn;
end

-------------------------------------------------------------------------------- for menu.lua: the box and the menu page
BT_POPS = {};
function BT_POPS.rows()                                               -- (as the box wants them: label, text, colour)
    local out = {};
    if not cfg.pop_box then return out; end
    for _, t in ipairs(S.timers) do
        if not t.gone then
            local s, col = text_of(t);
            out[#out + 1] = { t.idx and t.name ~= '???' and (t.name .. ' ???') or t.name, s, col, 'pop', t.back == nil,
                dismiss = function () t.gone = true; end };   -- (still tracked and measured; the next pop is a new row)
        end
    end
    return out;
end
function BT_POPS.show_all() for _, t in ipairs(S.timers) do t.gone = nil; end end

local function sw(label, key)
    local v = vc.switch_row('bt_' .. key, label, cfg[key]);
    if v ~= nil then cfg[key] = v; M.save(); end
end
local function slide(label, key, lo, hi, step)
    vc.label_row(label, 200);
    local v = vc.slider(key, cfg[key], lo, hi, step, '%.0f s', 150);
    if v ~= nil then cfg[key] = v; M.save(); end
end
function BT_POPS.page()
    vc.title('Dynamis ???', 'when each ??? is back after a pop');
    vc.section('NOW');
    if #S.timers == 0 then
        vc.note(ZONES[S.zone or 0] and 'Nothing popped yet. A countdown starts by itself when a ??? near you goes away.'
            or 'You are not in Dynamis. Countdowns start by themselves there.');
    end
    for _, t in ipairs(S.timers) do
        local s, col = text_of(t);
        vc.stat(t.name, s, col, 230);
    end
    if vc.button('Start one by hand##pop_st', nil, 160) then start_manual(); end
    M.imgui.SameLine();
    if vc.button('Clear all##pop_cl', 'danger', 100) then clear_all(); end
    vc.section('TIME');
    vc.label_row('Count from', 200);
    local v = vc.seg('pop_from', { { false, 'The pop' }, { true, 'The kill' } }, cfg.pop_from_kill);
    if v ~= nil then cfg.pop_from_kill = v; M.save(); end
    slide('Until the ??? is back', 'pop_secs', 0, 900, 5);
    vc.section('MEASURED');
    if #S.seen == 0 then
        vc.note('Stay near a ??? from the pop until it is back and the real time is listed here.');
    end
    for _, m in ipairs(S.seen) do
        vc.stat(m.name, string.format('%s after the pop%s', clock(m.pop), m.kill and (', ' .. clock(m.kill) .. ' after the kill') or ''), nil, 230);
    end
    if #S.seen > 1 then vc.note('Whichever of the two times stays the same is the one to count from.'); end
    vc.section('SHOW');
    sw('Show them in the timer box', 'pop_box');
    sw('Say in chat when a ??? is back (only you see it)', 'pop_chat');
    slide('Change colour for the last', 'pop_warn', 0, 60, 5);
    slide('Keep a ??? that is up listed for', 'pop_keep', 10, 300, 10);
    sw('Keep a log for troubleshooting (pops_log.txt)', 'pop_log');
end

-------------------------------------------------------------------------------- events
local function tick()
    local n = who();
    if n ~= S.name then S.name, S.zone, S.timers = n, nil, {}; end   -- (logged in, or another character)
    if n == nil or n ~= M.name or os.clock() < S.settle then return; end
    local z = mm():GetParty():GetMemberZone(0) or 0;
    if z == 0 then return; end
    if z ~= S.zone then
        S.zone, S.qms, S.since, S.timers = z, {}, {}, {};
        load_timers();
    end
    if ZONES[z] then scan(); end
    expire();
end

ashita.events.register('packet_in', 'bt_pops_in', function (e)
    if e.id == 0x00A or e.id == 0x00B then                            -- (zoning: everything goes away, and nothing was popped)
        S.settle = os.clock() + 6;
        S.qms, S.since = {}, {};
    end
end);

ashita.events.register('d3d_present', 'bt_pops_tick', function ()
    if os.clock() < S.tick then return; end
    S.tick = os.clock() + 0.5;
    vc.safe(tick);
end);

ashita.events.register('command', 'bt_pops_cmd', function (e)
    local cmd, sub, rest = (e.command or ''):match('^%s*(/%S+)%s+(%S+)%s*(.-)%s*$');
    if cmd == nil or (cmd:lower() ~= '/itimer' and cmd:lower() ~= '/it') or sub:lower() ~= 'pop' then return; end
    e.blocked = true;
    if rest:lower() == 'clear' then
        clear_all();
        say('??? countdowns cleared.');
    elseif rest:lower() == 'status' then
        local q = 0;
        for _, v in pairs(S.qms) do if v.shown then q = q + 1; end end
        say(string.format('%s, %d ??? in view, %d countdowns, %d s from the %s.', ZONES[S.zone or 0] and ('Dynamis - ' .. ZONES[S.zone])
            or 'Not in Dynamis', q, #S.timers, cfg.pop_secs, cfg.pop_from_kill and 'kill' or 'pop'));
        for _, t in ipairs(S.timers) do say('  ' .. t.name .. ': ' .. (text_of(t))); end
    else
        start_manual(rest);
    end
end);
