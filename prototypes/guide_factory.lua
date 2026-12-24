-- Shared invisible guide-ray prototype factory for Compact Fluid Handling.

local util = require("util")

local M = {}

local HAS_SE = (mods and mods["space-exploration"] ~= nil)

---@param gname string
---@param base_ptg table
---@param reach integer
---@param volume? number
---@param order_str? string
---@param guide_cat? string
---@return table
function M.make_guide_entity(gname, base_ptg, reach, volume, order_str, guide_cat)
  local guide = util.table.deepcopy(base_ptg)
  guide.name = gname
  guide.icons = util.table.deepcopy(base_ptg.icons)
  guide.icon = base_ptg.icon
  guide.icon_size = base_ptg.icon_size
  guide.localised_name = { "entity-name.cfh-guide" }
  guide.flags = {
    "not-selectable-in-game",
    "not-blueprintable",
    "not-deconstructable",
    "not-on-map",
    "hide-alt-info",
    "not-flammable",
    "not-repairable",
    "not-upgradable",
    "not-in-kill-statistics",
    "placeable-off-grid",
  }
  guide.hidden = true
  guide.hidden_in_factoriopedia = true
  guide.minable = nil
  guide.placeable_by = nil
  guide.next_upgrade = nil
  guide.fast_replaceable_group = nil
  guide.factoriopedia_alternative = nil
  guide.deconstruction_alternative = nil
  guide.subgroup = "other"
  guide.corpse = nil
  guide.dying_explosion = nil
  guide.collision_box = { { -0.1, -0.1 }, { 0.1, 0.1 } }
  guide.collision_mask = { layers = {} }
  guide.selection_box = nil
  guide.pictures = nil
  guide.visualization = nil
  guide.disabled_visualization = nil
  guide.underground_sprite = nil
  guide.frozen_patch = nil
  guide.draw_fluid_icon_override = false
  guide.circuit_connector = nil
  guide.circuit_wire_max_distance = 0
  guide.created_smoke = nil
  guide.heating_energy = nil
  if HAS_SE then
    guide.se_allow_in_space = true
  end
  guide.fluid_box = {
    volume = volume or 100,
    pipe_connections = {
      {
        connection_type = "underground",
        direction = defines.direction.north,
        position = { 0, 0 },
        max_underground_distance = reach,
        hide_connection_info = true,
        connection_category = guide_cat or "cfh-guide",
      },
    },
  }
  if order_str then
    guide.order = order_str
  end
  return guide
end

return M
