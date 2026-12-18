-- Tests for hypr/monitor-control.lua under a mock Hyprland `hl` and Omarchy
-- `o`. Run by tests/lua_test.sh:
--
--   lua module_test.lua unit REPO STATE_HOME [WIDE_GAMUT_LUA]
--   lua module_test.lua integration REPO STATE_HOME MONITORS_LUA
--
-- Prints one "ok"/"not ok" line per test and exits 1 if any failed. Writes
-- only the settings file under STATE_HOME.

local mode, repo, state_home, extra = arg[1], arg[2], arg[3], arg[4]
assert(mode and repo and state_home, "usage: module_test.lua unit|integration REPO STATE_HOME [FILE]")

local MODULE = repo .. "/hypr/monitor-control.lua"
local SETTINGS = state_home .. "/omarchy-monitor-control/settings"
local GIGA = "GIGA-BYTE TECHNOLOGY CO. LTD. Gigabyte M32U SN0000000001"
local EXAMPLE = "Example Co HDR27 0001"

package.preload["default.hypr.paths"] = function()
  return {
    home = state_home,
    config_home = state_home .. "/config",
    state_home = state_home,
    omarchy_path = "/nonexistent-omarchy",
  }
end

-- --- Helpers ----------------------------------------------------------------

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = deepcopy(x) end
  return c
end

local function show(v)
  if type(v) ~= "table" then return type(v) == "string" and string.format("%q", v) or tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. show(v[k]) end
  return "{" .. table.concat(parts, ", ") .. "}"
end

