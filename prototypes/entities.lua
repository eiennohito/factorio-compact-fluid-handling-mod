-- Entity and hidden/cursor prototype definitions for Compact Fluid Handling.

local shared = require("shared")
local sprites = require("prototypes.sprites")

local D = defines.direction
local DIR_LIST = { D.north, D.east, D.south, D.west }
local BIT_FOR_DIR = { [D.north] = 1, [D.east] = 2, [D.south] = 4, [D.west] = 8 }
-- Alt-mode fluid icon placement (see dev/docs/internals/README.md).
-- GTU splits North vs East/South/West (`-d`) variants because `icon_draw_specification.shift`
-- cannot vary by direction; do NOT move `shared.GTU_PLATE_SHIFT` to chase icon centering.
local CFH_ICON_DRAW_SPEC         = { scale = 0.28, shift = { 0, 10.5 / 64 } }
local CFH_GTU_N_ICON_DRAW_SPEC   = { scale = 0.28, shift = { 0,  6.5 / 64 } }
local CFH_GTU_ESW_ICON_DRAW_SPEC = { scale = 0.28, shift = { 0, 13.5 / 64 } }
local HAS_SE = (mods and mods["space-exploration"] ~= nil)
local HIDDEN_ORDER_PREFIX = (shared.PACK_CONFIG.defaults.guide_order_prefix == "cube") and "cube-" or ""

---@param str string
---@return string
local function hidden_order(str)
  return HIDDEN_ORDER_PREFIX .. str
end

data:extend({
  {
    type = "recipe-category",
    name = "cfh-passthrough",
  },
})

---@param kind CFH.ConnectorKind
---@param local_mask CFH.BitMask
---@param ug_distance integer
---@param ug_category? string
---@param normal_category? string
---@param flow_dir? string
---@return table[]
local function build_pipe_connections(kind, local_mask, ug_distance, ug_category, normal_category, flow_dir)
  local conns = {}
  if kind == "gtu" then
    local nc = {
      direction = D.north,
      position = { 0, 0 },
    }
    if flow_dir then
      nc.flow_direction = flow_dir
    end
    if normal_category and normal_category ~= "default" then
      nc.connection_category = util.table.deepcopy(normal_category)
    end
    table.insert(conns, nc)
  end
  for _, dir in ipairs(DIR_LIST) do
    if shared.has_bit(local_mask, BIT_FOR_DIR[dir]) then
      local c = {
        connection_type = "underground",
        direction = dir,
        position = { 0, 0 },
        max_underground_distance = ug_distance,
        hide_connection_info = true,
      }
      if flow_dir then
        c.flow_direction = flow_dir
      end
      if ug_category and ug_category ~= "default" then
        c.connection_category = util.table.deepcopy(ug_category)
      end
      table.insert(conns, c)
    end
  end
  return conns
end

---@param kind CFH.ConnectorKind
---@param local_mask CFH.BitMask
---@param ug_distance integer
---@param ug_category? string
---@param normal_category? string
---@return table[]
local function build_furnace_pipe_connections(kind, local_mask, ug_distance, ug_category, normal_category)
  return build_pipe_connections(kind, local_mask, ug_distance, ug_category, normal_category, "input-output")
end

---@param gname string
---@param base_ptg table
---@param reach integer
---@param volume? number
---@param order_str? string
---@param guide_cat? string
---@return table
local function make_guide_entity(gname, base_ptg, reach, volume, order_str, guide_cat)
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
  if HAS_SE then
    guide.se_allow_in_space = true
  end
  guide.fluid_box = {
    volume = volume or 100,
    pipe_connections = build_pipe_connections("utu", 1, reach, guide_cat or "cfh-guide"),
  }
  if order_str then
    guide.order = order_str
  end
  return guide
end

local SIBLINGS_BY_KIND = { gtu = {}, utu = {} }
for _, t in ipairs(shared.TIERS) do
  for _, k in ipairs({ "gtu", "utu" }) do
    for m = 0, 15 do
      for _, rname in ipairs(shared.all_real_entity_names(t.id, k, m)) do
        table.insert(SIBLINGS_BY_KIND[k], rname)
      end
    end
  end
end

---@param tier CFH.TierConfig
---@return table
local function clone_base_pipe_to_ground(tier)
  local src = data.raw["pipe-to-ground"][tier.source_pipe] or data.raw["pipe-to-ground"]["pipe-to-ground"]
  return util.table.deepcopy(src)
end

