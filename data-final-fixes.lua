-- Data-final-fixes stage: dynamically sync item stack sizes, valve flow rate,
-- pipe_covers, and Artisanal Reskins palettes/tier labels after all mods have run.

local compat = require("compat.init")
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

local valve_item = shared.VALVE and data.raw.item and data.raw.item[shared.VALVE.name] or nil
if valve_item then
  local fallback_pipe_item = shared.TIERS[1] and shared.TIERS[1].regular_pipe_item or "pipe"
  local src = (shared.VALVE.source_valve and data.raw.item[shared.VALVE.source_valve])
    or data.raw.item[fallback_pipe_item]
    or data.raw.item["pipe"]
  if src and src.stack_size then
    valve_item.stack_size = src.stack_size
  end
end

for _, pcfg in ipairs(shared.PUMPS) do
  local item = data.raw.item and data.raw.item[pcfg.name]
  if item then
    local src = (pcfg.source_pump and data.raw.item[pcfg.source_pump])
      or data.raw.item["pump"]
      or data.raw.item["pipe"]
    if src and src.stack_size then
      item.stack_size = src.stack_size
    end
  end
end

if shared.VALVE and data.raw.valve then
  local setting = settings.startup["cfh-ug-valve-flow-rate"]
  local override_per_sec = setting and setting.value or 0
  local resolved_rate
  if override_per_sec > 0 then
    resolved_rate = override_per_sec / 60
  else
    local src_name = shared.VALVE.source_valve
    local src_valve = src_name and data.raw.valve[src_name] or nil
    if src_valve and src_valve.flow_rate then
      resolved_rate = src_valve.flow_rate
    else
      resolved_rate = shared.VALVE.default_flow_rate or (300 / 60)
    end
  end
  for _, v in ipairs(shared.flow_control_variants(shared.VALVE)) do
    local ve = data.raw.valve[v.name]
    if ve then
      ve.flow_rate = resolved_rate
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
  local reg_pipe_name = tier.regular_pipe_entity or tier.regular_pipe_item
  local src_pipe = reg_pipe_name and data.raw.pipe and data.raw.pipe[reg_pipe_name]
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
          gtu_real.integration_patch_render_layer = "floor"
          gtu_real.integration_patch = sprites.make_connector_plate_pictures(tier, "gtu", mask)
          gtu_real.pictures = sprites.make_connector_top_pictures(tier, "gtu", mask, src_pics, src_pipe_pics)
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
          utu_real.integration_patch_render_layer = "floor"
          utu_real.integration_patch = sprites.make_connector_plate_pictures(tier, "utu", mask)
          utu_real.pictures = sprites.make_connector_top_pictures(tier, "utu", mask, src_pics, src_pipe_pics)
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

local final_valve_trim = shared.VALVE and util.table.deepcopy(shared.VALVE.trim_tint) or nil
local final_pump_trims = {}
for _, pcfg in ipairs(shared.PUMPS) do
  final_pump_trims[pcfg.id] = util.table.deepcopy(pcfg.trim_tint)
end

if shared.VALVE then
  local vcfg = shared.VALVE
  local v_anims = sprites.make_valve_animations(vcfg.plate_tint, final_valve_trim, nil, vcfg.regular_pipe_name)
  local v_plate = sprites.make_hatch_plate_pictures(vcfg.plate_tint, final_valve_trim)
  local v_top_anims = sprites.make_valve_top_animations(vcfg.plate_tint, final_valve_trim, nil, vcfg.regular_pipe_name)
  for _, v in ipairs(shared.flow_control_variants(vcfg)) do
    local ve = data.raw.valve and data.raw.valve[v.name]
    if ve then
      ve.integration_patch_render_layer = "floor"
      ve.integration_patch = util.table.deepcopy(v_plate)
      ve.animations = util.table.deepcopy(v_top_anims)
    end
  end
  local valve_auto = data.raw["storage-tank"] and data.raw["storage-tank"][vcfg.name .. "-auto"]
  if valve_auto and valve_auto.pictures then
    valve_auto.pictures.picture = util.table.deepcopy(v_anims)
  end
