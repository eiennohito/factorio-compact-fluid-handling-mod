-- Data-final-fixes stage: dynamically sync item stack sizes, valve flow rate,
-- pipe_covers, and Artisanal Reskins palettes/tier labels after all mods have run.

local shared = require("shared")
local sprites = require("prototypes.sprites")

for _, tier in ipairs(shared.TIERS) do
  local src = data.raw.item[tier.regular_pipe_item] or data.raw.item["pipe"]
  if src and src.stack_size then
    for _, kind in ipairs({ "gtu", "utu" }) do
      local item = data.raw.item[shared.user_item_name(tier.id, kind)]
      if item then
        item.stack_size = src.stack_size
      end
    end
  end
end

local valve_item = data.raw.item[shared.VALVE_NAME]
if valve_item then
  local src = (shared.IS_NULLIUS and data.raw.item["nullius-one-way-valve"]) or data.raw.item["pipe"]
  if src and src.stack_size then
    valve_item.stack_size = src.stack_size
  end
end

local pump_pairs = {
  { cfh = "cfh-ug-small-pump-1", nullius = "nullius-small-pump-1", vanilla = "pump" },
  { cfh = "cfh-ug-small-pump-2", nullius = "nullius-small-pump-2", vanilla = "pump" },
}

for _, pair in ipairs(pump_pairs) do
  local item = data.raw.item[pair.cfh]
  if item then
    local src = (shared.IS_NULLIUS and data.raw.item[pair.nullius])
      or data.raw.item[pair.vanilla]
      or data.raw.item["pipe"]
    if src and src.stack_size then
      item.stack_size = src.stack_size
    end
  end
end

local valve_entity = data.raw.valve and data.raw.valve[shared.VALVE_NAME]
if valve_entity then
  local setting = settings.startup["cfh-ug-valve-flow-rate"]
  local override_per_sec = setting and setting.value or 0
  if override_per_sec > 0 then
    valve_entity.flow_rate = override_per_sec / 60
  else
    local src_valve = shared.IS_NULLIUS and data.raw.valve["nullius-one-way-valve"] or nil
    if src_valve and src_valve.flow_rate then
      valve_entity.flow_rate = src_valve.flow_rate
    else
      valve_entity.flow_rate = 300 / 60
    end
  end
end

-- =========================================================================
-- Sync GTU/UTU/Valve pipe_covers & source pipe pictures for each tier
-- =========================================================================