---@param base_tank table
---@param base_ptg table
---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@param local_mask CFH.BitMask
---@param ug_mask CFH.BitMask
---@param reach integer
---@param icons table[]
---@param guide_cat string
---@param tier_cat string
---@return table
local function make_cursor_tank(base_tank, base_ptg, tier, kind, local_mask, ug_mask, reach, icons, guide_cat, tier_cat)
  local t = util.table.deepcopy(base_tank)
  t.type = "storage-tank"
  t.icons = util.table.deepcopy(icons)
  t.icon = nil
  t.icon_size = nil
  t.flags = { "placeable-neutral", "player-creation" }
  t.max_health = tier.max_health
  t.fast_replaceable_group = "pipe"
  t.next_upgrade = nil
  t.additional_pastable_entities = nil
  t.factoriopedia_alternative = nil
  t.corpse = "pipe-remnants"
  t.dying_explosion = "pipe-explosion"
  t.resistances = base_ptg.resistances and util.table.deepcopy(base_ptg.resistances) or nil
  t.collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } }
  t.selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } }
  t.two_direction_only = false
  t.flow_length_in_ticks = 360
  t.window_bounding_box = { { 0, 0 }, { 0, 0 } }
  t.show_fluid_icon = false
  t.show_fluid_visualization_when_in_cursor = true
  t.pictures = {
    picture = sprites.make_connector_pictures(tier, kind, local_mask, base_ptg and base_ptg.pictures),
  }
  t.circuit_connector = nil
  t.circuit_wire_max_distance = 0
  t.working_sound = nil
  t.open_sound = nil
  t.close_sound = nil
  t.water_reflection = nil
  t.frozen_patch = nil
  t.fluid_box = {
    volume = tier.volume,
    pipe_covers = (kind == "gtu") and (base_ptg.fluid_box and base_ptg.fluid_box.pipe_covers or nil) or nil,
    pipe_connections = build_pipe_connections(kind, ug_mask, reach, guide_cat or "cfh-guide", tier_cat),
  }
  return t
end

---@param kind CFH.ConnectorKind
---@param tier_id string
---@param mask CFH.BitMask
---@return LocalisedString
local function variant_localised_name(kind, tier_id, mask)
  local kind_loc_key = (kind == "gtu") and "entity-name.cfh-gtu" or "entity-name.cfh-utu"
  return {
    "entity-name.cfh-variant",
    { kind_loc_key, { "cfh-tier." .. tier_id } },
    { "cfh-mask." .. kind .. "-" .. tostring(mask) },
  }
end

---@param base_ptg table
---@param tier CFH.TierConfig
---@param mask CFH.BitMask
---@param reach integer
---@param icons table[]
---@param ug_cat string
---@param tier_cat string
---@param name string
---@param cost integer
---@param user_item string
---@return table
local function make_chiral_gtu_furnace(base_ptg, tier, mask, reach, icons, ug_cat, tier_cat, name, cost, user_item)
  local covers = base_ptg.fluid_box and base_ptg.fluid_box.pipe_covers
  local auto_name = shared.auto_name(tier.id, "gtu")
  local f = {
    type = "furnace",
    name = name,
    icons = util.table.deepcopy(icons),
    localised_name = variant_localised_name("gtu", tier.id, mask),
    localised_description = { "entity-description.cfh-gtu", tostring(reach) },
    icon_draw_specification = util.table.deepcopy(CFH_GTU_N_ICON_DRAW_SPEC),
    flags = {
      "placeable-neutral",
      "player-creation",
      "not-in-made-in",
      "no-automated-item-insertion",
      "no-automated-item-removal",
      "not-upgradable",
    },
    hidden = true,
    hidden_in_factoriopedia = true,
    factoriopedia_alternative = auto_name,
    deconstruction_alternative = auto_name,
    subgroup = "other",
    max_health = tier.max_health,
    corpse = "pipe-remnants",
    dying_explosion = "pipe-explosion",
    resistances = base_ptg.resistances and util.table.deepcopy(base_ptg.resistances) or nil,
    fast_replaceable_group = "pipe",
    next_upgrade = nil,
    allow_copy_paste = true,
    collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } },
    selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } },
    minable = { mining_time = 0.2, result = user_item, count = cost },
    placeable_by = { { item = user_item, count = cost } },
    use_mirroring = true,
    show_recipe_icon = false,
    show_recipe_icon_on_map = false,
    show_fluid_visualization_when_in_cursor = true,
    crafting_categories = { "cfh-passthrough" },
    crafting_speed = 1,
    source_inventory_size = 0,
    result_inventory_size = 0,
    energy_usage = "1W",
    energy_source = { type = "void" },
    graphics_set = {
      animation = sprites.make_connector_pictures(tier, "gtu", mask, base_ptg and base_ptg.pictures),
    },
    graphics_set_flipped = {
      animation = sprites.make_connector_pictures(tier, "gtu", shared.flip_mask_h(mask), base_ptg and base_ptg.pictures),
    },
    fluid_boxes = {
      {
        production_type = "input",
        volume = tier.volume,
        pipe_covers = covers and util.table.deepcopy(covers) or nil,
        pipe_connections = build_furnace_pipe_connections("gtu", mask, reach, ug_cat, tier_cat),
      },
    },
  }
  if HAS_SE and tier.se_allow_in_space == true then
    f.se_allow_in_space = true
  end
  return f
