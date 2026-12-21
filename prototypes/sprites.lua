-- Modular tintable sprite, animation, and icon builders for Compact Fluid Handling.

local shared = require("shared")

local M = {}

local GFX = "__compact-fluid-handling__/graphics/"
local EMPTY = {
  filename = "__core__/graphics/empty.png",
  width = 1,
  height = 1,
}

local D = defines.direction
local DIR_SPECS = {
  { bit = 1, sfx = "n" },
  { bit = 2, sfx = "e" },
  { bit = 4, sfx = "s" },
  { bit = 8, sfx = "w" },
}

local KEY_FOR_DIR = {
  [D.north] = "north",
  [D.east]  = "east",
  [D.south] = "south",
  [D.west]  = "west",
}

local PIPE_KEY_FOR_MASK = {
  [0]  = "straight_vertical_single",
  [1]  = "ending_up",
  [2]  = "ending_right",
  [3]  = "corner_up_right",
  [4]  = "ending_down",
  [5]  = "straight_vertical",
  [6]  = "corner_down_right",
  [7]  = "t_right",
  [8]  = "ending_left",
  [9]  = "corner_up_left",
  [10] = "straight_horizontal",
  [11] = "t_up",
  [12] = "corner_down_left",
  [13] = "t_left",
  [14] = "t_down",
  [15] = "cross",
}

---@param path string
---@param tint? CFH.ColorRGBA
---@param extra? table
---@return table
local function tile_layer(path, tint, extra)
  local t = {
    filename = GFX .. "entity/" .. path,
    priority = "extra-high",
    width = 128,
    height = 128,
    scale = 0.5,
    shift = { 0, 0 },
  }
  if tint then
    t.tint = tint
  end
  if extra then
    for k, v in pairs(extra) do
      t[k] = v
    end
  end
  return t
end

---@param base_tint? CFH.ColorRGBA
---@param extra_tint? CFH.ColorRGBA
---@return CFH.ColorRGBA?
local function multiply_tints(base_tint, extra_tint)
  if not extra_tint then
    return base_tint and util.table.deepcopy(base_tint) or nil
  end
  if not base_tint then
    return util.table.deepcopy(extra_tint)
  end
  return {
    r = (base_tint.r or base_tint[1] or 1) * (extra_tint.r or extra_tint[1] or 1),
    g = (base_tint.g or base_tint[2] or 1) * (extra_tint.g or extra_tint[2] or 1),
    b = (base_tint.b or base_tint[3] or 1) * (extra_tint.b or extra_tint[3] or 1),
    a = (base_tint.a or base_tint[4] or 1) * (extra_tint.a or extra_tint[4] or 1),
  }
end

---@param source_pictures? table
---@param tier? CFH.TierConfig
---@param facing_dir defines.direction
---@return table?
local function resolve_source_dir_pic(source_pictures, tier, facing_dir)
  local pics = source_pictures
  if not pics and data and data.raw and data.raw["pipe-to-ground"] then
    local src_name = (tier and tier.source_pipe) or "pipe-to-ground"
    local src_ent = data.raw["pipe-to-ground"][src_name] or data.raw["pipe-to-ground"]["pipe-to-ground"]
    pics = src_ent and src_ent.pictures or nil
  end
  if not pics then return nil end
  return pics[KEY_FOR_DIR[facing_dir] or "north"]
end

---@param source_pipe_pictures? table
---@param tier? CFH.TierConfig
---@param mask_or_key CFH.BitMask | string
---@param pipe_name? string
---@return table?
local function resolve_source_pipe_pic(source_pipe_pictures, tier, mask_or_key, pipe_name)
  local pics = source_pipe_pictures
  if not pics and data and data.raw and data.raw.pipe then
    local src_name = pipe_name or (tier and (tier.regular_pipe_entity or tier.regular_pipe_item)) or "pipe"
    local src_ent = data.raw.pipe[src_name] or data.raw.pipe["pipe"]
    pics = src_ent and src_ent.pictures or nil
  end
  if not pics then return nil end
  local key = (type(mask_or_key) == "string") and mask_or_key or (PIPE_KEY_FOR_MASK[mask_or_key] or "cross")
  return pics[key]
end

