-- instancetimer: the game's own battlefield countdown (the one a BCNM shows) in Dynamis, Einherjar chambers and Assaults.
-- The server sends packet 0x075 for a BCNM; for these it sends none, so the same packet is handed to the client here and
-- the game draws its own timer. Server messages about time left ("... 10 minutes ...", "extended by ...") set it again.
--   /itimer status     what it is doing
--   /itimer <minutes>  set the time left by hand (here, now)
--   /itimer off        take the timer away
-- Which kinds get it is switched in the /itimer menu (menu.lua), which also starts each kind's lockout when a new run begins.

local HERE = ...;

local DYNAMIS, ASSAULT, EINHERJAR = 'Dynamis', 'Assault', 'Einherjar';
local ZONES = {
    [39] = DYNAMIS, [40] = DYNAMIS, [41] = DYNAMIS, [42] = DYNAMIS, [134] = DYNAMIS, [135] = DYNAMIS,
    [185] = DYNAMIS, [186] = DYNAMIS, [187] = DYNAMIS, [188] = DYNAMIS,
    [55] = ASSAULT, [56] = ASSAULT, [63] = ASSAULT, [66] = ASSAULT, [69] = ASSAULT, [77] = ASSAULT,
    [78] = EINHERJAR,
};
local MINUTES = { [DYNAMIS] = 60, [ASSAULT] = 30, [EINHERJAR] = 30 };
local EIN_GATE_X = 486;                                              -- (Hazhalm: past this, west, are the chambers; the lobby is east of it)
local VANA_EPOCH = 1009810800;                                       -- (the server's timestamps count from here, in seconds)
local MARK = 0x42;                                                   -- (in the packet's padding: ours, not the server's)

local T = {
    zone = nil,           -- the zone we last looked at
    kind = nil,           -- what is being timed there, or nil
    ends = nil,           -- os.time() when it runs out
    shown = false,        -- a timer of ours is up in the client
    server = false,       -- the server sent its own timer in this zone: leave it be
    check = os.clock() + 1,
    tick = 0,
};

local function say(t) print('[instancetimer] ' .. t); end
local function mm() return AshitaCore:GetMemoryManager(); end
local function who()
    local ok, n = pcall(function() return mm():GetParty():GetMemberName(0); end);
    return (ok and n and n ~= '') and n or nil;
end

-- (kept on disk, so a reload or a disconnect in Dynamis picks up where it was)
local function save_file() local n = who(); return n and (HERE .. 'itimer_' .. n .. '.txt') or nil; end
local function save()
    local p = save_file();
    if p == nil then return; end
    if T.ends and T.zone then
        local f = io.open(p, 'w');
        if f then f:write(string.format('%d %d\n', T.zone, T.ends)); f:close(); end
    else
        os.remove(p);
    end
end
local function saved(zone)                                           -- (the end time saved for this zone, if it has not passed)
    local p = save_file();
    local f = p and io.open(p, 'r');
    if f == nil then return nil; end
    local s = f:read('*a') or '';
    f:close();
    local z, e = s:match('(%d+)%s+(%d+)');
    z, e = tonumber(z), tonumber(e);
    if z == zone and e and e > os.time() then return e; end
    return nil;
end

-- Packet 0x075 as the server builds it (LandSandBoat GP_SERV_COMMAND_BATTLEFIELD): 4 byte header + 168.
-- 0x04 Mode, 0x08 Timestamp (seconds since the Vana'diel epoch), 0x0C Duration (seconds), 0x10 warning,
-- 0x14..0x23 the fence (none), 0x24 Flags (1 = countdown). All zero takes the timer away.
local function packet(secs)
    local p = {};
    for i = 1, 172 do p[i] = 0; end
    p[1], p[2] = 0x75, bit.lshift(172 / 4, 1);
    local function u32(o, v)
        v = math.max(0, math.floor(v));
        for i = 0, 3 do p[o + 1 + i] = bit.band(bit.rshift(v, 8 * i), 0xFF); end
    end
    if secs then
        u32(0x04, 1);
        u32(0x08, os.time() - VANA_EPOCH);
        u32(0x0C, secs);
        p[0x24 + 1] = 0x01;
    end
    p[0x27 + 1] = MARK;
    return p;
end
local function send(secs)
    pcall(function() AshitaCore:GetPacketManager():AddIncomingPacket(0x075, packet(secs)); end);
end

local function on() local B = rawget(_G, 'BT_TIMERS'); return B == nil or B.inst_on(T.kind); end   -- (switched on in the /itimer menu)
local function entered(kind) local B = rawget(_G, 'BT_TIMERS'); if B then B.entered(kind, T.zone); end end  -- (a new run: its lockout starts)

local function show()                                                -- (the client's timer from what we know now)
    if T.server or T.ends == nil or not on() then return; end
    local left = T.ends - os.time();
    if left <= 0 then return; end
    send(left);
    T.shown = true;
end
local function hide()
    if T.shown then send(nil); end
    T.shown = false;
end
local function start(secs)
    T.ends = os.time() + secs;
    save();
    show();
end
local function stop()
    hide();
    T.ends = nil;
    save();
end

local function in_chamber()
    local x = nil;
    pcall(function()
        local idx = mm():GetParty():GetMemberTargetIndex(0) or 0;
        if idx ~= 0 then x = mm():GetEntity():GetLocalPositionX(idx); end
    end);
    return x ~= nil and x ~= 0 and x < EIN_GATE_X;
end

-- (a new zone, or the addon just loaded: what is there to time?)
local function arrive(zone)
    local was = T.zone;
    if T.kind == DYNAMIS and ZONES[zone] ~= DYNAMIS then                -- (out of Dynamis: its lockout starts)
        local B = rawget(_G, 'BT_TIMERS'); if B then B.left(DYNAMIS, was); end
    end
    T.zone, T.kind = zone, ZONES[zone];
    if T.kind == nil then
        if T.ends then T.ends = nil; save(); end
        return;
    end
    if T.kind == EINHERJAR then                                      -- (the lobby: nothing yet; the chamber starts it)
        T.ends = nil;
        return;
    end
    local e = saved(zone);
    if T.kind == DYNAMIS and e then                                  -- (back after a disconnect or a reload: carry on)
        T.ends = e;
        show();
    elseif T.kind == ASSAULT and e and was == nil then               -- (a reload or a login in the middle of it, not a new one)
        T.ends = e;
        show();
    else
        start(MINUTES[T.kind] * 60);
        entered(T.kind);
    end
end

BT_ITIMER = { T = T, show = show, hide = hide };                     -- (for the /itimer menu and the timer box)

ashita.events.register('packet_in', 'bt_itimer_in', function(e)
    if e.id == 0x00A then                                            -- (zoning: ours goes with the old zone, the new one is looked at once it settles)
        if T.shown then send(nil); T.shown = false; end
        T.server, T.check = false, os.clock() + 6;
    elseif e.id == 0x075 and not e.injected then
        local d = e.data or '';
        if d:byte(0x27 + 1) ~= MARK and (d:byte(0x24 + 1) or 0) % 2 == 1 then
            T.server, T.shown = true, false;                         -- (the server's own timer here: it knows best)
        end
    end
end);

-- What the server says about time. "extended by N minutes" adds, "reduced by N minutes" takes off (Nyzul's gears);
-- "Time remaining: N minutes", "You have N minutes ... remaining" / "to complete this mission", "expelled in N" set it.
-- Not the time left: a knocked-out party warning, battlefield records and clear times, Unity's "appear in the next 5 minutes".
local NOT_TIME = { 'incapacitat', 'fallen', 'defeat', 'revive', 'raise', 'knocked', 'unconscious', ' if ', 'record',
                   'clear time', 'appear', 'locked out' };
local IS_TIME = { 'remain', 'expel', 'to complete' };
ashita.events.register('text_in', 'bt_itimer_text', function(e)
    if T.kind == nil or T.server or (T.ends == nil and T.kind ~= DYNAMIS) then return; end
    local m = (tonumber(e.mode) or 0) % 256;
    if (m >= 1 and m <= 15) or (m >= 212 and m <= 215) then return; end   -- (players talking: say, shout, tell, party, linkshells, emotes)
    local s = (e.message or ''):lower();
    local n, unit = s:match('(%d+)%s*(minute)');
    if n == nil then n, unit = s:match('(%d+)%s*(second)'); end
    n = tonumber(n);
    if n == nil then return; end
    for _, w in ipairs(NOT_TIME) do if s:find(w, 1, true) then return; end end
    local secs = (unit == 'minute') and n * 60 or n;
    if s:find('extend', 1, true) then                                 -- ("Your stay in Dynamis has been extended by 10 minutes.")
        T.ends = (T.ends or os.time()) + secs;
        local B = rawget(_G, 'BT_TIMERS'); if B then B.extended(); end
    elseif T.ends == nil then
        return;
    elseif s:find('reduc', 1, true) then
        T.ends = T.ends - secs;
    else
        local hit = s:find('%f[%a]left%f[%A]') ~= nil;
        for _, w in ipairs(IS_TIME) do if s:find(w, 1, true) then hit = true; break; end end
        if not hit then return; end
        T.ends = os.time() + secs;
    end
    save();
    show();
end);

ashita.events.register('d3d_present', 'bt_itimer_tick', function()
    local now = os.clock();
    if now < T.tick then return; end
    T.tick = now + 0.5;
    if T.check and now >= T.check then
        local z = nil;
        pcall(function() z = mm():GetParty():GetMemberZone(0); end);
        if z and z ~= 0 and who() then
            T.check = nil;
            arrive(z);
        else
            T.check = now + 1;
        end
        return;
    end
    if T.kind == EINHERJAR then                                      -- (into a chamber: 30 minutes; back in the lobby: gone)
        local inside = in_chamber();
        if inside and T.ends == nil then
            local e = saved(T.zone);
            if e then T.ends = e; show(); else start(MINUTES[EINHERJAR] * 60); entered(EINHERJAR); end
        elseif not inside and T.ends ~= nil then
            stop();
        end
    end
    if T.ends and os.time() >= T.ends + 5 then                       -- (run out: the client's timer has ended on its own)
        T.ends, T.shown = nil, false;
        save();
    end
end);

ashita.events.register('command', 'bt_itimer_cmd', function(e)
    local cmd, arg = (e.command or ''):lower():match('^%s*(/%S+)%s*(%S*)');
    if cmd == '/it' then cmd = '/itimer'; end                         -- (the short form)
    if cmd ~= '/itimer' and cmd ~= '/btimer' then return; end
    if cmd == '/itimer' and not (arg == 'off' or arg == 'clear' or arg == 'status' or tonumber(arg)) then return; end   -- (the rest is the menu's: menu.lua)
    e.blocked = true;
    if arg == 'off' or arg == 'clear' then
        stop();
        say('Instance timer off.');
    elseif tonumber(arg) then
        T.server = false;
        start(tonumber(arg) * 60);
        say(string.format('Instance timer: %d minutes left.', tonumber(arg)));
    else
        local left = T.ends and (T.ends - os.time()) or nil;
        say(string.format('Instance timer: %s%s.', T.kind or 'not a timed zone',
            left and string.format(', %d:%02d left', math.floor(left / 60), left % 60)
            or (T.server and ', the server\'s own timer is up' or ', not running')));
    end
end);