end

---@param tier CFH.TierConfig
---@param next_tier? CFH.TierConfig
local function make_connector_variants(tier, next_tier)
  local kind_configs = { "gtu", "utu" }
  local entities = {}
  local items = {}

  local base_ptg = clone_base_pipe_to_ground(tier)
  local base_pipe = util.table.deepcopy(data.raw.pipe.pipe)
  local base_tank = util.table.deepcopy(data.raw["storage-tank"]["storage-tank"])
  local tier_order_prefix = tier.order or tier.id
  local tier_cat = shared.tier_connection_category(tier.id)
  local guide_cat = shared.tier_guide_category(tier.id)

  for _, kind in ipairs(kind_configs) do
    local user_item = shared.user_item_name(tier.id, kind)
    local icons = sprites.make_connector_icons(tier, kind)
    local reach = shared.tier_distance(tier.id, kind)
    local kind_loc_key = (kind == "gtu") and "entity-name.cfh-gtu" or "entity-name.cfh-utu"
    local tier_loc_key = "cfh-tier." .. tier.id

    -- 1. User auto entity (underground connections use `guide_cat` so native yellow guide rays appear while holding)
    -- Both `gtu-auto` and `utu-auto` use type="storage-tank" (two_direction_only=false) so cursor rotation
    -- matches `*-preview` entities cleanly and connectors do not auto-rotate 180 deg on placement.
    do
      local auto_name = shared.auto_name(tier.id, kind)
      local dflt_mask = (kind == "gtu") and shared.DEFAULT_GTU_LOCAL_MASK or shared.DEFAULT_UTU_LOCAL_MASK
      local e = make_cursor_tank(base_tank, base_ptg, tier, kind, dflt_mask, 15, reach, icons, guide_cat, tier_cat)

      e.name = auto_name
      e.icons = util.table.deepcopy(icons)
      e.icon = nil
      e.icon_size = nil
      e.localised_name = { "", { kind_loc_key, { tier_loc_key } } }
      e.localised_description = { (kind == "gtu") and "entity-description.cfh-gtu" or "entity-description.cfh-utu", tostring(reach) }
      e.icon_draw_specification = util.table.deepcopy((kind == "gtu") and CFH_GTU_N_ICON_DRAW_SPEC or CFH_ICON_DRAW_SPEC)
      e.flags = { "placeable-neutral", "player-creation", "not-upgradable" }
      e.max_health = tier.max_health
      e.fast_replaceable_group = "pipe"
      e.next_upgrade = nil
      e.factoriopedia_alternative = nil
      e.deconstruction_alternative = nil
      e.subgroup = nil
      e.order = nil
      e.minable = { mining_time = 0.2, result = user_item, count = 1 }
      e.placeable_by = { { item = user_item, count = 1 } }
      e.collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } }
      e.selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } }
      if HAS_SE and tier.se_allow_in_space == true then
        e.se_allow_in_space = true
      end
      table.insert(entities, e)
    end

    -- 2. Masks 0..15 real, preview, and cursor items
    local auto_name = shared.auto_name(tier.id, kind)
    for mask = 0, 15 do
      local ename = shared.entity_name(tier.id, kind, mask)
      local pname = shared.preview_name(tier.id, kind, mask)
      local cname = shared.cursor_item_name(tier.id, kind, mask)
      local cost = shared.item_cost(kind, mask)
      local var_loc_name = variant_localised_name(kind, tier.id, mask)

      -- Real entity
      local real = util.table.deepcopy(base_ptg)
      real.name = ename
      real.icons = util.table.deepcopy(icons)
      real.icon = nil
      real.icon_size = nil
      real.localised_name = var_loc_name
      real.localised_description = { (kind == "gtu") and "entity-description.cfh-gtu" or "entity-description.cfh-utu", tostring(reach) }
      real.icon_draw_specification = util.table.deepcopy((kind == "gtu") and CFH_GTU_N_ICON_DRAW_SPEC or CFH_ICON_DRAW_SPEC)
      real.flags = { "placeable-neutral", "player-creation", "not-in-made-in" }
      real.hidden_in_factoriopedia = true
      real.max_health = tier.max_health
      real.fast_replaceable_group = "pipe"
      real.factoriopedia_alternative = auto_name
      real.deconstruction_alternative = auto_name
      real.subgroup = "other"
      real.order = hidden_order(string.format("cfh-%s-%s-m%02d", tier.id, (kind == "utu") and "a-utu" or "b-gtu", mask))
      real.collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } }
      real.selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } }
      real.integration_patch_render_layer = "floor"
      real.integration_patch = sprites.make_connector_plate_pictures(tier, kind, mask)
      real.pictures = sprites.make_connector_top_pictures(tier, kind, mask, base_ptg and base_ptg.pictures)
      real.visualization = nil
      real.disabled_visualization = nil
      real.underground_sprite = nil
      if kind == "utu" then
        real.frozen_patch = nil
      end
      if HAS_SE and tier.se_allow_in_space == true then
        real.se_allow_in_space = true
      end
      real.draw_fluid_icon_override = true
      real.minable = { mining_time = 0.2, result = user_item, count = cost }
      real.placeable_by = { { item = user_item, count = cost } }
      real.fluid_box = {
        volume = tier.volume,
        pipe_covers = (kind == "gtu") and (base_ptg.fluid_box and base_ptg.fluid_box.pipe_covers or nil) or nil,
        pipe_connections = build_pipe_connections(kind, mask, reach, tier_cat, tier_cat),
      }
      local pastable = {}
      for _, sib in ipairs(SIBLINGS_BY_KIND[kind]) do
        if sib ~= ename then
          table.insert(pastable, sib)
        end
      end
      real.additional_pastable_entities = pastable
      if next_tier then
        real.next_upgrade = shared.entity_name(next_tier.id, kind, mask)
      else
        real.next_upgrade = nil
      end
      table.insert(entities, real)

      if kind == "gtu" then
        local real_d = util.table.deepcopy(real)
        local dname = shared.entity_name(tier.id, "gtu", mask, D.south)
        real_d.name = dname
        real_d.icon_draw_specification = util.table.deepcopy(CFH_GTU_ESW_ICON_DRAW_SPEC)
        real_d.order = hidden_order(string.format("cfh-%s-b-gtu-m%02d-d", tier.id, mask))
        local pastable_d = {}
        for _, sib in ipairs(SIBLINGS_BY_KIND.gtu) do
          if sib ~= dname then
            table.insert(pastable_d, sib)
          end
        end
        real_d.additional_pastable_entities = pastable_d
        if next_tier then
          real_d.next_upgrade = shared.entity_name(next_tier.id, "gtu", mask, D.south)
        else
          real_d.next_upgrade = nil
        end
        table.insert(entities, real_d)
      end

      -- Preview entity (furnace with use_mirroring for chiral GTUs; storage-tank otherwise)
      -- and Blueprint proxy entity (furnace with use_mirroring for chiral GTUs).
      if kind == "gtu" and shared.is_chiral_gtu_mask(mask) then
        local prev = make_chiral_gtu_furnace(base_ptg, tier, mask, reach, icons, guide_cat, tier_cat, pname, cost, user_item)
        prev.order = hidden_order(string.format("cfh-z-prev-%s-%s-m%02d", tier.id, kind, mask))
        table.insert(entities, prev)

        local bp_name = shared.bp_entity_name(tier.id, mask)
        local bp_ent = make_chiral_gtu_furnace(base_ptg, tier, mask, reach, icons, tier_cat, tier_cat, bp_name, cost, user_item)
        bp_ent.order = hidden_order(string.format("cfh-z-bp-%s-gtu-m%02d", tier.id, mask))
        table.insert(entities, bp_ent)
      else
        local prev = make_cursor_tank(base_tank, base_ptg, tier, kind, mask, mask, reach, icons, guide_cat, tier_cat)
        prev.name = pname
        prev.localised_name = var_loc_name
        prev.localised_description = { (kind == "gtu") and "entity-description.cfh-gtu" or "entity-description.cfh-utu", tostring(reach) }
        prev.flags = { "placeable-neutral", "player-creation", "not-in-made-in", "not-upgradable" }
        prev.next_upgrade = nil
        prev.hidden = true
        prev.hidden_in_factoriopedia = true
        prev.factoriopedia_alternative = auto_name
        prev.deconstruction_alternative = auto_name
        prev.subgroup = "other"
        prev.order = hidden_order(string.format("cfh-z-prev-%s-%s-m%02d", tier.id, kind, mask))
        prev.placeable_by = { { item = user_item, count = cost } }
        prev.minable = { mining_time = 0.2, result = user_item, count = cost }
        if HAS_SE and tier.se_allow_in_space == true then
          prev.se_allow_in_space = true
        end
        table.insert(entities, prev)
      end

      -- Hidden cursor item
      local citem = {
        type = "item",
        name = cname,
        icons = util.table.deepcopy(icons),
        localised_name = var_loc_name,
        hidden = true,
        hidden_in_factoriopedia = true,
        flags = { "only-in-cursor", "not-stackable", "spawnable" },
        subgroup = "other",
        order = hidden_order(string.format("cfh-z-cur-%s-%s-m%02d", tier.id, kind, mask)),
        place_result = pname,
        stack_size = 1,
      }
      table.insert(items, citem)
    end
  end

  data:extend(entities)
  data:extend(items)