---@param dst table[]
---@param sprite? table
---@param extra_tint? CFH.ColorRGBA
local function append_sprite_layers(dst, sprite, extra_tint)
  if type(sprite) ~= "table" then return end
  local src_layers = sprite.layers or { sprite }
  for _, src in ipairs(src_layers) do
    local layer = util.table.deepcopy(src)
    if extra_tint and not layer.draw_as_shadow then
      layer.tint = multiply_tints(layer.tint, extra_tint)
    end
    table.insert(dst, layer)
  end
end

---@param val number | number[] | nil
---@param idx integer
---@return number?
local function get_dim(val, idx)
  if type(val) == "table" then
    return val[idx]
  end
  return val
end

-- Crop native 128x128 (or 160x160 single) pipe sprite cleanly inside the shared vault pit window
-- centered at (64, 74.5), gracefully falling back for custom mod sizes.
---@param dst table[]
---@param sprite? table
---@param extra_tint? CFH.ColorRGBA
---@param crop_mode string
---@param world_mask CFH.BitMask
local function append_cropped_pipe_layers(dst, sprite, extra_tint, crop_mode, world_mask)
  if type(sprite) ~= "table" then return end
  local is_ending = (crop_mode == "ending")
  local src_layers = sprite.layers or { sprite }
  for _, src in ipairs(src_layers) do
    if not src.draw_as_shadow then
      local layer = util.table.deepcopy(src)
      local w = layer.width or get_dim(layer.size, 1) or 0
      local h = layer.height or get_dim(layer.size, 2) or 0
      local lx = layer.x or 0
      local ly = layer.y or 0
      local orig_scale = layer.scale or 0.5
      local sx = (layer.shift and (layer.shift[1] or layer.shift.x)) or 0
      local sy = (layer.shift and (layer.shift[2] or layer.shift.y)) or 0

      if w == 128 and h == 128 and lx == 0 and ly == 0 then
        if is_ending then
          local ratio = 0.35 / orig_scale
          layer.x = 34
          layer.y = (world_mask == 4) and 26 or 34
          layer.width = 60
          layer.height = 56
          layer.size = nil
          layer.scale = 0.35
          layer.shift = { sx * ratio, sy * ratio + (10.5 / 64) }
        else
          local ratio = 0.44 / orig_scale
          layer.x = 37
          layer.y = 40
          layer.width = 54
          layer.height = 44
          layer.size = nil
          layer.scale = 0.44
          layer.shift = { sx * ratio, sy * ratio + (10.5 / 64) }
        end
      elseif w == 160 and h == 160 and lx == 0 and ly == 0 then
        if is_ending then
          local ratio = 0.35 / orig_scale
          layer.x = 50
          layer.y = (world_mask == 4) and 42 or 50
          layer.width = 60
          layer.height = 56
          layer.size = nil
          layer.scale = 0.35
          layer.shift = { sx * ratio, sy * ratio + (10.5 / 64) }
        else
          local ratio = 0.44 / orig_scale
          layer.x = 53
          layer.y = 56
          layer.width = 54
          layer.height = 44
          layer.size = nil
          layer.scale = 0.44
          layer.shift = { sx * ratio, sy * ratio + (10.5 / 64) }
        end
      else
        layer.scale = orig_scale * 0.43
        layer.shift = { sx * 0.43, sy * 0.43 + (10.5 / 64) }
      end

      if extra_tint then
        layer.tint = multiply_tints(layer.tint, extra_tint)
      end
      table.insert(dst, layer)
    end
  end
end

M.GTU_PLATE_SHIFT = shared.GTU_PLATE_SHIFT

---@param s? number[] | { x?: number, y?: number }
---@return number[]
local function shift_copy(s)
  if not s then return { 0, 0 } end
  return { s[1] or s.x or 0, s[2] or s.y or 0 }
end

---@param dst table[]
---@param world_mask CFH.BitMask
---@param arrow_tint? CFH.ColorRGBA
---@param shift? number[]
local function append_arrow_layers(dst, world_mask, arrow_tint, shift)
  local extra = shift and { shift = shift_copy(shift) } or nil
  for _, spec in ipairs(DIR_SPECS) do
    if shared.has_bit(world_mask, spec.bit) then
      table.insert(dst, tile_layer("arrow-frame-" .. spec.sfx .. ".png", nil, extra))
      table.insert(dst, tile_layer("arrow-" .. spec.sfx .. ".png", arrow_tint, extra))
    end
  end
