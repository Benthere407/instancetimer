-- instancetimer: the menu (/itimer) and the on-screen timer box.
--   Instance countdowns: which of Dynamis, Einherjar and Assault get the game's BCNM-style countdown (instance_timer.lua).
--   Lockouts: how long until you can go back in, counted from when you entered, shown in a small box on screen.
--     Dynamis: 60 minutes from leaving (CatsEyeXI says "You are locked out of Dynamis - <zone> for 60 minutes."; that line sets it).
--     Nyzul floor skip: !skipfloor, 30 minutes, from the server's "Skipping floor... locked out for 30 minutes." The server
--       keeps the real time to itself (it only ever says "This command is still on cooldown!"), so it is counted here.
--     Einherjar: 20 hours from entering a chamber. Assault: 24 hours for an ID tag to restock, from the start of an Assault.
--     Einherjar and Assault are LandSandBoat's defaults; CatsEyeXI may set its own, so the hours can be changed in the menu.
--   Dynamis ???: how long until a popped NM's ??? is back (pops.lua).
--   Countdown and Stopwatch: ones you start yourself (clocks.lua).
--   /itimer or /it                  open or close the menu (right-clicking the box opens it too)
--   /itimer lock <dyna|ein|assault> <hours>   set the time left on a lockout by hand (0 clears it)
-- Settings and lockout times are kept per character in timers_<name>.txt, so they last through reloads and logouts.

local HERE = ...;
local imgui = require('imgui');
local vc = nil;
do
    local f, err = loadfile(HERE .. 'vcmenu.lua');
    if f == nil then error('vcmenu.lua: ' .. tostring(err)); end
    vc = f();
end
local C = vc.colors;

local KINDS = { 'Dynamis', 'Skip', 'Einherjar', 'Assault' };
local SHORT = { dyna = 'Dynamis', dynamis = 'Dynamis', ein = 'Einherjar', einherjar = 'Einherjar', assault = 'Assault', ass = 'Assault', skip = 'Skip', nyzul = 'Skip' };
local LOCK_LABEL = { Dynamis = 'Dynamis', Skip = 'Nyzul floor skip', Einherjar = 'Einherjar', Assault = 'Assault tag' };
local DYNA_ZONES = {
    [39] = 'Valkurm', [40] = 'Buburimu', [41] = 'Qufim', [42] = 'Tavnazia', [134] = 'Beaucedine', [135] = 'Xarcabard',
    [185] = "San d'Oria", [186] = 'Bastok', [187] = 'Windurst', [188] = 'Jeuno',
};
local SETTINGS_V = 2;                                                -- (2: Dynamis counts 60 minutes from leaving, not to JP midnight)

local GROUPS = {                                                      -- (the rows of the box: id, name in the menu, its on/off setting)
    { 'cd', 'Countdown', 'cd_box' }, { 'sw', 'Stopwatch', 'sw_box' },
    { 'inside', 'Time left inside', 'box_inst' }, { 'pops', 'Dynamis ??? countdowns', 'pop_box' },
    { 'Dynamis', 'Dynamis lockouts', 'lock_Dynamis' }, { 'Skip', 'Nyzul floor skip', 'lock_Skip' },
    { 'Einherjar', 'Einherjar lockout', 'lock_Einherjar' }, { 'Assault', 'Assault tag', 'lock_Assault' },
    { 'reset', 'Daily reset (Japanese midnight)', 'jp_midnight' },
};
local COLS = {                                                        -- (the box's colours: id, name in the menu, default, true for text)
    { 'label', 'Names', C.dim, true }, { 'inside', 'Time left inside', C.gold, true }, { 'count', 'Countdowns', C.text, true },
    { 'warn', 'Last seconds, and overdue', C.gold, true }, { 'ready', 'Ready and UP', C.good, true }, { 'reset', 'Daily reset', C.acc, true },
    { 'dot', 'Colour', C.mute }, { 'bg', 'Colour', C.bg }, { 'line', 'Colour', C.line },
};
local SOUNDS = {                                                      -- (what can play a Call when it is ready or up: id, name, on at first)
    { 'pops', 'Dynamis ??? is up', true }, { 'Dynamis', 'Dynamis lockout is over', true }, { 'Skip', 'Nyzul floor skip is ready', true },
    { 'Einherjar', 'Einherjar is ready', true }, { 'Assault', 'Assault tag is ready', true },
    { 'reset', 'Daily reset (Japanese midnight)', true }, { 'inside', 'Time inside has run out', false },
};
local function col_text(c) return string.format('%.3f,%.3f,%.3f', c[1], c[2], c[3]); end
local DEFAULTS = {
    inst_Dynamis = true, inst_Einherjar = true, inst_Assault = true,   -- the game's countdown inside
    box_inst = true,                                                   -- the time left inside, in the box too
    lock_Dynamis = true, lock_Skip = true, lock_Einherjar = true, lock_Assault = false,  -- lockouts in the box
    hours_Dynamis = 1, hours_Skip = 0.5, hours_Einherjar = 20, hours_Assault = 24,
    dyna_midnight = false,                                             -- Dynamis: next Japanese midnight instead of hours after leaving
    v = SETTINGS_V,
    jp_midnight = false,                                               -- the daily reset (Japanese midnight) in the box
    box = true, box_locked = false, box_ready = true, box_scale = 1.0, box_x = -1, box_y = -1,
    box_dots = true, box_quiet = false,                                -- the circles; no box while nothing is counting
    look_font = 'default', look_text = 1.0, look_text_a = 1.0,         -- the text: which font, its size against the box's, how solid
    look_bg = 0.88, look_border = true, look_round = 6, look_pad = 10, look_row = 4, look_gap = 14, look_right = false,
    order = 'cd,sw,inside,pops,Dynamis,Skip,Einherjar,Assault,reset',        -- the rows from top to bottom
    cd_amount = 5, cd_minutes = true, cd_box = true, cd_chat = true, cd_sound = true, cd_call = false, cd_call_num = 14, sw_box = true,   -- the countdown and stopwatch (clocks.lua)
    pop_box = true, pop_secs = 180, pop_from_kill = false,             -- Dynamis ???: in the box, how long it is away, counted from what
    pop_warn = 15, pop_keep = 60, pop_chat = true, pop_log = true,     -- gold for the last seconds, listed once up, chat line, log
    ui_scale = 1.0,
};
for _, c in ipairs(COLS) do DEFAULTS['col_' .. c[1]] = col_text(c[3]); end
for _, r in ipairs(SOUNDS) do DEFAULTS['snd_' .. r[1]], DEFAULTS['call_' .. r[1]] = r[3], 14; end

-- (dyna: when each Dynamis zone opens again, by name, '' when the zone is not known; gone: the rows taken off the box)
local B = { cfg = {}, ends = {}, dyna = {}, gone = {}, DYNA_ZONES = DYNA_ZONES, name = nil, dirty = false, save_at = 0 };
for k, v in pairs(DEFAULTS) do B.cfg[k] = v; end
B.vc, B.imgui, B.col = vc, imgui, {};
local function read_cols()                                            -- (B.col from the settings; the tables stay the same ones)
    for _, c in ipairs(COLS) do
        local r, g, b = tostring(B.cfg['col_' .. c[1]]):match('^([%d.]+),([%d.]+),([%d.]+)$');
        r, g, b = tonumber(r), tonumber(g), tonumber(b);
        local t = B.col[c[1]] or {};
        B.col[c[1]] = t;
        if not (r and g and b) then r, g, b = c[3][1], c[3][2], c[3][3]; end
        t[1], t[2], t[3], t[4] = r, g, b, 1;
    end
end
read_cols();
BT_TIMERS = B;

local function say(t) print('[instancetimer] ' .. t); end
local function who()
    local ok, n = pcall(function() return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0); end);
    return (ok and n and n ~= '') and n or nil;
