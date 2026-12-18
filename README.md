# Monitor Control

A replacement for Omarchy's built-in Display widget (`omarchy.monitor`) that adds HDR. The panel starts from a copy of Omarchy's Display panel, so everything that panel does still works here: brightness for every display, text size, scale, resolution, refresh rate, mirroring, layout and rotation. When the display you're looking at can do HDR, the panel adds a section to switch HDR on and off and to set how normal apps look while it's on.

HDR in Hyprland is a few fields in a monitor rule. Without this plugin, switching it means editing `monitors.lua` and reloading. With it, it's a right-click on the bar.

![Monitor Control on the bar](docs/screenshot.png)

## The bar icon

The icon is a desktop monitor. While HDR is on, "HDR" is written inside its screen. Omarchy's Display widget uses a different monitor glyph, so you can tell the two apart on the bar.

- Left-click opens the panel.
- Scroll changes the brightness of the focused display in 5% steps and shows Omarchy's brightness OSD.
- Right-click switches HDR on or off, once setup is done.
- Hover for the monitor, HDR state and brightness.

## The panel

From top to bottom. Rows show only when they apply, the same as in Omarchy's panel.

- **Display picker.** The shown display's name, resolution and refresh rate, with one button per display when more than one is on. Each time the panel opens it starts on the focused display. When it's an HDR monitor, the HDR section below controls that monitor, so picking another HDR monitor here moves HDR control to it.
- **Brightness.** The shown display's brightness, through Omarchy's own `omarchy-brightness-display`. That covers a laptop's backlight, Apple Studio and Pro Displays, and external monitors over DDC/CI. The row is hidden for a display Omarchy can't set.
- **Text size.** One size for the whole desktop, set with `omarchy-display-text-size`. It changes the shell, GTK apps and terminals.
- **Scale.** Presets from 1x to 4x, rounded to a scale the display's mode can actually use.
- **Resolution.** Shown when the display offers more than one.
- **Refresh rate.** The rates the current resolution offers, shown when one is faster than 60 Hz.
- **Mirror or Extend.** Shown with a built-in display and an external one. Mirror copies the laptop screen to every external monitor.
- **Layout.** A map of the displays. Drag one to move it, or use the keyboard (see below). Right-click a display to rotate it.
- **HDR.** Shown when the shown display reports HDR support.
  - **Set up.** Until the one-time Hyprland setup is done, the section explains what it changes and has a **Set up** button, or says why setup can't run on this system.
  - **HDR switch.** Runs the monitor at 10-bit with Hyprland's `hdr` color management.
  - **SDR brightness** and **SDR saturation.** How normal, non-HDR windows look while HDR is on. Outside HDR the plugin keeps both at 1.0 so colors stay accurate, and the sliders are greyed out. The line under them names the values HDR will use.
  - **10-bit refresh limit.** Off by default. Some connections can't carry 10-bit color at the monitor's fastest rates, and the screen goes blank. Pick a rate here and, while HDR is on, the plugin runs the monitor no faster than that and hides the faster refresh rates.

On the HDR monitor, the refresh rate is remembered separately for SDR and HDR. Turn HDR on and the monitor goes to the last rate you picked in HDR. Turn it off and it goes back to the last SDR rate. Resolution, scale, rotation, mirroring and layout go through Omarchy's own commands, which save your choices where Omarchy keeps them, the same as with the built-in panel.

**TODO (0.4.0): how refresh rate and resolution are split between Omarchy's saved monitor settings and this plugin's settings on the HDR monitor.**

## Keyboard

The panel takes the same keys as Omarchy's Display panel.

| Key | Does |
| --- | --- |
| `j` / `k`, Down / Up | Move between rows |
| `h` / `l`, Left / Right | Move a slider by one step, walk a row of buttons, or show the next display in the picker |
| Enter, Space | Pick the highlighted scale, resolution, refresh rate, or Mirror/Extend |
| Ctrl + `h` `j` `k` `l`, Ctrl + arrows | On the layout row, place the shown display left of, below, above or right of the others |
| `r` | Open the shown display's rotate menu. `j` / `k` pick a quarter turn and Enter applies it |
| Esc | Close the rotate menu, then the panel |
| Tab, Shift+Tab | Go to the next or previous panel on the bar |

## Requirements

- Omarchy with shell plugin support. Tested on Omarchy 4.6.1.
- Hyprland 0.57 or newer with the Lua config (`~/.config/hypr/hyprland.lua` and `~/.config/hypr/monitors.lua`). The HDR section needs it. Tested on Hyprland 0.57.2.
- `jq` and `hyprctl`, which Omarchy installs.
- `ddcutil` for brightness on external monitors. Omarchy's own DDC brightness uses it, and Omarchy installs it as part of its base packages. If `ddcutil detect` as your user lists your monitor, brightness will work. Many monitors have DDC/CI as an on-screen menu option, and some ship with it off.
- An HDR-capable monitor for the HDR section. `hyprctl monitors all -j` shows `"hdr": true` under `hardwareDetails` for those. Without one, the plugin works as a plain Display widget.