end

---@param dst table[]
---@param tier CFH.TierConfig
---@param facing_dir defines.direction
local function append_gtu_plate_layers(dst, tier, facing_dir)
  local extra_base = { shift = shift_copy(M.GTU_PLATE_SHIFT[facing_dir]) }
  local extra_sh = { draw_as_shadow = true, shift = shift_copy(M.GTU_PLATE_SHIFT[facing_dir]) }
  table.insert(dst, tile_layer("gtu-plate-shadow.png", nil, extra_sh))
  table.insert(dst, tile_layer("gtu-plate-base.png", tier.plate_tint, extra_base))
  table.insert(dst, tile_layer("gtu-plate-wear.png", nil, extra_base))
end

---@param dst table[]
---@param tier CFH.TierConfig
---@param world_mask CFH.BitMask
---@param facing_dir defines.direction
---@param source_pictures? table
local function append_gtu_top_layers(dst, tier, world_mask, facing_dir, source_pictures)
  local src_pic = resolve_source_dir_pic(source_pictures, tier, facing_dir)
  local pipe_tint = tier and tier.source_pipe_tint or nil
  if src_pic then
    append_sprite_layers(dst, src_pic, pipe_tint)
  end
  append_arrow_layers(dst, world_mask, tier.arrow_tint, M.GTU_PLATE_SHIFT[facing_dir])
end

---@param dst table[]
---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@param is_closed? boolean
---@param repeat_count? integer
local function append_hatch_plate_layers(dst, plate_tint, trim_tint, is_closed, repeat_count)
  local sh_extra = { draw_as_shadow = true }
  local rep_extra = repeat_count and { repeat_count = repeat_count } or nil
  if repeat_count then
    sh_extra.repeat_count = repeat_count
  end
  if is_closed then
    table.insert(dst, tile_layer("utu-closed-shadow.png", nil, sh_extra))
    table.insert(dst, tile_layer("utu-closed-base.png", plate_tint, rep_extra))
    table.insert(dst, tile_layer("utu-closed-wear.png", nil, rep_extra))
    table.insert(dst, tile_layer("utu-closed-trim.png", trim_tint, rep_extra))
  else
    table.insert(dst, tile_layer("hatch-shadow.png", nil, sh_extra))
    table.insert(dst, tile_layer("hatch-pit.png", nil, rep_extra))
    table.insert(dst, tile_layer("hatch-frame-base.png", plate_tint, rep_extra))
    table.insert(dst, tile_layer("hatch-frame-wear.png", nil, rep_extra))
    table.insert(dst, tile_layer("hatch-trim.png", trim_tint, rep_extra))
  end
end

---@param dst table[]
---@param tier CFH.TierConfig
---@param world_mask CFH.BitMask
---@param source_pipe_pictures? table
local function append_utu_pit_contents(dst, tier, world_mask, source_pipe_pictures)
  local conn_count = shared.mask_popcount(world_mask or 0)
  local pipe_pic = resolve_source_pipe_pic(source_pipe_pictures, tier, world_mask)
  local pit_pipe_tint = (tier and tier.pit_pipe_tint) or { r = 0.86, g = 0.88, b = 0.90, a = 1 }
  if pipe_pic then
    local crop_mode = (conn_count == 1) and "ending" or "pipe"
    append_cropped_pipe_layers(dst, pipe_pic, pit_pipe_tint, crop_mode, world_mask)
  end
end

---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@param world_mask CFH.BitMask
---@param facing_dir defines.direction
---@return table
local function build_connector_plate_dir_sprite(tier, kind, world_mask, facing_dir)
  local layers = {}
  if kind == "gtu" then
    append_gtu_plate_layers(layers, tier, facing_dir)
  else
    local is_closed = (shared.mask_popcount(world_mask or 0) == 0)
    append_hatch_plate_layers(layers, tier.plate_tint, tier.trim_tint, is_closed)
  end
  return { layers = layers }
end

