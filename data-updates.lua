-- Data-updates stage: synchronize Nullius pipeline extents, resistances,
-- pump energy/speeds (updated by Nullius override.lua), and tech unlocks.

local shared = require("shared")

-- Sync connector fluid_box extent & resistances from source_pipe for every tier.
for _, tier in ipairs(shared.TIERS) do
  local src = data.raw["pipe-to-ground"][tier.source_pipe]
  if src and src.fluid_box then
    local src_extent = src.fluid_box.max_pipeline_extent
    local src_volume = src.fluid_box.volume or tier.volume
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
end

if shared.IS_NULLIUS then
  -- Sync Nullius underground pump stats with nullius-small-pump-1 / -2 and pipe tier extents
  local pump_pairs = {
    { cfh = "cfh-ug-small-pump-1", src = "nullius-small-pump-1", ug_pipe = "nullius-underground-pipe-2", tech = "nullius-pumping-2" },
    { cfh = "cfh-ug-small-pump-2", src = "nullius-small-pump-2", ug_pipe = "nullius-underground-pipe-4", tech = "nullius-pumping-3" },
  }

  for _, pair in ipairs(pump_pairs) do
    local s = data.raw.pump[pair.src]
    local ug = pair.ug_pipe and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][pair.ug_pipe] or nil
    for _, pname in ipairs({ pair.cfh, pair.cfh .. "-cv", pair.cfh .. "-auto" }) do
      local p = data.raw.pump[pname] or (data.raw["storage-tank"] and data.raw["storage-tank"][pname])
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

    local tech = data.raw.technology[pair.tech]
    if tech then
      tech.effects = tech.effects or {}
      local already = false
      for _, eff in ipairs(tech.effects) do
        if eff.type == "unlock-recipe" and eff.recipe == pair.cfh then
          already = true
          break
        end
      end
      if not already then
        table.insert(tech.effects, { type = "unlock-recipe", recipe = pair.cfh })
      end
    end
  end

  -- Sync valve resistances & extent from nullius-underground-pipe-2
  local n1_src = data.raw["pipe-to-ground"]["nullius-underground-pipe-2"]
  for _, vent in ipairs({
    data.raw.valve and data.raw.valve[shared.VALVE_NAME],
    data.raw["storage-tank"] and data.raw["storage-tank"][shared.VALVE_NAME .. "-auto"],
  }) do
    if vent and n1_src then
      if n1_src.resistances then
        vent.resistances = util.table.deepcopy(n1_src.resistances)
      end
      if vent.fluid_box and n1_src.fluid_box and n1_src.fluid_box.max_pipeline_extent then
        vent.fluid_box.max_pipeline_extent = n1_src.fluid_box.max_pipeline_extent
      end
    end
  end
end