end

for _, tier in ipairs(shared.TIERS) do
  local next_tier = tier.next_tier and shared.TIER_MAP[tier.next_tier] or nil
  make_connector_variants(tier, next_tier)
end

-- Exact-length single-direction guide dummies (`1..reach`, rotated N/E/S/W at runtime)
do
  local guide_entities = {}
  local base_ptg = data.raw["pipe-to-ground"]["pipe-to-ground"]
  local guide_prefix = shared.PACK_CONFIG.defaults.guide_order_prefix
  if shared.ISOLATE_PIPE_TIERS then
    for _, tier in ipairs(shared.TIERS) do
      local src = clone_base_pipe_to_ground(tier)
      local gcat = shared.tier_guide_category(tier.id)
      local max_d = shared.tier_max_reach(tier.id)
      for d = 1, max_d do
        local order_str = guide_prefix and ((tier.order or tier.id) .. "-z-guide-" .. tostring(d)) or nil
        table.insert(guide_entities, make_guide_entity(shared.guide_ray_name(tier.id, d), src, d, tier.volume, order_str, gcat))
      end
    end
    for d = 1, shared.MAX_CFH_REACH do
      local order_str = guide_prefix and (guide_prefix .. "-z-guide-" .. tostring(d)) or nil
      table.insert(guide_entities, make_guide_entity(shared.guide_ray_name(nil, d), base_ptg, d, 100, order_str, "cfh-guide"))
    end
  else
    for d = 1, shared.MAX_CFH_REACH do
      local order_str = guide_prefix and (guide_prefix .. "-z-guide-" .. tostring(d)) or nil
      table.insert(guide_entities, make_guide_entity(shared.guide_ray_name(nil, d), base_ptg, d, 100, order_str, "cfh-guide"))
    end
  end
  data:extend(guide_entities)
