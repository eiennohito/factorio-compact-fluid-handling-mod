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

for _, vcfg in ipairs(shared.VALVES) do
  local valve_item = data.raw.item and data.raw.item[vcfg.name] or nil
  if valve_item then
    local fallback_pipe_item = shared.TIERS[1] and shared.TIERS[1].regular_pipe_item or "pipe"
    local src = (vcfg.source_valve and data.raw.item[vcfg.source_valve])
      or data.raw.item[fallback_pipe_item]
      or data.raw.item["pipe"]
    if src and src.stack_size then
      valve_item.stack_size = src.stack_size
    end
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

-- Piggyback on each source valve's flow_rate, threshold, volume, health, resistances, and valves-lib description.
if data.raw.valve then
  for _, vcfg in ipairs(shared.VALVES) do
    local src_valve = vcfg.source_valve and data.raw.valve[vcfg.source_valve] or nil
    local resolved_rate = (src_valve and src_valve.flow_rate) or vcfg.default_flow_rate or 20
    local resolved_threshold = (vcfg.mode ~= "one-way") and ((src_valve and src_valve.threshold) or vcfg.threshold) or nil
    local resolved_volume = (src_valve and src_valve.fluid_box and src_valve.fluid_box.volume) or nil
    local resolved_health = (src_valve and src_valve.max_health) or nil
    local resolved_res = (src_valve and src_valve.resistances) or nil
    local desc_key = vcfg.desc_key or "entity-description.cfh-ug-one-way-valve"

    local v_auto = data.raw["storage-tank"] and data.raw["storage-tank"][vcfg.name .. "-auto"] or nil
    if v_auto then
      if resolved_volume and v_auto.fluid_box then
        v_auto.fluid_box.volume = resolved_volume
      end
      if resolved_health then
        v_auto.max_health = resolved_health
      end
      if resolved_res then
        v_auto.resistances = util.table.deepcopy(resolved_res)
      end
    end

    for _, v in ipairs(shared.flow_control_variants(vcfg)) do
      local ve = data.raw.valve[v.name]
      if ve then
        ve.flow_rate = resolved_rate
        if resolved_threshold ~= nil then
          ve.threshold = resolved_threshold
        end
        if resolved_volume and ve.fluid_box then
          ve.fluid_box.volume = resolved_volume
        end
        if resolved_health then
          ve.max_health = resolved_health
        end
        if resolved_res then
          ve.resistances = util.table.deepcopy(resolved_res)
        end
        if vcfg.register_valves_lib then
          ve.localised_description = { "", { desc_key, tostring(vcfg.distance) }, " ", { "valves.more-in-factoriopedia" } }
        end
      end
    end
  end
end

-- =========================================================================
-- Sync GTU/UTU/Valve pipe_covers & source pipe pictures for each tier
-- =========================================================================

