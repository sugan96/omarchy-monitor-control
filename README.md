# Monitor Control

A bar widget for the Omarchy shell that sets an external monitor's brightness over DDC/CI and switches Hyprland's HDR on and off. It also sets the SDR brightness and saturation Hyprland uses for normal apps while HDR is on, and the refresh rate. Omarchy's brightness keys already reach DDC monitors, and HDR is a few fields in a Hyprland monitor rule. This plugin puts both in one card on the bar, so switching HDR doesn't mean editing `monitors.lua` and reloading.

![Monitor Control on the bar](docs/screenshot.png)

## Requirements

- Omarchy with the Lua Hyprland config (`~/.config/hypr/hyprland.lua` and `~/.config/hypr/monitors.lua`) and shell plugin support. Tested on Omarchy 4.6.1 with Hyprland 0.57.2.
- `jq` and `hyprctl`, which Omarchy installs.
- `ddcutil` for the brightness slider. Omarchy installs it. The `ddcutil` package loads the `i2c-dev` module and ships a udev rule that gives the logged-in user access to the monitors' I2C buses, so no `i2c` group membership is needed. If `ddcutil detect` as your user lists your monitor, the slider will work.
- A monitor that answers DDC/CI for brightness. Many monitors have DDC/CI as an on-screen menu option, and some ship with it off.
- A monitor that Hyprland reports as HDR-capable for the HDR controls. `hyprctl monitors all -j` shows `"hdr": true` under `hardwareDetails` for those.

## Install

```sh
omarchy plugin add https://github.com/OWNER/omarchy-monitor-control --enable
```

`--enable` asks which bar section to put it in. If you added it without `--enable`, enable it now:

```sh
omarchy plugin enable sugan.monitor-control --section right
```

If it's enabled but not on the bar:

```sh
omarchy bar put sugan.monitor-control --section right
```

The brightness slider works right away. The HDR, SDR and refresh-rate controls need a one-time Hyprland setup. Open the card and press **Set up**, or run:

```sh
~/.config/omarchy/plugins/sugan.monitor-control/hdrctl setup
```

Hyprland reloads its config whenever `monitors.lua` changes, so the controls work as soon as setup returns. If they don't, run `hyprctl reload`.

## Usage

The bar shows a monitor icon, with "HDR" written inside its screen while HDR is on. Hover it for the monitor, HDR state and brightness. Scroll on it to change brightness in 5% steps. Right-click switches HDR once setup is done. Left-click opens the card.

The card, from top to bottom:

- **Header.** The monitor's connector, pixel format and refresh rate as Hyprland runs it now, such as `DP-2 · XBGR2101010 · 98 Hz`. Errors from the last change show in red below it.
- **Monitor.** Shown only when more than one HDR-capable monitor is connected, or when the one picked before is gone. Picking another monitor clears the remembered refresh rates, because those belonged to the old one.
- **Hyprland setup.** Shown until setup is done. Explains what setup will change and has the **Set up** button, or says why setup can't run here.
- **Monitor brightness.** The monitor's own backlight setting, DDC/CI VCP code 0x10, as a percentage. It applies when you let go of the slider. It follows the brightness keys and re-reads the monitor each time the card opens and when you hover the icon. If brightness can't be set, a line under the heading says why.
- **HDR.** Runs the monitor at 10-bit with Hyprland's `hdr` color management.
- **Auto HDR in fullscreen.** Sets Hyprland's `render.cm_auto_hdr`, so the monitor switches to HDR only while fullscreen HDR content is showing. The monitor stays at 10-bit while this is on, so the switch doesn't change the link.
- **SDR brightness** and **SDR saturation.** How normal, non-HDR windows look while HDR is on. The sliders show the values Hyprland runs with now. Outside HDR the plugin keeps both at 1.0 so colors stay accurate, and the sliders are greyed out; the line below them names the values HDR will use.
- **Refresh rate.** One chip per whole rate at the current resolution, from 48 Hz up, plus **Auto**, which leaves the rate to your Hyprland config. With Auto picked, the heading shows the rate the monitor runs at. The plugin remembers the last rate picked in SDR and the last one picked in HDR, and switches between them when HDR goes on or off.
- **10-bit refresh limit.** Off by default. Some connections can't carry 10-bit color at the monitor's fastest rates, and the screen goes blank. Pick a rate here and, while HDR or Auto HDR is on, the plugin runs the monitor no faster than that: it pins the fastest mode at the current resolution that fits and hides the faster refresh chips. When 10-bit goes off, it goes back to the rate you picked for SDR.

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

The module wraps `hl.monitor`. Every rule your config sends for the controlled monitor gets the HDR fields added: `bitdepth`, `cm`, `sdrbrightness`, `sdrsaturation`, and `mode` when you picked a rate. The apply block then sends the monitor's full rule once. Rules from Omarchy's monitor panel and from `hyprctl eval` go through the same wrapper. On Apple Silicon Macs, Omarchy's `wide-gamut.lua` wraps `hl.monitor` too; this module wraps around it and passes an explicit `cm` on every rule so the two agree. That path hasn't been tested on a Mac.

If you set up HDR by hand before with a `require("hypr.hdr")` module, take out its require and apply lines. `hdrctl status` reports it as `"legacyHdrModule": true`, and the card shows a note until it's gone.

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

