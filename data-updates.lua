-- Data-updates stage: synchronize source pipeline extents, resistances,
-- pump energy/speeds, and tech unlocks for the active compatibility pack.

local compat = require("compat.init")
local shared = require("shared")

---@param tech_name? string
---@param recipe_name string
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

---@param src_ptg? table
---@return table?
local function extract_ug_collision_mask(src_ptg)
  if src_ptg and src_ptg.fluid_box and src_ptg.fluid_box.pipe_connections then
    for _, pc in ipairs(src_ptg.fluid_box.pipe_connections) do
      if pc.connection_type == "underground" and pc.underground_collision_mask then
        return util.table.deepcopy(pc.underground_collision_mask)
      end
    end
  end
  if mods and mods["space-age"] then
    local vanilla_ptg = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"]["pipe-to-ground"]
    if vanilla_ptg and vanilla_ptg.fluid_box and vanilla_ptg.fluid_box.pipe_connections then
      for _, pc in ipairs(vanilla_ptg.fluid_box.pipe_connections) do
        if pc.connection_type == "underground" and pc.underground_collision_mask then
          return util.table.deepcopy(pc.underground_collision_mask)
        end
      end
    end
  end
  return nil
end

---@param fb? table
---@param mask? table
local function apply_ug_collision_mask(fb, mask)
  if not (fb and fb.pipe_connections and mask) then return end
  for _, pc in ipairs(fb.pipe_connections) do
    if pc.connection_type == "underground" then
      pc.underground_collision_mask = util.table.deepcopy(mask)
    end
  end
end

-- Sync connector fluid_box extent, resistances, underground collision mask, and frozen covers from source_pipe for every tier.
for _, tier in ipairs(shared.TIERS) do
  local src = data.raw["pipe-to-ground"][tier.source_pipe]
  local ug_coll_mask = extract_ug_collision_mask(src)
  local covers_frozen = src and src.fluid_box and src.fluid_box.pipe_covers_frozen or nil
  if src and src.fluid_box then
    local src_extent = src.fluid_box.max_pipeline_extent
    local src_volume = (tier.owns_source_pipes and src.fluid_box.volume) or tier.volume
    local src_res = src.resistances and util.table.deepcopy(src.resistances) or nil

    for _, kind in ipairs({ "gtu", "utu" }) do
      local names = { shared.auto_name(tier.id, kind) }
      for mask = 0, 15 do
        for _, ename in ipairs(shared.all_real_entity_names(tier.id, kind, mask)) do
          table.insert(names, ename)
        end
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
            if kind == "gtu" and covers_frozen and fb.pipe_covers then
              fb.pipe_covers_frozen = util.table.deepcopy(covers_frozen)
            end
            apply_ug_collision_mask(fb, ug_coll_mask)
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

for _, vcfg in ipairs(shared.VALVES) do
  local v_tier = shared.TIER_MAP[vcfg.tier_id]
  local v_src_ptg = v_tier and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][v_tier.source_pipe] or nil
  local v_ug_mask = extract_ug_collision_mask(v_src_ptg)
  if v_ug_mask then
    local v_auto = data.raw["storage-tank"] and data.raw["storage-tank"][vcfg.name .. "-auto"]
    if v_auto then
      apply_ug_collision_mask(v_auto.fluid_box, v_ug_mask)
    end
    for _, v in ipairs(shared.flow_control_variants(vcfg)) do
      local ve = data.raw.valve and data.raw.valve[v.name]
      if ve then
        apply_ug_collision_mask(ve.fluid_box, v_ug_mask)
      end
    end
  end
  if vcfg.unlock_in_tech then
    add_recipe_unlock(vcfg.unlock_in_tech, vcfg.name)
  end
end

for _, pcfg in ipairs(shared.PUMPS) do
  local p_tier = shared.TIER_MAP[pcfg.tier_id]
  local p_src_ptg = (pcfg.sync_extent_pipe and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][pcfg.sync_extent_pipe])
    or (p_tier and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][p_tier.source_pipe])
    or nil
  local p_ug_mask = extract_ug_collision_mask(p_src_ptg)
  local pump_names = { pcfg.name .. "-auto" }
  for _, v in ipairs(shared.flow_control_variants(pcfg)) do
    table.insert(pump_names, v.name)
    table.insert(pump_names, v.cv_name)
    if v.gauge_base then
      table.insert(pump_names, v.gauge_base .. "-input")
      table.insert(pump_names, v.gauge_base .. "-output")
    end
  end

  if p_ug_mask then
    for _, pname in ipairs(pump_names) do
      local p = (data.raw.pump and data.raw.pump[pname]) or (data.raw["storage-tank"] and data.raw["storage-tank"][pname])
      if p and p.fluid_box then
        apply_ug_collision_mask(p.fluid_box, p_ug_mask)
      end
    end
  end

  if pcfg.sync_from_source and pcfg.source_pump then
    ---@type any
    local s = data.raw.pump and data.raw.pump[pcfg.source_pump]
    ---@type any
    local ug = pcfg.sync_extent_pipe and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][pcfg.sync_extent_pipe] or nil
    for _, pname in ipairs(pump_names) do
      ---@type any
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
          if s.fluid_box and s.fluid_box.volume and not pname:match("^cfh%-ug%-pump%-gauge%-") then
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