for _, tier in ipairs(shared.TIERS) do
  local src_ptg = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][tier.source_pipe]
  local covers = src_ptg and src_ptg.fluid_box and src_ptg.fluid_box.pipe_covers
  local src_pics = src_ptg and src_ptg.pictures
  local src_pipe = tier.regular_pipe_item and data.raw.pipe and data.raw.pipe[tier.regular_pipe_item]
  local src_pipe_pics = src_pipe and src_pipe.pictures

  if covers or src_pics or src_pipe_pics then
    local gtu_auto = data.raw["storage-tank"] and data.raw["storage-tank"][shared.auto_name(tier.id, "gtu")]
    if gtu_auto then
      if covers and gtu_auto.fluid_box then
        gtu_auto.fluid_box.pipe_covers = util.table.deepcopy(covers)
      end
      if src_pics and gtu_auto.pictures then
        gtu_auto.pictures.picture = sprites.make_connector_pictures(tier, "gtu", shared.DEFAULT_GTU_LOCAL_MASK, src_pics, src_pipe_pics)
      end
    end

    local utu_auto = data.raw["storage-tank"] and data.raw["storage-tank"][shared.auto_name(tier.id, "utu")]
    if utu_auto and src_pipe_pics and utu_auto.pictures then
      utu_auto.pictures.picture = sprites.make_connector_pictures(tier, "utu", shared.DEFAULT_UTU_LOCAL_MASK, src_pics, src_pipe_pics)
    end

    for mask = 0, 15 do
      local gtu_real = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][shared.entity_name(tier.id, "gtu", mask)]
      if gtu_real then
        if covers and gtu_real.fluid_box then
          gtu_real.fluid_box.pipe_covers = util.table.deepcopy(covers)
        end
        if src_pics then
          gtu_real.pictures = sprites.make_connector_pictures(tier, "gtu", mask, src_pics, src_pipe_pics)
        end
      end
      local gtu_prev = data.raw["storage-tank"] and data.raw["storage-tank"][shared.preview_name(tier.id, "gtu", mask)]
      if gtu_prev then
        if covers and gtu_prev.fluid_box then
          gtu_prev.fluid_box.pipe_covers = util.table.deepcopy(covers)
        end
        if src_pics and gtu_prev.pictures then
          gtu_prev.pictures.picture = sprites.make_connector_pictures(tier, "gtu", mask, src_pics, src_pipe_pics)
        end
      end
      local gtu_prev_f = data.raw.furnace and data.raw.furnace[shared.preview_name(tier.id, "gtu", mask)]
      if gtu_prev_f then
        if covers and gtu_prev_f.fluid_boxes and gtu_prev_f.fluid_boxes[1] then
          gtu_prev_f.fluid_boxes[1].pipe_covers = util.table.deepcopy(covers)
        end
        if src_pics then
          if gtu_prev_f.graphics_set then
            gtu_prev_f.graphics_set.animation = sprites.make_connector_pictures(tier, "gtu", mask, src_pics, src_pipe_pics)
          end
          if gtu_prev_f.graphics_set_flipped then
            gtu_prev_f.graphics_set_flipped.animation = sprites.make_connector_pictures(tier, "gtu", shared.flip_mask_h(mask), src_pics, src_pipe_pics)
          end
        end
      end
      if shared.is_chiral_gtu_mask(mask) then
        local gtu_bp = data.raw.furnace and data.raw.furnace[shared.bp_entity_name(tier.id, mask)]
        if gtu_bp then
          if covers and gtu_bp.fluid_boxes and gtu_bp.fluid_boxes[1] then
            gtu_bp.fluid_boxes[1].pipe_covers = util.table.deepcopy(covers)
          end
          if src_pics then
            if gtu_bp.graphics_set then
              gtu_bp.graphics_set.animation = sprites.make_connector_pictures(tier, "gtu", mask, src_pics, src_pipe_pics)
            end
            if gtu_bp.graphics_set_flipped then
              gtu_bp.graphics_set_flipped.animation = sprites.make_connector_pictures(tier, "gtu", shared.flip_mask_h(mask), src_pics, src_pipe_pics)
            end
          end
        end
      end

      if src_pipe_pics then
        local utu_real = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][shared.entity_name(tier.id, "utu", mask)]
        if utu_real then
          utu_real.pictures = sprites.make_connector_pictures(tier, "utu", mask, src_pics, src_pipe_pics)
        end
        local utu_prev = data.raw["storage-tank"] and data.raw["storage-tank"][shared.preview_name(tier.id, "utu", mask)]
        if utu_prev and utu_prev.pictures then
          utu_prev.pictures.picture = sprites.make_connector_pictures(tier, "utu", mask, src_pics, src_pipe_pics)
        end
      end
    end
  end
end

local final_tier_arrow_tints = {}
for _, t in ipairs(shared.TIERS) do
  final_tier_arrow_tints[t.id] = util.table.deepcopy(t.arrow_tint)
end

local final_valve_trim = { r = 0.96, g = 0.74, b = 0.20, a = 1 }
local final_pump_trims = {
  ["1"] = { r = 0.26, g = 0.82, b = 0.45, a = 1 },
}
if shared.IS_NULLIUS then
  final_pump_trims["2"] = { r = 1.00, g = 0.82, b = 0.24, a = 1 }
end