end

-- =========================================================================
-- Artisanal Reskins compatibility (reskins-framework / pack reskin addons)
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

  for _, tier in ipairs(shared.TIERS) do
    local spec = tier.reskin
    if spec and ((not spec.required_mod) or mods[spec.required_mod]) then
      local ref_pipe = spec.ref_pipe or tier.regular_pipe_entity or tier.regular_pipe_item
      local reskins_tier = resolve_tier_number(ref_pipe, spec.default_tier)
      local trim_tint = normalize_color(rf_tiers.get_tint(reskins_tier))
      local plate_tint = spec.plate_tint or tier.plate_tint
      local arrow_tint = brighten_color(trim_tint, spec.arrow_boost or 0.30)
      local palette_tier = {
        id = tier.id,
        source_pipe = tier.source_pipe,
        regular_pipe_item = tier.regular_pipe_item,
        regular_pipe_entity = tier.regular_pipe_entity,
        plate_tint = plate_tint,
        trim_tint = trim_tint,
        arrow_tint = arrow_tint,
        source_pipe_tint = tier.source_pipe_tint,
        pit_pipe_tint = tier.pit_pipe_tint,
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
            re.integration_patch_render_layer = "floor"
            re.integration_patch = sprites.make_connector_plate_pictures(palette_tier, kind, mask)
            re.pictures = sprites.make_connector_top_pictures(palette_tier, kind, mask)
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

  for _, pcfg in ipairs(shared.PUMPS) do
    local rspec = pcfg.reskin
    if rspec and ((not rspec.required_mod) or mods[rspec.required_mod]) then
      local ptier = resolve_tier_number(rspec.ref_pipe, rspec.default_tier)
      local ptrim = normalize_color(rf_tiers.get_tint(ptier))
      local plate_tint = rspec.plate_tint or pcfg.plate_tint
      final_pump_trims[pcfg.id] = util.table.deepcopy(ptrim)
      local picons = maybe_label_icons(sprites.make_pump_icons(plate_tint, ptrim), ptier, false)
      local pplate = sprites.make_hatch_plate_pictures(plate_tint, ptrim)
      local panims = sprites.make_pump_top_animations(plate_tint, ptrim)
      for _, v in ipairs(shared.flow_control_variants(pcfg)) do
        for _, ep_name in ipairs({ v.name, v.cv_name }) do
          local pe = data.raw.pump and data.raw.pump[ep_name]
          if pe then
            pe.integration_patch_render_layer = "floor"
            pe.integration_patch = util.table.deepcopy(pplate)
            pe.animations = util.table.deepcopy(panims)
            pe.icons = util.table.deepcopy(picons)
          end
        end
      end
      local pe_auto = data.raw["storage-tank"] and data.raw["storage-tank"][pcfg.name .. "-auto"]
      if pe_auto then
        if pe_auto.pictures then
          pe_auto.pictures.picture = sprites.make_pump_pictures(plate_tint, ptrim)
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

  if shared.HAS_UG_VALVE then
    for _, sfx in ipairs(dirs) do
      table.insert(overlay_sprites, sprites.make_overlay_sprite(
        "cfh-ov-valve-" .. sfx,
        "valve-frame-" .. sfx .. ".png",
        "valve-arrow-" .. sfx .. ".png",
        final_valve_trim
      ))
    end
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
      local targets = {}
      for _, pname in ipairs(tier.owned_pipes or {}) do
        local reg = data.raw.pipe and data.raw.pipe[pname]
        if reg then table.insert(targets, reg) end
      end
      for _, ugname in ipairs(tier.owned_ug_pipes or {}) do
        local ptg = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][ugname]
        if ptg then table.insert(targets, ptg) end
      end
      for _, ent in ipairs(targets) do
        if ent.fluid_box and ent.fluid_box.pipe_connections then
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
  if shared.PACK_CONFIG.defaults.patch_non_pipe_entities and #extra_cats > 0 then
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

compat.run_hook("on_data_final_fixes", { shared = shared, sprites = sprites })