end

-- (kept on disk per character: plain key=value lines)
local function file() return B.name and (HERE .. 'timers_' .. B.name .. '.txt') or nil; end
local function load()
    for k, v in pairs(DEFAULTS) do B.cfg[k] = v; end
    B.ends, B.dyna, B.gone = {}, {}, {};
    local p = file();
    local f = p and io.open(p, 'r');
    if f == nil then read_cols(); return; end
    B.cfg.v = 1;                                                      -- (a file without v= is from before version 2)
    for line in f:lines() do
        local k, v = line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$');
        if k then
            local end_kind = k:match('^ends_(%w+)$');
            local e, z = v:match('^(%d+)|(.*)$');
            if k == 'dyna' and e then
                B.dyna[z] = tonumber(e);
            elseif k == 'gone' then
                local g, id = v:match('^(%w+)|(.*)$');
                if g then B.gone[id] = g; end
            elseif end_kind == 'Dynamis' then                         -- (from before each zone had its own)
                B.dyna[''] = tonumber(v);
            elseif end_kind then
                B.ends[end_kind] = tonumber(v);
            elseif DEFAULTS[k] ~= nil then
                if type(DEFAULTS[k]) == 'boolean' then B.cfg[k] = (v == 'true');
                elseif type(DEFAULTS[k]) == 'string' then B.cfg[k] = v;
                else B.cfg[k] = tonumber(v) or DEFAULTS[k]; end
            end
        end
    end
    f:close();
    if (tonumber(B.cfg.v) or 1) < 2 then                              -- (older files: take the new Dynamis rule)
        B.cfg.dyna_midnight, B.cfg.hours_Dynamis = DEFAULTS.dyna_midnight, DEFAULTS.hours_Dynamis;
    end
    if B.cfg.order == 'inside,pops,Dynamis,Skip,Einherjar,Assault,reset' then B.cfg.order = DEFAULTS.order; end   -- (as it came before 1.5)
    B.cfg.v = SETTINGS_V;
    read_cols();