end

-- =========================================================================
-- Underground One-Way Valve & Underground Small Pumps
-- =========================================================================

local has_cv = mods["configurable-valves"] ~= nil

---@param gauge_name string
---@param is_input boolean
---@param reach integer
---@param order_str string
---@param ug_cat? string
---@return table
local function create_hidden_pump_gauge(gauge_name, is_input, reach, order_str, ug_cat)
  local base_tank = util.table.deepcopy(data.raw["storage-tank"]["storage-tank"])
  local pipe_conns
  if is_input then
    local ug_conn = {
      connection_type = "underground",
      direction = D.south,
      position = { 0, 0 },
      max_underground_distance = reach,
      flow_direction = "input-output",
    }
    if ug_cat and ug_cat ~= "default" then
      ug_conn.connection_category = util.table.deepcopy(ug_cat)
    end
    pipe_conns = {
      ug_conn,
      {
        connection_type = "linked",
        flow_direction = "input-output",
        linked_connection_id = 31113,
        hide_connection_info = true,
      },
    }
  else
    local ug_conn = {
      connection_type = "underground",
      direction = D.north,
      position = { 0, 0 },
      max_underground_distance = reach,
      flow_direction = "input-output",
    }
    if ug_cat and ug_cat ~= "default" then
      ug_conn.connection_category = util.table.deepcopy(ug_cat)
    end
    pipe_conns = {
      {
        connection_type = "linked",
        flow_direction = "input-output",
        linked_connection_id = 31113,
        hide_connection_info = true,
      },
      ug_conn,
    }
  end

  base_tank.name = gauge_name
  base_tank.two_direction_only = false
  base_tank.localised_name = { "entity-name.cfh-ug-pump-gauge" }
  base_tank.flags = {
    "not-repairable",
    "not-on-map",
    "not-deconstructable",
    "not-blueprintable",
    "not-flammable",
    "not-upgradable",
    "not-in-kill-statistics",
    "placeable-off-grid",
    "hide-alt-info",
  }
  base_tank.selectable_in_game = false
  base_tank.selection_priority = 1
  base_tank.hidden = true
  base_tank.hidden_in_factoriopedia = true
  base_tank.subgroup = "other"
  base_tank.minable = nil
  base_tank.placeable_by = nil
  base_tank.next_upgrade = nil
  base_tank.fast_replaceable_group = nil
  base_tank.additional_pastable_entities = nil
  base_tank.factoriopedia_alternative = nil
  base_tank.deconstruction_alternative = nil
  base_tank.corpse = nil
  base_tank.dying_explosion = nil
  base_tank.damaged_trigger_effect = nil
  base_tank.working_sound = nil
  base_tank.open_sound = nil
  base_tank.close_sound = nil
  base_tank.water_reflection = nil
  base_tank.created_smoke = nil
  base_tank.heating_energy = nil
  base_tank.max_health = 500
  base_tank.collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } }
  base_tank.collision_mask = { layers = {} }
  base_tank.selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } }
  base_tank.show_fluid_icon = false
  base_tank.window_bounding_box = { { 0, 0 }, { 0, 0 } }
  base_tank.pictures = {
    picture = {
      sheets = {
        {
          filename = "__core__/graphics/empty.png",
          priority = "extra-high",
          frames = 1,
          width = 1,
          height = 1,
        },
      },
    },
    fluid_background = { filename = "__core__/graphics/empty.png", width = 1, height = 1 },
    window_background = { filename = "__core__/graphics/empty.png", width = 1, height = 1 },
    flow_sprite = { filename = "__core__/graphics/empty.png", width = 1, height = 1 },
    gas_flow = {
      filename = "__core__/graphics/empty.png",
      width = 1,
      height = 1,
      frame_count = 1,
    },
  }
  base_tank.fluid_box = {
    volume = 100,
    pipe_connections = pipe_conns,
    max_pipeline_extent = 1000000,
  }
  if HAS_SE then
    base_tank.se_allow_in_space = true
  end
  if order_str then
    base_tank.order = order_str
  end
  return base_tank
