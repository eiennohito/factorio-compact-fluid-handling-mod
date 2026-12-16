-- Data-updates stage: synchronize source pipeline extents, resistances,
-- pump energy/speeds, and tech unlocks for the active compatibility pack.

local compat = require("compat.init")
local shared = require("shared")

local function add_recipe_unlock(tech_name, recipe_name)
  local tech = tech_name and data.raw.technology and data.raw.technology[tech_name]
  if not tech then return end
  tech.effects = tech.effects or {}
  for _, eff in ipairs(tech.effects) do
    if eff.type == "unlock-recipe" and eff.recipe == recipe_name then
      return
    end
  end
  table.insert(tech.effects, { type = "unlock-recipe", recipe = recipe_name })
end

-- Sync connector fluid_box extent & resistances from source_pipe for every tier.
for _, tier in ipairs(shared.TIERS) do
  local src = data.raw["pipe-to-ground"][tier.source_pipe]
  if src and src.fluid_box then
    local src_extent = src.fluid_box.max_pipeline_extent
    local src_volume = (tier.owns_source_pipes and src.fluid_box.volume) or tier.volume
    local src_res = src.resistances and util.table.deepcopy(src.resistances) or nil

    for _, kind in ipairs({ "gtu", "utu" }) do
      local names = { shared.auto_name(tier.id, kind) }
      for mask = 0, 15 do
        table.insert(names, shared.entity_name(tier.id, kind, mask))
        table.insert(names, shared.preview_name(tier.id, kind, mask))
        if kind == "gtu" and shared.is_chiral_gtu_mask(mask) then
          table.insert(names, shared.bp_entity_name(tier.id, mask))
        end
      end

      for _, ename in ipairs(names) do
        local proto = data.raw["pipe-to-ground"][ename] or data.raw.pipe[ename] or data.raw["storage-tank"][ename] or data.raw.furnace[ename]
        if proto then
          local fb = proto.fluid_box or (proto.fluid_boxes and proto.fluid_boxes[1])
          if fb then
            fb.volume = src_volume
            if src_extent then
              fb.max_pipeline_extent = src_extent
            end
          end
          if src_res then
            proto.resistances = util.table.deepcopy(src_res)
          end
        end
      end
    end
  end

  if tier.unlock_in_tech then
    add_recipe_unlock(tier.unlock_in_tech, shared.user_item_name(tier.id, "gtu"))
    add_recipe_unlock(tier.unlock_in_tech, shared.user_item_name(tier.id, "utu"))
  end
end

if shared.VALVE and shared.VALVE.unlock_in_tech then
  add_recipe_unlock(shared.VALVE.unlock_in_tech, shared.VALVE.name)
end

for _, pcfg in ipairs(shared.PUMPS) do
  if pcfg.sync_from_source and pcfg.source_pump then
    local s = data.raw.pump and data.raw.pump[pcfg.source_pump]
    local ug = pcfg.sync_extent_pipe and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][pcfg.sync_extent_pipe] or nil
    local pump_names = { pcfg.name .. "-auto" }
    for _, v in ipairs(shared.flow_control_variants(pcfg)) do
      table.insert(pump_names, v.name)
      table.insert(pump_names, v.cv_name)
    end
    for _, pname in ipairs(pump_names) do
      local p = (data.raw.pump and data.raw.pump[pname]) or (data.raw["storage-tank"] and data.raw["storage-tank"][pname])
      if p and s then
        p.max_health = s.max_health or p.max_health
        if p.type == "pump" then
          p.pumping_speed = s.pumping_speed or p.pumping_speed
          p.energy_usage = s.energy_usage or p.energy_usage
          if s.energy_source then
            p.energy_source = util.table.deepcopy(s.energy_source)
          end
        end
        if s.resistances then
          p.resistances = util.table.deepcopy(s.resistances)
        end
        if p.fluid_box then
          local ext = (s.fluid_box and s.fluid_box.max_pipeline_extent)
            or (ug and ug.fluid_box and ug.fluid_box.max_pipeline_extent)
            or nil
          if ext then
            p.fluid_box.max_pipeline_extent = ext
          end
          if s.fluid_box and s.fluid_box.volume then
            p.fluid_box.volume = s.fluid_box.volume
          end
        end
      end
    end
  end

  if pcfg.unlock_in_tech then
    add_recipe_unlock(pcfg.unlock_in_tech, pcfg.name)
  end
end

compat.run_hook("on_data_updates", { shared = shared })
