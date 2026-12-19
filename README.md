# Monitor Control

A replacement for Omarchy's built-in Display widget (`omarchy.monitor`) that adds HDR. The panel starts from a copy of Omarchy's Display panel, so everything that panel does still works here: brightness for every display, text size, scale, resolution, refresh rate, mirroring, layout and rotation. When the display you're looking at can do HDR, the panel adds a section to switch HDR on and off and to set how normal apps look while it's on.

HDR in Hyprland is a few fields in a monitor rule. Without this plugin, switching it means editing `monitors.lua` and reloading. With it, it's a right-click on the bar.

![The Monitor Control panel with HDR on, left, and off, right](preview.png)

## The bar icon

The icon is a desktop monitor. While HDR is on, "HDR" is written inside its screen. Omarchy's Display widget uses a different monitor glyph, so you can tell the two apart on the bar.

- Left-click opens the panel.
- Scroll changes the brightness of the focused display in 5% steps and shows Omarchy's brightness OSD.
- Right-click switches HDR on or off, once setup is done.
- Hover shows the brightness and HDR state. Hovering reads them fresh, which takes about a second with external displays because it asks them over DDC.

## The panel

Sections that don't apply to the shown display are hidden. An SDR monitor has no HDR section. From top to bottom:

- **Display picker.** The header shows the display's name, resolution and refresh rate, with one button per display when more than one is on. Each time the panel opens it starts on the focused display.
- **Brightness.** The shown display's brightness, through Omarchy's own `omarchy-monitor-state` and `omarchy-brightness-display`. That covers a laptop's backlight, Apple Studio and Pro Displays, and external monitors over DDC/CI. The row is hidden for a display Omarchy can't set. The panel reads brightness when it opens and every 5 seconds while it's open. If the HDR monitor turns out to lock its backlight while HDR is on, this slider sets the SDR brightness instead, and the separate SDR brightness slider goes away.
- **HDR.** A heading with the HDR switch on the right. The switch runs the monitor at 10-bit with Hyprland's `hdr` color management. A note and a button show up under it only when needed:
  - **Set up**, when the Hyprland side isn't installed yet. See [Set up HDR](#set-up-hdr).
  - **Use this copy**, when `monitors.lua` loads the module from another copy of the plugin.
  - "HDR is on for" another display, when that display holds HDR. Turning HDR on here turns it off there.

  Under that are the **SDR brightness** and **SDR saturation** sliders, which set how normal, non-HDR windows look while HDR is on. They show the values Hyprland runs with now. Outside HDR the plugin holds both at 1.0 so colors stay accurate, greys the sliders out, and names the saved HDR values in one line.
- **Text size.** One size for the whole desktop, set with `omarchy-display-text-size`. It changes the shell, GTK apps and terminals.
- **Scale.** Presets from 1x to 4x, rounded to a scale the display's mode can actually use.
- **Resolution.** Shown when the display offers more than one.
- **Refresh rate.** The rates the current resolution offers, shown when one is faster than 60 Hz. While HDR is on, only the rates 10-bit color can run at. Some connections can't carry 10-bit at the monitor's fastest rates. When you pick one of those in HDR and Hyprland falls back to a slower rate, the plugin remembers the rate it fell back to as the 10-bit limit and stops offering anything faster.
- **Layout.** A map of the displays. Drag one to move it, or use the keyboard (see below). Right-click a display to rotate it. With a built-in display and an external one, **Mirror** and **Extend** sit here too. Mirror copies the laptop screen to every external monitor.

### Which HDR monitor

The plugin controls HDR on one monitor at a time, and it follows the display picker. Touch an HDR control while another HDR-capable display is shown, and that display becomes the controlled one. If HDR was on elsewhere, it goes off there.

### Who owns which setting

Omarchy's Display commands (`omarchy hyprland monitor ...`) own resolution, scale, rotation and position, and save them where Omarchy keeps them. The plugin owns one thing outside HDR itself: the refresh rate of the HDR monitor, at whatever resolution it runs.

