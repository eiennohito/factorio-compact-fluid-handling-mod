-- Startup mod settings for Compact Fluid Handling.

local mod_settings = {}

if not (mods and mods["nullius"]) then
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

table.insert(mod_settings, {
  type = "bool-setting",
  name = "cfh-isolate-pipe-tiers",
  setting_type = "startup",
  default_value = false,
  order = "b",
})

table.insert(mod_settings, {
  type = "bool-setting",
  name = "cfh-enable-dev-tools",
  setting_type = "startup",
  default_value = false,
  order = "z",
})

data:extend(mod_settings)
