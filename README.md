# rexsurfer

Your build takes 40 seconds.
Your agent thinks for two minutes.
Do not watch a spinner.
Watch a runner.

rexsurfer is a plugin for [Rex](https://www.superlogical.com/rex), the terminal multiplexer.
When a program in a pane is busy, a small game opens next to it.
When the program is done, the game celebrates and closes.
You do nothing.

![Five worlds and the title card of Rail Runner](docs/worlds.png)

## Why you will like it

- **No setup with Claude Code.**
  Claude Code reports when it works.
  The game opens while Claude Code works, and closes when it is done or needs your permission.
- **It works with your build tools too.**
  Cargo and many other tools send a progress sequence, and rexsurfer sees it.
- **It plays itself.**
  You can watch, or press a key to play.
  When you stop, the autopilot plays again.
- **It does not take your keys.**
  The game opens without the focus.
  Your keys still go to your program.
- **It tells you that the work is done.**
  A "you win" finale with confetti, fireworks, or a coin fountain plays for about 4 seconds.
  When you see it, look back at your program.
- **It closes by itself.**
  No pane stays open after the work.
- **It is new each time.**
  Five worlds, five courses, a new runner, and a new finale for each run.
- **It is real pixels.**
  The game draws with the kitty graphics protocol at 30 frames a second, not with blocks of text.
- **It is gentle on the eyes.**
  No screen shake, no flashes, and a horizon that does not move.
- **It needs only Python 3.**
  The game uses only the standard library.
  There is nothing to compile and nothing to install from a package index.

![Four finales: confetti, a coin fountain, and fireworks](docs/finale.png)

## Quick start

```sh
git clone https://github.com/grahamc/rex-subway-surfer
cd rex-subway-surfer
rex do "$PWD/lua/rexsurfer-watch.lua" --all
```

Keep that tab open.
In a different tab, start Claude Code, or run this:

```sh
printf '\e]7501;state=working\e\\'; sleep 10; printf '\e]7501;state=done\e\\'
```

After 3 seconds, the game opens.
After 10 seconds, it plays its finale and closes.

For the palette actions and the options, see [Install](#install) and [Configure](#configure).

## How it works

1. A program reports that it is busy.
2. After 3 seconds, if the program is still busy and its pane is in the active tab, rexsurfer splits the pane.
   The game gets the left 40 % of the pane.
   The game does not take the focus, so your keys still go to your program.
3. The program reports that it is done, or that it needs you.
4. rexsurfer tells the game to finish.
   The game plays its finale for about 4 seconds, then exits, and its pane closes.

If you close the game pane yourself, rexsurfer does not open it again until the program stops being busy.

### What counts as busy

rexsurfer listens for two terminal escape sequences:

- **OSC 7501**, the [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status).
  A program reports `working`, `blocked`, `done`, `error`, or `idle`.
  rexsurfer opens the game for `working` and closes it for all other states.
  So the game also closes when a program stops to ask you a question.
- **OSC 9;4**, the progress sequence that many tools send.
  rexsurfer opens the game for an active or indeterminate progress bar, and closes it when the bar goes away.

[Claude Code](https://claude.com/claude-code) reports OSC 7501 by itself.
No setup is necessary: the game opens while Claude Code works, and closes when it is done or asks for permission.

#### Cargo

Cargo can send OSC 9;4, but it does so only in the terminals that it knows.
Rex is not one of them yet, so tell Cargo to send it.
Add this to `~/.cargo/config.toml`:

```toml
[term]
progress.term-integration = true
```

Or set `CARGO_TERM_PROGRESS_TERM_INTEGRATION=true` in your shell.
A build must take longer than `delay`, 3 seconds by default, before the game opens.

## Requirements

- Rex.
  Tested with Rex 1.0.1 on macOS.
- Python 3.
  The game uses only the standard library.
  Tested with Python 3.9.
- A terminal with the kitty graphics protocol for the smooth game.
  Rex has it.
  In other terminals, the game falls back to drawing with text.

## Install

Clone the repository:

```sh
git clone https://github.com/grahamc/rex-subway-surfer
cd rex-subway-surfer
```

### The automatic pane

The watcher is a Lua script that `rex do` keeps running.
Start it in a tab of its own:

```sh
rex do "$PWD/lua/rexsurfer-watch.lua" --all
```

Stop it with <kbd>Ctrl</kbd>+<kbd>C</kbd>.
The watcher finds the game in `bin/` by itself.

### The palette actions

To add the actions to the Rex command palette, link the module into your Rex configuration folder:

```sh
ln -s "$PWD/lua/rexsurfer.lua" ~/.config/rex/rexsurfer.lua
```

Then add this to `~/.config/rex/init.lua`, with the path to your clone:

```lua
require("rexsurfer").setup{
  runner = "/path/to/rex-subway-surfer/bin/rexsurfer-runner",
}
```

| Action | Name | What it does |
| --- | --- | --- |
| Surfer: Open Pane | `surfer_open` | Opens the game on the left of the focused pane. |
| Surfer: Close Panes | `surfer_close` | Closes the game panes in this session. |
| Surfer: Turn Automatic Pane On or Off | `surfer_toggle_auto` | Stops or starts the watcher from opening panes. |

You can bind the actions to keys, as with all Rex actions:

```lua
rex.bind("cmd+shift+g", "surfer_open")
```

## Try it

To see the game now, open it next to the focused pane:

```sh
rex split --split=left -- "$PWD/bin/rexsurfer-runner"
```

To see the finale, add `--finale-after 5`.

To test the watcher, make a pane report that it is busy for 10 seconds:

```sh
printf '\e]7501;state=working\e\\'; sleep 10; printf '\e]7501;state=done\e\\'
```

## Configure

Give the watcher options as `KEY=VALUE` arguments, or as JSON with `--args`:

```sh
rex do lua/rexsurfer-watch.lua --all delay=5
rex do lua/rexsurfer-watch.lua --all --args '{"apps": ["claude-code"], "ratio": 0.35}'
```

Give the same options to `setup{}` in `init.lua`.

| Option | Default | What it does |
| --- | --- | --- |
| `delay` | `3` | Seconds a program must be busy before the pane opens. |
| `ratio` | `0.4` | The part of the busy pane's width that the game gets, from 0 to 1. |
| `apps` | all | Only these programs count, by the `app` name they report, such as `["claude-code", "cargo"]`. When set, OSC 9;4 progress does not count, because it has no name. |
| `progress` | `true` | Treat OSC 9;4 progress as busy. |
| `linger` | `0` | Seconds to keep the pane after the program stops being busy. |
| `finale` | `true` | Play the finale before the pane closes. |
| `finale_timeout` | `8` | Seconds to wait for the finale before rexsurfer closes the pane. |
| `command` | the game | Another program for the pane, as a list, such as `["htop"]`. |
| `video` | none | A video file to play with mpv in place of the game. Experimental, and not tested yet. |
| `runner` | found | The path of the game. |
| `mpv` | `mpv` | The path of mpv, for `video`. |
| `label` | `rexsurfer` | The label of the game pane. |
| `require_app` | `true` | Open the pane only when a Rex app is attached to the session. |
| `state_dir` | `~/.local/state/rexsurfer` | Where the on and off switch of the palette action is kept. |
| `category` | `Surfer` | The palette category of the actions. |

## The game

Rail Runner plays itself.
Press a key to take over.
After 4 seconds without a key, the autopilot plays again.

| Key | Action |
| --- | --- |
| <kbd>←</kbd> <kbd>→</kbd>, <kbd>A</kbd> <kbd>D</kbd>, <kbd>H</kbd> <kbd>L</kbd> | Change lanes |
| <kbd>↑</kbd>, <kbd>W</kbd>, <kbd>K</kbd>, <kbd>Space</kbd> | Jump |
| <kbd>↓</kbd>, <kbd>S</kbd>, <kbd>J</kbd> | Roll |
| <kbd>P</kbd> | Pause |
| <kbd>Q</kbd> | Quit |

Jump over the striped barriers, roll under the yellow bars, and keep out of the way of the trains.

### Every run is different

Each run picks a world:

| World | `--theme` | Sky and weather |
| --- | --- | --- |
| Night City | `city` | A lit skyline, stars, and a moon. |
| Sunset Dunes | `dunes` | Dunes, a large low sun, and slow dust. |
| Snowy Peaks | `snow` | Mountains with snow caps, and slow snowfall. |
| Neon Grid | `neon` | Glowing ridges, a striped sun, and a grid floor. |
| Pine Dawn | `pines` | Two rows of pines, a rising sun, and floating specks of light. |

And a course:

| Course | `--course` | How it plays |
| --- | --- | --- |
| Classic | `classic` | A mix of everything. |
| Rush Hour | `rush` | Many more trains. |
| Gold Rush | `gold` | Many more coins, with arcs of coins over the barriers. |
| Hurdles | `hurdles` | Many more barriers and bars. |
| Chill | `chill` | Slower, with a lower top speed. |

The runner's clothes, hair, and hat change too.
The finale has a different title, subtitle, and glow each time, with confetti, fireworks, or a fountain of coins.

To repeat a run, give its seed with `--seed`.
To choose, give `--theme` or `--course`.

### Gentle on the eyes

The game avoids the things that can cause motion sickness:

- Real pixels at 30 frames a second, not blocks of text that jump.
- No screen shake and no flashes of the full screen.
- A horizon that does not move.
- Textures with low contrast that fade with distance, so the far ground does not shimmer.
- Fog that brings far objects in slowly, so they do not appear suddenly.

If the speed is too much, use `--course chill`.

### Options

| Option | What it does |
| --- | --- |
| `--seed N` | Repeat a run. |
| `--theme NAME` | Choose the world. |
| `--course NAME` | Choose the course. |
| `--mode auto\|graphics\|text` | How to draw. `auto` uses graphics when the terminal has the kitty graphics protocol. |
| `--fps N` | Frames a second. The default is 30. |
| `--finale-after SECONDS` | Play the finale and exit after this time. |

To end the game with its finale, the watcher types a private sequence into the game's pane.
In graphics mode, you can also send the game `SIGUSR1`.

## Limits

- **"Visible" means "in the active tab".**
  Rex does not tell plugins which session a Rex app shows, or if the app is in front.
  The Rex app attaches to all sessions, so `require_app` only stops the pane when no app is open.
- **The busy pane gets narrower.**
  When the game opens and closes, the busy program gets a resize and draws again.
  Most programs do this well.
- **Only local sessions.**
  The watcher sees the sessions of the Rex server that `rex do` connects to.
- **One game for each busy pane.**
  Three busy panes in one tab get three games.
- **Panes left open.**
  If the watcher stops, the game panes that it opened stay open.
  Close them with **Surfer: Close Panes** or with <kbd>Q</kbd>.
- **CPU.**
  The game uses about a quarter of one CPU core at 30 frames a second.
  Use `--fps 20` to use less.

## Development

```text
bin/rexsurfer-runner      the game
lua/rexsurfer.lua         the plugin: the palette actions and the watcher's logic
lua/rexsurfer-watch.lua   the script that rex do runs
docs/                     the images in this file
```

The game has three modes that draw nothing on the screen:

```sh
# Let the autopilot play for 10 minutes. Fails if it crashes.
bin/rexsurfer-runner --selftest 600 --seed 3 --course hurdles

# Save one frame as a PNG, here 2.5 seconds into the finale.
bin/rexsurfer-runner --snapshot frame.png --at 20 --finale 2.5 --theme snow

# Measure the time and the size of each frame.
bin/rexsurfer-runner --bench 120 --theme neon
```

The images in this file come from `--snapshot`.
