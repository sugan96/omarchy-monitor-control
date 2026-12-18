-- HDR for one monitor, switched from the Monitor Control bar plugin
-- (sugan.monitor-control).
--
-- The plugin's hdrctl writes $XDG_STATE_HOME/omarchy-monitor-control/settings
-- (key=value lines) and then runs `hyprctl eval 'o.monitor_control.apply()'`;
-- this module turns that file into monitor rule fields. Nothing here writes
-- the file.
--
-- `hdrctl setup` loads it with dofile() from a marked block at the top of
-- hypr/monitors.lua and calls apply() from a second block at the bottom. A
-- plugin's folder is named after its id, which has a dot in it, so require()
-- can't name it as a module; dofile() also reruns it on every config load,
-- which is what Omarchy's bootstrap does for its own modules.
--
-- hl.monitor is wrapped, the way Omarchy's wide-gamut.lua does it: every rule
-- for the controlled monitor (from hypr/monitors.lua, from the Display panel's
-- saved choices in monitor-settings.lua, which load after it, or from
-- Omarchy's `omarchy hyprland monitor` commands, which go through hyprctl
-- eval) gets the HDR fields added. The rules seen are layered per output the
-- way Hyprland layers them, and apply() rebuilds the monitor's full rule from
-- them instead of sending a partial one.
--
-- The mode. The Display panel owns the resolution; hdrctl owns the refresh
-- rate at that resolution. So:
--   - The saved mode replaces a rule's mode only when both are for the same
--     resolution. A rule's resolution is its own mode's WxH, else that of the
--     rules seen for the monitor, else the one the monitor runs now. A rule
--     for another resolution (the panel just changed it, or loads a choice
--     made there) keeps its mode, so a stale saved mode never forces the old
--     resolution back; hdrctl moves its mode over on its next run.
--   - In HDR (10-bit) with a refresh limit, hdr_limit_modes names the fastest
--     mode under the limit for each resolution. A rule whose rate is over it,
--     or unknown ("preferred", no rate), runs that mode instead, whatever set
--     the resolution.
--
-- Load order on a config (re)load: Omarchy's general rule, then
-- hypr/monitors.lua (this module's load block first, its apply block last),
-- then default/hypr/monitor-settings.lua sends the panel's saved choices,
-- which come through the wrapper like any other rule. So a resolution saved in
-- the panel wins, and at that resolution the rate hdrctl saved wins.
--
-- Omarchy loads wide-gamut.lua before any monitor rule, so on an Apple Silicon
-- Mac its wrapper is already in place and this one goes around it. Every rule
-- this one passes on carries an explicit cm: "hdr" in HDR, and otherwise the cm
-- the config chose for the monitor, or the one wide-gamut would have picked
-- ("edid" there, "srgb" elsewhere). wide-gamut remembers a cm it is given for
-- a port, so leaving cm out after HDR would have it put "hdr" back.

local paths = require("default.hypr.paths")

local STATE_FILE = paths.state_home .. "/omarchy-monitor-control/settings"

local DEFAULTS = {
  output = "",          -- description prefix of the controlled monitor
  enabled = "0",        -- 1 = HDR (10-bit, cm = "hdr"); 0 = SDR
  sdrbrightness = "1.0",
  sdrsaturation = "1.0",
  mode = "",            -- mode to run, e.g. 3840x2160@97.98; empty = config's
  hdr_limit_modes = "", -- in HDR, the fastest mode under the limit per resolution
}

local M = { state_file = STATE_FILE }

-- The hl.monitor this module wraps. On a reload that keeps the Lua state, the
-- wrapper from the last load is still in place: wrap what it wrapped instead.
local previous = o.monitor_control
local monitor_fn = hl.monitor
if previous and previous.wrapper ~= nil and rawequal(hl.monitor, previous.wrapper) then
  monitor_fn = previous.base
end

-- Whether Omarchy's wide-gamut.lua is mapping sRGB to the EDID gamut: the same
-- test it makes.
local wide_gamut = false
if o.shell_succeeds and o.shell_quote then
  wide_gamut = o.shell_succeeds(o.shell_quote(paths.omarchy_path .. "/bin/omarchy-hw-aarch64-apple"))
end

-- Rules seen, by their output key ("", "DP-2", "desc:...").
local seen = {}

-- The monitor this module last sent HDR fields for, so a switch to another
-- monitor can put the first one back.
local controlled = previous and previous.controlled or nil

function M.load()
  local s = {}
  for k, v in pairs(DEFAULTS) do s[k] = v end

  local file = io.open(STATE_FILE, "r")
  if not file then return s end
  for line in file:lines() do
    local key, value = line:match("^([%w_]+)=(.*)$")
    if key and DEFAULTS[key] ~= nil then s[key] = value end
  end
  file:close()
  return s
end

local function monitor_named(name)
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.name == name then return monitor end
  end
  return nil
end

local function target(s)
  if s.output == "" then return nil end
  for _, monitor in ipairs(hl.get_monitors()) do
    local description = monitor.description or ""
    if description:sub(1, #s.output) == s.output then return monitor end
  end
  return nil
end

local function copy(t)
  local c = {}
  for k, v in pairs(t or {}) do c[k] = v end
  return c
end

local function rule_is_for(output, monitor)
  if output == monitor.name then return true end
  local prefix = output:match("^desc:(.+)$")
  return prefix ~= nil and (monitor.description or ""):sub(1, #prefix) == prefix
end

-- The monitor's rule as the config gave it: the general rule, then any rule
-- naming its description, then any naming its port.
local function merged(monitor)
  local rule = copy(seen[""])
  for output, r in pairs(seen) do
    if output:match("^desc:") and rule_is_for(output, monitor) then
      for k, v in pairs(r) do rule[k] = v end
    end
  end
  for k, v in pairs(seen[monitor.name] or {}) do rule[k] = v end
  return rule
end

-- The cm and bitdepth to use outside HDR: the config's, else the defaults.
local function sdr_fields(rule, monitor)
  local base = merged(monitor)
  local cm = rule.cm or base.cm
  if cm == nil or cm == "hdr" or cm == "hdredid" then
    cm = wide_gamut and "edid" or "srgb"
  end
  return cm, rule.bitdepth or base.bitdepth or 8
end

-- "3840x2160@97.98" -> "3840x2160", "97.98"; "2560x1440" -> "2560x1440", nil.
-- Anything else ("preferred", "highrr", nil) -> nil.
local function split_mode(mode)
  if type(mode) ~= "string" then return nil end
  local res, rate = mode:match("^(%d+x%d+)@(%d+%.?%d*)$")
  if res then return res, tonumber(rate) end
  res = mode:match("^(%d+x%d+)$")
  return res, nil
end

-- The resolution a rule for the monitor runs at: its own mode's, else that of
-- the rules seen for it, else the one it runs now.
local function rule_resolution(rule, monitor)
  local res = split_mode(rule.mode)
  if res then return res end
  if rule.mode == nil then
    res = split_mode(merged(monitor).mode)
    if res then return res end
  end
  if tonumber(monitor.width) and tonumber(monitor.height) then
    return string.format("%dx%d", monitor.width, monitor.height)
  end
  return nil
end

-- hdr_limit_modes, by resolution.
local function limit_modes(s)
  local fits = {}
  for mode in (s.hdr_limit_modes or ""):gmatch("[^,]+") do
    local res, rate = split_mode(mode)
    if res and rate then fits[res] = mode end
  end
  return fits
end

-- The mode for a rule for the controlled monitor: the saved one at the same
-- resolution, then, in HDR, held under the refresh limit.
local function fit_mode(rule, s, monitor, hdr_on)
  local res = rule_resolution(rule, monitor)
  local saved_res = split_mode(s.mode)
  if saved_res and res == saved_res then rule.mode = s.mode end

  if not hdr_on or not res then return end
  local fit = limit_modes(s)[res]
  if not fit then return end
  -- A rule without a mode keeps the one Hyprland has for the monitor: the
  -- rules seen, or, with none, the one it runs now.
  local mode = rule.mode
  if mode == nil then mode = merged(monitor).mode end
  local _, rate = split_mode(mode)
  if mode == nil then rate = tonumber(monitor.refresh_rate) end
  local _, fit_rate = split_mode(fit)
  if rate == nil or rate > fit_rate + 0.5 then rule.mode = fit end
end

-- The HDR fields for the monitor, layered onto any rule for it.
local function add_hdr(rule, s, monitor)
  local hdr_on = s.enabled == "1"
  local cm, bitdepth = sdr_fields(rule, monitor)
  rule.bitdepth = hdr_on and 10 or bitdepth
  rule.cm = hdr_on and "hdr" or cm
  -- Stored SDR tuning applies in HDR only; SDR stays neutral for accuracy.
  rule.sdrbrightness = hdr_on and (tonumber(s.sdrbrightness) or 1.0) or 1.0
  rule.sdrsaturation = hdr_on and (tonumber(s.sdrsaturation) or 1.0) or 1.0
  fit_mode(rule, s, monitor, hdr_on)
  return rule
end

-- A monitor's full rule from the config, filling what no rule set from how
-- the monitor runs now.
local function full_rule(monitor)
  local rule = merged(monitor)
  rule.output = monitor.name
  rule.mode = rule.mode or "preferred"
  rule.position = rule.position or "auto"
  rule.scale = rule.scale or monitor.scale
  return rule
end

local function wrapper(rule)
  if type(rule) == "table" and not rule.disabled then
    local output = rule.output or ""
    -- Layered onto the earlier rule for the same output, as Hyprland does:
    -- monitor-settings.lua and the panel's commands send only what changed.
    local layered = seen[output] or {}
    for k, v in pairs(rule) do layered[k] = v end
    seen[output] = layered

    local s = M.load()
    local monitor = target(s)
    if monitor and output ~= "" and rule_is_for(output, monitor) then
      rule = add_hdr(copy(rule), s, monitor)
    end
  end
  return monitor_fn(rule)
end

hl.monitor = wrapper

-- Send the controlled monitor's full rule with the HDR fields, or only when
-- it is `only`. A monitor controlled before and no longer gets its config's
-- rule back, without HDR.
function M.apply(only)
  local s = M.load()
  local monitor = target(s)

  if controlled and (not monitor or controlled ~= monitor.name) then
    local before = monitor_named(controlled)
    if before and (not only or only == before.name) then
      local rule = full_rule(before)
      rule.cm, rule.bitdepth = sdr_fields(rule, before)
      rule.sdrbrightness = rule.sdrbrightness or 1.0
      rule.sdrsaturation = rule.sdrsaturation or 1.0
      monitor_fn(rule)
    end
    controlled = nil
    M.controlled = nil
  end

  if not monitor or (only and only ~= monitor.name) then return end

  -- monitor_fn, not hl.monitor: the merged rule must not overwrite seen[].
  monitor_fn(add_hdr(full_rule(monitor), s, monitor))
  controlled = monitor.name
  M.controlled = controlled
end

hl.on("monitor.added", function(monitor)
  M.apply(monitor and monitor.name)
end)

M.base = monitor_fn
M.wrapper = wrapper
M.controlled = controlled
o.monitor_control = M

return M