for _, tier in ipairs(shared.TIERS) do
  local src_ptg = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][tier.source_pipe]
  local covers = src_ptg and src_ptg.fluid_box and src_ptg.fluid_box.pipe_covers
  local covers_frozen = src_ptg and src_ptg.fluid_box and src_ptg.fluid_box.pipe_covers_frozen
  local src_pics = src_ptg and src_ptg.pictures
  local reg_pipe_name = tier.regular_pipe_entity or tier.regular_pipe_item
  local src_pipe = reg_pipe_name and data.raw.pipe and data.raw.pipe[reg_pipe_name]
  local src_pipe_pics = src_pipe and src_pipe.pictures

  if covers or covers_frozen or src_pics or src_pipe_pics then
    local gtu_auto = data.raw["storage-tank"] and data.raw["storage-tank"][shared.auto_name(tier.id, "gtu")]
    if gtu_auto then
      if gtu_auto.fluid_box then
        if covers then
          gtu_auto.fluid_box.pipe_covers = util.table.deepcopy(covers)
        end
        if covers_frozen then
          gtu_auto.fluid_box.pipe_covers_frozen = util.table.deepcopy(covers_frozen)
        end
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
      for _, gname in ipairs(shared.all_real_entity_names(tier.id, "gtu", mask)) do
        local gtu_real = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][gname]
        if gtu_real then
          if gtu_real.fluid_box then
            if covers then
              gtu_real.fluid_box.pipe_covers = util.table.deepcopy(covers)
            end
            if covers_frozen then
              gtu_real.fluid_box.pipe_covers_frozen = util.table.deepcopy(covers_frozen)
            end
          end
          if src_pics then
            gtu_real.integration_patch_render_layer = "floor"
            gtu_real.integration_patch = sprites.make_connector_plate_pictures(tier, "gtu", mask)
            gtu_real.pictures = sprites.make_connector_top_pictures(tier, "gtu", mask, src_pics, src_pipe_pics)
          end
        end
      end
      local gtu_prev = data.raw["storage-tank"] and data.raw["storage-tank"][shared.preview_name(tier.id, "gtu", mask)]
      if gtu_prev then
        if gtu_prev.fluid_box then
          if covers then
            gtu_prev.fluid_box.pipe_covers = util.table.deepcopy(covers)
          end
          if covers_frozen then
            gtu_prev.fluid_box.pipe_covers_frozen = util.table.deepcopy(covers_frozen)
          end
        end
        if src_pics and gtu_prev.pictures then
          gtu_prev.pictures.picture = sprites.make_connector_pictures(tier, "gtu", mask, src_pics, src_pipe_pics)
        end
      end
      local gtu_prev_f = data.raw.furnace and data.raw.furnace[shared.preview_name(tier.id, "gtu", mask)]
      if gtu_prev_f then
        if gtu_prev_f.fluid_boxes and gtu_prev_f.fluid_boxes[1] then
          if covers then
            gtu_prev_f.fluid_boxes[1].pipe_covers = util.table.deepcopy(covers)
          end
          if covers_frozen then
            gtu_prev_f.fluid_boxes[1].pipe_covers_frozen = util.table.deepcopy(covers_frozen)
          end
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
          if gtu_bp.fluid_boxes and gtu_bp.fluid_boxes[1] then
            if covers then
              gtu_bp.fluid_boxes[1].pipe_covers = util.table.deepcopy(covers)
            end
            if covers_frozen then
              gtu_bp.fluid_boxes[1].pipe_covers_frozen = util.table.deepcopy(covers_frozen)
            end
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

local final_valve_trims = {}
for _, vcfg_sprite in ipairs(shared.VALVES) do
  final_valve_trims[vcfg_sprite.id] = util.table.deepcopy(vcfg_sprite.trim_tint)
end
local final_pump_trims = {}
for _, pcfg in ipairs(shared.PUMPS) do
  final_pump_trims[pcfg.id] = util.table.deepcopy(pcfg.trim_tint)
end

for _, vcfg_sprite in ipairs(shared.VALVES) do
  local v_trim = final_valve_trims[vcfg_sprite.id]
  local v_anims = sprites.make_valve_animations(vcfg_sprite.plate_tint, v_trim, nil, vcfg_sprite.regular_pipe_name)
  local v_plate = sprites.make_hatch_plate_pictures(vcfg_sprite.plate_tint, v_trim)
  local v_top_anims = sprites.make_valve_top_animations(vcfg_sprite.plate_tint, v_trim, nil, vcfg_sprite.regular_pipe_name)
  for _, v in ipairs(shared.flow_control_variants(vcfg_sprite)) do
    local ve = data.raw.valve and data.raw.valve[v.name]
    if ve then
      ve.integration_patch_render_layer = "floor"
      ve.integration_patch = util.table.deepcopy(v_plate)
      ve.animations = util.table.deepcopy(v_top_anims)
    end
  end
  local valve_auto = data.raw["storage-tank"] and data.raw["storage-tank"][vcfg_sprite.name .. "-auto"]
  if valve_auto and valve_auto.pictures then
    valve_auto.pictures.picture = util.table.deepcopy(v_anims)
  end
end

-- =========================================================================
-- Artisanal Reskins compatibility (reskins-framework / pack reskin addons)
-- =========================================================================

