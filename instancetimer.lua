--[[
instancetimer - Dynamis, Einherjar, Assault and Nyzul (floor skip too) timers for CatsEyeXI (Ashita v4, running under VanaCore).
  Inside: the game's own BCNM-style countdown (countdown.lua).
  Outside: lockouts until you can go back in, in a small box on screen (menu.lua), set up in a VanaCore-style menu.
  In Dynamis: when a ??? is back after its NM is popped (pops.lua), in the same box.
  Any time: a countdown and a stopwatch of your own (clocks.lua).
Split out of BenUI: load it on its own with /addon load instancetimer ashita
  /itimer or /it           open or close the menu (/it works for all of these)
  /itimer status           what the countdown is doing
  /itimer <minutes>        set the time left inside by hand; /itimer off takes it away
  /itimer pop [name]       start a ??? countdown by hand; /itimer pop clear takes them away
  /it timer <90s|5m|start|pause|reset>   your own countdown
  /it watch <start|pause|reset>          the stopwatch
  /itimer lock <dyna|skip|ein|assault> <hours>   set the time left on a lockout (0 clears it)
]]
addon.name    = 'instancetimer';
addon.author  = 'Claude';
addon.version = '1.8.1';
addon.desc    = 'Countdowns in Dynamis, Einherjar and Assaults, their lockouts, and the Dynamis ??? after a pop.';
addon.link    = '';

require('common');
local HERE = addon.path:gsub('[\\/]+$', '') .. '\\';

for _, part in ipairs({ 'menu.lua', 'countdown.lua', 'pops.lua', 'clocks.lua' }) do             -- (the menu first: the countdown asks it)
    local f, err = loadfile(HERE .. part);
    local ok = false;
    if f then ok, err = pcall(f, HERE); end
    if not ok then print('[instancetimer] ' .. part .. ' not started: ' .. tostring(err)); end
end