- The refresh rate is remembered separately for SDR and HDR. Turn HDR on and the monitor goes to the last rate you picked in HDR. Turn it off and it goes back to the last SDR rate.
- When the resolution changes, each remembered rate moves to the same rate, within 0.5 Hz, at the new resolution. If the new resolution doesn't have that rate, the plugin forgets it and the mode from the Resolution row runs. The panel runs `hdrctl apply` after a resolution change, so this happens right away.
- While HDR is on with a 10-bit limit known, a mode with no rate (Hyprland's `preferred`) is replaced by the fastest mode under the limit.
- If you change the HDR monitor's refresh rate somewhere else, such as Omarchy's own Display widget or `monitors.lua`, the plugin's saved rate for that resolution wins.

## Keyboard

There are no new keys. The panel takes the same keys as Omarchy's Display panel, and the HDR rows fit into them.

| Key | Does |
| --- | --- |
| `j` / `k`, Down / Up | Move between rows |
| `h` / `l`, Left / Right | Move a slider, walk a row of buttons, or show the next display in the picker. The SDR sliders move in 0.05 steps |
| Enter, Space | Pick the highlighted scale, resolution, refresh rate, or Mirror/Extend. On the HDR row, flip the switch, or press Set up or Use this copy when that's the row's button |
| Ctrl + `h` `j` `k` `l`, Ctrl + arrows | On the layout row, place the shown display left of, below, above or right of the others |
| `r` | Open the shown display's rotate menu. `j` / `k` pick a quarter turn and Enter applies it |
| Esc | Close the rotate menu, then the panel |
| Tab, Shift+Tab | Go to the next or previous panel on the bar |

The SDR sliders are rows of their own only while HDR is on. The panel opens with the keyboard on Brightness, or on HDR when the display has no brightness row, or else on Scale.

Omarchy's Display shortcut, Super+Ctrl+D, opens this panel while the plugin is enabled. The panel also answers IPC as `sugan.monitor-control`, with the Display panel's methods plus `toggleHdr`:

```sh
omarchy-shell sugan.monitor-control toggleHdr
```

### Brightness keys in HDR

Omarchy's brightness keys set the backlight, which many monitors lock in HDR. To have them follow the panel's Brightness slider while HDR is on, add this to `~/.config/hypr/bindings.lua`. Outside HDR the keys still run Omarchy's command, and without the plugin the stock bindings stay.

```lua
-- Brightness keys that also work in HDR (Monitor Control plugin).
local brightness_key = os.getenv("HOME") .. "/.config/omarchy/plugins/sugan.monitor-control/brightness-key"
local brightness_key_file = io.open(brightness_key, "r")
if brightness_key_file then
  brightness_key_file:close()
  for _, key in ipairs({
    { "XF86MonBrightnessUp", "Brightness up", "+5%" },
    { "XF86MonBrightnessDown", "Brightness down", "5%-" },
    { "SHIFT + XF86MonBrightnessUp", "Brightness maximum", "100%" },
    { "SHIFT + XF86MonBrightnessDown", "Brightness minimum", "1%" },
    { "ALT + XF86MonBrightnessUp", "Brightness up precise", "+1%" },
    { "ALT + XF86MonBrightnessDown", "Brightness down precise", "1%-" },
  }) do
    o.rebind(key[1], key[2], brightness_key .. " " .. key[3], { locked = true, repeating = true })
  end
end
```

## Requirements

- Omarchy with shell plugin support. Tested on Omarchy 4.6.1.
- Hyprland 0.57 or newer with the Lua config (`~/.config/hypr/hyprland.lua` and `~/.config/hypr/monitors.lua`). The HDR section needs it. Tested on Hyprland 0.57.2.
- `jq` and `hyprctl`, which Omarchy installs.
- `ddcutil` for brightness on external monitors. Omarchy's own DDC brightness uses it, and Omarchy installs it as part of its base packages. If `ddcutil detect` as your user lists your monitor, brightness will work. Many monitors have DDC/CI as an on-screen menu option, and some ship with it off.
- An HDR-capable monitor for the HDR section. `hyprctl monitors all -j` shows `"hdr": true` under `hardwareDetails` for those. Without one, the plugin works as a plain Display widget.

## Install

```sh
omarchy plugin add https://github.com/sugan96/omarchy-monitor-control --enable
```

The plugin is marked as a clone of Omarchy's Display widget, so enabling it swaps it in. It takes the Display widget's spot on the bar and keeps that entry's settings. If the Display widget isn't on your bar, it goes in the right section. If you added it without `--enable`, enable it now:

```sh
omarchy plugin enable sugan.monitor-control
```

If it's enabled but not on the bar, put it there:

```sh
omarchy bar put sugan.monitor-control --section right
```

To go back to Omarchy's Display widget, disable the plugin. The Display widget returns to the same spot:

```sh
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

The module wraps `hl.monitor`. Every rule your config sends for the controlled monitor gets the HDR fields added: `bitdepth`, `cm`, `sdrbrightness`, `sdrsaturation`, and the saved SDR or HDR refresh rate at the rule's resolution. While HDR is on with a 10-bit limit, a rule asking for `preferred` gets the fastest mode under the limit instead. The apply block then sends the monitor's full rule once. Rules from Omarchy's monitor commands and from `hyprctl eval` go through the same wrapper, so a scale, resolution or rotation change from the panel keeps HDR on, and a refresh rate set there for the HDR monitor gives way to the plugin's saved one. On Apple Silicon Macs, Omarchy's `wide-gamut.lua` wraps `hl.monitor` too. This module wraps around it and passes an explicit `cm` on every rule so the two agree. That path hasn't been tested on a Mac.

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

The HDR settings live in `~/.local/state/omarchy-monitor-control/settings`, or under `$XDG_STATE_HOME` if you set it. It's a plain `key=value` file with the controlled monitor, HDR on or off, the SDR values, the HDR monitor's refresh rate in use, the ones remembered for SDR and HDR, and the 10-bit limit. Brightness, scale, text size, resolution, rotation, mirroring and layout aren't in it. Omarchy stores those. A settings file from 0.3 still works. Its `auto_hdr` line is ignored and dropped the next time the plugin saves.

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

- HDR is on for one monitor at a time. With several HDR monitors, turning HDR on for one turns it off on the other.
- The 10-bit limit is one rate for every resolution of the monitor. A link that accepts a 10-bit rate but shows a blank screen can't be detected; set the limit by hand for that (see Troubleshooting).
- DDC/CI often doesn't get through docks, KVM switches and some USB-C hubs, so external brightness may be missing there. That's the same as with Omarchy's own widget.
- Many monitors lock their backlight in HDR. The Brightness slider then sets how bright Hyprland draws normal windows, which leaves HDR video as it is. Omarchy's brightness keys do nothing there until you [rebind them](#brightness-keys-in-hdr).
- The Apple Silicon wide-gamut path hasn't been tested on a Mac.
- It's been tested on one machine: an NVIDIA GeForce GTX 1070 on the 580 driver, with a 4K 144 Hz DisplayPort monitor. AMD and Intel GPUs haven't been tried.
- On that machine, the driver refused 4K 144 Hz in 10-bit over DisplayPort 1.4 and Hyprland fell back to 120 Hz, which the plugin then learned as the limit. Leaving 10-bit 98 Hz straight for 8-bit 144 Hz was also refused, so turning HDR off switches in two steps: 8-bit at the running rate first, then the SDR rate.

## Troubleshooting

**There's no brightness row for a display.** Omarchy can't set that display's brightness. The panel reads it through `omarchy-monitor-state`, the same as Omarchy's own widget, so if the Display widget shows no brightness for it either, the plugin can't do better. For an external monitor, turn DDC/CI on in its on-screen menu, connect it directly instead of through a dock or hub, and check that `ddcutil detect` lists it. If `ddcutil` reports permission errors, log out and back in so its udev rule applies.

**The HDR section isn't there.** It shows only for a display that reports HDR support. Pick the HDR monitor in the display picker, and check that `hyprctl monitors all -j` shows `"hdr": true` for it.

**The HDR switch does nothing.** Run `hdrctl status`. `installed` must be `true`. If `luaConfig` is `false`, the system uses the older `hyprland.conf` config, which this plugin doesn't support. If the panel says "Saved, but Hyprland didn't apply it", run `hyprctl reload` and check `hyprctl configerrors`.

**The refresh rate I set in Omarchy's Display widget or monitors.lua doesn't stick.** On the HDR monitor the plugin owns the refresh rate, and its saved rate for that resolution wins. Pick the rate in this panel instead.

**The panel says monitors.lua loads the module from another copy.** The load block points at a different folder, for example a development checkout. Press **Use this copy** or run `hdrctl setup` from the copy you want.

**Refresh rates are missing while HDR is on.** The plugin learned that the link refused them in 10-bit. To try again, run `hdrctl set hdr_max_refresh 0`, which forgets the limit.

**The screen goes blank after turning HDR on.** The link accepted 10-bit at that rate but can't carry it, which the plugin can't see. Turn HDR off with `hdrctl toggle` from a terminal or keybinding, set a limit below that rate with `hdrctl set hdr_max_refresh 98` (or whatever runs), then turn HDR on again.

**The Brightness slider sets SDR brightness, but my monitor can change its backlight in HDR.** The plugin remembers a lock it found, for example in another picture mode. Run `hdrctl set backlight_locked 0` and move the slider again.

**Reset the HDR settings.** Delete `~/.local/state/omarchy-monitor-control/settings` and run `hdrctl apply`, or `hyprctl reload`. To remove the Hyprland side too, run `hdrctl unsetup`.

## Uninstall

Take the blocks out of `monitors.lua` first, while `hdrctl` is still there. Then disable the plugin, which puts Omarchy's Display widget back in its spot, and remove it:

```sh
~/.config/omarchy/plugins/sugan.monitor-control/hdrctl unsetup
omarchy plugin disable sugan.monitor-control
omarchy plugin remove sugan.monitor-control
```

If you removed the plugin first, the load block does nothing on its own, but delete both marked blocks from `monitors.lua` by hand. If the Display widget didn't come back, put it on the bar with `omarchy bar put omarchy.monitor --section right`. The settings file in `~/.local/state/omarchy-monitor-control/` stays until you delete it.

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