if mods["reskins-framework"] then
  local rf_tiers = require("__reskins-framework__.api.tiers")

  ---@param c? CFH.ColorRGBA
  ---@return CFH.ColorRGBA?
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

  ---@param c CFH.ColorRGBA
  ---@param amt number
  ---@return CFH.ColorRGBA
  local function brighten_color(c, amt)
    return {
      r = c.r + (1 - c.r) * amt,
      g = c.g + (1 - c.g) * amt,
      b = c.b + (1 - c.b) * amt,
      a = 1,
    }
  end

  ---@param ref_name? string
  ---@param default_tier integer
  ---@param prog_tier integer
  ---@return integer
  local function resolve_tier_number(ref_name, default_tier, prog_tier)
    local src = ref_name and (
      (data.raw.pipe and data.raw.pipe[ref_name])
      or (data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][ref_name])
      or (data.raw.pump and data.raw.pump[ref_name])
    ) or nil
    if src and type(src.icons) == "table" and #src.icons > 0 then
      local ok, t = pcall(rf_tiers.get_tier_from_icons, src.icons)
      if ok and type(t) == "number" and t >= 0 then
        return t
      end
    end
    return rf_tiers.get_tier({ tier = default_tier, prog_tier = prog_tier or default_tier })
  end

  ---@param icons? table[]
  ---@param reskins_tier? integer
  ---@param is_pipe? boolean
  ---@return table[]?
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
      local reskins_tier = resolve_tier_number(ref_pipe, spec.default_tier, spec.prog_tier)
      local trim_tint = normalize_color(rf_tiers.get_tint(reskins_tier)) or tier.trim_tint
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
          for _, rname in ipairs(shared.all_real_entity_names(tier.id, kind, mask)) do
            local re = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][rname]
            if re then
              re.integration_patch_render_layer = "floor"
              re.integration_patch = sprites.make_connector_plate_pictures(palette_tier, kind, mask)
              re.pictures = sprites.make_connector_top_pictures(palette_tier, kind, mask)
              re.icons = util.table.deepcopy(labeled_icons)
            end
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

      ---@type any
      local tech = tier.tech_name and data.raw.technology and data.raw.technology[tier.tech_name]
      if tech then
        tech.icons = sprites.make_tech_icons(palette_tier)
      end
    end
  end

  for _, pcfg in ipairs(shared.PUMPS) do
    local rspec = pcfg.reskin
    if rspec and ((not rspec.required_mod) or mods[rspec.required_mod]) then
      local ptier = resolve_tier_number(rspec.ref_pipe, rspec.default_tier, rspec.prog_tier)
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

  for vid, vtint in pairs(final_valve_trims) do
    for _, sfx in ipairs(dirs) do
      table.insert(overlay_sprites, sprites.make_overlay_sprite(
        "cfh-ov-valve-" .. vid .. "-" .. sfx,
        "valve-frame-" .. sfx .. ".png",
        "valve-arrow-" .. sfx .. ".png",
        vtint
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
    ---@param pc table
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

    ---@param fb? table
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

-- =========================================================================
-- Space Age / Aquilo heating_energy scaling & underground collision re-sync
-- =========================================================================

do
  ---@param val? string | number
  ---@return number?
  local function parse_energy_kw(val)
    if type(val) == "number" then
      return val / 1000
    end
    if type(val) ~= "string" then
      return nil
    end
    local num, unit = val:match("^%s*([%d%.]+)%s*([kKmMgG]?[wW])%s*$")
    if not num then return nil end
    local n = tonumber(num)
    if not n then return nil end
    local u = unit:lower()
    if u == "w" then return n / 1000 end
    if u == "kw" then return n end
    if u == "mw" then return n * 1000 end
    if u == "gw" then return n * 1000000 end
    return nil
  end

  ---@param n number
  ---@return integer
  local function round_up_10(n)
    return math.ceil(n / 10) * 10
  end

  ---@param ptg? table
  ---@return number?
  local function extract_ug_reach(ptg)
    if ptg and ptg.fluid_box and ptg.fluid_box.pipe_connections then
      for _, pc in ipairs(ptg.fluid_box.pipe_connections) do
        if pc.connection_type == "underground" and pc.max_underground_distance then
          return pc.max_underground_distance
        end
      end
    end
    return 10
  end

  ---@param ptg? table
  ---@return table?
  local function extract_ug_collision_mask(ptg)
    if ptg and ptg.fluid_box and ptg.fluid_box.pipe_connections then
      for _, pc in ipairs(ptg.fluid_box.pipe_connections) do
        if pc.connection_type == "underground" and pc.underground_collision_mask then
          return util.table.deepcopy(pc.underground_collision_mask)
        end
      end
    end
    if mods and mods["space-age"] then
      local vptg = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"]["pipe-to-ground"]
      if vptg and vptg.fluid_box and vptg.fluid_box.pipe_connections then
        for _, pc in ipairs(vptg.fluid_box.pipe_connections) do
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
  local function apply_ug_coll(fb, mask)
    if not (fb and fb.pipe_connections and mask) then return end
    for _, pc in ipairs(fb.pipe_connections) do
      if pc.connection_type == "underground" then
        pc.underground_collision_mask = util.table.deepcopy(mask)
      end
    end
  end

  local vanilla_ptg = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"]["pipe-to-ground"]
  local vanilla_kw = parse_energy_kw(vanilla_ptg and vanilla_ptg.heating_energy)
  local vanilla_reach = extract_ug_reach(vanilla_ptg)
  local tier_per_port_kw = {}

  for _, tier in ipairs(shared.TIERS) do
    local src_ptg = (data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][tier.source_pipe]) or vanilla_ptg
    local ug_coll = extract_ug_collision_mask(src_ptg)
    local src_kw = parse_energy_kw(src_ptg and src_ptg.heating_energy) or (mods and mods["space-age"] and vanilla_kw) or nil
    local src_reach = extract_ug_reach(src_ptg)

    for _, kind in ipairs({ "gtu", "utu" }) do
      local reach = shared.tier_distance(tier.id, kind)
      local auto_ent = data.raw["storage-tank"] and data.raw["storage-tank"][shared.auto_name(tier.id, kind)]
      if auto_ent then
        auto_ent.heating_energy = nil
        apply_ug_coll(auto_ent.fluid_box, ug_coll)
      end

      for mask = 0, 15 do
        for _, rname in ipairs(shared.all_real_entity_names(tier.id, kind, mask)) do
          local real = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][rname]
          if real then
            apply_ug_coll(real.fluid_box, ug_coll)
            if src_kw and src_kw > 0 then
              local per_port_kw = src_kw * math.max(1, reach / math.max(1, src_reach))
              if vanilla_kw and vanilla_kw > 0 then
                per_port_kw = math.max(per_port_kw, vanilla_kw * math.max(1, reach / math.max(1, vanilla_reach)))
              end
              local ports = math.max(1, shared.mask_popcount(mask))
              real.heating_energy = tostring(round_up_10(per_port_kw * ports)) .. "kW"
            end
          end
        end

        local pname = shared.preview_name(tier.id, kind, mask)
        local prev_t = data.raw["storage-tank"] and data.raw["storage-tank"][pname]
        if prev_t then
          prev_t.heating_energy = nil
          apply_ug_coll(prev_t.fluid_box, ug_coll)
        end
        local prev_f = data.raw.furnace and data.raw.furnace[pname]
        if prev_f then
          prev_f.heating_energy = nil
          if prev_f.fluid_boxes and prev_f.fluid_boxes[1] then
            apply_ug_coll(prev_f.fluid_boxes[1], ug_coll)
          end
        end

        if kind == "gtu" and shared.is_chiral_gtu_mask(mask) then
          local bp_ent = data.raw.furnace and data.raw.furnace[shared.bp_entity_name(tier.id, mask)]
          if bp_ent then
            bp_ent.heating_energy = nil
            if bp_ent.fluid_boxes and bp_ent.fluid_boxes[1] then
              apply_ug_coll(bp_ent.fluid_boxes[1], ug_coll)
            end
          end
        end
      end
    end

    if src_kw and src_kw > 0 then
      local per_port = src_kw * math.max(1, tier.utu_distance / math.max(1, src_reach))
      if vanilla_kw and vanilla_kw > 0 then
        per_port = math.max(per_port, vanilla_kw * math.max(1, tier.utu_distance / math.max(1, vanilla_reach)))
      end
      tier_per_port_kw[tier.id] = per_port
    end
  end

  for _, vcfg_sa in ipairs(shared.VALVES) do
    local v_tier = shared.TIER_MAP[vcfg_sa.tier_id]
    local v_src_ptg = v_tier and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][v_tier.source_pipe] or nil
    local v_ug_coll = extract_ug_collision_mask(v_src_ptg)
    local v_auto = data.raw["storage-tank"] and data.raw["storage-tank"][vcfg_sa.name .. "-auto"]
    if v_auto then
      v_auto.heating_energy = nil
      apply_ug_coll(v_auto.fluid_box, v_ug_coll)
    end
    local per_port = tier_per_port_kw[vcfg_sa.tier_id]
    local src_valve = (vcfg_sa.source_valve and data.raw.valve and data.raw.valve[vcfg_sa.source_valve])
      or (data.raw.valve and data.raw.valve["one-way-valve"])
      or nil
    local v_base_kw = parse_energy_kw(src_valve and src_valve.heating_energy) or 20
    for _, v in ipairs(shared.flow_control_variants(vcfg_sa)) do
      local ve = data.raw.valve and data.raw.valve[v.name]
      if ve then
        apply_ug_coll(ve.fluid_box, v_ug_coll)
        if per_port then
          ve.heating_energy = tostring(round_up_10(v_base_kw + 2 * per_port)) .. "kW"
        end
      end
    end
  end

  for _, pcfg in ipairs(shared.PUMPS) do
    local p_tier = shared.TIER_MAP[pcfg.tier_id]
    local p_src_ptg = (pcfg.sync_extent_pipe and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][pcfg.sync_extent_pipe])
      or (p_tier and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][p_tier.source_pipe])
      or nil
    local p_ug_coll = extract_ug_collision_mask(p_src_ptg)
    local p_auto = data.raw["storage-tank"] and data.raw["storage-tank"][pcfg.name .. "-auto"]
    if p_auto then
      p_auto.heating_energy = nil
      apply_ug_coll(p_auto.fluid_box, p_ug_coll)
    end
    local per_port = tier_per_port_kw[pcfg.tier_id]
    local src_p = (pcfg.source_pump and data.raw.pump and data.raw.pump[pcfg.source_pump])
      or (data.raw.pump and data.raw.pump["pump"])
      or nil
    local p_base_kw = parse_energy_kw(src_p and src_p.heating_energy) or 30
    for _, v in ipairs(shared.flow_control_variants(pcfg)) do
      for _, ep_name in ipairs({ v.name, v.cv_name }) do
        local pe = data.raw.pump and data.raw.pump[ep_name]
        if pe then
          apply_ug_coll(pe.fluid_box, p_ug_coll)
          if per_port then
            pe.heating_energy = tostring(round_up_10(p_base_kw + 2 * per_port)) .. "kW"
          end
        end
      end
      if v.gauge_base then
        for _, sfx in ipairs({ "-input", "-output" }) do
          local ge = data.raw["storage-tank"] and data.raw["storage-tank"][v.gauge_base .. sfx]
          if ge then
            ge.next_upgrade = nil
            ge.heating_energy = nil
            apply_ug_coll(ge.fluid_box, p_ug_coll)
          end
        end
      end
    end
  end

  if data.raw["pipe-to-ground"] then
    for ename, proto in pairs(data.raw["pipe-to-ground"]) do
      if type(ename) == "string" and ename:match("^cfh%-guide%-") then
        proto.heating_energy = nil
      end
    end
  end