---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@param world_mask CFH.BitMask
---@param facing_dir defines.direction
---@param source_pictures? table
---@param source_pipe_pictures? table
---@return table
local function build_connector_top_dir_sprite(tier, kind, world_mask, facing_dir, source_pictures, source_pipe_pictures)
  local layers = {}
  if kind == "gtu" then
    append_gtu_top_layers(layers, tier, world_mask, facing_dir, source_pictures)
    return { layers = layers }
  end

  local conn_count = shared.mask_popcount(world_mask or 0)
  if conn_count == 0 then
    -- Minimal center panel on `object` so closed UTU ghosts/blueprints remain visible
    table.insert(layers, tile_layer("utu-closed-center-base.png", tier.plate_tint))
    table.insert(layers, tile_layer("utu-closed-center-wear.png"))
    return { layers = layers }
  end

  append_utu_pit_contents(layers, tier, world_mask, source_pipe_pictures)
  table.insert(layers, tile_layer("pit-cover-base.png", tier.plate_tint))
  table.insert(layers, tile_layer("pit-cover-wear.png"))
  table.insert(layers, tile_layer("hatch-glass.png"))
  append_arrow_layers(layers, world_mask, tier.arrow_tint)
  return { layers = layers }
end

---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@param world_mask CFH.BitMask
---@param facing_dir defines.direction
---@param source_pictures? table
---@param source_pipe_pictures? table
---@return table
local function build_connector_dir_sprite(tier, kind, world_mask, facing_dir, source_pictures, source_pipe_pictures)
  local layers = {}

  if kind == "gtu" then
    append_gtu_plate_layers(layers, tier, facing_dir)
    append_gtu_top_layers(layers, tier, world_mask, facing_dir, source_pictures)
    return { layers = layers }
  end

  local conn_count = shared.mask_popcount(world_mask or 0)
  if conn_count == 0 then
    append_hatch_plate_layers(layers, tier.plate_tint, tier.trim_tint, true)
    return { layers = layers }
  end

  -- Full composite UTU (for cursor/preview/auto tanks)
  table.insert(layers, tile_layer("hatch-shadow.png", nil, { draw_as_shadow = true }))
  table.insert(layers, tile_layer("hatch-pit.png"))
  append_utu_pit_contents(layers, tier, world_mask, source_pipe_pictures)
  table.insert(layers, tile_layer("hatch-frame-base.png", tier.plate_tint))
  table.insert(layers, tile_layer("hatch-frame-wear.png"))
  table.insert(layers, tile_layer("hatch-glass.png"))
  table.insert(layers, tile_layer("hatch-trim.png", tier.trim_tint))
  append_arrow_layers(layers, world_mask, tier.arrow_tint)
  return { layers = layers }
end

---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@param local_mask CFH.BitMask
---@return table
function M.make_connector_plate_pictures(tier, kind, local_mask)
  return {
    north = build_connector_plate_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.north), D.north),
    east  = build_connector_plate_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.east),  D.east),
    south = build_connector_plate_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.south), D.south),
    west  = build_connector_plate_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.west),  D.west),
  }
end

---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@param local_mask CFH.BitMask
---@param source_pictures? table
---@param source_pipe_pictures? table
---@return table
function M.make_connector_top_pictures(tier, kind, local_mask, source_pictures, source_pipe_pictures)
  return {
    north = build_connector_top_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.north), D.north, source_pictures, source_pipe_pictures),
    east  = build_connector_top_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.east),  D.east,  source_pictures, source_pipe_pictures),
    south = build_connector_top_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.south), D.south, source_pictures, source_pipe_pictures),
    west  = build_connector_top_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.west),  D.west,  source_pictures, source_pipe_pictures),
  }
end

---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@param local_mask CFH.BitMask
---@param source_pictures? table
---@param source_pipe_pictures? table
---@return table
function M.make_connector_pictures(tier, kind, local_mask, source_pictures, source_pipe_pictures)
  return {
    north = build_connector_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.north), D.north, source_pictures, source_pipe_pictures),
    east  = build_connector_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.east),  D.east,  source_pictures, source_pipe_pictures),
    south = build_connector_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.south), D.south, source_pictures, source_pipe_pictures),
    west  = build_connector_dir_sprite(tier, kind, shared.local_to_world(local_mask, D.west),  D.west,  source_pictures, source_pipe_pictures),
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@return table
function M.make_hatch_plate_pictures(plate_tint, trim_tint)
  local layers = {}
  append_hatch_plate_layers(layers, plate_tint, trim_tint, false)
  local sprite = { layers = layers }
  return {
    north = util.table.deepcopy(sprite),
    east  = util.table.deepcopy(sprite),
    south = util.table.deepcopy(sprite),
    west  = util.table.deepcopy(sprite),
  }
