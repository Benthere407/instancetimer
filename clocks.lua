-- instancetimer: a countdown you set yourself, and a stopwatch. Each has its page in the menu (Start, Pause, Reset) and a row in
-- the timer box (menu.lua) with the same buttons and, for the countdown, a small box to type its time in. A row's circle takes it
-- off the box until it is started again.
--   /it timer 90s   /it timer 5m      set the countdown and start it (a bare number is minutes)
--   /it timer start | pause | reset
--   /it watch start | pause | reset
-- Settings are menu.lua's (the cd_ and sw_ ones). Where both stand is kept in clocks_<name>.txt, so they carry on through a reload.

local HERE = ...;
local M = rawget(_G, 'BT_TIMERS');                                    -- (menu.lua: settings, look, the box)
if M == nil then error('menu.lua is not running'); end
local cfg, vc, imgui = M.cfg, M.vc, M.imgui;
local C = vc.colors;

local MAX = 24 * 3600;                                                -- (the longest countdown)
local base = os.time() - os.clock();
local function now() return base + os.clock(); end                    -- (seconds since 1970, with fractions)

local cd = {};                                                        -- countdown: total; left when not running; ends when running; done; gone (off the box)
local sw = {};                                                        -- stopwatch: acc, the time gathered; since when running; used; gone
local S = { name = nil, tick = 0, buf = { '' }, fresh = false };              -- (fresh: a time typed since the last start, so Start uses it)

local function say(t) print('[instancetimer] ' .. t); end
local function clock(s, tenths)
    s = math.max(0, s);
    if tenths then s = math.floor(s * 10) / 10; end
    local w = math.floor(s);
    local t = w >= 3600 and string.format('%d:%02d:%02d', math.floor(w / 3600), math.floor(w % 3600 / 60), w % 60)
        or string.format('%d:%02d', math.floor(w / 60), w % 60);
    return tenths and string.format('%s.%d', t, math.floor((s - w) * 10 + 0.5)) or t;
end

-------------------------------------------------------------------------------- where they stand, per character
local function file() return HERE .. 'clocks_' .. S.name .. '.txt'; end
local function save()
    local f = S.name and io.open(file(), 'w');
    if not f then return; end
    if cd.ends or cd.left then f:write(string.format('cd=%.1f|%.1f|%.1f\n', cd.total, cd.left or 0, cd.ends or 0)); end
    if sw.used then f:write(string.format('sw=%.1f|%.1f\n', sw.acc, sw.since or 0)); end
    if cd.gone then f:write('gone=cd\n'); end
    if sw.gone then f:write('gone=sw\n'); end
    f:close();
end
local function load()
    cd, sw = {}, { acc = 0 };
    S.fresh = false;
    S.buf[1] = string.format('%g', cfg.cd_amount);
    local f = io.open(file(), 'r');
    if f == nil then return; end
    local gone = {};
    for line in f:lines() do
        local g = line:match('^gone=(%w+)$');
        if g then gone[g] = true; end
        local t, l, e = line:match('^cd=([%d.]+)|([%d.]+)|([%d.]+)$');
        if t then
            cd.total, l, e = tonumber(t), tonumber(l), tonumber(e);
            if e > now() then cd.ends = e; elseif e == 0 and l > 0 then cd.left = l; else cd = {}; end   -- (one that ran out while away is over)
        end
        local a, s = line:match('^sw=([%d.]+)|([%d.]+)$');
        if a then sw = { acc = tonumber(a), since = tonumber(s) > 0 and tonumber(s) or nil, used = true }; end
    end
    cd.gone, sw.gone = gone.cd, gone.sw;
    f:close();
end

-------------------------------------------------------------------------------- the countdown
local function entered()                                              -- (the seconds typed in the menu, or nil)
    local n = tonumber(S.buf[1]);
    if n == nil or n <= 0 then return nil; end
    return math.max(1, math.min(MAX, n * (cfg.cd_minutes and 60 or 1)));
end
local function cd_left()
    if cd.ends then return math.max(0, cd.ends - now()); end
    return cd.done and 0 or cd.left or entered() or 0;
end
local function cd_start(secs)                                         -- (secs: from the top; none: from a time just typed, or carry on from a pause)
    if secs == nil and S.fresh then secs = entered(); end
    if secs == nil and cd.ends then return true; end
    local left = secs or cd.left or entered();
    if left == nil then return false; end
    if secs or cd.left == nil then cd.total = left; end
    cd = { total = cd.total, ends = now() + left };
    S.fresh = false;
    save();
    return true;
