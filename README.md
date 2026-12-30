# instancetimer

An Ashita v4 addon for CatsEyeXI, running under VanaCore. It keeps your timers in one small box on screen: the time left
inside an instance, how long until you can go back in, when a Dynamis ??? is up again, and a countdown and stopwatch of your own.

## What it does

- **Time left inside**: the game's own BCNM-style countdown in Dynamis, Einherjar chambers and Assaults, and the same time in
  the box. Dynamis time extensions are added as they happen.
- **Dynamis ???**: when an NM near you is popped, by anyone, a countdown named after it shows when the ??? is back
  (3 minutes after the pop on CatsEyeXI). The menu also lists the real times it measured.
- **Lockouts**: Dynamis (each zone on its own), the Nyzul floor skip, Einherjar and the Assault tag, and the daily reset if you
  want it. The Einherjar and Assault hours can be changed in the menu.
- **Countdown**: type a time in seconds or minutes right on the box, with start, pause and reset buttons.
- **Stopwatch**: start, pause and reset, on the box too.
- **Sounds**: a timer can play one of the game's Calls when it is ready or up. Pick one for each, or turn them off.
- **Circles**: click the circle beside a timer to take it off the box. It comes back when its next countdown starts.
- **Your look**: font, text size, colors and opacity, background, spacing, and which rows show in what order. Drag the box to
  move it and its bottom right corner to resize it. Right click it to open the menu.

Settings are kept for each character, and running timers carry on through a reload.

The addon only reads what the game receives. It sends nothing to the server, and nobody else sees or hears its messages and Calls.

## Install

1. Download `instancetimer-v<version>.zip` from the latest release and unzip it into `addons/ashita` (VanaCore).
2. In game: `/addon load instancetimer ashita`

Choosing another font needs VanaCore.

## Commands

`/it` is short for `/itimer`; either works for all of these.

| Command | What it does |
|---|---|
| `/it` | Open or close the menu |
| `/it timer 90s` | Count down 90 seconds (`5m` or `5` for 5 minutes) |
| `/it timer start`, `pause`, `reset` | Your countdown |
| `/it watch start`, `pause`, `reset` | The stopwatch |
| `/it pop [name]` | Start a ??? countdown by hand |
| `/it pop clear`, `/it pop status` | Take the ??? countdowns away; what is being tracked |
| `/it lock <dyna\|skip\|ein\|assault> <hours>` | Set the time left on a lockout (0 clears it) |
| `/it 45` | Set the time left inside to 45 minutes |
| `/it off` | Take the inside countdown away |
| `/it status` | What the inside countdown is doing |

## Files

| File | What is in it |
|---|---|
| `instancetimer.lua` | Loads the rest |
| `menu.lua` | Settings, lockouts, sounds, the box and the menu |
| `countdown.lua` | The time left inside |
| `pops.lua` | The Dynamis ??? |
| `clocks.lua` | The countdown and stopwatch |
| `vcmenu.lua` | The VanaCore-style menu windows |
