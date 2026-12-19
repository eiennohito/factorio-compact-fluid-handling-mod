-- Ordered list of test suite modules under tests/suites/.
-- Keep this file pure Lua data (no Factorio runtime globals) so settings.lua
-- and control.lua can safely probe for test availability via pcall(require, ...).

---@type string[]
return {
  "shared_math_and_costs",
  "prototypes_and_menu_ordering",
  "connector_fluid_and_mutation",
  "autoconnect_and_recent_bias",
  "fluid_isolation_and_multihop",
  "tier_isolation",
  "placement_guides_and_truth",
  "flow_control_pumps_and_valves",
  "blueprints_flipping_and_ghosts",
  "inventory_quality_and_pipette",
  "remote_view_and_robot_upgrades",
}