Settings live in `~/.local/state/omarchy-monitor-control/settings`, or under `$XDG_STATE_HOME` if you set it. It's a plain `key=value` file: the controlled monitor, HDR, Auto HDR, the SDR values, the refresh rate in use, the ones remembered for SDR and HDR, and the 10-bit limit. Brightness isn't stored; it's read from the monitor. The I2C bus found for the monitor is cached under `$XDG_RUNTIME_DIR/omarchy-monitor-control/`, which is cleared at logout.

`hdrctl` is the command-line side of the card:

```
hdrctl state                 print settings, monitor and setup as JSON
hdrctl set KEY VALUE [...]   change settings, apply, print state
hdrctl toggle                flip HDR on/off, apply, print state
hdrctl apply                 ask Hyprland to re-apply the saved settings
hdrctl brightness [N|+N|-N]  read, set or step the monitor's brightness
hdrctl status                print whether the Hyprland side is set up
hdrctl setup                 load the module from hypr/monitors.lua
hdrctl unsetup               take it out again
```

Exit codes: 0 ok, 1 error, 2 setup refused, 3 setup needed (`apply` before setup). Errors go to stderr.

## Known limits

- It controls one monitor at a time. With several HDR-capable monitors you pick which one in the card.
- DDC/CI often doesn't get through docks, KVM switches and some USB-C hubs. Laptop panels don't speak DDC/CI at all; use Omarchy's brightness keys for those.
- To follow the brightness keys, the widget watches a cache file that Omarchy's `omarchy-brightness-display-ddc` writes under `$XDG_RUNTIME_DIR/omarchy-brightness-display-ddc/`. That file is internal to Omarchy. If a later Omarchy release changes it, the widget stops following the keys, but it still re-reads brightness when the card opens and when you hover the icon.
- It's been tested on one machine: an NVIDIA GeForce GTX 1070 on the 580 driver, with a 4K 144 Hz DisplayPort monitor. AMD and Intel GPUs haven't been tried.
- Some monitors lock their brightness in HDR mode. The card then shows the monitor's refusal under the slider.
- On that test setup, DisplayPort 1.4 at 4K couldn't carry 10-bit above about 98 Hz, so HDR needed the 10-bit limit set to 98. Your link may manage more or less; the limit is there for that case and is off until you set it.

## Troubleshooting

**Brightness is unavailable.** The card says why:

- "Install ddcutil…": `ddcutil` isn't on `PATH`. Install it with `omarchy pkg add ddcutil` or `sudo pacman -S ddcutil`.
- "This monitor doesn't answer DDC/CI…": `ddcutil detect` didn't find the monitor on any I2C bus, or the monitor didn't answer a brightness read. Turn DDC/CI on in the monitor's menu, connect it directly instead of through a dock or hub, and check that `ddcutil detect` lists it. If `ddcutil` reports permission errors, log out and back in so the udev rule applies.
- "The monitor is not connected.": the monitor the plugin controls isn't connected or is disabled in Hyprland.
- "The monitor didn't take the brightness change." or a message from the monitor: the write was refused. Some monitors refuse in HDR mode or with certain picture presets.

**The HDR switch isn't there or does nothing.** The HDR controls show only after setup. Run `hdrctl status`: `installed` must be `true`. If `luaConfig` is `false`, the system uses the older `hyprland.conf` config, which this plugin doesn't support. If the card says "Saved, but Hyprland didn't apply it", run `hyprctl reload` and check `hyprctl configerrors`.

**The card says monitors.lua loads the module from another copy.** The load block points at a different folder, for example a development checkout. Press **Use this copy** or run `hdrctl setup` from the copy you want.

**Refresh chips are missing while HDR is on.** The 10-bit refresh limit hides rates above it. Set the limit to **Off**, or to a higher rate if your link carries it.

**The screen goes blank after turning HDR on.** The link can't carry 10-bit at that rate. Set a 10-bit refresh limit below the monitor's top rate, then turn HDR on again.

**Reset everything.** Delete `~/.local/state/omarchy-monitor-control/settings` and run `hdrctl apply`, or `hyprctl reload`. To remove the Hyprland side too, run `hdrctl unsetup`.

## Uninstall

Take the blocks out of `monitors.lua` first, while `hdrctl` is still there:

```sh
~/.config/omarchy/plugins/sugan.monitor-control/hdrctl unsetup
omarchy plugin remove sugan.monitor-control
```

If you removed the plugin first, the load block does nothing on its own, but delete both marked blocks from `monitors.lua` by hand. The settings file in `~/.local/state/omarchy-monitor-control/` stays until you delete it.

## Development

Clone the repo into `~/.config/omarchy/plugins/sugan.monitor-control`, or symlink it there. Saving a file under the plugin folder reloads it on the bar.

```sh
tests/run.sh                                                  # tests, using stub hyprctl and ddcutil
omarchy plugin validate ~/.config/omarchy/plugins/sugan.monitor-control
omarchy agent look plugin ~/.config/omarchy/plugins/sugan.monitor-control
omarchy agent look plugin ~/.config/omarchy/plugins/sugan.monitor-control --set popupOpen=true
```

The tests run `hdrctl` against stub `hyprctl` and `ddcutil` commands in `tests/fixtures/bin`, with monitor lists in `tests/fixtures/`, so they don't touch your monitors or your config. `omarchy agent look plugin` renders the widget on a strip of bar and lists QML errors without touching the running bar.

A new setting goes in four places: `KEYS`, the defaults, `validate` and `state` in `hdrctl`; `add_hdr()` in `hypr/monitor-control.lua`; and a control in `BarWidget.qml` that calls `hdr.set(key, value)`.

## License

MIT. See [LICENSE](LICENSE).
