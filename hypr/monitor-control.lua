-- HDR for one monitor, switched from the sugan.hdr bar widget.
--
-- The widget writes ~/.local/state/sugan-hdr/settings (key=value lines) and
-- then runs `hyprctl eval 'o.sugan_hdr.apply()'`; this module turns that file
-- into monitor rule fields. Nothing here writes the file.
--
-- A Hyprland monitor rule replaces the one before it whole: a rule without
-- scale puts the monitor back to scale 1, and one without cm puts it back on
-- sRGB. So hl.monitor is wrapped, the way Omarchy's wide-gamut.lua does it:
-- every rule for the HDR monitor (from hypr/monitors.lua, the display panel,
-- or Omarchy's own commands) gets the HDR fields added, and apply() rebuilds
-- the monitor's full rule from the rules seen so far instead of sending a
-- partial one.
--
-- Load it at the top of hypr/monitors.lua and call apply() at the bottom.

local paths = require("default.hypr.paths")

local STATE_FILE = paths.state_home .. "/sugan-hdr/settings"

local DEFAULTS = {
  output = "",          -- description prefix of the HDR monitor
  enabled = "0",        -- 1 = HDR (10-bit, cm = "hdr"); 0 = SDR
  auto_hdr = "0",       -- 1 = switch to HDR for fullscreen HDR content
  sdrbrightness = "1.0",
  sdrsaturation = "1.0",
  mode = "",            -- pinned mode, e.g. 3840x2160@97.98; empty = config's
  hdr_max_refresh = "98",
  mode_auto = "0",      -- 1 = mode was picked by the widget to fit 10-bit
}

local M = { state_file = STATE_FILE }

-- Rules seen, by their output key ("", "DP-2", "desc:...").
local seen = {}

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

local function target(s)
  if s.output == "" then return nil end
  for _, monitor in ipairs(hl.get_monitors()) do
    local description = monitor.description or ""
    if description:sub(1, #s.output) == s.output then return monitor end
  end
  return nil
end

local function ten_bit(s)
  return s.enabled == "1" or s.auto_hdr == "1"
end

-- The HDR fields for the monitor, layered onto any rule for it.
local function add_hdr(rule, s)
  rule.bitdepth = ten_bit(s) and 10 or 8
  local hdr_on = s.enabled == "1"
  rule.cm = hdr_on and "hdr" or "srgb"
  -- Stored SDR tuning applies in HDR only; SDR stays neutral for accuracy.
  rule.sdrbrightness = hdr_on and (tonumber(s.sdrbrightness) or 1.0) or 1.0
  rule.sdrsaturation = hdr_on and (tonumber(s.sdrsaturation) or 1.0) or 1.0
  if s.mode ~= "" then rule.mode = s.mode end
  return rule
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

local monitor_fn = hl.monitor
hl.monitor = function(rule)
  if type(rule) == "table" and not rule.disabled then
    local output = rule.output or ""
    seen[output] = copy(rule)

    local s = M.load()
    local monitor = target(s)
    if monitor and output ~= "" and rule_is_for(output, monitor) then
      rule = add_hdr(copy(rule), s)
    end
  end
  return monitor_fn(rule)
end

-- Rebuild the HDR monitor's rule from the general rule, then any rule naming
-- its description, then any naming its port, filling what none of them set
-- from how the monitor runs now, and send it with the HDR fields.
function M.apply(only)
  local s = M.load()
  local monitor = target(s)
  if not monitor or (only and only ~= monitor.name) then return end

  local rule = copy(seen[""])
  for output, r in pairs(seen) do
    if output:match("^desc:") and rule_is_for(output, monitor) then
      for k, v in pairs(r) do rule[k] = v end
    end
  end
  for k, v in pairs(seen[monitor.name] or {}) do rule[k] = v end

  rule.output = monitor.name
  rule.mode = rule.mode or "preferred"
  rule.position = rule.position or "auto"
  rule.scale = rule.scale or monitor.scale

  -- monitor_fn, not hl.monitor: the merged rule must not overwrite seen[].
  monitor_fn(add_hdr(rule, s))
  hl.config({ render = { cm_auto_hdr = s.auto_hdr == "1" and 1 or 0 } })
end

hl.on("monitor.added", function(monitor)
  M.apply(monitor and monitor.name)
end)

o.sugan_hdr = M

return M