end

---@param tier CFH.TierConfig
---@return table
function M.make_utu_auto_pipe_pictures(tier)
  local sprite = build_connector_dir_sprite(tier, "utu", 0, D.north)
  local shape_keys = {
    "straight_vertical_single",
    "straight_vertical",
    "straight_horizontal",
    "corner_up_right",
    "corner_up_left",
    "corner_down_right",
    "corner_down_left",
    "t_up",
    "t_down",
    "t_right",
    "t_left",
    "cross",
    "ending_up",
    "ending_down",
    "ending_right",
    "ending_left",
  }
  local pics = {}
  for _, k in ipairs(shape_keys) do
    pics[k] = util.table.deepcopy(sprite)
  end
  return pics
end

---@return table
function M.make_empty_pictures()
  return {
    north = util.table.deepcopy(EMPTY),
    east  = util.table.deepcopy(EMPTY),
    south = util.table.deepcopy(EMPTY),
    west  = util.table.deepcopy(EMPTY),
  }
end

local VANILLA_PUMP_CORE = {
  n = {
    filename = "__base__/graphics/entity/pump/pump-north.png",
    width = 103,
    height = 164,
    scale = 0.105,
    shift = { 4.0 / 64, 12.0 / 64 },
  },
  e = {
    filename = "__base__/graphics/entity/pump/pump-east.png",
    width = 130,
    height = 109,
    scale = 0.155,
    shift = { -0.2 / 64, 13.8 / 64 },
  },
  s = {
    filename = "__base__/graphics/entity/pump/pump-south.png",
    width = 114,
    height = 160,
    scale = 0.105,
    shift = { 5.2 / 64, 9.0 / 64 },
  },
  w = {
    filename = "__base__/graphics/entity/pump/pump-west.png",
    width = 131,
    height = 111,
    scale = 0.155,
    shift = { 0.0, 13.6 / 64 },
  },
}

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@param sfx string
---@param include_plate boolean
---@return table
local function make_pump_dir_anim(plate_tint, trim_tint, sfx, include_plate)
  local core = VANILLA_PUMP_CORE[sfx]
  local layers = {}
  if include_plate then
    table.insert(layers, tile_layer("hatch-shadow.png", nil, { draw_as_shadow = true, repeat_count = 32 }))
    table.insert(layers, tile_layer("hatch-pit.png", nil, { repeat_count = 32 }))
  end
  table.insert(layers, {
    filename = core.filename,
    priority = "extra-high",
    width = core.width,
    height = core.height,
    scale = core.scale,
    shift = core.shift,
    line_length = 8,
    frame_count = 32,
    animation_speed = 0.5,
    tint = { r = 0.92, g = 0.93, b = 0.94, a = 1 },
  })
  if include_plate then
    table.insert(layers, tile_layer("hatch-frame-base.png", plate_tint, { repeat_count = 32 }))
    table.insert(layers, tile_layer("hatch-frame-wear.png", nil, { repeat_count = 32 }))
    table.insert(layers, tile_layer("hatch-glass.png", nil, { repeat_count = 32 }))
    table.insert(layers, tile_layer("hatch-trim.png", trim_tint, { repeat_count = 32 }))
  else
    table.insert(layers, tile_layer("pit-cover-base.png", plate_tint, { repeat_count = 32 }))
    table.insert(layers, tile_layer("pit-cover-wear.png", nil, { repeat_count = 32 }))
    table.insert(layers, tile_layer("hatch-glass.png", nil, { repeat_count = 32 }))
  end
  table.insert(layers, tile_layer("flow-frame-" .. sfx .. ".png", nil, { repeat_count = 32 }))
  table.insert(layers, tile_layer("flow-arrow-" .. sfx .. ".png", trim_tint, { repeat_count = 32 }))
  return { layers = layers }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@return table
