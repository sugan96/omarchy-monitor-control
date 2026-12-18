# Changelog

## 0.4.0

Monitor Control now replaces Omarchy's Display widget instead of sitting next to it. The panel starts from a copy of Omarchy's Display panel, with the HDR controls added.

### Added

- Everything from Omarchy's Display panel: the display picker, per-display brightness for laptop backlights, Apple displays and DDC monitors, text size, scale presets, resolution, refresh rate, Mirror or Extend, the layout map with drag and keyboard placement, the rotate menu, keyboard navigation and the brightness OSD.
- The HDR section appears for the shown display when it reports HDR support, and controls that monitor. Picking another HDR monitor in the display picker moves HDR control to it.
- README instructions for swapping the plugin in for `omarchy.monitor` on the bar, and back.
- A notice in LICENSE for the code taken from Omarchy's Display panel, which is MIT licensed.

### Changed

- Brightness works on every display Omarchy can set, not only on HDR monitors. It goes through Omarchy's own brightness commands.
- Resolution, scale, rotation, mirroring and layout use Omarchy's commands and saved choices. On the HDR monitor the refresh rate is still remembered separately for SDR and HDR, and the 10-bit refresh limit still applies.

### Removed

- Auto HDR in fullscreen.
- The plugin's own ddcutil code, `hdrctl brightness`, and the watch on Omarchy's brightness-key cache file. Omarchy's brightness mechanism does that job now.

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