if valve_entity then
  local v_plate = shared.IS_NULLIUS
    and { r = 0.78, g = 0.58, b = 0.44, a = 1 }
    or  { r = 0.74, g = 0.75, b = 0.69, a = 1 }
  valve_entity.animations = sprites.make_valve_animations(v_plate, final_valve_trim)
  local valve_auto = data.raw["storage-tank"] and data.raw["storage-tank"][shared.VALVE_NAME .. "-auto"]
  if valve_auto and valve_auto.pictures then
    valve_auto.pictures.picture = sprites.make_valve_animations(v_plate, final_valve_trim)
  end
end

-- =========================================================================
-- Artisanal Reskins compatibility (reskins-framework / reskins-nullius)
-- =========================================================================

if mods["reskins-framework"] then
  local rf_tiers = require("__reskins-framework__.api.tiers")

  local function normalize_color(c)
    if not c then return nil end
    local r = c.r or c[1] or 1
    local g = c.g or c[2] or 1
    local b = c.b or c[3] or 1
    if r > 1 or g > 1 or b > 1 then
      r = r / 255
      g = g / 255
      b = b / 255
    end
    return { r = r, g = g, b = b, a = 1 }
  end

  local function brighten_color(c, amt)
    return {
      r = c.r + (1 - c.r) * amt,
      g = c.g + (1 - c.g) * amt,
      b = c.b + (1 - c.b) * amt,
      a = 1,
    }
  end

  local function resolve_tier_number(src_pipe_name, default_tier)
    local src = src_pipe_name and data.raw.pipe and data.raw.pipe[src_pipe_name]
    if src and type(src.icons) == "table" and #src.icons > 0 then
      local ok, t = pcall(rf_tiers.get_tier_from_icons, src.icons)
      if ok and type(t) == "number" and t >= 0 then
        return t
      end
    end
    return rf_tiers.get_tier({ tier = default_tier, prog_tier = default_tier })
  end

  local function maybe_label_icons(icons, reskins_tier, is_pipe)
    local show = is_pipe and rf_tiers.show_labels_on_pipes or ((not is_pipe) and rf_tiers.show_labels)
    if show and reskins_tier and reskins_tier > 0 then
      return rf_tiers.add_tier_labels_to_icons(reskins_tier, icons)
    end
    return icons
  end

  local function extract_valve_tint(src_valve)
    if src_valve and src_valve.animations then
      for _, dir_anim in pairs(src_valve.animations) do
        if type(dir_anim) == "table" and dir_anim.layers then
          for _, layer in ipairs(dir_anim.layers) do
            if layer.tint then
              return normalize_color(layer.tint)
            end
          end
        elseif type(dir_anim) == "table" and dir_anim.tint then
          return normalize_color(dir_anim.tint)
        end
      end
    end
    return normalize_color(util.color("#689ed3"))
  end

  local NULLIUS_RESKIN_TIERS = {
    n1 = { default_tier = 2, plate_tint = { r = 0.84, g = 0.86, b = 0.90, a = 1 }, arrow_boost = 0.28 },
    n2 = { default_tier = 3, plate_tint = { r = 0.34, g = 0.62, b = 0.94, a = 1 }, arrow_boost = 0.42 },
    n3 = { default_tier = 4, plate_tint = { r = 0.56, g = 0.54, b = 0.50, a = 1 }, arrow_boost = 0.28 },
  }

  local VANILLA_RESKIN_TIERS = {
    t1 = { default_tier = 1, arrow_boost = 0.30 },
    t2 = { default_tier = 2, arrow_boost = 0.30 },
  }

  local use_nullius_reskin = shared.IS_NULLIUS and (mods["reskins-nullius"] ~= nil)
  for _, tier in ipairs(shared.TIERS) do
    local spec = use_nullius_reskin and NULLIUS_RESKIN_TIERS[tier.id] or ((not shared.IS_NULLIUS) and VANILLA_RESKIN_TIERS[tier.id] or nil)
    if spec then
      local reskins_tier = resolve_tier_number(tier.regular_pipe_item, spec.default_tier)
      local trim_tint = normalize_color(rf_tiers.get_tint(reskins_tier))
      local plate_tint = spec.plate_tint or tier.plate_tint
      local arrow_tint = brighten_color(trim_tint, spec.arrow_boost)
      local palette_tier = {
        id = tier.id,
        source_pipe = tier.source_pipe,
        regular_pipe_item = tier.regular_pipe_item,
        plate_tint = plate_tint,
        trim_tint = trim_tint,
        arrow_tint = arrow_tint,
      }
      final_tier_arrow_tints[tier.id] = util.table.deepcopy(arrow_tint)

      for _, kind in ipairs({ "gtu", "utu" }) do
        local base_icons = sprites.make_connector_icons(palette_tier, kind)
        local labeled_icons = maybe_label_icons(base_icons, reskins_tier, true)

        -- Auto entity (both gtu-auto and utu-auto are storage-tank)
        local auto_name = shared.auto_name(tier.id, kind)
        local dflt_mask = (kind == "gtu") and shared.DEFAULT_GTU_LOCAL_MASK or shared.DEFAULT_UTU_LOCAL_MASK
        local ae = data.raw["storage-tank"] and data.raw["storage-tank"][auto_name]
        if ae and ae.pictures then
          ae.pictures.picture = sprites.make_connector_pictures(palette_tier, kind, dflt_mask)
          ae.icons = util.table.deepcopy(labeled_icons)
        end

        -- User item
        local uitem = data.raw.item and data.raw.item[shared.user_item_name(tier.id, kind)]
        if uitem then
          uitem.icons = util.table.deepcopy(labeled_icons)
        end

        -- Real, preview, and cursor prototypes for masks 0..15
        for mask = 0, 15 do
          local re = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][shared.entity_name(tier.id, kind, mask)]
          if re then
            re.pictures = sprites.make_connector_pictures(palette_tier, kind, mask)
            re.icons = util.table.deepcopy(labeled_icons)
          end

          local pname = shared.preview_name(tier.id, kind, mask)
          local pe = data.raw["storage-tank"] and data.raw["storage-tank"][pname]
          if pe and pe.pictures then
            pe.pictures.picture = sprites.make_connector_pictures(palette_tier, kind, mask)
            pe.icons = util.table.deepcopy(labeled_icons)
          end
          local pf = data.raw.furnace and data.raw.furnace[pname]
          if pf then
            if pf.graphics_set then
              pf.graphics_set.animation = sprites.make_connector_pictures(palette_tier, kind, mask)
            end
            if pf.graphics_set_flipped then
              pf.graphics_set_flipped.animation = sprites.make_connector_pictures(palette_tier, kind, shared.flip_mask_h(mask))
            end
            pf.icons = util.table.deepcopy(labeled_icons)
          end
          if kind == "gtu" and shared.is_chiral_gtu_mask(mask) then
            local bp_ent = data.raw.furnace and data.raw.furnace[shared.bp_entity_name(tier.id, mask)]
            if bp_ent then
              if bp_ent.graphics_set then
                bp_ent.graphics_set.animation = sprites.make_connector_pictures(palette_tier, "gtu", mask)
              end
              if bp_ent.graphics_set_flipped then
                bp_ent.graphics_set_flipped.animation = sprites.make_connector_pictures(palette_tier, "gtu", shared.flip_mask_h(mask))
              end
              bp_ent.icons = util.table.deepcopy(labeled_icons)
            end
          end

          local citem = data.raw.item and data.raw.item[shared.cursor_item_name(tier.id, kind, mask)]
          if citem then
            citem.icons = util.table.deepcopy(labeled_icons)
          end
        end

      end

      local tech = tier.tech_name and data.raw.technology and data.raw.technology[tier.tech_name]
      if tech then
        tech.icons = sprites.make_tech_icons(palette_tier)
      end
    end
  end

  if use_nullius_reskin then
    -- Reskin Underground One-Way Valve to match reskins-nullius valve tint + aluminum plate
    local v_plate = { r = 0.84, g = 0.86, b = 0.90, a = 1 }
    local v_raw_tint = extract_valve_tint(data.raw.valve and data.raw.valve["nullius-one-way-valve"])
    local v_trim = brighten_color(v_raw_tint, 0.12)
    final_valve_trim = util.table.deepcopy(v_trim)
    local v_icons = sprites.make_valve_icons(v_plate, v_trim)

    local ve = data.raw.valve and data.raw.valve[shared.VALVE_NAME]
    if ve then
      ve.animations = sprites.make_valve_animations(v_plate, v_trim)
      ve.icons = util.table.deepcopy(v_icons)
    end
    local ve_auto = data.raw["storage-tank"] and data.raw["storage-tank"][shared.VALVE_NAME .. "-auto"]
    if ve_auto then
      if ve_auto.pictures then
        ve_auto.pictures.picture = sprites.make_valve_animations(v_plate, v_trim)
      end
      ve_auto.icons = util.table.deepcopy(v_icons)
    end
    local vi = data.raw.item and data.raw.item[shared.VALVE_NAME]
    if vi then
      vi.icons = util.table.deepcopy(v_icons)
    end

    -- Reskin Underground Small Pumps 1 & 2 (Aluminum Tier 2 / Titanium-Tungsten Tier 4)
    local nullius_pumps = {
      { idx = "1", name = "cfh-ug-small-pump-1", ref_pipe = "nullius-pipe-2", default_tier = 2, plate_tint = { r = 0.84, g = 0.86, b = 0.90, a = 1 } },
      { idx = "2", name = "cfh-ug-small-pump-2", ref_pipe = "nullius-pipe-4", default_tier = 4, plate_tint = { r = 0.56, g = 0.54, b = 0.50, a = 1 } },
    }
    for _, pcfg in ipairs(nullius_pumps) do
      local ptier = resolve_tier_number(pcfg.ref_pipe, pcfg.default_tier)
      local ptrim = normalize_color(rf_tiers.get_tint(ptier))
      final_pump_trims[pcfg.idx] = util.table.deepcopy(ptrim)
      local picons = maybe_label_icons(sprites.make_pump_icons(pcfg.plate_tint, ptrim), ptier, false)
      for _, ep_name in ipairs({ pcfg.name, pcfg.name .. "-cv" }) do
        local pe = data.raw.pump and data.raw.pump[ep_name]
        if pe then
          pe.animations = sprites.make_pump_animations(pcfg.plate_tint, ptrim)
          pe.icons = util.table.deepcopy(picons)
        end
      end
      local pe_auto = data.raw["storage-tank"] and data.raw["storage-tank"][pcfg.name .. "-auto"]
      if pe_auto then
        if pe_auto.pictures then
          pe_auto.pictures.picture = sprites.make_pump_pictures(pcfg.plate_tint, ptrim)
        end
        pe_auto.icons = util.table.deepcopy(picons)
      end
      local pi = data.raw.item and data.raw.item[pcfg.name]
      if pi then
        pi.icons = util.table.deepcopy(picons)
      end
    end
  end
