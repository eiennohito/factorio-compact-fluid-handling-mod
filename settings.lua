-- Startup mod settings for Compact Fluid Handling.

local compat = require("compat.init")
local active_pack = compat.get_active_pack()

local mod_settings = {}

if active_pack.features and active_pack.features.has_ug_valve then
  table.insert(mod_settings, {
    type = "int-setting",
    name = "cfh-ug-valve-flow-rate",
    setting_type = "startup",
    default_value = 0,
    minimum_value = 0,
    maximum_value = 24000,
    order = "a",
  })
end

if not (active_pack.features and active_pack.features.native_pipe_tier_isolation) then
  table.insert(mod_settings, {
    type = "bool-setting",
    name = "cfh-isolate-pipe-tiers",
    setting_type = "startup",
    default_value = false,
    order = "b",
  })
end

if pcall(require, "tests.manifest") then
  table.insert(mod_settings, {
    type = "bool-setting",
    name = "cfh-enable-dev-tools",
    setting_type = "startup",
    default_value = false,
    order = "z",
  })
end

if active_pack.register_settings then
  active_pack.register_settings(compat.detect_env(), mod_settings)
end

data:extend(mod_settings)