end
local function save_now()
    local p = file();
    if p == nil then return; end
    local f = io.open(p, 'w');
    if f == nil then return; end
    local keys = {};
    for k in pairs(DEFAULTS) do keys[#keys + 1] = k; end
    table.sort(keys);
    for _, k in ipairs(keys) do f:write(k, '=', tostring(B.cfg[k]), '\n'); end
    for _, k in ipairs(KINDS) do
        if B.ends[k] then f:write('ends_', k, '=', string.format('%d', B.ends[k]), '\n'); end
    end
    for z, e in pairs(B.dyna) do f:write('dyna=', string.format('%d', e), '|', z, '\n'); end
    for id, g in pairs(B.gone) do f:write('gone=', g, '|', id, '\n'); end
    f:close();
    B.dirty = false;
end
local function save() B.dirty = true; B.save_at = os.clock() + 1; end   -- (sliders change every frame: write once they settle)
B.save = save;                                                        -- (for pops.lua)

local function next_jp_midnight(t)                                    -- (os.time() is UTC; Japan is UTC+9)
    return (math.floor((t + 9 * 3600) / 86400) + 1) * 86400 - 9 * 3600;
end

-- The game's own Calls, <call0> to <call21>. The game only plays one for a line of party chat that comes in (in /echo it just
-- prints the <call14>), so it is handed such a line here, from "Timer". It goes to this game only: nothing is sent to anyone.
B.CALLS = {
    [0] = 'whistle', 'whistle', 'whistle', 'whistle', 'trumpet fanfare', 'trumpet fanfare', 'drums', 'drums', 'drums', 'drums',
    'harp (the prelude)', 'harp (the prelude)', 'gong', 'gong', 'chime', 'buzzer', 'phone ringing', 'phone ringing', 'boing', 'boing',
    'soft chime', 'soft chime',
};
function B.call(n, text)                                              -- (play one, with a line of text or none)
    n = math.max(0, math.min(#B.CALLS, math.floor(tonumber(n) or 14)));
    local line = string.format('%s<call%d>', text and (text .. ' ') or '', n);
    -- (packet 0x017, a chat message: 0x04 the kind (4 is party), 0x08 the name, 15 bytes, 0x17 the text)
    local size = math.ceil((0x17 + #line + 1) / 4) * 4;
    local p = {};
    for i = 1, size do p[i] = 0; end
    p[1], p[2], p[0x04 + 1] = 0x17, bit.lshift(size / 4, 1), 4;
    local function put(at, s) for i = 1, #s do p[at + i] = s:byte(i); end end
    put(0x08, 'Timer');
    put(0x17, line);
    pcall(function () AshitaCore:GetPacketManager():AddIncomingPacket(0x017, p); end);
end
function B.ring(id, text)                                             -- (a timer is ready or up: its Call, if that is on)
    if B.cfg['snd_' .. id] then B.call(B.cfg['call_' .. id], text); end
end

-- Called by instance_timer.lua
function B.inst_on(kind) return kind ~= nil and B.cfg['inst_' .. kind] ~= false; end
function B.entered(kind, zone)                                        -- (a new run started: the lockout starts now)
    if kind == nil or B.name == nil then return; end
    local now = os.time();
    if kind == 'Assault' and B.ends.Assault and B.ends.Assault > now then return; end   -- (a tag restocks on its own clock)
    if kind == 'Dynamis' then
        if not B.cfg.dyna_midnight then return; end                   -- (counted from leaving: B.left)
        B.dyna[DYNA_ZONES[zone] or ''] = next_jp_midnight(now);
    else
        B.ends[kind] = now + math.floor((tonumber(B.cfg['hours_' .. kind]) or 24) * 3600);
    end
    save();
end

function B.extended()                                                 -- (more time inside: its row comes back if it was taken off the box)
    if B.gone.inside then B.gone.inside = nil; save(); end
end
function B.left(kind, zone)                                          -- (out of the zone: Dynamis counts from here)
    if kind ~= 'Dynamis' or B.cfg.dyna_midnight or B.name == nil then return; end
    B.dyna[DYNA_ZONES[zone] or ''] = os.time() + math.floor((tonumber(B.cfg.hours_Dynamis) or 1) * 3600);
    save();
end
local function start_kind(k)                                          -- (the menu's Start now)
    B.gone[k] = nil;
    if k == 'Dynamis' then
        B.gone['dyna_'] = nil;
        if not B.cfg.dyna_midnight then B.left(k); return; end
    end
    if k == 'Skip' then B.ends.Skip = os.time() + 30 * 60; save(); return; end
    if k == 'Assault' then B.ends.Assault = nil; end                  -- (by hand: start over even if one is running)
    B.entered(k);
end
local function dyna_locks()                                           -- (the Dynamis zones still locked, soonest first: { zone, end })
    local out, now = {}, os.time();
    for z, e in pairs(B.dyna) do
        if e > now then out[#out + 1] = { z, e }; else B.dyna[z] = nil; end
    end
    table.sort(out, function (a, b) if a[2] ~= b[2] then return a[2] < b[2]; end return a[1] < b[1]; end);
    return out;
end
local function dyna_label(z) return z == '' and 'Dynamis lockout' or (z .. ' lockout'); end
local function dyna_name(text)                                        -- (the zone as the server writes it, in our spelling)
    local s = text:lower():gsub('[^%a]', '');
    for _, z in pairs(DYNA_ZONES) do
        if s:find((z:lower():gsub('[^%a]', '')), 1, true) then return z; end
    end
    return '';
end

local function itimer_refresh()                                       -- (an instance countdown switched on or off: show or take it away now)
    local I = rawget(_G, 'BT_ITIMER');
    if I == nil or I.T.kind == nil then return; end
    if B.inst_on(I.T.kind) then I.show(); else I.hide(); end
end

local function clock(s)
    s = math.max(0, math.floor(s));
    if s >= 86400 then return string.format('%dd %dh', math.floor(s / 86400), math.floor(s % 86400 / 3600)); end
    if s >= 3600 then return string.format('%d:%02d:%02d', math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60); end
    return string.format('%d:%02d', math.floor(s / 60), s % 60);
end

-- What the box shows now: { label, text, colour, id, dismiss }
-- A row whose circle was clicked is in B.gone by its id: 'count' while the countdown it had is running, 'ready' once that is
-- over. The next countdown to start brings it back.
local function order()                                                -- (the groups as set; one missing from the setting goes last)
    local out, seen = {}, {};
    local function add(id)
        for _, g in ipairs(GROUPS) do if g[1] == id and not seen[id] then seen[id] = true; out[#out + 1] = g; end end
    end
    for id in tostring(B.cfg.order):gmatch('%w+') do add(id); end
    for _, g in ipairs(GROUPS) do add(g[1]); end
    return out;
end
local function rows()
    local groups, out, now = {}, {}, os.time();
    local function group(id) out = {}; groups[id] = out; end          -- (what follows goes in this one)
    group('inside');
    local function row(id, counting, label, text, col)
        local g = B.gone[id];
        if g == 'count' and not counting then g = 'ready'; B.gone[id] = g; save();
        elseif g == 'ready' and counting then g = nil; B.gone[id] = nil; save(); end
        if g == nil and label then out[#out + 1] = { label, text, col, id, counting }; end
    end
    local I = rawget(_G, 'BT_ITIMER');
    local inside = I and I.T.kind and I.T.ends and true or false;
    if inside and B.cfg.box_inst and not I.T.server and B.inst_on(I.T.kind) then
        local z = I.T.kind == 'Dynamis' and DYNA_ZONES[I.T.zone];
        row('inside', true, z and ('Dynamis - ' .. z) or (I.T.kind .. ' (inside)'), clock(I.T.ends - now), B.col.inside);
    elseif I and not inside and I.T.check == nil then                 -- (nothing to time here, and not still zoning)
        row('inside', false);
    end
    local P = rawget(_G, 'BT_POPS');
    if P then groups.pops = P.rows(); end
    local K = rawget(_G, 'BT_CLOCKS');
    if K then groups.cd, groups.sw = K.rows('cd'), K.rows('sw'); end
    for _, k in ipairs(KINDS) do
        group(k);
        if B.cfg['lock_' .. k] then
            local e = B.ends[k];
            if k == 'Dynamis' then
                local locks = dyna_locks();
                for _, l in ipairs(locks) do row('dyna_' .. l[1], true, dyna_label(l[1]), clock(l[2] - now), B.col.count); end
                for id in pairs(B.gone) do                            -- (those that ran out)
                    if id:sub(1, 5) == 'dyna_' and B.dyna[id:sub(6)] == nil then B.gone[id] = nil; save(); end
                end
                local quiet = #locks > 0 or (inside and I.T.kind == 'Dynamis') or not B.cfg.box_ready;
                row(k, #locks > 0, not quiet and LOCK_LABEL[k] or nil, 'Ready', B.col.ready);
            elseif e and e > now then
                row(k, true, LOCK_LABEL[k], clock(e - now), B.col.count);
            else
                row(k, false, B.cfg.box_ready and LOCK_LABEL[k] or nil, 'Ready', B.col.ready);
            end
        end
    end
    group('reset');
    if B.cfg.jp_midnight then
        local e = next_jp_midnight(now);
        if B.gone.reset ~= tostring(e) then out[#out + 1] = { 'Daily reset', clock(e - now), B.col.reset, 'reset', true }; end
    end
    local all = {};
    for _, g in ipairs(order()) do
        for _, r in ipairs(groups[g[1]] or {}) do all[#all + 1] = r; end
    end
    return all;
end
local function dismiss(r)                                             -- (its circle was clicked)
    if r.dismiss then r.dismiss(); return; end
    local id = r[4];
    if id == 'reset' then B.gone.reset = tostring(next_jp_midnight(os.time()));
    else B.gone[id] = r[5] and 'count' or 'ready'; end
    if id:sub(1, 5) == 'dyna_' then B.gone.Dynamis = 'count'; end      -- (nor "Ready" when it is over)
    save();
end

-- Lockouts, the daily reset and the time inside as they were at the last look, to ring for one that has run out since. One that is
-- switched off in the box, or was taken off it by its circle, stays quiet.
local watch = {};                                                     -- ([key] = { end, id of its sound, what to say, quiet })
local function ring_check()
    local now, new = os.time(), {};
    local function see(key, id, e, text, quiet) if e and e > now then new[key] = { e, id, text, quiet }; end end
    for _, k in ipairs(KINDS) do
        if B.cfg['lock_' .. k] and k ~= 'Dynamis' then see(k, k, B.ends[k], LOCK_LABEL[k] .. ' is ready.', B.gone[k] ~= nil); end
    end
    if B.cfg.lock_Dynamis then
        for z, e in pairs(B.dyna) do
            see('dyna_' .. z, 'Dynamis', e, (z == '' and 'Dynamis' or 'Dynamis - ' .. z) .. ' is ready.', B.gone['dyna_' .. z] ~= nil);
        end
    end
    if B.cfg.jp_midnight then
        local e = next_jp_midnight(now);
        see('reset', 'reset', e, 'The daily reset is here.', B.gone.reset == tostring(e));
    end
    local I = rawget(_G, 'BT_ITIMER');
    if I and I.T.kind and B.cfg.box_inst then
        see('inside', 'inside', I.T.ends, 'Your time in ' .. I.T.kind .. ' has run out.', B.gone.inside ~= nil);
    end
    for key, w in pairs(watch) do
        if w[1] <= now and not w[4] and (new[key] == nil or key == 'reset') then B.ring(w[2], w[3]); end
    end
    watch = new;
end

-------------------------------------------------------------------------------- the box
local win = vc.new_state('timers');
local sample, place = false, false;                                   -- (show made-up rows; put the box where the settings say)
local function sample_rows()
    local none, c = function () end, B.col;
    local s = {
        inside = { 'Dynamis - Qufim', '42:10', c.inside }, pops = { 'Antaeus ???', '0:12', c.warn },
        Dynamis = { 'Valkurm lockout', '58:03', c.count }, Skip = { 'Nyzul floor skip', 'Ready', c.ready },
        Einherjar = { 'Einherjar', '19:24:51', c.count }, Assault = { 'Assault tag', 'Ready', c.ready },
        reset = { 'Daily reset', '6:15:30', c.reset },
    };
    local out = {};
    local K = rawget(_G, 'BT_CLOCKS');
    for _, g in ipairs(order()) do
        local r = s[g[1]];
        if r == nil then                                              -- (the countdown and stopwatch are there as they are)
            if K then out[#out + 1] = K.rows(g[1])[1]; end
        elseif B.cfg[g[3]] and (B.cfg.box_ready or r[2] ~= 'Ready') then
            r[4], r[5], r.dismiss = 'sample', true, none;
            out[#out + 1] = r;
        end
    end
    return out;
end
local dots = {};                                                      -- (what takes the mouse even in a locked box, where it was last frame: { x, y, width, height })
local function over_dot()
    local x, y = vc.xy(imgui.GetMousePos());
    for _, d in ipairs(dots) do
        if x >= d[1] and x < d[1] + d[3] and y >= d[2] and y < d[2] + d[4] then return true; end
    end
    return false;
end
local function dot(r, i, h)                                           -- (the circle at the left of a row; true when clicked)
    local x, y = vc.screen_pos();
    dots[#dots + 1] = { x, y, h, h };
    local hit = imgui.InvisibleButton('##dot_' .. i .. '_' .. tostring(r[4]), { h, h });
    local hov = imgui.IsItemHovered();
    pcall(function ()
        local dl, c = imgui.GetWindowDrawList(), { x + h / 2, y + h / 2 };
        dl:AddCircle(c, h * 0.32, vc.u32(hov and C.teal or B.col.dot), 16, 1.2);
        if hov then dl:AddCircleFilled(c, h * 0.18, vc.u32(C.teal), 12); end
    end);
    return hit;
end
local function right_clicked()                                        -- (on the box, locked or not)
    if not imgui.IsMouseClicked(1) then return false; end
    if not B.cfg.box_locked then return imgui.IsWindowHovered(); end
    local mx, my = vc.xy(imgui.GetMousePos());                        -- (locked it takes no mouse, so look where the pointer is)
    local x, y = vc.xy(imgui.GetWindowPos());
    local w, h = vc.xy(imgui.GetWindowSize());
    return mx >= x and mx < x + w and my >= y and my < y + h;
end
-- The box's font. Under VanaCore (ImGui 1.92) Windows' own fonts can be added while running, each the first time it is picked,
-- and are used from the next frame. Anywhere else the game's ImGui font stays.
local FONTS = {
    { 'default', 'Default' }, { 'segoeui', 'Segoe UI' }, { 'segoeuib', 'Segoe UI bold' }, { 'arial', 'Arial' }, { 'arialbd', 'Arial bold' },
    { 'verdana', 'Verdana' }, { 'verdanab', 'Verdana bold' }, { 'tahoma', 'Tahoma' }, { 'tahomabd', 'Tahoma bold' }, { 'trebuc', 'Trebuchet' },
    { 'calibri', 'Calibri' }, { 'consola', 'Consolas' }, { 'consolab', 'Consolas bold' }, { 'cour', 'Courier New' }, { 'georgia', 'Georgia' },
    { 'comic', 'Comic Sans' }, { 'impact', 'Impact' },
};
local FONT_PX = 16;
local faces, on_disk = {}, {};
local function font_path(id) return (os.getenv('WINDIR') or 'C:\\Windows') .. '\\Fonts\\' .. id .. '.ttf'; end
local function has_font(id)
    if id == 'default' then return true; end
    if on_disk[id] == nil then
        local f = io.open(font_path(id), 'rb');
        if f then f:close(); end
        on_disk[id] = f ~= nil;
    end
    return on_disk[id];
end
local function face(id)                                               -- (nil: use the default)
    if id == 'default' or not rawget(_G, 'vana') then return nil; end
    local frame = imgui.GetFrameCount();
    local known = false;
    for _, f in ipairs(FONTS) do known = known or f[1] == id; end
    if faces[id] == nil then
        faces[id] = { frame = frame };
        if known and has_font(id) then
            local ok, f = pcall(imgui.AddFontFromFileTTF, font_path(id), FONT_PX);
            if not (ok and f) then ok, f = pcall(function () return imgui.GetIO().Fonts:AddFontFromFileTTF(font_path(id), FONT_PX); end); end
            faces[id].font = ok and f or nil;
        end
    end
    return frame > faces[id].frame and faces[id].font or nil;
end

-- The triangle in the bottom right corner: drag it to make the box bigger or smaller, right-click it for size 1. It is not an
-- ImGui item (one in the corner would stretch the box), so the box is kept from moving while the pointer is on it.
local SC_MIN, SC_MAX = 0.5, 3.0;
local corner, pull = nil, nil;                                        -- (where it was last frame: { x, y, size }; the drag: { mouse x, scale, width })
local function on_corner()
    if corner == nil then return false; end
    local x, y = vc.xy(imgui.GetMousePos());
    local n = corner[3];
    return x <= corner[1] and y <= corner[2] and (corner[1] - x) + (corner[2] - y) <= n;
end
local function draw_corner(sc)
    local wx, wy = vc.xy(imgui.GetWindowPos());
    local ww, wh = vc.xy(imgui.GetWindowSize());
    local n = math.max(12, 12 * sc);
    corner = { wx + ww, wy + wh, n };
    local hov = on_corner() and (pull ~= nil or imgui.IsWindowHovered());
    if hov and imgui.IsMouseClicked(0) then pull = { (vc.xy(imgui.GetMousePos())), sc, math.max(1, ww) }; end
    if pull and not imgui.IsMouseDown(0) then pull = nil; end
    if pull then
        local mx = vc.xy(imgui.GetMousePos());
        local v = pull[2] * (pull[3] + mx - pull[1]) / pull[3];
        v = math.floor(math.max(SC_MIN, math.min(SC_MAX, v)) * 100 + 0.5) / 100;
        if v ~= B.cfg.box_scale then B.cfg.box_scale = v; save(); end
    elseif hov and imgui.IsMouseClicked(1) then
        B.cfg.box_scale = 1.0;
        save();
    end
    pcall(function ()
        local x, y, i = corner[1] - 2, corner[2] - 2, n - 3;
        imgui.GetWindowDrawList():AddTriangleFilled({ x, y - i }, { x, y }, { x - i, y }, vc.u32((hov or pull) and C.teal or B.col.dot));
    end);
    if hov or pull then
        imgui.SetTooltip(string.format('Drag to resize (size %.2f)\nRight-click: back to size 1', B.cfg.box_scale));
    end
end
local function draw_box()
    if not B.cfg.box or B.name == nil then dots, corner, pull = {}, nil, nil; return; end
    local list = rows();
    if sample and win.open[1] then list = sample_rows(); end
    local busy = not B.cfg.box_quiet;
    for _, r in ipairs(list) do busy = busy or r[5]; end
    if #list == 0 or not busy then dots, corner, pull = {}, nil, nil; return; end
    local sc = tonumber(B.cfg.box_scale) or 1;
    if B.cfg.box_x >= 0 then imgui.SetNextWindowPos({ B.cfg.box_x, B.cfg.box_y }, place and (ImGuiCond_Always or 1) or (ImGuiCond_Once or 2)); end
    place = false;
    local locked = 0;
    if B.cfg.box_locked then                                          -- (locked, clicks go through it, except on a circle or button)
        local typing = rawget(_G, 'BT_CLOCKS') and BT_CLOCKS.typing();
        locked = bit.bor(ImGuiWindowFlags_NoMove or 0, (over_dot() or typing) and 0 or (ImGuiWindowFlags_NoInputs or 0));
    end
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar or 0, ImGuiWindowFlags_NoResize or 0, ImGuiWindowFlags_AlwaysAutoResize or 0,
        ImGuiWindowFlags_NoScrollbar or 0, ImGuiWindowFlags_NoCollapse or 0, ImGuiWindowFlags_NoFocusOnAppearing or 0,
        ImGuiWindowFlags_NoNav or 0, ImGuiWindowFlags_NoSavedSettings or 0, locked,
        (pull or on_corner()) and (ImGuiWindowFlags_NoMove or 0) or 0);
    local pad = B.cfg.look_pad * sc;
    imgui.PushStyleColor(ImGuiCol_WindowBg, vc.alpha(B.col.bg, B.cfg.look_bg));
    imgui.PushStyleColor(ImGuiCol_Border, B.col.line);
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, B.cfg.look_round * sc);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { pad, pad * 0.7 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, B.cfg.look_border and 1 or 0);
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, { 8 * sc, B.cfg.look_row * sc });
    if imgui.Begin('Instance timers###itimer_box', { true }, flags) then
        vc.safe(function()
            local text = sc * B.cfg.look_text;
            local f = face(B.cfg.look_font);
            local pushed = f and pcall(imgui.PushFont, f, FONT_PX * text) or false;
            pcall(imgui.SetWindowFontScale, pushed and 1 or text);
            local ink = {};                                           -- (the colours as solid as the text is set)
            local function shade(c)
                ink[c] = ink[c] or vc.alpha(c, B.cfg.look_text_a);
                return ink[c];
            end
            local ok, err = pcall(function ()
                local lw, vw, cw, ex, h, hit = 0, 0, 0, 0, 14 * sc, nil;
                for _, r in ipairs(list) do
                    local tw, th = vc.xy(imgui.CalcTextSize(r[1]));
                    lw, h = math.max(lw, tw), (th and th > 0) and th or h;
                    r.w = r.width and r.width(sc) or (vc.xy(imgui.CalcTextSize(r[2])));
                    if r.width then cw = math.max(cw, r.w); end
                    if r.extra then ex = r.extra(sc); end
                    vw = math.max(vw, r.w);
                end
                dots = {};
                local at = pad + (B.cfg.box_dots and h + 5 * sc or 0) + lw + B.cfg.look_gap * sc;
                local entry = at + (B.cfg.look_right and vw or cw) + 8 * sc;
                local box = { h = h, sc = sc, entry = entry, side = entry + ex, shade = shade,
                    value = function (w) imgui.SameLine(at + (B.cfg.look_right and vw - w or 0)); end,
                    hot = function (w, tall) local x, y = vc.screen_pos(); dots[#dots + 1] = { x, y, w, tall }; end };
                for i, r in ipairs(list) do
                    if B.cfg.box_dots then
                        if dot(r, i, h) then hit = r; end
                        imgui.SameLine(0, 5 * sc);
                    end
                    imgui.TextColored(shade(B.col.label), r[1]);
                    if r.draw then
                        r.draw(box);
                    else
                        imgui.SameLine(at + (B.cfg.look_right and vw - r.w or 0));
                        imgui.TextColored(shade(r[3]), r[2]);
                    end
                end
                if hit then dismiss(hit); end
            end);
            if pushed then pcall(imgui.PopFont); end
            if not ok then error(err, 0); end
            if right_clicked() and (B.cfg.box_locked or not on_corner()) then win.open[1] = true; end
            if B.cfg.box_locked then corner, pull = nil, nil; else draw_corner(sc); end
            if not B.cfg.box_locked then                              -- (remember where it was dragged)
                local x, y = vc.xy(imgui.GetWindowPos());
                if math.abs(x - B.cfg.box_x) > 0.5 or math.abs(y - B.cfg.box_y) > 0.5 then
                    B.cfg.box_x, B.cfg.box_y = math.floor(x), math.floor(y);
                    save();
                end
            end
        end);
    end
    imgui.End();
    imgui.PopStyleVar(4);
    imgui.PopStyleColor(2);
end

-------------------------------------------------------------------------------- the menu
local PAGES = {};

local function sw(id, label, key, after)
    local v = vc.switch_row('bt_' .. id, label, B.cfg[key]);
    if v ~= nil then B.cfg[key] = v; save(); if after then after(); end end
end

PAGES.timers = function ()
    vc.title('Instance countdowns', 'the BCNM-style timer inside');
    vc.section('SHOW THE GAME\'S COUNTDOWN IN');
    sw('inst_dyna', 'Dynamis (60 minutes, plus extensions)', 'inst_Dynamis', itimer_refresh);
    sw('inst_ein', 'Einherjar chambers (30 minutes)', 'inst_Einherjar', itimer_refresh);
    sw('inst_ass', 'Assaults (30 minutes)', 'inst_Assault', itimer_refresh);
    vc.section('TIMER BOX');
    sw('box_inst', 'Also show the time left inside in the timer box', 'box_inst');
    vc.note('/itimer <minutes> sets the time left by hand, /itimer off takes the countdown away.');
end

PAGES.pops = function ()
    local P = rawget(_G, 'BT_POPS');
    if P then P.page(); else vc.title('Dynamis ???', 'pops.lua did not start: see the chat log'); end
end

PAGES.countdown = function ()
    local K = rawget(_G, 'BT_CLOCKS');
    if K then K.page_cd(); else vc.title('Countdown', 'clocks.lua did not start: see the chat log'); end
end
PAGES.stopwatch = function ()
    local K = rawget(_G, 'BT_CLOCKS');
    if K then K.page_sw(); else vc.title('Stopwatch', 'clocks.lua did not start: see the chat log'); end
end

PAGES.sounds = function ()
    vc.title('Sounds', 'the in-game Call each timer plays when it is ready or up');
    local function pick_call(id, label, n)
        vc.label_row(label, 290);
        local v = vc.slider('call_' .. id, n, 0, #B.CALLS, 1, '<call%d>', 150);
        imgui.SameLine();
        if vc.button('Hear it##hear_' .. id, nil, 70) then B.call(v or n); end
        return v;
    end
    vc.section('ALL OF THEM AT ONCE');
    B.all_call = B.all_call or 14;
    local v = pick_call('all', B.CALLS[B.all_call], B.all_call);
    if v ~= nil then
        B.all_call = v;
        for _, r in ipairs(SOUNDS) do B.cfg['call_' .. r[1]] = v; end
        save();
    end
    vc.section('EACH TIMER');
    for _, r in ipairs(SOUNDS) do
        sw('snd_' .. r[1], r[2], 'snd_' .. r[1]);
        if B.cfg['snd_' .. r[1]] then
            local n = B.cfg['call_' .. r[1]];
            v = pick_call(r[1], '    ' .. (B.CALLS[n] or '?'), n);
            if v ~= nil then B.cfg['call_' .. r[1]] = v; save(); end
        end
    end
    vc.note('Only you hear them. A timer that is turned off on the Rows page, or that you took off the box with its circle, stays quiet. Your own countdown has its sound on its page.');
end

PAGES.lockouts = function ()
    local now = os.time();
    vc.title('Lockouts', 'how long until you can go back in');
    vc.note('Dynamis starts when you leave and is corrected by the server\'s "locked out of Dynamis" line. The floor skip starts with the server\'s "Skipping floor" line. Einherjar and Assault start when you enter; their hours are LandSandBoat\'s defaults, so change them here if CatsEyeXI\'s differ.');
    for _, k in ipairs(KINDS) do
        vc.section(LOCK_LABEL[k]:upper(), nil, nil);
        sw('lock_' .. k, 'Show in the timer box', 'lock_' .. k);
        if k == 'Dynamis' then
            vc.label_row('Lockout ends', 230);
            local v = vc.seg('dyna_mode', { { false, 'Hours after leaving' }, { true, 'JP midnight' } }, B.cfg.dyna_midnight);
            if v ~= nil then B.cfg.dyna_midnight = v; save(); end
        end
        if k == 'Skip' then
            vc.note('30 minutes, as the server says when you use !skipfloor.');
        elseif k ~= 'Dynamis' or not B.cfg.dyna_midnight then
            vc.label_row('Hours', 200);
            local v = vc.slider('hours_' .. k, B.cfg['hours_' .. k], 0.5, 72, 0.5, '%.1f h', 150);
            if v ~= nil then B.cfg['hours_' .. k] = v; save(); end
        end
        local e = B.ends[k];
        local locks = k == 'Dynamis' and dyna_locks() or {};
        for _, l in ipairs(locks) do vc.stat(l[1] == '' and 'Any zone' or l[1], clock(l[2] - now) .. ' left', C.text); end
        if #locks == 0 then vc.stat('Now', (e and e > now) and (clock(e - now) .. ' left') or 'Ready', (e and e > now) and C.text or C.good); end
        if vc.button('Start now##st_' .. k, nil, 110) then start_kind(k); end
        imgui.SameLine();
        if vc.button('Clear##cl_' .. k, 'danger', 80) then B.ends[k] = nil; if k == 'Dynamis' then B.dyna = {}; end save(); end
    end
    vc.section('DAILY RESET');
    sw('jp_midnight', 'Show the time to Japanese midnight (daily reset)', 'jp_midnight');
end

-- The pages under ON SCREEN: everything about the box itself.
local function slide(label, key, lo, hi, step, fmt)
    vc.label_row(label, 220);
    local v = vc.slider(key, tonumber(B.cfg[key]) or DEFAULTS[key], lo, hi, step, fmt, 150);
    if v ~= nil then B.cfg[key] = v; save(); return true; end
    return false;
end
local function defaults(...)                                          -- (a section's reset: these settings back to how they came)
    local keys = { ... };
    return function ()
        for _, k in ipairs(keys) do B.cfg[k] = DEFAULTS[k]; end
        read_cols();
        save();
    end;
end
local function sample_row()
    local v = vc.switch_row('bt_sample', 'Show sample rows while this menu is open', sample);
    if v ~= nil then sample = v; end
end

PAGES.box = function ()
    vc.title('Box', 'the small box of timers on screen');
    vc.section('BOX');
    sw('box', 'Show the box', 'box');
    sw('box_quiet', 'Hide it while nothing is counting down', 'box_quiet');
    sample_row();
    vc.section('PLACE');
    local w, h = 1920, 1080;
    pcall(function ()
        local d = imgui.GetIO().DisplaySize;
        w, h = d.x, d.y;
    end);
    if slide('From the left', 'box_x', 0, w, 1, '%.0f') then place = true; end
    if slide('From the top', 'box_y', 0, h, 1, '%.0f') then place = true; end
    if vc.button('Bring it to the middle', nil, 180) then
        B.cfg.box_x, B.cfg.box_y, place = math.floor(w / 2 - 100), math.floor(h / 2 - 60), true;
        save();
    end
    sw('box_locked', 'Locked (clicks go through, can\'t be dragged or resized)', 'box_locked');
    vc.note('Unlocked, drag the box to move it and its corner triangle to resize it. Locked or not, the circles still work and a right-click on the box opens this menu.');
    vc.section('SIZE AND SPACING', nil, defaults('box_scale', 'look_pad', 'look_row', 'look_gap', 'look_right'));
    slide('Size of the whole box', 'box_scale', SC_MIN, SC_MAX, 0.05, '%.2f');
    slide('Around the edge', 'look_pad', 0, 30, 1, '%.0f');
    slide('Between rows', 'look_row', 0, 16, 1, '%.0f');
    slide('Between names and times', 'look_gap', 4, 80, 2, '%.0f');
    sw('look_right', 'Line the times up on the right', 'look_right');
end

local function pick(id, label, t, done)                               -- (a colour: click it to change it)
    vc.label_row(label, 30);
    local flags = bit.bor(ImGuiColorEditFlags_NoInputs or 0, ImGuiColorEditFlags_NoLabel or 0, ImGuiColorEditFlags_NoAlpha or 0);
    if imgui.ColorEdit4('##col_' .. id, t, flags) then done(t); end
end
local function pick_cols(text)                                        -- (the text's colours, or the others by id)
    for _, c in ipairs(COLS) do
        if (text == true and c[4]) or text == c[1] then
            pick(c[1], c[2], B.col[c[1]], function (t) B.cfg['col_' .. c[1]] = col_text(t); save(); end);
        end
    end
end
local all_col = { 1, 1, 1, 1 };

PAGES.text = function ()
    vc.title('Text', 'the font and its colours');
    sample_row();
    vc.section('FONT', nil, defaults('look_font', 'look_text', 'look_text_a'));
    if rawget(_G, 'vana') then
        local n = 0;
        for _, f in ipairs(FONTS) do
            if has_font(f[1]) then
                if n % 3 ~= 0 then imgui.SameLine(); end
                n = n + 1;
                if vc.button(f[2] .. '##font_' .. f[1], B.cfg.look_font == f[1] and 'primary' or nil, 130) then
                    B.cfg.look_font = f[1];
                    save();
                end
            end
        end
    else
        vc.note('Other fonts need VanaCore.');
    end
    slide('Text size', 'look_text', 0.5, 2.5, 0.05, '%.2f');
    slide('Text opacity', 'look_text_a', 0.1, 1, 0.05, '%.2f');
    local keys = {};
    for _, c in ipairs(COLS) do if c[4] then keys[#keys + 1] = 'col_' .. c[1]; end end
    vc.section('FONT COLOURS', nil, defaults(unpack(keys)));
    pick('all', 'All of them at once', all_col, function (t)
        for _, k in ipairs(keys) do B.cfg[k] = col_text(t); end
        read_cols();
        save();
    end);
    pick_cols(true);
end

PAGES.back = function ()
    vc.title('Background', 'what is behind the text');
    sample_row();
    vc.section('BACKGROUND', nil, defaults('look_bg', 'col_bg', 'look_round'));
    slide('Opacity (0 is see-through)', 'look_bg', 0, 1, 0.02, '%.2f');
    pick_cols('bg');
    slide('Corner rounding', 'look_round', 0, 16, 1, '%.0f');
    vc.section('BORDER', nil, defaults('look_border', 'col_line'));
    sw('look_border', 'Show the border', 'look_border');
    pick_cols('line');
    vc.section('CIRCLES AND TRIANGLE', nil, defaults('col_dot'));
    pick_cols('dot');
end

PAGES.rows = function ()
    vc.title('Rows', 'what the box lists, from top to bottom');
    sample_row();
    vc.section('ROWS', nil, defaults('order'));
    local list = order();
    local from, to;
    for i, g in ipairs(list) do
        vc.label_row(g[2], 170);
        if vc.button('Up##up_' .. g[1], nil, 44) then from, to = i, i - 1; end
        imgui.SameLine();
        if vc.button('Down##dn_' .. g[1], nil, 54) then from, to = i, i + 1; end
        imgui.SameLine();
        local v = vc.switch('row_' .. g[1], '', B.cfg[g[3]]);
        if v ~= nil then
            B.cfg[g[3]] = v;
            save();
            if v and rawget(_G, 'BT_CLOCKS') then BT_CLOCKS.show(g[1]); end
        end
    end
    if from and list[to] then
        list[from], list[to] = list[to], list[from];
        local ids = {};
        for i, g in ipairs(list) do ids[i] = g[1]; end
        B.cfg.order = table.concat(ids, ',');
        save();
    end
    vc.section('READY');
    sw('box_ready', 'List lockouts that are ready', 'box_ready');
    vc.section('CIRCLES');
    sw('box_dots', 'Show the circles', 'box_dots');
    vc.note('Click the circle beside a timer to take it off the box. It comes back when its next countdown starts, or when you get a time extension inside.');
    if vc.button('Show them all again', nil, 160) then
        B.gone = {};
        if rawget(_G, 'BT_POPS') then BT_POPS.show_all(); end
        if rawget(_G, 'BT_CLOCKS') then BT_CLOCKS.show_all(); end
        save();
    end
end

PAGES.about = function ()
    vc.title('About', 'instancetimer ' .. addon.version);
    vc.section('COMMANDS');
    vc.stat('/it or /itimer', 'open or close this window', nil, 230);
    vc.stat('/itimer lock dyna 10', 'Dynamis lockout: 10 hours left', nil, 230);
    vc.stat('/itimer lock ein 0', 'clear the Einherjar lockout', nil, 230);
    vc.stat('/itimer pop [name]', 'start a ??? countdown by hand', nil, 230);
    vc.stat('/itimer pop clear', 'take the ??? countdowns away', nil, 230);
    vc.stat('/itimer pop status', 'what is known of the ??? here', nil, 230);
    vc.stat('/it timer 90s', 'count down 90 seconds (5m: 5 minutes)', nil, 230);
    vc.stat('/it timer pause', 'or start, reset', nil, 230);
    vc.stat('/it watch start', 'the stopwatch: start, pause, reset', nil, 230);
    vc.stat('/itimer status', 'what the instance countdown is doing', nil, 230);
    vc.stat('/itimer 45', 'instance countdown: 45 minutes left', nil, 230);
    vc.stat('/itimer off', 'take the instance countdown away', nil, 230);
end

local PAGE_NAME = { sounds = 'Sounds', countdown = 'Countdown', stopwatch = 'Stopwatch', timers = 'Instance countdowns', pops = 'Dynamis ???', lockouts = 'Lockouts', box = 'Box', text = 'Text', back = 'Background', rows = 'Rows', about = 'About' };
local WINDOW = {
    id = 'instancetimer', title = 'Instance Timer', size = { 660, 560 }, min = { 540, 420 }, pages = PAGES,
    scaler = true,
    on_scale = function (s) B.cfg.ui_scale = s; save(); end,
    subtitle = function (page) return PAGE_NAME[page]; end,
    sidebar = function (nav)
        if nav.head('about', 'About', win.page == 'about') then win.page = 'about'; end
        nav.gap();
        nav.caption('TIMERS');
        if nav.item('Instance countdowns', win.page == 'timers') then win.page = 'timers'; end
        if nav.item('Dynamis ???', win.page == 'pops') then win.page = 'pops'; end
        if nav.item('Lockouts', win.page == 'lockouts') then win.page = 'lockouts'; end
        if nav.item('Sounds', win.page == 'sounds') then win.page = 'sounds'; end
        nav.gap();
        nav.caption('CLOCKS');
        if nav.item('Countdown', win.page == 'countdown') then win.page = 'countdown'; end
        if nav.item('Stopwatch', win.page == 'stopwatch') then win.page = 'stopwatch'; end
        nav.gap();
        nav.caption('ON SCREEN');
        if nav.item('Box', win.page == 'box') then win.page = 'box'; end
        if nav.item('Text', win.page == 'text') then win.page = 'text'; end
        if nav.item('Background', win.page == 'back') then win.page = 'back'; end
        if nav.item('Rows', win.page == 'rows') then win.page = 'rows'; end
    end,
};

-------------------------------------------------------------------------------- events
local tick = 0;
ashita.events.register('d3d_present', 'bt_timers_present', function ()
    local now = os.clock();
    if now >= tick then
        tick = now + 0.5;
        local n = who();
        if n ~= B.name then                                           -- (logged in, or another character)
            if B.dirty then save_now(); end
            B.name = n;
            watch = {};
            if n then load(); win.scale = tonumber(B.cfg.ui_scale) or 1; end
        end
        if B.dirty and now >= B.save_at then save_now(); end
        if n then vc.safe(ring_check); end
    end
    win.scale = tonumber(B.cfg.ui_scale) or 1;
    vc.window(win, WINDOW);
    draw_box();
end);

ashita.events.register('unload', 'bt_timers_unload', function ()
    if B.dirty then save_now(); end
end);

-- What the server says: "Skipping floor... This command will be locked out for 30 minutes." and
-- "You are locked out of Dynamis - Valkurm for 60 minutes." (at login, and on leaving). Players talking is skipped.
ashita.events.register('text_in', 'bt_timers_text', function (e)
    if B.name == nil then return; end
    local m = (tonumber(e.mode) or 0) % 256;
    if (m >= 1 and m <= 15) or (m >= 212 and m <= 215) then return; end
    local s = e.message or '';
    local n = s:match('Skipping floor.-locked out for (%d+) minute');
    if n then B.ends.Skip = os.time() + tonumber(n) * 60; save(); return; end
    local z;
    z, n = s:match('You are locked out of Dynamis(.-) for (%d+) minute');
    if n then B.dyna[dyna_name(z)] = os.time() + tonumber(n) * 60; save(); return; end
end);

ashita.events.register('command', 'bt_timers_cmd', function (e)
    local a = {};
    for w in (e.command or ''):gmatch('%S+') do a[#a + 1] = w:lower(); end
    if a[1] ~= '/itimer' and a[1] ~= '/it' then return; end
    if not (a[2] == nil or a[2] == 'lock') then return; end          -- (status, off and minutes are countdown.lua's)
    e.blocked = true;
    if a[2] == 'lock' then
        local k, h = SHORT[a[3] or ''], tonumber(a[4] or '');
        if k == nil or h == nil then say('Usage: /itimer lock <dyna|skip|ein|assault> <hours left>  (0 clears it)'); return; end
        local at = (h > 0) and (os.time() + math.floor(h * 3600)) or nil;
        if k == 'Dynamis' then
            if at then B.dyna[''] = at; else B.dyna = {}; end
            B.gone['dyna_'] = nil;
        else
            B.ends[k] = at;
        end
        B.gone[k] = nil;
        save();
        say(string.format('%s lockout: %s.', LOCK_LABEL[k], h > 0 and (clock(h * 3600) .. ' left') or 'cleared'));
    else
        win.open[1] = not win.open[1];
    end
end);