end

-- =========================================================================
-- Register runtime higher-object-above overlay sprites using final resolved tints
-- =========================================================================

do
  local overlay_sprites = {}
  local dirs = { "n", "e", "s", "w" }

  for _, tier in ipairs(shared.TIERS) do
    local atint = final_tier_arrow_tints[tier.id] or tier.arrow_tint
    for _, sfx in ipairs(dirs) do
      table.insert(overlay_sprites, sprites.make_overlay_sprite(
        "cfh-ov-" .. tier.id .. "-" .. sfx,
        "arrow-frame-" .. sfx .. ".png",
        "arrow-" .. sfx .. ".png",
        atint
      ))
    end
  end

  for idx, ptint in pairs(final_pump_trims) do
    for _, sfx in ipairs(dirs) do
      table.insert(overlay_sprites, sprites.make_overlay_sprite(
        "cfh-ov-pump-" .. idx .. "-" .. sfx,
        "flow-frame-" .. sfx .. ".png",
        "flow-arrow-" .. sfx .. ".png",
        ptint
      ))
    end
  end

  for _, sfx in ipairs(dirs) do
    table.insert(overlay_sprites, sprites.make_overlay_sprite(
      "cfh-ov-valve-" .. sfx,
      "valve-frame-" .. sfx .. ".png",
      "valve-arrow-" .. sfx .. ".png",
      final_valve_trim
    ))
  end

  data:extend(overlay_sprites)