## Install

```sh
omarchy plugin add https://github.com/OWNER/omarchy-monitor-control
```

### Swap it in for the Display widget

Put Monitor Control next to Omarchy's Display widget, then take the Display widget off the bar:

```sh
omarchy bar put sugan.monitor-control --after omarchy.monitor
omarchy plugin disable omarchy.monitor
```

If the Display widget isn't on your bar, put Monitor Control in a section instead:

```sh
omarchy bar put sugan.monitor-control --section right
```

To go back to Omarchy's widget:

```sh
omarchy bar put omarchy.monitor --before sugan.monitor-control
omarchy plugin disable sugan.monitor-control
```

### Set up HDR

Everything outside the HDR section works right away. The HDR section needs a one-time Hyprland setup. Open the panel and press **Set up**, or run:

```sh
~/.config/omarchy/plugins/sugan.monitor-control/hdrctl setup
```

Hyprland reloads its config whenever `monitors.lua` changes, so HDR works as soon as setup returns. If it doesn't, run `hyprctl reload`.

## What setup changes

`hdrctl setup` edits `~/.config/hypr/monitors.lua`, following a symlink to the real file. It first copies the file to `monitors.lua.bak.<unix time>` beside it. Then it adds one marked block at the top and one at the bottom. Your own rules stay between them, unchanged.

At the top, the module path is this plugin's folder on your machine:

```lua
-- >>> omarchy-monitor-control: load >>>
-- Monitor Control (Omarchy bar plugin): wrap hl.monitor before any rule below,
-- so each rule for the controlled monitor carries its HDR settings. Added by
-- `hdrctl setup`; `hdrctl unsetup` takes this and the block at the end out.
do
  local module = "/home/you/.config/omarchy/plugins/sugan.monitor-control/hypr/monitor-control.lua"
  local file = io.open(module, "r")
  if file then
    file:close()
    local ok, err = pcall(dofile, module)
    if not ok then print("monitor-control: " .. tostring(err)) end
  end
end
-- <<< omarchy-monitor-control: load <<<
```

At the bottom:

```lua
-- >>> omarchy-monitor-control: apply >>>
-- Monitor Control: send the controlled monitor's full rule once every rule
-- above has been seen.
if o and o.monitor_control then o.monitor_control.apply() end
-- <<< omarchy-monitor-control: apply <<<
```

If the plugin folder is deleted, the load block finds no file and does nothing, so Hyprland still starts.

Keep the apply block last in the file. If you add monitor rules later, put them above it.

The module wraps `hl.monitor`. Every rule your config sends for the controlled monitor gets the HDR fields added: `bitdepth`, `cm`, `sdrbrightness`, `sdrsaturation`, and the refresh rate the plugin picked for SDR or HDR. The apply block then sends the monitor's full rule once. Rules from Omarchy's monitor commands and from `hyprctl eval` go through the same wrapper, so a scale or rotation change from the panel keeps HDR on. On Apple Silicon Macs, Omarchy's `wide-gamut.lua` wraps `hl.monitor` too. This module wraps around it and passes an explicit `cm` on every rule so the two agree. That path hasn't been tested on a Mac.

If you set up HDR by hand before with a `require("hypr.hdr")` module, take out its require and apply lines. `hdrctl status` reports it as `"legacyHdrModule": true`, and the panel shows a note until it's gone.

To undo setup:

```sh
~/.config/omarchy/plugins/sugan.monitor-control/hdrctl unsetup
```

This takes both blocks out, and the blank lines setup added beside them, after making another backup. Each run of setup or unsetup leaves a `monitors.lua.bak.*` file, which you can delete once you're happy with the result.

### When setup refuses

`hdrctl setup` exits with status 2 and changes nothing when:

- there is no `~/.config/hypr/hyprland.lua`, meaning the system doesn't use the Lua config
- there is no `~/.config/hypr/monitors.lua`
- the plugin's path has characters other than letters, digits and `._/+@-`, so it can't be written into a Lua string safely
- `monitors.lua` isn't writable
- `monitors.lua` has a Monitor Control begin marker without its end marker
- `monitors.lua` ends in a `return` statement, so nothing can follow it

`hdrctl status` prints the setup state as JSON at any time and changes nothing.

## Settings

The HDR settings live in `~/.local/state/omarchy-monitor-control/settings`, or under `$XDG_STATE_HOME` if you set it. It's a plain `key=value` file with the controlled monitor, HDR on or off, the SDR values, the refresh rates remembered for SDR and HDR, and the 10-bit limit. Brightness, scale, text size, resolution, rotation, mirroring and layout aren't in it. Omarchy stores those.

`hdrctl` is the command-line side of the HDR section:

```
hdrctl state                 print settings, monitor and setup as JSON
hdrctl set KEY VALUE [...]   change settings, apply, print state
hdrctl toggle                flip HDR on/off, apply, print state
hdrctl apply                 ask Hyprland to re-apply the saved settings
hdrctl status                print whether the Hyprland side is set up
hdrctl setup                 load the module from hypr/monitors.lua
hdrctl unsetup               take it out again
```

Exit codes: 0 ok, 1 error, 2 setup refused, 3 setup needed (`apply` before setup). Errors go to stderr.

## Known limits

- HDR controls one monitor at a time. With several HDR monitors, the one shown in the picker is the one the HDR section controls.
- DDC/CI often doesn't get through docks, KVM switches and some USB-C hubs, so external brightness may be missing there. That's the same as with Omarchy's own widget.
- Some monitors lock their brightness in HDR mode.
- The Apple Silicon wide-gamut path hasn't been tested on a Mac.
- It's been tested on one machine: an NVIDIA GeForce GTX 1070 on the 580 driver, with a 4K 144 Hz DisplayPort monitor. AMD and Intel GPUs haven't been tried.
- On that machine, DisplayPort 1.4 at 4K couldn't carry 10-bit above about 98 Hz, so HDR needed the 10-bit limit set to 98. Your link may manage more or less. The limit is there for that case and is off until you set it.

## Troubleshooting

**There's no brightness row for a display.** Omarchy can't set that display's brightness. Run `omarchy brightness display --monitor <name>`, with the name from the picker. If it prints nothing, the panel can't do better. For an external monitor, turn DDC/CI on in its on-screen menu, connect it directly instead of through a dock or hub, and check that `ddcutil detect` lists it. If `ddcutil` reports permission errors, log out and back in so its udev rule applies.

**The HDR section isn't there.** It shows only for a display that reports HDR support. Pick the HDR monitor in the display picker, and check that `hyprctl monitors all -j` shows `"hdr": true` for it.

**The HDR switch does nothing.** Run `hdrctl status`. `installed` must be `true`. If `luaConfig` is `false`, the system uses the older `hyprland.conf` config, which this plugin doesn't support. If the panel says "Saved, but Hyprland didn't apply it", run `hyprctl reload` and check `hyprctl configerrors`.

**The panel says monitors.lua loads the module from another copy.** The load block points at a different folder, for example a development checkout. Press **Use this copy** or run `hdrctl setup` from the copy you want.

**Refresh rates are missing while HDR is on.** The 10-bit refresh limit hides rates above it. Set the limit to **Off**, or to a higher rate if your link carries it.

**The screen goes blank after turning HDR on.** The link can't carry 10-bit at that rate. Set a 10-bit refresh limit below the monitor's top rate, then turn HDR on again.

**Reset the HDR settings.** Delete `~/.local/state/omarchy-monitor-control/settings` and run `hdrctl apply`, or `hyprctl reload`. To remove the Hyprland side too, run `hdrctl unsetup`.

## Uninstall

Take the blocks out of `monitors.lua` first, while `hdrctl` is still there. Then put Omarchy's Display widget back and remove the plugin:

```sh
~/.config/omarchy/plugins/sugan.monitor-control/hdrctl unsetup
omarchy bar put omarchy.monitor --before sugan.monitor-control
omarchy plugin remove sugan.monitor-control
```

If you removed the plugin first, the load block does nothing on its own, but delete both marked blocks from `monitors.lua` by hand, and put the Display widget back with `omarchy bar put omarchy.monitor --section right`. The settings file in `~/.local/state/omarchy-monitor-control/` stays until you delete it.

## Development

Clone the repo into `~/.config/omarchy/plugins/sugan.monitor-control`, or symlink it there. Saving a file under the plugin folder reloads it on the bar.

```sh
tests/run.sh
omarchy plugin validate ~/.config/omarchy/plugins/sugan.monitor-control
omarchy agent look plugin ~/.config/omarchy/plugins/sugan.monitor-control
omarchy agent look plugin ~/.config/omarchy/plugins/sugan.monitor-control --set popupOpen=true
```

`tests/run.sh` runs `hdrctl` and the Lua module against stub commands in `tests/fixtures/bin`, with monitor lists in `tests/fixtures/`, so the tests don't touch your monitors or your config. `omarchy plugin validate` checks the manifest. `omarchy agent look plugin` renders the widget on a strip of bar and lists QML errors without touching the running bar.

## Credits

The display panel is based on the Display panel that ships with [Omarchy](https://github.com/omacom/omarchy), used under the MIT license. Copyright (c) David Heinemeier Hansson. The display picker, brightness, text size, scale, resolution, refresh rate, mirroring, layout, rotation, keyboard handling and OSD all come from that panel. The full notice is in [LICENSE](LICENSE).

## License

MIT. See [LICENSE](LICENSE), which also carries Omarchy's notice for the code taken from its Display panel.