local function deep_equal(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not deep_equal(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function eq(desc, expected, actual)
  if not deep_equal(expected, actual) then
    error(desc .. "\n      expected: " .. show(expected) .. "\n      actual:   " .. show(actual), 2)
  end
end

local function truthy(desc, v)
  if not v then error(desc, 2) end
end

local function write_settings(t)
  os.remove(SETTINGS)
  if t == nil then return end
  local f = assert(io.open(SETTINGS, "w"))
  for _, line in ipairs(t) do f:write(line, "\n") end
  f:close()
end

-- --- Mock Hyprland ----------------------------------------------------------

local env -- the current mock's recordings

-- A fresh hl and o. apple: whether omarchy-hw-aarch64-apple "succeeds".
local function mock(opts)
  opts = opts or {}
  env = {
    calls = {},     -- rules that reached Hyprland's own hl.monitor
    configs = {},   -- hl.config calls
    handlers = {},  -- hl.on handlers by event
    shell = {},     -- commands o.shell_succeeds was asked about
    monitors = opts.monitors or {
      { name = "DP-2", description = GIGA, scale = 1.6, width = 3840, height = 2160, refresh_rate = 119.91 },
      { name = "HDMI-A-1", description = EXAMPLE, scale = 1, width = 2560, height = 1440, refresh_rate = 60 },
    },
  }
  env.base = function(rule)
    env.calls[#env.calls + 1] = deepcopy(rule)
    return true
  end
  local strict = function(name)
    return function(_, key) error(name .. "." .. tostring(key) .. " is not mocked", 2) end
  end
  _G.hl = setmetatable({
    monitor = env.base,
    get_monitors = function() return deepcopy(env.monitors) end,
    on = function(event, fn) env.handlers[event] = fn end,
    config = function(t) env.configs[#env.configs + 1] = deepcopy(t) end,
  }, { __index = strict("hl") })
  _G.o = setmetatable({
    shell_quote = function(s) return "'" .. s .. "'" end,
    shell_succeeds = function(cmd)
      env.shell[#env.shell + 1] = cmd
      return opts.apple == true
    end,
  }, { __index = function(t, key)
    -- monitor_control is read before it is set; anything else is unexpected.
    if key == "monitor_control" then return nil end
    error("o." .. tostring(key) .. " is not mocked", 2)
  end })
  return env
end

local function load_module()
  local M = dofile(MODULE)
  truthy("the module sets o.monitor_control", rawequal(rawget(o, "monitor_control"), M))
  return M
end

local wide_gamut_file = extra
local function load_wide_gamut()
  local chunk = assert(loadfile(wide_gamut_file))
  chunk()
end

local function last() return env.calls[#env.calls] end

local HDR_ON = { "output=" .. GIGA, "enabled=1", "sdrbrightness=1.3", "sdrsaturation=1.2", "mode=3840x2160@97.98" }
local HDR_OFF = { "output=" .. GIGA, "enabled=0", "sdrbrightness=1.3", "sdrsaturation=1.2", "mode=" }
-- HDR with a 98 Hz limit: hdrctl's pin at 4K and its fits per resolution.
local LIMIT_MODES = "hdr_limit_modes=1920x1080@60.00,2560x1440@59.95,3840x2160@97.98"
local HDR_LIMITED = { "output=" .. GIGA, "enabled=1", "mode=3840x2160@97.98", LIMIT_MODES }

-- A monitor that runs at another resolution now (changed in the panel).
local function runs_at(width, height, rate)
  for _, m in ipairs(env.monitors) do
    if m.name == "DP-2" then m.width, m.height, m.refresh_rate = width, height, rate end
  end
end

-- --- Tests ------------------------------------------------------------------

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

test("a rule for the controlled monitor gets the HDR fields", function()
  mock()
  write_settings(HDR_ON)
  load_module()
  local rule = { output = "DP-2", mode = "preferred", position = "auto", scale = 1.6 }
  hl.monitor(rule)
  eq("sent", {
    output = "DP-2", mode = "3840x2160@97.98", position = "auto", scale = 1.6,
    cm = "hdr", bitdepth = 10, sdrbrightness = 1.3, sdrsaturation = 1.2,
  }, last())
  eq("the caller's table is not changed", { output = "DP-2", mode = "preferred", position = "auto", scale = 1.6 }, rule)
end)

test("a desc: rule for the controlled monitor gets them too", function()
  mock()
  write_settings(HDR_ON)
  load_module()
  hl.monitor({ output = "desc:GIGA-BYTE TECHNOLOGY CO. LTD. Gigabyte M32U", scale = 1.5 })
  eq("cm", "hdr", last().cm)
  eq("bitdepth", 10, last().bitdepth)
end)

test("rules for other monitors pass through untouched", function()
  mock()
  write_settings(HDR_ON)
  load_module()
  local rules = {
    { output = "HDMI-A-1", mode = "preferred", position = "auto", scale = 1 },
    { output = "", mode = "preferred", position = "auto", scale = 1.6 },
    { output = "desc:Example Co", scale = 2 },
    { output = "DP-2", disabled = true },
    { output = "desc:GIGA" .. "X", scale = 1 },
  }
  for _, r in ipairs(rules) do
    hl.monitor(deepcopy(r))
    eq("untouched: " .. r.output, r, last())
  end
  hl.monitor("not a table")
  eq("a non-table rule passes through", "not a table", last())
end)

test("outside HDR, SDR brightness and saturation are 1.0 and cm is the config's", function()
  mock()
  write_settings(HDR_OFF)
  load_module()
  hl.monitor({ output = "DP-2", scale = 1.6 })
  eq("SDR", { output = "DP-2", scale = 1.6, cm = "srgb", bitdepth = 8, sdrbrightness = 1.0, sdrsaturation = 1.0 }, last())
  hl.monitor({ output = "DP-2", cm = "dcip3", bitdepth = 10 })
  eq("the config's cm and bitdepth are kept", { "dcip3", 10 }, { last().cm, last().bitdepth })
  hl.monitor({ output = "DP-2", cm = "hdr" })
  eq("a config cm of hdr is not kept outside HDR", "srgb", last().cm)
end)

test("the general rule's cm counts as the config's", function()
  mock()
  write_settings(HDR_OFF)
  load_module()
  hl.monitor({ output = "", cm = "wide" })
  hl.monitor({ output = "DP-2" })
  eq("cm", "wide", last().cm)
end)

test("an old auto_hdr key does nothing: SDR stays 8-bit, no render config", function()
  mock()
  write_settings({ "output=" .. GIGA, "enabled=0", "auto_hdr=1", "sdrbrightness=1.3" })
  local M = load_module()
  hl.monitor({ output = "DP-2" })
  eq("fields", { 8, "srgb", 1.0 }, { last().bitdepth, last().cm, last().sdrbrightness })
  M.apply()
  eq("no hl.config call (render.cm_auto_hdr is left alone)", 0, #env.configs)
end)

test("stored SDR values apply in HDR; garbage falls back to 1.0", function()
  mock()
  write_settings({ "output=" .. GIGA, "enabled=1", "sdrbrightness=abc", "sdrsaturation=1\\0560" })
  load_module()
  hl.monitor({ output = "DP-2" })
  eq("fallbacks", { 1.0, 1.0 }, { last().sdrbrightness, last().sdrsaturation })
end)

test("apply() rebuilds the monitor's full rule from the rules seen", function()
  mock()
  write_settings(HDR_ON)
  load_module()
  hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.6 })
  hl.monitor({ output = "DP-2", position = "0x0" })
  hl.monitor({ output = "HDMI-A-1", scale = 1 })
  env.calls = {}
  o.monitor_control.apply()
  eq("one rule sent", 1, #env.calls)
  eq("full rule", {
    output = "DP-2", mode = "3840x2160@97.98", position = "0x0", scale = 1.6,
    cm = "hdr", bitdepth = 10, sdrbrightness = 1.3, sdrsaturation = 1.2,
  }, env.calls[1])

  write_settings(HDR_OFF)
  env.calls = {}
  o.monitor_control.apply()
  eq("HDR off: nothing of the HDR rule is left over", {
    output = "DP-2", mode = "preferred", position = "0x0", scale = 1.6,
    cm = "srgb", bitdepth = 8, sdrbrightness = 1.0, sdrsaturation = 1.0,
  }, env.calls[1])

end)

test("apply() with no rules seen fills from the monitor", function()
  mock()
  write_settings(HDR_OFF)
  local M = load_module()
  M.apply()
  eq("rule", {
    output = "DP-2", mode = "preferred", position = "auto", scale = 1.6,
    cm = "srgb", bitdepth = 8, sdrbrightness = 1.0, sdrsaturation = 1.0,
  }, last())
  eq("controlled", "DP-2", M.controlled)
end)

test("no settings, or a monitor not connected: nothing is changed", function()
  mock()
  write_settings(nil)
  local M = load_module()
  hl.monitor({ output = "DP-2", scale = 1 })
  eq("untouched without settings", { output = "DP-2", scale = 1 }, last())
  env.calls = {}
  M.apply()
  eq("apply sends nothing", 0, #env.calls)
  write_settings({ "output=Gone Monitor", "enabled=1" })
  hl.monitor({ output = "DP-2", scale = 1 })
  eq("untouched with the monitor gone", { output = "DP-2", scale = 1 }, last())
  write_settings({ 'output=x"]] os.exit(3) --[[', "enabled=1" })
  hl.monitor({ output = "DP-2", scale = 1 })
  eq("a Lua-quote-shaped output is only text", { output = "DP-2", scale = 1 }, last())
  write_settings({ "output=%a+.*", "enabled=1" })
  hl.monitor({ output = "DP-2", scale = 1 })
  eq("pattern characters in output are not patterns", { output = "DP-2", scale = 1 }, last())
end)

test("switching monitors puts the old one back without HDR", function()
  mock()
  write_settings(HDR_ON)
  local M = load_module()
  hl.monitor({ output = "DP-2", scale = 1.5 })
  M.apply()
  write_settings({ "output=" .. EXAMPLE, "enabled=1" })
  env.calls = {}
  M.apply()
  eq("two rules", 2, #env.calls)
  eq("old one back to SDR", { "DP-2", "srgb", 8, 1.0, 1.5 },
    { env.calls[1].output, env.calls[1].cm, env.calls[1].bitdepth, env.calls[1].sdrbrightness, env.calls[1].scale })
  eq("new one in HDR", { "HDMI-A-1", "hdr", 10 }, { env.calls[2].output, env.calls[2].cm, env.calls[2].bitdepth })
  eq("controlled", "HDMI-A-1", M.controlled)
end)

test("monitor.added applies for that monitor only", function()
  mock()
  write_settings(HDR_ON)
  load_module()
  truthy("handler registered", env.handlers["monitor.added"])
  env.handlers["monitor.added"]({ name = "HDMI-A-1" })
  eq("another monitor: nothing", 0, #env.calls)
  env.handlers["monitor.added"]({ name = "DP-2" })
  eq("the controlled one: its rule", { "DP-2", "hdr" }, { last().output, last().cm })
end)

test("loading twice does not wrap twice", function()
  mock()
  write_settings(HDR_ON)
  local first = load_module()
  first.apply()
  local second = load_module()
  truthy("the second load wraps Hyprland's own hl.monitor", rawequal(second.base, env.base))
  truthy("hl.monitor is the new wrapper", rawequal(hl.monitor, second.wrapper))
  eq("the controlled monitor is carried over", "DP-2", second.controlled)
  env.calls = {}
  hl.monitor({ output = "DP-2" })
  eq("one rule reaches Hyprland", 1, #env.calls)
  for _ = 1, 3 do load_module() end
  truthy("still one wrapper deep", rawequal(o.monitor_control.base, env.base))
end)

test("only hl.monitor, hl.get_monitors and hl.on are used", function()
  -- The strict mocks raise on anything else; this runs the paths that touch
  -- Hyprland once more in one go.
  mock({ apple = true })
  write_settings(HDR_ON)
  local M = load_module()
  hl.monitor({ output = "DP-2" })
  M.apply()
  env.handlers["monitor.added"]({ name = "DP-2" })
  eq("asked about Apple hardware once", { "'/nonexistent-omarchy/bin/omarchy-hw-aarch64-apple'" }, env.shell)
end)

-- --- Resolution and refresh rate with Omarchy's Display panel ---------------
-- The panel's commands send hl.monitor({ output, mode = "WxH@R", position,
-- scale }) through hyprctl eval, and monitor-settings.lua sends its saved
-- choices on every load. Both come through the wrapper.

local function dp2_calls()
  local dp = {}
  for _, c in ipairs(env.calls) do if c.output == "DP-2" then dp[#dp + 1] = c end end
  return dp
end

test("a panel resolution change is not undone by a saved mode at the old one", function()
  mock()
  write_settings(HDR_ON)
  local M = load_module()
  hl.monitor({ output = "DP-2", mode = "2560x1440@144", position = "auto", scale = 1.6 })
  eq("the panel's mode goes through", "2560x1440@144", last().mode)
  eq("with the HDR fields", { "hdr", 10 }, { last().cm, last().bitdepth })
  runs_at(2560, 1440, 144)
  M.apply()
  eq("apply() keeps the new resolution", "2560x1440@144", last().mode)
  hl.monitor({ output = "DP-2", position = "0x0" })
  eq("a position-only rule (the layout) gets no mode", nil, last().mode)
end)

test("at the saved mode's resolution the saved rate wins", function()
  mock()
  write_settings(HDR_ON)
  load_module()
  hl.monitor({ output = "DP-2", mode = "3840x2160@60", position = "auto", scale = 1.6 })
  eq("the panel's rate at the same resolution", "3840x2160@97.98", last().mode)
  hl.monitor({ output = "DP-2", mode = "3840x2160" })
  eq("a rule without a rate", "3840x2160@97.98", last().mode)
  hl.monitor({ output = "DP-2", mode = "preferred" })
  eq("preferred, with the monitor running that resolution", "3840x2160@97.98", last().mode)
end)

test("a rule without a mode takes the saved one only at the resolution it runs", function()
  mock()
  write_settings(HDR_ON)
  load_module()
  hl.monitor({ output = "DP-2", position = "0x0" })
  eq("runs 4K: saved mode", "3840x2160@97.98", last().mode)
  mock()
  write_settings(HDR_ON)
  load_module()
  runs_at(2560, 1440, 144)
  hl.monitor({ output = "DP-2", position = "0x0" })
  eq("runs 1440p: no mode", nil, last().mode)
  hl.monitor({ output = "DP-2", mode = "preferred" })
  eq("preferred, running 1440p: left alone", "preferred", last().mode)
end)

test("10-bit limit holds after a panel resolution change", function()
  mock()
  write_settings(HDR_LIMITED)
  local M = load_module()
  hl.monitor({ output = "DP-2", mode = "2560x1440@144", position = "auto", scale = 1.6 })
  eq("over the limit at the new resolution: its fit", "2560x1440@59.95", last().mode)
  runs_at(2560, 1440, 59.95)
  M.apply()
  eq("apply() too", "2560x1440@59.95", last().mode)
  hl.monitor({ output = "DP-2", mode = "2560x1440@59.95" })
  eq("under the limit: as sent", "2560x1440@59.95", last().mode)
  hl.monitor({ output = "DP-2", mode = "2560x1440" })
  eq("no rate (Hyprland would take the fastest): the fit", "2560x1440@59.95", last().mode)
  hl.monitor({ output = "DP-2", mode = "1680x1050@59.95" })
  eq("a resolution with no fit listed: as sent", "1680x1050@59.95", last().mode)
  hl.monitor({ output = "DP-2", mode = "3840x2160@144" })
  eq("back at the saved resolution: the saved pin", "3840x2160@97.98", last().mode)

  mock()
  write_settings(HDR_LIMITED)
  load_module()
  runs_at(2560, 1440, 144)
  hl.monitor({ output = "DP-2", position = "0x0" })
  eq("no mode, running over the limit: the fit", "2560x1440@59.95", last().mode)
  hl.monitor({ output = "DP-2", mode = "preferred" })
  eq("preferred: the fit at the resolution it runs", "2560x1440@59.95", last().mode)

  mock()
  write_settings({ "output=" .. GIGA, "enabled=0", LIMIT_MODES })
  load_module()
  hl.monitor({ output = "DP-2", mode = "2560x1440@144" })
  eq("SDR (8-bit): no limit", { "2560x1440@144", 8 }, { last().mode, last().bitdepth })

  mock()
  write_settings({ "output=" .. GIGA, "enabled=1", "hdr_limit_modes=2560x1440@59.95,os.exit(3),x@y" })
  load_module()
  hl.monitor({ output = "DP-2", mode = "2560x1440@144" })
  eq("garbage entries are skipped", "2560x1440@59.95", last().mode)
end)

test("rules for one output layer, so apply() keeps the config's fields", function()
  mock()
  write_settings(HDR_ON)
  local M = load_module()
  -- hypr/monitors.lua, then monitor-settings.lua's partial rule.
  hl.monitor({ output = "DP-2", mode = "preferred", position = "0x0", scale = 1.6, vrr = 1, bitdepth = 10 })
  hl.monitor({ output = "DP-2", mode = "3840x2160@60", scale = 1.5 })
  env.calls = {}
  M.apply()
  eq("full rule", {
    output = "DP-2", mode = "3840x2160@97.98", position = "0x0", scale = 1.5, vrr = 1,
    cm = "hdr", bitdepth = 10, sdrbrightness = 1.3, sdrsaturation = 1.2,
  }, env.calls[1])
  write_settings(HDR_OFF)
  M.apply()
  eq("SDR keeps the config's own bitdepth", { 10, 1, "3840x2160@60" }, { last().bitdepth, last().vrr, last().mode })
end)

-- A config reload after the resolution was changed in the panel while hdrctl
-- had pinned a mode at the old one, in Omarchy's order: the general rule,
-- hypr/monitors.lua (load block, rules, apply block), then monitor-settings.lua
-- sending the panel's saved choice.
local function reload(running_width, running_height, running_rate)
  mock()
  write_settings(HDR_LIMITED)
  runs_at(running_width, running_height, running_rate)
  hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
  local M = load_module()
  hl.monitor({ output = "DP-2", position = "0x0", vrr = 1 })
  M.apply()
  hl.monitor({ output = "DP-2", mode = "2560x1440@144", position = "0x0", scale = 1.25 })
  return dp2_calls()
end

test("reload order: the panel's resolution and the 10-bit limit both hold", function()
  local dp = reload(2560, 1440, 59.95)
  for i, c in ipairs(dp) do
    truthy("rule " .. i .. " never forces the old resolution: " .. tostring(c.mode),
      not tostring(c.mode):match("^3840x2160"))
  end
  eq("the last rule: panel resolution, limited rate, config fields", {
    output = "DP-2", mode = "2560x1440@59.95", position = "0x0", scale = 1.25,
    cm = "hdr", bitdepth = 10, sdrbrightness = 1.0, sdrsaturation = 1.0,
  }, dp[#dp])
  eq("apply() in between kept vrr", 1, dp[2].vrr)

  -- A cold start: the monitor comes up at its preferred 4K, where the saved
  -- pin applies, until the panel's choice arrives.
  dp = reload(3840, 2160, 60)
  eq("apply block at 4K: the pin", "3840x2160@97.98", dp[2].mode)
  eq("then the panel's resolution, limited", "2560x1440@59.95", dp[#dp].mode)
end)

-- wide-gamut.lua: Omarchy loads it before monitors.lua, so its wrapper sits
-- under this module's. On Apple Silicon it remembers a cm it is given per
-- port and puts it back on rules without one.
if wide_gamut_file then
  test("wide-gamut (Apple) under the module: HDR then SDR never leaves cm on hdr", function()
    mock({ apple = true })
    load_wide_gamut()
    truthy("wide-gamut wrapped hl.monitor", not rawequal(hl.monitor, env.base))
    write_settings(HDR_ON)
    local M = load_module()
    hl.monitor({ output = "DP-2", scale = 1.5 })
    eq("HDR", "hdr", last().cm)
    write_settings(HDR_OFF)
    hl.monitor({ output = "DP-2", scale = 1.5 })
    eq("SDR: wide-gamut's edid, not the remembered hdr", "edid", last().cm)
    M.apply()
    eq("apply in SDR", "edid", last().cm)
    hl.monitor({ output = "HDMI-A-1" })
    eq("another monitor gets wide-gamut's edid", "edid", last().cm)
    hl.monitor({ output = "", cm = "srgb" })
    hl.monitor({ output = "DP-2" })
    eq("a cm the config chose wins", "srgb", last().cm)
    write_settings(HDR_ON)
    M.apply()
    eq("HDR again", "hdr", last().cm)
  end)

  test("wide-gamut (not Apple): no wrapper, SDR cm is srgb", function()
    mock({ apple = false })
    load_wide_gamut()
    truthy("wide-gamut left hl.monitor alone", rawequal(hl.monitor, env.base))
    write_settings(HDR_ON)
    local M = load_module()
    M.apply()
    eq("HDR", "hdr", last().cm)
    write_settings(HDR_OFF)
    M.apply()
    eq("SDR", "srgb", last().cm)
  end)

  test("wide-gamut (Apple) loaded over the module: cm still right both ways", function()
    mock({ apple = true })
    write_settings(HDR_ON)
    local M = load_module()
    load_wide_gamut()
    hl.monitor({ output = "DP-2" })
    eq("HDR", "hdr", last().cm)
    write_settings(HDR_OFF)
    hl.monitor({ output = "DP-2" })
    eq("SDR", "edid", last().cm)
    M.apply()
    eq("apply in SDR", "edid", last().cm)
    hl.monitor({ output = "HDMI-A-1" })
    eq("another monitor", "edid", last().cm)
  end)
end

-- The monitors.lua `hdrctl setup` wrote, run as Hyprland would: the load
-- block wraps hl.monitor before the rules, the apply block sends the rule.
local function integration(monitors_lua)
  mock()
  local chunk = assert(loadfile(monitors_lua))
  chunk()
  truthy("the load block loaded the module", rawget(o, "monitor_control"))
  truthy("hl.monitor is wrapped", rawequal(hl.monitor, o.monitor_control.wrapper))
  local dp = {}
  for _, c in ipairs(env.calls) do if c.output == "DP-2" then dp[#dp + 1] = c end end
  eq("the config's DP-2 rule and the apply block's", 2, #dp)
  eq("the config's rule got HDR", { "hdr", 10, 1.3 }, { dp[1].cm, dp[1].bitdepth, dp[1].sdrbrightness })
  eq("the apply block sent the full rule", {
    output = "DP-2", mode = "3840x2160@97.98", position = "0x0", scale = 1.5,
    cm = "hdr", bitdepth = 10, sdrbrightness = 1.3, sdrsaturation = 1.1,
  }, dp[2])
  for _, c in ipairs(env.configs) do truthy("render.cm_auto_hdr is never set", c.render == nil) end
  -- A config reload in the same Lua state: no double wrap.
  chunk()
  truthy("reload keeps one wrapper", rawequal(o.monitor_control.base, env.base))
end

-- --- Run --------------------------------------------------------------------

local failed = 0
if mode == "integration" then
  tests = { { name = "set-up monitors.lua runs", fn = function() integration(extra) end } }
end
for _, t in ipairs(tests) do
  local ok, err = pcall(t.fn)
  if ok then
    print("ok - " .. t.name)
  else
    failed = failed + 1
    print("not ok - " .. t.name)
    print("    " .. tostring(err))
  end
end
os.exit(failed == 0 and 0 or 1)
