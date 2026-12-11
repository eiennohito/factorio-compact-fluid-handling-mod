-- Startup mod settings for Compact Fluid Handling.

data:extend({
  {
    type = "int-setting",
    name = "cfh-ug-valve-flow-rate",
    setting_type = "startup",
    default_value = 0,
    minimum_value = 0,
    maximum_value = 24000,
    order = "a",
  },
  {
    type = "bool-setting",
    name = "cfh-isolate-pipe-tiers",
    setting_type = "startup",
    default_value = false,
    order = "b",
  },
})
