-- Mod settings for Compact Fluid Handling.

local compat = require("compat.init")
local active_pack, pack_config = compat.get_active()

local mod_settings = {
  {
    type = "bool-setting",
    name = "cfh-autoconnect-underground-pipes",
    setting_type = "runtime-per-user",
    default_value = true,
    order = "a",
  },
}

if not compat.is_native_pipe_tier_isolated(active_pack, pack_config) then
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