end

-- =========================================================================
-- Pipe tier connection isolation (`cfh-isolate-pipe-tiers`)
-- =========================================================================

if shared.ISOLATE_PIPE_TIERS then
  -- 1. Assign dedicated single categories to tier-owned source pipes (e.g. Nullius Mk 1/2/3 pipes)
  for _, tier in ipairs(shared.TIERS) do
    local cat = shared.tier_connection_category(tier.id)
    if tier.owns_source_pipes and cat ~= "default" then
      local reg = tier.regular_pipe_item and data.raw.pipe and data.raw.pipe[tier.regular_pipe_item]
      local ptg = tier.source_pipe and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][tier.source_pipe]
      for _, ent in ipairs({ reg, ptg }) do
        if ent and ent.fluid_box and ent.fluid_box.pipe_connections then
          for _, pc in ipairs(ent.fluid_box.pipe_connections) do
            if pc.connection_type == nil or pc.connection_type == "normal" or pc.connection_type == "underground" then
              pc.connection_category = cat
            end
          end
        end
      end
    end
  end

  -- 2. Allow all non-pipe entities (machines, tanks, pumps, valves, offshore pumps, infinity pipes, etc.)
  -- whose normal connections accept "default" to connect to every custom tier category.
  local extra_cats = shared.all_custom_tier_categories()
  if #extra_cats > 0 then
    local function patch_normal_pc(pc)
      if not (pc and type(pc) == "table") then return end
      if pc.connection_type ~= nil and pc.connection_type ~= "normal" then return end

      local cats = {}
      local seen = {}
      local has_default = false
      if pc.connection_category == nil then
        has_default = true
        table.insert(cats, "default")
        seen["default"] = true
      elseif type(pc.connection_category) == "string" then
        if pc.connection_category == "default" then
          has_default = true
        end
        table.insert(cats, pc.connection_category)
        seen[pc.connection_category] = true
      elseif type(pc.connection_category) == "table" then
        for _, c in ipairs(pc.connection_category) do
          if c == "default" then
            has_default = true
          end
          if not seen[c] then
            seen[c] = true
            table.insert(cats, c)
          end
        end
      end

      if not has_default then return end
      for _, ec in ipairs(extra_cats) do
        if not seen[ec] then
          seen[ec] = true
          table.insert(cats, ec)
        end
      end
      pc.connection_category = cats
    end

    local function patch_fluid_box(fb)
      if type(fb) == "table" and type(fb.pipe_connections) == "table" then
        for _, pc in ipairs(fb.pipe_connections) do
          patch_normal_pc(pc)
        end
      end
    end

    local SINGLE_FB_FIELDS = { "fluid_box", "output_fluid_box", "input_fluid_box", "fuel_fluid_box", "oxidizer_fluid_box" }
    for proto_type, type_table in pairs(data.raw) do
      if proto_type ~= "pipe" and proto_type ~= "pipe-to-ground" and type(type_table) == "table" then
        for ename, proto in pairs(type_table) do
          if type(proto) == "table" and not (type(ename) == "string" and ename:match("^cfh%-")) then
            for _, field in ipairs(SINGLE_FB_FIELDS) do
              if proto[field] then
                patch_fluid_box(proto[field])
              end
            end
            if type(proto.fluid_boxes) == "table" then
              for _, fb in pairs(proto.fluid_boxes) do
                patch_fluid_box(fb)
              end
            end
            if type(proto.energy_source) == "table" then
              patch_fluid_box(proto.energy_source.fluid_box)
              patch_fluid_box(proto.energy_source.output_fluid_box)
            end
          end
        end
      end
    end
  end
end