end

---@param opts table
---@return table
local function make_flow_control_cursor_tank(opts)
  local base_tank = util.table.deepcopy(data.raw["storage-tank"]["storage-tank"])
  base_tank.name = opts.auto_name
  base_tank.icons = util.table.deepcopy(opts.icons)
  base_tank.icon = nil
  base_tank.icon_size = nil
  base_tank.localised_name = opts.localised_name
  base_tank.localised_description = opts.localised_description
  base_tank.icon_draw_specification = util.table.deepcopy(CFH_ICON_DRAW_SPEC)
  base_tank.flags = { "placeable-neutral", "player-creation", "not-upgradable" }
  base_tank.hidden = true
  base_tank.hidden_in_factoriopedia = true
  base_tank.factoriopedia_alternative = opts.real_name
  base_tank.deconstruction_alternative = opts.real_name
  base_tank.subgroup = "other"
  base_tank.order = hidden_order("cfh-z-auto-" .. opts.real_name)
  base_tank.minable = { mining_time = 0.2, result = opts.real_name, count = 1 }
  base_tank.placeable_by = { { item = opts.real_name, count = 1 } }
  base_tank.max_health = opts.max_health
  base_tank.corpse = "pipe-remnants"
  base_tank.dying_explosion = "pipe-explosion"
  base_tank.resistances = opts.resistances and util.table.deepcopy(opts.resistances) or nil
  base_tank.fast_replaceable_group = "pipe"
  base_tank.next_upgrade = nil
  base_tank.additional_pastable_entities = nil
  base_tank.collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } }
  base_tank.selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } }
  base_tank.two_direction_only = false
  base_tank.flow_length_in_ticks = 360
  base_tank.window_bounding_box = { { 0, 0 }, { 0, 0 } }
  base_tank.show_fluid_icon = false
  base_tank.show_fluid_visualization_when_in_cursor = true
  base_tank.pictures = { picture = opts.picture }
  base_tank.circuit_connector = nil
  base_tank.circuit_wire_max_distance = 0
  base_tank.working_sound = nil
  base_tank.open_sound = nil
  base_tank.close_sound = nil
  base_tank.water_reflection = nil
  base_tank.frozen_patch = nil
  if HAS_SE and opts.se_allow_in_space == true then
    base_tank.se_allow_in_space = true
  end
  base_tank.fluid_box = {
    volume = opts.volume or 200,
    pipe_connections = build_pipe_connections("utu", 5, opts.distance, opts.guide_cat or "cfh-guide"),
  }
  return base_tank
end

