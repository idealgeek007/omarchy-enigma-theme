# Enigma — Omarchy theme

A dark, Nothing-style dotted theme for Omarchy: charcoal surfaces, soft grey
text, one signal red (`#d71921`), dot-matrix numbers and headings. It comes with
a full collection of matching bar widgets.

![preview](preview.png)

## Install

One command, everything included:

```bash
omarchy theme install https://github.com/idealgeek007/omarchy-enigma-theme && ~/.config/omarchy/themes/enigma/extras/install.sh
```

The first half gives you colours, wallpapers, icons and the shell styling
(menus, launcher, notifications, lock screen). Omarchy won't let a theme
installed from git ship code, so the second half installs the rest. It backs
up anything it replaces as `*.bak.<timestamp>` and is safe to re-run.

## What the extras add

| Extra | What you get |
|---|---|
| `plugins/enigma.menu` | Menu with a dot-matrix title, depth dots (current level in red) and a red icon on the selected row |
| `plugins/enigma.osd` `.notifications` `.lock` | Volume/brightness pop-up as a dot row; notifications with dotted titles, a draining dot countdown and a red dot for urgent ones; lock screen with a big dot-matrix clock |
| `plugins/enigma.indicators` | Red privacy dots by the clock while the mic, camera or a screen recording is active |
| `plugins/enigma.dock` `.clipboard` `.emojis` | App launcher, clipboard and emoji pickers with the menu's dotted title |
| `sounds/` | Original synthesized UI sounds (notification, urgent, volume tick, screenshot); `touch ~/.config/omarchy/enigma-sounds-off` to mute them |
| `plugins/enigma.clock` | Dot-matrix bar clock; calendar with dotted date, red "today" disc, year as a dot bar |
| `plugins/enigma.workspaces` | Workspace dots: red pill = focused, white = occupied, dim = empty |
| `plugins/enigma.system-stats` | CPU / RAM: dim labels, dotted values, red past 85% |
| `plugins/enigma.usage` | What is using the machine: CPU history and RAM as dot grids, storage as a treemap; red marks the biggest user |
| `plugins/enigma.disk-space` | Free disk space, with a card per disk |
| `plugins/enigma.running-apps` | Running apps with their memory use; close or kill them |
| `plugins/enigma.ports` `.docker` | Ports your dev servers listen on; Docker containers with start and stop (added to the bar only if Docker is installed) |
| `plugins/enigma.lid-awake` | Keep the laptop running with the lid closed (laptops only) |
| `plugins/enigma.monitor` | Brightness, scaling and display controls. The HDMI TV slider needs [wl-gammarelay-rs](https://github.com/MaxVerevkin/wl-gammarelay-rs) |
| `plugins/enigma.network` `.bluetooth` `.audio` `.power` `.weather` | The Wi‑Fi, Bluetooth, sound, power and weather panels with dotted numbers and headings, dot-style level indicators |
| `hypr/enigma.lua` | Soft pop-in animations, red→white borders, 12px rounded panels (only while Enigma is active; keeps windows square under the no-gaps toggle) |
| `fish/` | One-line prompt `▍dir  branch*  ⟢` (red on failure) and syntax colours read from the active theme |
| `fastfetch/` | Red logo and keys, dot bullets |
| `hooks/code-oss-theme.hook` | Syncs the theme into Code - OSS (Arch's `code`), which Omarchy skips |
| `fonts/Doto-ExtraBold.ttf` | Dot-matrix font, [Doto](https://github.com/oliverlalan/Doto), SIL OFL 1.1 |

## Wallpaper

`wallpapers/enigma-glyph.mp4`: a 24 s loop of a dot ring with one red light orbiting it, for video wallpaper players (mpvpaper etc.). A still of it is in `backgrounds/`.

## Credits

Wallpapers adapted (inverted to dark) from [EnsixD/Panacea](https://github.com/EnsixD/Panacea), MIT.
Doto font © The Doto Project Authors, SIL OFL 1.1.
