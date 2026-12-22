# Changelog

## 0.4.4

### Fixed

- The panel can no longer stay busy for good when Hyprland stops answering. Every `hyprctl` call hdrctl makes now has a time limit (2 seconds, `HDRCTL_HYPRCTL_TIMEOUT` to change it), its waits for a mode count wall-clock time, and the panel stops an hdrctl run that goes past 45 seconds.
- Calls made while hdrctl is busy no longer pile up. A call already waiting is not queued twice, and at most 8 wait: when the queue is full a waiting state read makes room, otherwise the new call is dropped and the panel says so.

## 0.4.3

### Changed

- SDR brightness goes down to 0.1 instead of 0.5, so in HDR the Brightness slider and the brightness keys reach 5%. On a monitor that locks its backlight this only darkens the picture: blacks stay as they are.

## 0.4.2

### Added

- `brightness-key`, for brightness keys that follow the Brightness slider in HDR. The README has the bindings.

### Fixed

- The Brightness slider works in HDR on monitors that lock their backlight there. Such a monitor accepts the change, reports success and stays where it was. The panel now checks the first change made in HDR. If the backlight didn't move, the slider sets Hyprland's SDR brightness instead, from 25% to 100% (50% is 1.0), and takes the place of the separate SDR brightness slider. The bar icon's scroll and the `brightness` IPC call follow. `hdrctl set backlight_locked 0` makes it check again.
- The SDR sliders apply while they're dragged, and stay where they're let go instead of jumping back for a moment.

## 0.4.1

### Changed

- The 10-bit refresh limit section is gone. The refresh rate row shows only rates that can be picked: every rate in SDR, and in HDR only rates up to the 10-bit limit. The plugin learns that limit itself. When a rate picked in HDR is refused and Hyprland falls back to a slower one, it tries once more, then keeps the rate it fell back to as the limit. `hdrctl set hdr_max_refresh` still sets or clears it by hand.

### Fixed

- Turning HDR off could leave the monitor at a slower rate than the saved SDR one. Leaving 10-bit for a faster 8-bit mode in one modeset was refused on an NVIDIA DisplayPort link, so the switch now goes to 8-bit at the running rate first, then to the SDR rate.
- The bar icon and the panel follow HDR changes made outside the panel, such as `hdrctl toggle` from a keybinding.
- After a change, the panel shows the refresh rate Hyprland ends up running, not the one it ran a moment before.

### Removed

- Moving settings over from the plugin's first version (`sugan.hdr`, settings in `~/.local/state/sugan-hdr`), and the warning about a hand-made `require("hypr.hdr")` setup in `monitors.lua`. `hdrctl status` no longer reports `legacyHdrModule`.

## 0.4.0

Monitor Control now replaces Omarchy's Display widget instead of sitting next to it. The panel starts from a copy of Omarchy's Display panel, with the HDR controls added.

### Added

- Everything from Omarchy's Display panel: the display picker, per-display brightness for laptop backlights, Apple displays and DDC monitors, text size, scale presets, resolution, refresh rate, Mirror or Extend, the layout map with drag and keyboard placement, the rotate menu, keyboard navigation and the brightness OSD.
- The manifest marks the plugin as a clone of `omarchy.monitor`. Enabling it takes the Display widget's spot on the bar, and disabling it puts the Display widget back. Omarchy's Display shortcut, Super+Ctrl+D, opens this panel while it's enabled.
- The HDR section sits right after Brightness, for the shown display when it reports HDR support. Its notes and buttons (Set up, Use this copy, the old `hypr.hdr` warning, and "HDR is on for" another display) show only when they apply.
- The HDR rows join the panel's keyboard navigation. Enter flips the HDR switch, and `h` / `l` move the SDR sliders in 0.05 steps.
- IPC target `sugan.monitor-control`, with the Display panel's methods plus `toggleHdr`.
- A notice in LICENSE for the code taken from Omarchy's Display panel, which is MIT licensed.

### Changed

- Brightness works on every display Omarchy can set, not only on HDR monitors. It goes through Omarchy's `omarchy-monitor-state` and `omarchy-brightness-display`. The panel re-reads it on open and every 5 seconds while open, and hovering the bar icon re-reads brightness and HDR state.
- The HDR monitor follows the display picker. Using an HDR control on another HDR-capable display makes it the controlled one, and turning HDR on there turns it off on the old one. The separate monitor-choice row is gone.
- Omarchy's commands own resolution, scale, rotation and position. The plugin owns only the HDR monitor's refresh rate, at whatever resolution it runs, and its saved rate wins over one set in Omarchy's Display widget or `monitors.lua`.
- When the resolution changes, the remembered SDR and HDR rates move to the same rate, within 0.5 Hz, at the new resolution, or are cleared if it doesn't have that rate. The panel runs `hdrctl apply` after a resolution change.
- The 10-bit refresh limit is its own section, shown once setup is done, with Off plus each rate below the fastest. HDR runs the fastest mode at or under it at the current resolution, and replaces a `preferred` mode with that one.

### Removed

- Auto HDR in fullscreen, and `autoHdr` in `hdrctl state`. An `auto_hdr` line in an old settings file is ignored and dropped on the next save.
- The plugin's own ddcutil code, `hdrctl brightness`, the `ddcutil` key in `hdrctl status`, and the watch on Omarchy's brightness-key cache file.

## 0.3.0

First public release.

- Bar icon that shows whether HDR is on. Scroll on it to change the monitor's brightness, right-click to switch HDR, left-click to open the card.
- Monitor brightness over DDC/CI with ddcutil. The slider follows Omarchy's brightness keys and re-reads the monitor when the card opens.
- HDR and Auto HDR in fullscreen switches.
- SDR brightness and saturation for HDR mode. Outside HDR they stay at 1.0, and the card names the values HDR will use.
- Refresh-rate chips for the current resolution. The last rate picked is remembered separately for SDR and HDR.
- Optional 10-bit refresh limit, off by default, for links that can't carry 10-bit color at the monitor's top rate.
- Monitor choice when more than one HDR-capable monitor is connected.
- `hdrctl setup`, `unsetup` and `status`, and a Set up button in the card. Setup adds two marked blocks to `hypr/monitors.lua` and backs the file up first.
- Wraps around Omarchy's `wide-gamut.lua` on Apple Silicon Macs instead of fighting it. Not tested on a Mac yet.