---@param cfg CFH.PumpConfig
local function make_ug_pump(cfg)
  local src_pump = data.raw.pump[cfg.source_pump] or data.raw.pump["pump"]
  local guide_cat = shared.flow_control_guide_category(cfg)
  local pump_icons = sprites.make_pump_icons(cfg.plate_tint, cfg.trim_tint)
  local pump_loc_desc = { "entity-description.cfh-ug-pump", tostring(cfg.distance) }
  local variants = shared.flow_control_variants(cfg)

  local function build_pump_base(name)
    local p = util.table.deepcopy(src_pump)
    p.name = name
    p.icons = util.table.deepcopy(pump_icons)
    p.icon = nil
    p.icon_size = nil
    p.localised_name = cfg.localised_name
    p.localised_description = pump_loc_desc
    p.icon_draw_specification = util.table.deepcopy(CFH_ICON_DRAW_SPEC)
    p.flags = { "placeable-neutral", "player-creation" }
    p.minable = { mining_time = 0.2, result = cfg.name, count = 1 }
    p.placeable_by = { { item = cfg.name, count = 1 } }
    p.max_health = cfg.max_health
    p.fast_replaceable_group = "pipe"
    p.next_upgrade = cfg.next_upgrade
    p.collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } }
    p.selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } }
    p.pumping_speed = cfg.pumping_speed
    p.energy_usage = cfg.energy_usage
    p.integration_patch_render_layer = "floor"
    p.integration_patch = sprites.make_hatch_plate_pictures(cfg.plate_tint, cfg.trim_tint)
    p.animations = sprites.make_pump_top_animations(cfg.plate_tint, cfg.trim_tint)
    p.fluid_animation = nil
    p.glass_pictures = nil
    p.wagon_connection_graphics = nil
    p.frozen_patch = nil
    p.circuit_wire_max_distance = default_circuit_wire_max_distance
    p.subgroup = nil
    p.order = nil
    if HAS_SE and cfg.se_allow_in_space == true then
      p.se_allow_in_space = true
    end
    return p
  end

  local all_sibling_names = {}
  for _, v in ipairs(variants) do
    table.insert(all_sibling_names, v.name)
    if has_cv then
      table.insert(all_sibling_names, v.cv_name)
    end
  end

  local function pastable_others(self_name)
    local list = {}
    for _, n in ipairs(all_sibling_names) do
      if n ~= self_name then
        table.insert(list, n)
      end
    end
    return list
  end

  local p_auto = make_flow_control_cursor_tank({
    auto_name = cfg.name .. "-auto",
    real_name = cfg.name,
    icons = pump_icons,
    localised_name = cfg.localised_name,
    localised_description = pump_loc_desc,
    max_health = cfg.max_health,
    resistances = src_pump and src_pump.resistances or nil,
    volume = cfg.volume,
    distance = cfg.distance,
    guide_cat = guide_cat,
    picture = sprites.make_pump_pictures(cfg.plate_tint, cfg.trim_tint),
    order = cfg.entity_order,
    se_allow_in_space = cfg.se_allow_in_space,
  })

  local to_extend = { p_auto }
  local cv_data = has_cv and data.raw["mod-data"] and data.raw["mod-data"]["mod-configurable-valves"] or nil

  for _, v in ipairs(variants) do
    -- Plain "just pump" prototype: direct underground South (input) and North (output) connections,
    -- NOT registered in mod-configurable-valves so default placement is a plain powered pump with native I-guides.
    local p = build_pump_base(v.name)
    local pc_in = {
      connection_type = "underground",
      direction = D.south,
      position = { 0, 0 },
      max_underground_distance = cfg.distance,
      flow_direction = "input",
    }
    local pc_out = {
      connection_type = "underground",
      direction = D.north,
      position = { 0, 0 },
      max_underground_distance = cfg.distance,
      flow_direction = "output",
    }
    if v.in_cat and v.in_cat ~= "default" then
      pc_in.connection_category = v.in_cat
    end
    if v.out_cat and v.out_cat ~= "default" then
      pc_out.connection_category = v.out_cat
    end
    p.fluid_box = {
      volume = cfg.volume,
      pipe_connections = { pc_in, pc_out },
    }
    p.next_upgrade = cfg.next_upgrade and shared.flow_control_variant_name(cfg.next_upgrade, v.in_cat, v.out_cat, false) or nil
    p.additional_pastable_entities = pastable_others(v.name)
    if not v.is_canonical then
      p.flags = { "placeable-neutral", "player-creation", "not-in-made-in" }
      p.hidden_in_factoriopedia = true
      p.factoriopedia_alternative = cfg.name
      p.deconstruction_alternative = cfg.name
      p.subgroup = "other"
      p.order = hidden_order("cfh-z-var-" .. v.name)
    end
    table.insert(to_extend, p)

    if has_cv then
      local p_cv = build_pump_base(v.cv_name)
      p_cv.flags = { "placeable-neutral", "player-creation", "not-in-made-in" }
      p_cv.hidden_in_factoriopedia = true
      p_cv.factoriopedia_alternative = cfg.name
      p_cv.deconstruction_alternative = cfg.name
      p_cv.subgroup = "other"
      p_cv.order = hidden_order("cfh-z-cv-" .. v.cv_name)
      p_cv.next_upgrade = cfg.next_upgrade and shared.flow_control_variant_name(cfg.next_upgrade, v.in_cat, v.out_cat, true) or nil
      p_cv.additional_pastable_entities = pastable_others(v.cv_name)
      p_cv.fluid_box = {
        volume = cfg.volume,
        pipe_connections = {
          { connection_type = "linked", flow_direction = "output", linked_connection_id = 31114, hide_connection_info = true },
          { connection_type = "linked", flow_direction = "input",  linked_connection_id = 31112, hide_connection_info = true },
        },
      }
      local g_in  = create_hidden_pump_gauge(v.gauge_base .. "-input",  true,  cfg.distance, cfg.entity_order, v.in_cat)
      local g_out = create_hidden_pump_gauge(v.gauge_base .. "-output", false, cfg.distance, cfg.entity_order, v.out_cat)
      table.insert(to_extend, p_cv)
      table.insert(to_extend, g_in)
      table.insert(to_extend, g_out)

      if cv_data and cv_data.data and cv_data.data.valves then
        cv_data.data.valves[v.cv_name] = {
          name = v.cv_name,
          gauge_name = v.gauge_base,
          ignore_techs = true,
        }
      end
    end
  end

  data:extend(to_extend)
end