function M.make_pump_animations(plate_tint, trim_tint)
  return {
    north = make_pump_dir_anim(plate_tint, trim_tint, "n", true),
    east  = make_pump_dir_anim(plate_tint, trim_tint, "e", true),
    south = make_pump_dir_anim(plate_tint, trim_tint, "s", true),
    west  = make_pump_dir_anim(plate_tint, trim_tint, "w", true),
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@return table
function M.make_pump_top_animations(plate_tint, trim_tint)
  return {
    north = make_pump_dir_anim(plate_tint, trim_tint, "n", false),
    east  = make_pump_dir_anim(plate_tint, trim_tint, "e", false),
    south = make_pump_dir_anim(plate_tint, trim_tint, "s", false),
    west  = make_pump_dir_anim(plate_tint, trim_tint, "w", false),
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@param sfx string
---@return table
local function make_pump_dir_pic(plate_tint, trim_tint, sfx)
  local core = VANILLA_PUMP_CORE[sfx]
  return {
    layers = {
      tile_layer("hatch-shadow.png", nil, { draw_as_shadow = true }),
      tile_layer("hatch-pit.png"),
      {
        filename = core.filename,
        priority = "extra-high",
        x = 0,
        y = 0,
        width = core.width,
        height = core.height,
        scale = core.scale,
        shift = core.shift,
        tint = { r = 0.92, g = 0.93, b = 0.94, a = 1 },
      },
      tile_layer("hatch-frame-base.png", plate_tint),
      tile_layer("hatch-frame-wear.png"),
      tile_layer("hatch-glass.png"),
      tile_layer("hatch-trim.png", trim_tint),
      tile_layer("flow-frame-" .. sfx .. ".png"),
      tile_layer("flow-arrow-" .. sfx .. ".png", trim_tint),
    },
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@return table
function M.make_pump_pictures(plate_tint, trim_tint)
  return {
    north = make_pump_dir_pic(plate_tint, trim_tint, "n"),
    east  = make_pump_dir_pic(plate_tint, trim_tint, "e"),
    south = make_pump_dir_pic(plate_tint, trim_tint, "s"),
    west  = make_pump_dir_pic(plate_tint, trim_tint, "w"),
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@param sfx string
---@param source_pipe_pictures? table
---@param regular_pipe_name? string
---@param include_plate boolean
---@return table
local function make_valve_dir_anim(plate_tint, trim_tint, sfx, source_pipe_pictures, regular_pipe_name, include_plate)
  local is_ns = (sfx == "n" or sfx == "s")
  local orient = is_ns and "ns" or "ew"
  local pipe_key = is_ns and "straight_vertical" or "straight_horizontal"
  local layers = {}
  if include_plate then
    table.insert(layers, tile_layer("hatch-shadow.png", nil, { draw_as_shadow = true }))
    table.insert(layers, tile_layer("hatch-pit.png"))
  end
  local fallback_pipe = (shared.VALVES[1] and shared.VALVES[1].regular_pipe_name)
    or (shared.TIERS[1] and (shared.TIERS[1].regular_pipe_entity or shared.TIERS[1].regular_pipe_item))
    or "pipe"
  local pipe_pic = resolve_source_pipe_pic(source_pipe_pictures, nil, pipe_key, regular_pipe_name or fallback_pipe)
  if pipe_pic then
    append_cropped_pipe_layers(layers, pipe_pic, { r = 0.86, g = 0.88, b = 0.90, a = 1 }, "pipe", 0)
  end
  table.insert(layers, tile_layer("valve-gate-" .. orient .. ".png"))
  if include_plate then
    table.insert(layers, tile_layer("hatch-frame-base.png", plate_tint))
    table.insert(layers, tile_layer("hatch-frame-wear.png"))
    table.insert(layers, tile_layer("hatch-glass.png"))
    table.insert(layers, tile_layer("hatch-trim.png", trim_tint))
  else
    table.insert(layers, tile_layer("pit-cover-base.png", plate_tint))
    table.insert(layers, tile_layer("pit-cover-wear.png"))
    table.insert(layers, tile_layer("hatch-glass.png"))
  end
  table.insert(layers, tile_layer("valve-frame-" .. sfx .. ".png"))
  table.insert(layers, tile_layer("valve-arrow-" .. sfx .. ".png", trim_tint))
  return { layers = layers }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@param source_pipe_pictures? table
---@param regular_pipe_name? string
---@return table
function M.make_valve_animations(plate_tint, trim_tint, source_pipe_pictures, regular_pipe_name)
  return {
    north = make_valve_dir_anim(plate_tint, trim_tint, "n", source_pipe_pictures, regular_pipe_name, true),
    east  = make_valve_dir_anim(plate_tint, trim_tint, "e", source_pipe_pictures, regular_pipe_name, true),
    south = make_valve_dir_anim(plate_tint, trim_tint, "s", source_pipe_pictures, regular_pipe_name, true),
    west  = make_valve_dir_anim(plate_tint, trim_tint, "w", source_pipe_pictures, regular_pipe_name, true),
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@param source_pipe_pictures? table
---@param regular_pipe_name? string
---@return table
function M.make_valve_top_animations(plate_tint, trim_tint, source_pipe_pictures, regular_pipe_name)
  return {
    north = make_valve_dir_anim(plate_tint, trim_tint, "n", source_pipe_pictures, regular_pipe_name, false),
    east  = make_valve_dir_anim(plate_tint, trim_tint, "e", source_pipe_pictures, regular_pipe_name, false),
    south = make_valve_dir_anim(plate_tint, trim_tint, "s", source_pipe_pictures, regular_pipe_name, false),
    west  = make_valve_dir_anim(plate_tint, trim_tint, "w", source_pipe_pictures, regular_pipe_name, false),
  }
end

---@param name string
---@param frame_path string
---@param arrow_path string
---@param arrow_tint? CFH.ColorRGBA
---@return table
function M.make_overlay_sprite(name, frame_path, arrow_path, arrow_tint)
  return {
    type = "sprite",
    name = name,
    layers = {
      tile_layer(frame_path),
      tile_layer(arrow_path, arrow_tint),
    },
  }
end

---@param tier CFH.TierConfig
---@param kind CFH.ConnectorKind
---@return table[]
function M.make_connector_icons(tier, kind)
  return {
    {
      icon = GFX .. "icons/" .. kind .. "-base.png",
      icon_size = 64,
      tint = tier.plate_tint,
    },
    {
      icon = GFX .. "icons/" .. kind .. "-trim.png",
      icon_size = 64,
      tint = tier.trim_tint,
    },
    {
      icon = GFX .. "icons/" .. kind .. "-wear.png",
      icon_size = 64,
    },
    {
      icon = GFX .. "icons/" .. kind .. "-arrows.png",
      icon_size = 64,
      tint = tier.arrow_tint,
    },
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@return table[]
function M.make_pump_icons(plate_tint, trim_tint)
  return {
    {
      icon = GFX .. "icons/pump-base.png",
      icon_size = 64,
      tint = plate_tint,
    },
    {
      icon = GFX .. "icons/pump-wear.png",
      icon_size = 64,
    },
    {
      icon = GFX .. "icons/pump-trim.png",
      icon_size = 64,
      tint = trim_tint,
    },
  }
end

---@param plate_tint? CFH.ColorRGBA
---@param trim_tint? CFH.ColorRGBA
---@return table[]
function M.make_valve_icons(plate_tint, trim_tint)
  return {
    {
      icon = GFX .. "icons/valve-base.png",
      icon_size = 64,
      tint = plate_tint,
    },
    {
      icon = GFX .. "icons/valve-wear.png",
      icon_size = 64,
    },
    {
      icon = GFX .. "icons/valve-trim.png",
      icon_size = 64,
      tint = trim_tint,
    },
  }
end

---@param tier CFH.TierConfig
---@return table[]
function M.make_tech_icons(tier)
  return {
    {
      icon = GFX .. "technology/cfh-tech-base.png",
      icon_size = 256,
      tint = tier.plate_tint,
    },
    {
      icon = GFX .. "technology/cfh-tech-trim.png",
      icon_size = 256,
      tint = tier.trim_tint,
    },
    {
      icon = GFX .. "technology/cfh-tech-wear.png",
      icon_size = 256,
    },
    {
      icon = GFX .. "technology/cfh-tech-arrows.png",
      icon_size = 256,
      tint = tier.arrow_tint,
    },
  }
end

return M
