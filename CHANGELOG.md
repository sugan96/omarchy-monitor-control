# Changelog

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