end
local function cd_pause()
    if cd.ends == nil then return; end
    cd = { total = cd.total, left = math.max(0.1, cd_left()), gone = cd.gone };
    save();
end
local function cd_reset() cd = { gone = cd.gone }; S.fresh = false; save(); end
local function beep()
    pcall(function () ashita.misc.play_sound((os.getenv('WINDIR') or 'C:\\Windows') .. '\\Media\\notify.wav'); end);
end

local function finished(total)                                        -- (the countdown ran out: say so, and make the noise that was picked)
    local text = 'Countdown done (' .. clock(total) .. ').';
    if cfg.cd_call then M.call(cfg.cd_call_num, cfg.cd_chat and text or nil);
    elseif cfg.cd_chat then say(text); end
    if cfg.cd_sound then beep(); end
end

-------------------------------------------------------------------------------- the stopwatch
local function sw_time() return sw.acc + (sw.since and now() - sw.since or 0); end
local function sw_start()
    if sw.since then return; end
    sw = { acc = sw.acc, since = now(), used = true };
    save();
end
local function sw_pause()
    if sw.since == nil then return; end
    sw.acc, sw.since = sw_time(), nil;
    save();
end
local function sw_reset() sw = { acc = 0, gone = sw.gone }; save(); end

-------------------------------------------------------------------------------- for menu.lua: the box and the menu pages
BT_CLOCKS = {};
-- Their rows draw themselves from the value on: `box` has what menu.lua lays the rows out with (h the text's height, sc the box's
-- size, value(w) to go where a value w wide starts, entry and side where the time box and the buttons start, shade(col) a colour as solid as the text, hot(w, h) to call just
-- before anything that takes the mouse, so that it still does in a locked box).
local typing = false;                                                 -- (the cursor is in the box for the countdown's time)
local function entry_w(sc)                                             -- (how wide that box and its unit are: the box, both)
    local w = vc.xy(imgui.CalcTextSize('88888')) + 8 * sc;
    return w, w + 4 * sc + vc.xy(imgui.CalcTextSize('min')) + 8 * sc;
end
local function cd_entry(box)
    local w, both = entry_w(box.sc);
    imgui.PushStyleVar(ImGuiStyleVar_FramePadding, { 4 * box.sc, 0 });
    imgui.PushStyleColor(ImGuiCol_FrameBg, C.field);
    imgui.PushStyleColor(ImGuiCol_Button, C.seg);
    imgui.PushStyleColor(ImGuiCol_Text, box.shade(M.col.count));
    local ok, err = pcall(function ()
        imgui.PushItemWidth(w);
        box.hot(w, box.h);
        local was = typing;
        if imgui.InputText('##cd_box_amount', S.buf, 8) and entered() then
            cfg.cd_amount = tonumber(S.buf[1]);
            S.fresh = true;
            M.save();
        end
        typing = imgui.IsItemActive() == true;
        if was and not typing and ImGuiKey_Enter ~= nil and imgui.IsKeyPressed(ImGuiKey_Enter) then cd_start(); end
        if not typing and imgui.IsItemHovered() then imgui.SetTooltip('Type a time to count down from'); end
        imgui.PopItemWidth();
        imgui.SameLine(0, 4 * box.sc);
        box.hot(both - w, box.h);
        if imgui.Button((cfg.cd_minutes and 'min' or 'sec') .. '##cd_box_unit') then cfg.cd_minutes = not cfg.cd_minutes; S.fresh = true; M.save(); end
        if imgui.IsItemHovered() then imgui.SetTooltip('Click for ' .. (cfg.cd_minutes and 'seconds' or 'minutes')); end
    end);
    imgui.PopStyleColor(3);
    imgui.PopStyleVar(1);
    if not ok then error(err, 0); end
end
local function icon_button(box, id, kind, tip, lit)                   -- (a small button with a picture: play, pause or reset)
    local x, y = vc.screen_pos();
    local h = box.h;
    box.hot(h, h);
    local hit = imgui.InvisibleButton('##' .. id .. '_' .. kind, { h, h });
    local hov = imgui.IsItemHovered();
    pcall(function ()
        local dl, col = imgui.GetWindowDrawList(), vc.u32(box.shade(hov and C.teal or lit and M.col.count or M.col.dot));
        local cy, a = y + h / 2, h * 0.32;
        if kind == 'play' then
            dl:AddTriangleFilled({ x + h * 0.25, cy - a }, { x + h * 0.82, cy }, { x + h * 0.25, cy + a }, col);
        elseif kind == 'pause' then
            dl:AddRectFilled({ x + h * 0.24, cy - a }, { x + h * 0.42, cy + a }, col, 0);
            dl:AddRectFilled({ x + h * 0.58, cy - a }, { x + h * 0.76, cy + a }, col, 0);
        else
            vc.icon(dl, 'reset', x + h * 0.1, cy, h * 0.8, col);
        end
    end);
    if hov then imgui.SetTooltip(tip); end
    return hit;
end
local function control_row(id, r, st)                                 -- (st: running, paused, idle, start, pause, reset)
    r.width = function (sc)
        return math.max((vc.xy(imgui.CalcTextSize('88:88'))), (vc.xy(imgui.CalcTextSize(r[2]))));
    end;
    if id == 'cd' then r.extra = function (sc) return select(2, entry_w(sc)) + 8 * sc; end; end
    r.draw = function (box)
        box.value((vc.xy(imgui.CalcTextSize(r[2]))));
        imgui.TextColored(box.shade(r[3]), r[2]);
        if id == 'cd' then
            imgui.SameLine(box.entry);
            cd_entry(box);
        end
        imgui.SameLine(box.side);
        if icon_button(box, id, 'play', st.fresh and 'Start with the new time' or st.paused and 'Resume' or 'Start', st.fresh or not st.running) then st.start(); end
        imgui.SameLine(0, 3 * box.sc);
        if icon_button(box, id, 'pause', 'Pause', st.running) then st.pause(); end
        imgui.SameLine(0, 3 * box.sc);
        if icon_button(box, id, 'reset', 'Reset', not st.idle) then st.reset(); end
    end;
    return r;
end
local function cd_row()                                               -- (as the box wants it: label, text, colour, id, counting)
    if not cfg.cd_box or cd.gone then return nil; end
    local idle = not (cd.ends or cd.left or cd.done);
    local col, text = M.col.count, clock(math.ceil(cd_left()));
    if cd.done then text, col = 'Done', M.col.ready;
    elseif cd.left or idle then col = M.col.label;
    elseif cd.ends and cd_left() <= 10 then col = M.col.warn; end
    return control_row('cd', { 'Countdown', text, col, 'cd', not idle, dismiss = function () cd.gone = true; typing = false; save(); end },
        { running = cd.ends ~= nil, paused = cd.left ~= nil, idle = idle, fresh = S.fresh, start = cd_start, pause = cd_pause, reset = cd_reset });
end
local function sw_row()
    if not cfg.sw_box or sw.gone then return nil; end
    return control_row('sw', { 'Stopwatch', clock(sw_time()), sw.since and M.col.count or M.col.label, 'sw', sw.used == true,
        dismiss = function () sw.gone = true; save(); end },
        { running = sw.since ~= nil, paused = sw.used and sw.since == nil, idle = not sw.used, start = sw_start, pause = sw_pause, reset = sw_reset });
end
function BT_CLOCKS.typing() return typing; end
function BT_CLOCKS.show(id)                                           -- (back on the box after its circle was clicked)
    if id == 'cd' then cd.gone = nil; elseif id == 'sw' then sw.gone = nil; end
    save();
end
function BT_CLOCKS.rows(id) return { id == 'cd' and cd_row() or id == 'sw' and sw_row() or nil }; end
function BT_CLOCKS.show_all() cd.gone, sw.gone = nil, nil; save(); end

local function toggle(label, key)
    local v = vc.switch_row('bt_' .. key, label, cfg[key]);
    if v ~= nil then
        cfg[key] = v;
        M.save();
        if v and (key == 'cd_box' or key == 'sw_box') then BT_CLOCKS.show(key:sub(1, 2)); end
    end
end
local function big(text, col)
    vc.in_font('bold', 40, function () imgui.TextColored(col, text); end);
end
local function buttons(id, running, paused, start, pause, reset)
    if vc.button((paused and 'Resume' or 'Start') .. '##' .. id .. '_start', not running and 'primary' or nil, 100) then start(); end
    imgui.SameLine();
    if vc.button('Pause##' .. id .. '_pause', running and 'primary' or nil, 100) then pause(); end
    imgui.SameLine();
    if vc.button('Reset##' .. id .. '_reset', 'danger', 100) then reset(); end
end

function BT_CLOCKS.page_cd()
    vc.title('Countdown', 'counts down from a time you set');
    vc.section('TIME');
    vc.label_row('Count down from', 230);
    pcall(imgui.PushItemWidth, vc.z(80));
    if imgui.InputText('##cd_amount', S.buf, 8) and entered() then
        cfg.cd_amount = tonumber(S.buf[1]);
        S.fresh = true;
        M.save();
    end
    pcall(imgui.PopItemWidth);
    imgui.SameLine();
    local v = vc.seg('cd_unit', { { false, 'Seconds' }, { true, 'Minutes' } }, cfg.cd_minutes);
    if v ~= nil then cfg.cd_minutes = v; S.fresh = true; M.save(); end
    if entered() == nil then vc.note('Type a number above 0, such as 90 or 2.5.'); end
    vc.section('COUNTDOWN');
    big(cd.done and 'Done' or clock(math.ceil(cd_left())), cd.done and C.good or cd.ends and C.text or C.dim);
    buttons('cd', cd.ends ~= nil and not S.fresh, cd.left ~= nil and not S.fresh, cd_start, cd_pause, cd_reset);
    if cd.ends or cd.left then vc.note('Type a new time and press Start to begin again with it.'); end
    vc.section('OPTIONS');
    toggle('Show it in the timer box', 'cd_box');
    toggle('Say in chat when it is done (only you see it)', 'cd_chat');
    vc.section('SOUND WHEN IT IS DONE');
    local kind = cfg.cd_call and 'call' or cfg.cd_sound and 'win' or 'off';
    vc.label_row('Play', 250);
    local k = vc.seg('cd_noise', { { 'off', 'Nothing' }, { 'win', 'Windows sound' }, { 'call', 'In-game Call' } }, kind);
    if k ~= nil then cfg.cd_call, cfg.cd_sound = k == 'call', k == 'win'; M.save(); end
    if cfg.cd_call then
        for n = 0, #M.CALLS do
            if n % 8 ~= 0 then imgui.SameLine(); end
            if vc.button(n .. '##cd_call_' .. n, n == cfg.cd_call_num and 'primary' or nil, 40) then
                cfg.cd_call_num = n;
                M.save();
                M.call(n);
            end
        end
        vc.stat('Call ' .. cfg.cd_call_num, M.CALLS[cfg.cd_call_num] or '?', nil, 80);
        vc.note('Click a number to pick it and hear it. Only you hear it, and nothing goes to party chat.');
    elseif cfg.cd_sound then
        if vc.button('Hear it##cd_hear', nil, 100) then beep(); end
    end
end

function BT_CLOCKS.page_sw()
    vc.title('Stopwatch', 'counts up until you stop it');
    vc.section('STOPWATCH');
    big(clock(sw_time(), true), sw.since and C.text or C.dim);
    buttons('sw', sw.since ~= nil, sw.used and sw.since == nil, sw_start, sw_pause, sw_reset);
    vc.section('OPTIONS');
    toggle('Show it in the timer box', 'sw_box');
end

-------------------------------------------------------------------------------- events
sw.acc = 0;
ashita.events.register('d3d_present', 'bt_clocks_tick', function ()
    if os.clock() < S.tick then return; end
    S.tick = os.clock() + 0.2;
    if M.name ~= S.name then                                          -- (logged in, or another character)
        S.name = M.name;
        if S.name then load(); else cd, sw = {}, { acc = 0 }; end
    end
    if cd.ends and now() >= cd.ends then
        local total = cd.total;
        cd = { total = total, done = true };                          -- (its row comes back to say so)
        save();
        finished(total);
    end
end);

ashita.events.register('command', 'bt_clocks_cmd', function (e)
    local cmd, which, arg = (e.command or ''):lower():match('^%s*(/%S+)%s+(%S+)%s*(%S*)');
    if (cmd ~= '/it' and cmd ~= '/itimer') or (which ~= 'timer' and which ~= 'watch') then return; end
    e.blocked = true;
    if S.name == nil then return; end
    if which == 'watch' then
        if arg == 'start' then sw_start(); elseif arg == 'pause' then sw_pause(); elseif arg == 'reset' then sw_reset();
        else say('Usage: /it watch start, pause or reset'); return; end
        say('Stopwatch: ' .. clock(sw_time(), true) .. (sw.since and '' or ', stopped') .. '.');
        return;
    end
    local n, unit = arg:match('^(%d+%.?%d*)([sm]?)$');
    n = tonumber(n);
    if n and n > 0 then cd_start(math.max(1, math.min(MAX, n * (unit == 's' and 1 or 60))));
    elseif arg == 'start' then cd_start(); elseif arg == 'pause' then cd_pause(); elseif arg == 'reset' then cd_reset();
    else say('Usage: /it timer 90s, 5m, start, pause or reset'); return; end
    say('Countdown: ' .. clock(math.ceil(cd_left())) .. (cd.ends and '' or ', stopped') .. '.');
end);