-- Underground Valves (generated only when a valve mod or overhaul provides source valves)
local mv_data = data.raw["mod-data"] and data.raw["mod-data"]["mod-valves"] or nil
for _, vcfg in ipairs(shared.VALVES) do
  local valve_guide_cat = shared.flow_control_guide_category(vcfg)
  local valve_icons = sprites.make_valve_icons(vcfg.plate_tint, vcfg.trim_tint)
  local valve_anims = sprites.make_valve_animations(vcfg.plate_tint, vcfg.trim_tint, nil, vcfg.regular_pipe_name)
  local valve_plate = sprites.make_hatch_plate_pictures(vcfg.plate_tint, vcfg.trim_tint)
  local valve_top_anims = sprites.make_valve_top_animations(vcfg.plate_tint, vcfg.trim_tint, nil, vcfg.regular_pipe_name)
  local desc_key = vcfg.desc_key or "entity-description.cfh-ug-one-way-valve"
  local valve_loc_desc = { desc_key, tostring(vcfg.distance) }
  local variants = shared.flow_control_variants(vcfg)

  local all_variant_names = {}
  for _, v in ipairs(variants) do
    table.insert(all_variant_names, v.name)
  end

  local function pastable_others(self_name)
    local list = {}
    for _, n in ipairs(all_variant_names) do
      if n ~= self_name then
        table.insert(list, n)
      end
    end
    return list
  end

  local valve_auto = make_flow_control_cursor_tank({
    auto_name = vcfg.name .. "-auto",
    real_name = vcfg.name,
    icons = valve_icons,
    localised_name = vcfg.localised_name,
    localised_description = valve_loc_desc,
    max_health = vcfg.max_health,
    volume = vcfg.volume,
    distance = vcfg.distance,
    guide_cat = valve_guide_cat,
    picture = util.table.deepcopy(valve_anims),
    order = vcfg.entity_order,
    se_allow_in_space = vcfg.se_allow_in_space,
  })

  local to_extend = { valve_auto }
  for _, v in ipairs(variants) do
    local valve_pc_in = {
      connection_type = "underground",
      direction = D.south,
      position = { 0, 0 },
      max_underground_distance = vcfg.distance,
      flow_direction = "input-output",
    }
    local valve_pc_out = {
      connection_type = "underground",
      direction = D.north,
      position = { 0, 0 },
      max_underground_distance = vcfg.distance,
      flow_direction = "output",
    }
    if v.in_cat and v.in_cat ~= "default" then
      valve_pc_in.connection_category = v.in_cat
    end
    if v.out_cat and v.out_cat ~= "default" then
      valve_pc_out.connection_category = v.out_cat
    end

    local valve = {
      type = "valve",
      name = v.name,
      icons = util.table.deepcopy(valve_icons),
      localised_name = vcfg.localised_name,
      localised_description = valve_loc_desc,
      icon_draw_specification = util.table.deepcopy(CFH_ICON_DRAW_SPEC),
      flags = { "placeable-neutral", "player-creation" },
      minable = { mining_time = 0.2, result = vcfg.name, count = 1 },
      placeable_by = { { item = vcfg.name, count = 1 } },
      max_health = vcfg.max_health,
      corpse = "pipe-remnants",
      dying_explosion = "pipe-explosion",
      fast_replaceable_group = "pipe",
      collision_box = { { -0.29, -0.29 }, { 0.29, 0.29 } },
      selection_box = { { -0.5, -0.5 }, { 0.5, 0.5 } },
      mode = vcfg.mode,
      flow_rate = vcfg.default_flow_rate,
      show_fluid_visualization_when_in_cursor = true,
      integration_patch_render_layer = "floor",
      integration_patch = util.table.deepcopy(valve_plate),
      animations = util.table.deepcopy(valve_top_anims),
      additional_pastable_entities = pastable_others(v.name),
      fluid_box = {
        volume = vcfg.volume,
        pipe_connections = { valve_pc_in, valve_pc_out },
      },
    }
    if vcfg.mode ~= "one-way" and vcfg.threshold ~= nil then
      valve.threshold = vcfg.threshold
    end
    if HAS_SE and vcfg.se_allow_in_space == true then
      valve.se_allow_in_space = true
    end
    if not v.is_canonical then
      valve.flags = { "placeable-neutral", "player-creation", "not-in-made-in", "not-upgradable" }
      valve.hidden = true
      valve.hidden_in_factoriopedia = true
      valve.factoriopedia_alternative = vcfg.name
      valve.deconstruction_alternative = vcfg.name
      valve.subgroup = "other"
      valve.order = hidden_order("cfh-z-var-" .. v.name)
    end
    table.insert(to_extend, valve)

    if vcfg.register_valves_lib and mv_data and mv_data.data and mv_data.data.valves then
      mv_data.data.valves[v.name] = {
        name = v.name,
        ignore_techs = true,
      }
    end
  end

  data:extend(to_extend)
end

-- Underground Small Pumps
for _, pcfg in ipairs(shared.PUMPS) do
  make_ug_pump(pcfg)
end