end

-- =========================================================================
-- Vanilla / modded pipe-to-ground cursor proxies (`cfh-ptg-auto-*`)
-- Redirects item.place_result to a hidden proxy whose underground ports use
-- the matching `cfh-guide*` category so yellow/green guides appear toward
-- nearby compatible CFH connectors and opposing underground pipes.
-- =========================================================================

do
  local HAS_SE = (mods and mods["space-exploration"] ~= nil)
  local hidden_prefix = (shared.PACK_CONFIG.defaults.guide_order_prefix == "cube") and "cube-" or ""

  ---@param flags? string[]
  ---@param flag string
  ---@return boolean
  local function has_flag(flags, flag)
    if type(flags) ~= "table" then return false end
    for i = 1, #flags do
      if flags[i] == flag then
        return true
      end
    end
    return false
  end

  local cat_to_guide = {}
  if shared.ISOLATE_PIPE_TIERS then
    for _, tier in ipairs(shared.TIERS) do
      local cat = shared.tier_connection_category(tier.id)
      if not cat_to_guide[cat] then
        cat_to_guide[cat] = {
          guide_cat = shared.tier_guide_category(tier.id),
          tier_id = tier.id,
          max_reach = shared.tier_max_reach(tier.id),
          source_pipe = tier.source_pipe,
          volume = tier.volume,
          order_base = tier.order or tier.id,
        }
      end
    end
  else
    cat_to_guide["default"] = {
      guide_cat = "cfh-guide",
      tier_id = nil,
      max_reach = shared.MAX_CFH_REACH,
      source_pipe = "pipe-to-ground",
      volume = 100,
      order_base = shared.PACK_CONFIG.defaults.guide_order_prefix,
    }
  end

  local ptg_items = {}
  if data.raw.item and data.raw["pipe-to-ground"] then
    for _, item in pairs(data.raw.item) do
      if type(item) == "table"
        and item.hidden ~= true
        and (not has_flag(item.flags, "only-in-cursor"))
        and type(item.place_result) == "string" then
        local ptg_name = item.place_result
        if not ptg_name:match("^cfh%-") then
          local ptg = data.raw["pipe-to-ground"][ptg_name]
          if ptg
            and ptg.hidden ~= true
            and ptg.minable
            and (not has_flag(ptg.flags, "not-selectable-in-game"))
            and (not has_flag(ptg.flags, "not-blueprintable")) then
            local pcs = ptg.fluid_box and ptg.fluid_box.pipe_connections
            if type(pcs) == "table" then
              local ug_count = 0
              local all_supported = true
              for _, pc in ipairs(pcs) do
                if pc.connection_type == "underground" then
                  if (pc.max_underground_distance or 0) > 0 then
                    ug_count = ug_count + 1
                    local pcat = (type(pc.connection_category) == "string") and pc.connection_category or "default"
                    if not cat_to_guide[pcat] then
                      all_supported = false
                      break
                    end
                  else
                    all_supported = false
                    break
                  end
                end
              end
              if ug_count > 0 and all_supported then
                local bucket = ptg_items[ptg_name]
                if not bucket then
                  bucket = {}
                  ptg_items[ptg_name] = bucket
                end
                table.insert(bucket, item)
              end
            end
          end
        end
      end
    end
  end

  local to_extend = {}
  local needed_max_reach = {}
  local guide_cat_info = {}
  for _, ginfo in pairs(cat_to_guide) do
    if not guide_cat_info[ginfo.guide_cat] then
      guide_cat_info[ginfo.guide_cat] = ginfo
    end
  end

  for ptg_name, items in pairs(ptg_items) do
    local ptg = data.raw["pipe-to-ground"][ptg_name]
    local primary_item = items[1]
    for i = 1, #items do
      if items[i].name == ptg_name then
        primary_item = items[i]
        break
      end
    end

    -- Preserve entity placement and menu metadata before redirecting item.place_result
    if ptg.placeable_by == nil then
      if #items == 1 then
        ptg.placeable_by = { item = items[1].name, count = 1 }
      else
        local pb = {}
        for i = 1, #items do
          table.insert(pb, { item = items[i].name, count = 1 })
        end
        ptg.placeable_by = pb
      end
    end
    if ptg.subgroup == nil and primary_item.subgroup ~= nil then
      ptg.subgroup = primary_item.subgroup
    end
    if ptg.order == nil and primary_item.order ~= nil then
      ptg.order = "z-" .. primary_item.order
    end

    local auto_name = shared.ptg_auto_name(ptg_name)
    local auto_ptg = util.table.deepcopy(ptg)
    auto_ptg.name = auto_name
    auto_ptg.localised_name = ptg.localised_name and util.table.deepcopy(ptg.localised_name) or { "entity-name." .. ptg_name }
    auto_ptg.localised_description = ptg.localised_description and util.table.deepcopy(ptg.localised_description) or nil
    auto_ptg.hidden = true
    auto_ptg.hidden_in_factoriopedia = true
    auto_ptg.factoriopedia_alternative = ptg_name
    auto_ptg.deconstruction_alternative = ptg_name
    auto_ptg.subgroup = "other"
    auto_ptg.order = hidden_prefix .. "cfh-z-ptg-" .. ptg_name
    auto_ptg.next_upgrade = nil
    auto_ptg.heating_energy = nil
    local auto_flags = ptg.flags and util.table.deepcopy(ptg.flags) or { "placeable-neutral", "player-creation" }
    if not has_flag(auto_flags, "not-upgradable") then
      table.insert(auto_flags, "not-upgradable")
    end
    auto_ptg.flags = auto_flags
    auto_ptg.placeable_by = util.table.deepcopy(ptg.placeable_by)

    for _, pc in ipairs(auto_ptg.fluid_box.pipe_connections) do
      if pc.connection_type == "underground" then
        local pcat = (type(pc.connection_category) == "string") and pc.connection_category or "default"
        local ginfo = cat_to_guide[pcat]
        pc.connection_category = ginfo.guide_cat
        local dist = pc.max_underground_distance or 0
        if dist > ginfo.max_reach then
          local prev = needed_max_reach[ginfo.guide_cat] or ginfo.max_reach
          if dist > prev then
            needed_max_reach[ginfo.guide_cat] = dist
          end
        end
      end
    end

    for i = 1, #items do
      items[i].place_result = auto_name
    end
    table.insert(to_extend, auto_ptg)
  end

  local guide_prefix = shared.PACK_CONFIG.defaults.guide_order_prefix
  local base_ptg_default = data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"]["pipe-to-ground"]
  for gcat, needed in pairs(needed_max_reach) do
    local ginfo = guide_cat_info[gcat]
    local capped = math.min(needed, 255)
    local src = (ginfo.source_pipe and data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][ginfo.source_pipe]) or base_ptg_default
    if src and capped > ginfo.max_reach then
      for d = ginfo.max_reach + 1, capped do
        local gname = shared.ISOLATE_PIPE_TIERS and ginfo.tier_id
          and (shared.MOD_PREFIX .. "guide-" .. ginfo.tier_id .. "-d" .. tostring(d))
          or (shared.MOD_PREFIX .. "guide-d" .. tostring(d))
        if not (data.raw["pipe-to-ground"] and data.raw["pipe-to-ground"][gname]) then
          local guide = util.table.deepcopy(src)
          guide.name = gname
          guide.icons = util.table.deepcopy(src.icons)
          guide.icon = src.icon
          guide.icon_size = src.icon_size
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
            volume = ginfo.volume or 100,
            pipe_connections = {
              {
                connection_type = "underground",
                direction = defines.direction.north,
                position = { 0, 0 },
                max_underground_distance = d,
                hide_connection_info = true,
                connection_category = gcat,
              },
            },
          }
          if guide_prefix then
            guide.order = (ginfo.order_base or guide_prefix) .. "-z-guide-" .. tostring(d)
          end
          table.insert(to_extend, guide)
        end
      end
    end
  end

  if #to_extend > 0 then
    data:extend(to_extend)
  end
end

compat.run_hook("on_data_final_fixes", { shared = shared, sprites = sprites })
