-- Prototype cache, connector/port geometry, terrain collision masks, and basic entity helpers.
-- Depends only on shared and scripts.inventory.

local shared = require("shared")
local inv = require("scripts.inventory")

local M = {}

local D = defines.direction

-- =========================================================================
-- Cached prototype lookup (underground ports & category-filtered entity lists)
-- =========================================================================

---@type boolean
local PROTO_CACHE_READY = false
---@type string[]
local UG_NAMES_ALL = {}
---@type table<string, string[]>
local UG_NAMES_BY_CAT = {}
---@type table<string, boolean>
local UG_SEEN_ALL = {}
---@type table<string, table<string, boolean>>
local UG_SEEN_BY_CAT = {}
---@type table<string, CFH.ProtoUgPort[]>
local PROTO_UG_PORTS_ALL = {}
---@type table<string, table<string, CFH.ProtoUgPort[]>>
local PROTO_UG_PORTS_BY_CAT = {}
---@type string[]
local ALL_CFH_CONNECTOR_NAMES = {}
---@type table<string, CFH.ProtoMeta>
local PROTO_META = {}
---@type table<string, table<defines.direction, CFH.ProtoUgPort[]>>
local PROTO_UG_ROTATED = {}

---@param p LuaPlayer | string | integer | nil
---@return LuaPlayer?
local function as_real_player(p)
  if type(p) == "userdata" then
    ---@cast p LuaPlayer
    if p.valid then
      return p
    end
  end
  return nil
end

---@type string[]
local ALL_CFH_GAUGE_NAMES = {}
---@type table<string, CFH.GaugePumpMeta>
local GAUGE_TO_CV_PUMP = {}
for _, p in ipairs(shared.PUMPS) do
  for _, v in ipairs(shared.flow_control_variants(p)) do
    if v.gauge_base then
      local gi = v.gauge_base .. "-input"
      local go = v.gauge_base .. "-output"
      ALL_CFH_GAUGE_NAMES[#ALL_CFH_GAUGE_NAMES + 1] = gi
      ALL_CFH_GAUGE_NAMES[#ALL_CFH_GAUGE_NAMES + 1] = go
      local cv_spec = shared.PUMP_NAMES[v.cv_name]
      GAUGE_TO_CV_PUMP[gi] = { cv = v.cv_name, side = "in", spec = cv_spec }
      GAUGE_TO_CV_PUMP[go] = { cv = v.cv_name, side = "out", spec = cv_spec }
    end
  end
end

---@param cat? string | string[]
---@return boolean
local function is_guide_category(cat)
  if cat == nil then return false end
  if type(cat) == "string" then
    return cat:match("^cfh%-guide") ~= nil
  end
  if type(cat) == "table" then
    for _, v in ipairs(cat) do
      if type(v) == "string" and v:match("^cfh%-guide") ~= nil then
        return true
      end
    end
  end
  return false
end

---@param cat? string | string[]
---@return string[]
local function extract_non_guide_categories(cat)
  if cat == nil then
    return { "default" }
  end
  if type(cat) == "string" then
    if cat:match("^cfh%-guide") ~= nil then return {} end
    return { cat }
  end
  if type(cat) == "table" then
    local cats = {}
    local seen = {}
    for _, v in ipairs(cat) do
      if type(v) == "string" and v:match("^cfh%-guide") == nil and not seen[v] then
        seen[v] = true
        cats[#cats + 1] = v
      end
    end
    return cats
  end
  return {}
end

---@param name string
---@param cat string
local function register_ug_name(name, cat)
  if not UG_SEEN_ALL[name] then
    UG_SEEN_ALL[name] = true
    UG_NAMES_ALL[#UG_NAMES_ALL + 1] = name
  end
  local bucket = UG_NAMES_BY_CAT[cat]
  local seen = UG_SEEN_BY_CAT[cat]
  if not bucket then
    bucket = {}
    seen = {}
    UG_NAMES_BY_CAT[cat] = bucket
    UG_SEEN_BY_CAT[cat] = seen
  end
  if not seen[name] then
    seen[name] = true
    bucket[#bucket + 1] = name
  end
end

local function ensure_proto_cache()
  if PROTO_CACHE_READY then return end
  PROTO_CACHE_READY = true
  if not (prototypes and prototypes.entity) then return end

  for name, proto in pairs(prototypes.entity) do
    if not shared.is_transient_entity(name) and shared.ptg_real_name(name) == nil then
      local info = shared.parse_entity_name(name)
      if info and not info.is_preview then
        ALL_CFH_CONNECTOR_NAMES[#ALL_CFH_CONNECTOR_NAMES + 1] = name
        if (not info.is_auto) and (not info.is_bp) then
          local ccat = shared.tier_connection_category(info.tier) or "default"
          register_ug_name(name, ccat)
        end
      end

      if (not info) or ((not info.is_preview) and (not info.is_auto) and (not info.is_bp)) then
        local has_ug_port = false
        local fbps = proto.fluidbox_prototypes
        local fb_count = fbps and #fbps or 0
        if fbps then
          for _, fbp in ipairs(fbps) do
            local pcs = fbp.pipe_connections
            if pcs then
              for _, pc in ipairs(pcs) do
                if pc.connection_type == "underground" and not is_guide_category(pc.connection_category) then
                  has_ug_port = true
                  local cats = extract_non_guide_categories(pc.connection_category)
                  local port_entry = {
                    dir = pc.direction,
                    dist = pc.max_underground_distance or 0,
                    cat = cats[1] or "default",
                    cats = (#cats > 1) and cats or nil,
                  }
                  local all_list = PROTO_UG_PORTS_ALL[name]
                  if not all_list then
                    all_list = {}
                    PROTO_UG_PORTS_ALL[name] = all_list
                  end
                  all_list[#all_list + 1] = port_entry

                  for _, cat in ipairs(cats) do
                    register_ug_name(name, cat)
                    local by_name = PROTO_UG_PORTS_BY_CAT[cat]
                    if not by_name then
                      by_name = {}
                      PROTO_UG_PORTS_BY_CAT[cat] = by_name
                    end
                    local plist = by_name[name]
                    if not plist then
                      plist = {}
                      by_name[name] = plist
                    end
                    plist[#plist + 1] = port_entry
                  end

                  if shared.ISOLATE_PIPE_TIERS then
                    local fcs = shared.FLOW_CONTROL_SPEC[name]
                    local ginfo = GAUGE_TO_CV_PUMP[name]
                    if (fcs and fcs.cross_tier) or (ginfo and ginfo.spec and ginfo.spec.cross_tier) then
                      for _, c in ipairs(shared.CROSS_TIER_CATEGORIES) do
                        register_ug_name(name, c)
                      end
                    end
                  end
                end
              end
            end
          end
        end

        if info then
          local lm = info.mask or 0
          PROTO_META[name] = {
            is_cfh = true,
            parsed = info,
            tier = info.tier,
            kind = info.kind,
            mask = lm,
            cat = shared.tier_connection_category(info.tier) or "default",
            reach = shared.tier_distance(info.tier, info.kind),
            mirror_sensitive = (shared.flip_mask_h(lm) ~= lm),
            is_single_fb = (fb_count == 1),
          }
        elseif has_ug_port then
          local ptype = proto.type
          PROTO_META[name] = {
            is_cfh = false,
            is_single_fb = (fb_count == 1),
            is_plain_pipe = (ptype == "pipe" or ptype == "pipe-to-ground"),
          }
        end
      end
    end
  end
end

---@param ename string
---@return CFH.ProtoMeta?
function M.get_proto_meta(ename)
  ensure_proto_cache()
  return PROTO_META[ename]
end

---@param expected_cat? string
---@return string[]
function M.get_ug_entity_names(expected_cat)
  ensure_proto_cache()
  if expected_cat == nil then
    return UG_NAMES_ALL
  end
  return UG_NAMES_BY_CAT[expected_cat] or {}
end

---@param surface LuaSurface?
---@param area BoundingBox
---@param expected_cat? string
---@return LuaEntity[], LuaEntity[]
function M.find_ug_entities_in_area_split(surface, area, expected_cat)
  if not (surface and surface.valid) then return {}, {} end
  local names = M.get_ug_entity_names(expected_cat)
  if #names == 0 then return {}, {} end
  return surface.find_entities_filtered({ area = area, name = names }),
    surface.find_entities_filtered({ area = area, ghost_name = names })
end

---@param surface LuaSurface?
---@param area BoundingBox
---@param expected_cat? string
---@return LuaEntity[]
function M.find_ug_entities_in_area(surface, area, expected_cat)
  local ents, ghosts = M.find_ug_entities_in_area_split(surface, area, expected_cat)
  for i = 1, #ghosts do
    ents[#ents + 1] = ghosts[i]
  end
  return ents
end

-- =========================================================================
-- Underground terrain collision mask lookup (exported via mod-data)
-- =========================================================================

local UG_COLLISION_READY = false
---@type table<string, string[]>
local UG_COLLISION_BY_ENTITY = {}

local function ensure_ug_collision_cache()
  if UG_COLLISION_READY then return end
  UG_COLLISION_READY = true
  local md = prototypes and prototypes.mod_data and prototypes.mod_data["cfh-ug-collision-masks"] or nil
  local data_tbl = md and md.data or nil
  local by_ent = data_tbl and data_tbl["by_entity"] or nil
  if type(by_ent) == "table" then
    UG_COLLISION_BY_ENTITY = by_ent
  end
end

---@param entity_name? string
---@return string[]?
function M.get_ug_collision_layers(entity_name)
  if type(entity_name) ~= "string" then return nil end
  ensure_ug_collision_cache()
  local layers = UG_COLLISION_BY_ENTITY[entity_name]
  if layers and #layers > 0 then
    return layers
  end
  return nil
end

---@param tier_id string
---@param kind CFH.ConnectorKind
---@return string[]?
function M.get_tier_ug_collision_layers(tier_id, kind)
  return M.get_ug_collision_layers(shared.entity_name(tier_id, kind, 1))
end

---@param surface LuaSurface?
---@param origin MapPosition
---@param dir defines.direction
---@param max_dist integer
---@param layers? string[]
---@return integer
function M.max_clear_ug_distance(surface, origin, dir, max_dist, layers)
  if (not layers) or (#layers == 0) or (not max_dist) or max_dist <= 1 then
    return max_dist or 0
  end
  local ox = origin.x or origin[1]
  local oy = origin.y or origin[2]
  local vec = shared.DIR_VECTOR[dir]
  if not (ox and oy and vec and surface and surface.valid) then
    return max_dist
  end
  local x1, y1 = ox + vec.x, oy + vec.y
  local x2, y2 = ox + vec.x * (max_dist - 1), oy + vec.y * (max_dist - 1)
  local area = {
    { math.min(x1, x2) - 0.1, math.min(y1, y2) - 0.1 },
    { math.max(x1, x2) + 0.1, math.max(y1, y2) + 0.1 },
  }
  local tiles = surface.find_tiles_filtered({ area = area, collision_mask = layers })
  if not tiles or #tiles == 0 then
    return max_dist
  end
  local min_blocked = max_dist
  for i = 1, #tiles do
    local tpos = tiles[i].position
    local step = math.floor((tpos.x + 0.5 - ox) * vec.x + (tpos.y + 0.5 - oy) * vec.y + 0.5)
    if step >= 1 and step < min_blocked then
      min_blocked = step
    end
  end
  return min_blocked - 1
end

-- =========================================================================
-- Basic lookup & fluid helpers
-- =========================================================================

---@param entity LuaEntity?
---@return boolean
function M.is_ghost(entity)
  return (entity and entity.valid and entity.type == "entity-ghost") == true
end

---@param entity LuaEntity?
---@return string?
function M.effective_name(entity)
  if not (entity and entity.valid) then return nil end
  if entity.type == "entity-ghost" then
    return entity.ghost_name
  end
  return entity.name
end

---@param list LuaEntity[]
---@return LuaEntity?, CFH.ParsedEntity?
local function match_cfh_connector(list)
  for _, e in ipairs(list) do
    if e.valid then
      local ename = M.effective_name(e)
      local info = shared.parse_entity_name(ename)
      if info and not info.is_preview then
        return e, info
      end
    end
  end
  return nil
end

---@param surface LuaSurface?
---@param pos MapPosition
---@return LuaEntity?, CFH.ParsedEntity?
function M.find_connector_at(surface, pos)
  if not (surface and surface.valid and pos) then return nil end
  local px = pos.x or pos[1]
  local py = pos.y or pos[2]
  if not (px and py) then return nil end
  ensure_proto_cache()
  local tx = math.floor(px) + 0.5
  local ty = math.floor(py) + 0.5
  local area = { { tx - 0.2, ty - 0.2 }, { tx + 0.2, ty + 0.2 } }
  if #ALL_CFH_CONNECTOR_NAMES > 0 then
    local e, info = match_cfh_connector(surface.find_entities_filtered({ area = area, name = ALL_CFH_CONNECTOR_NAMES }))
    if e then return e, info end
    return match_cfh_connector(surface.find_entities_filtered({ area = area, ghost_name = ALL_CFH_CONNECTOR_NAMES }))
  end
  return match_cfh_connector(surface.find_entities_filtered({ area = area }))
end

---@param entity LuaEntity?
---@return CFH.BitMask, CFH.ParsedEntity?
function M.get_connector_world_mask(entity)
  if not (entity and entity.valid) then return 0, nil end
  local ename = M.effective_name(entity)
  local info = shared.parse_entity_name(ename)
  if not info or info.is_preview then return 0, info end
  local lm = info.mask or 0
  if entity.mirroring then
    lm = shared.flip_mask_h(lm)
  end
  return shared.local_to_world(lm, entity.direction), info
end

---@param player LuaPlayer?
---@param entity LuaEntity?
---@return boolean
function M.needs_robot_job(player, entity)
  if not (player and player.valid and entity and entity.valid) then return false end
  if M.is_ghost(entity) or inv.player_has_free_build(player) then return false end
  if player.controller_type == defines.controllers.remote then return true end
  if defines.render_mode and player.render_mode and player.render_mode ~= defines.render_mode.game then
    return true
  end
  if player.can_reach_entity and not player.can_reach_entity(entity) then
    return true
  end
  return false
end

---@param entity LuaEntity?
---@return CFH.BitMask, CFH.ParsedEntity?, boolean
function M.get_planned_world_mask(entity)
  local actual_wmask, info = M.get_connector_world_mask(entity)
  if not (entity and entity.valid) or M.is_ghost(entity) or not info then
    return actual_wmask, info, false
  end
  if entity.to_be_upgraded and entity.to_be_upgraded() then
    local up_proto = entity.get_upgrade_target()
    local up_info = up_proto and shared.parse_entity_name(up_proto.name) or nil
    if up_info and not up_info.is_auto and not up_info.is_preview
      and up_info.tier == info.tier and up_info.kind == info.kind then
      return shared.local_to_world(up_info.mask or 0, entity.direction), up_info, true
    end
  end
  return actual_wmask, info, false
end

---@param entity LuaEntity?
---@param player LuaPlayer?
function M.cancel_connector_upgrade(entity, player)
  if not (entity and entity.valid) or M.is_ghost(entity) then return false end
  if entity.to_be_upgraded and entity.to_be_upgraded() then
    local real_player = as_real_player(player)
    entity.cancel_upgrade(entity.force, real_player)
    return true
  end
  return false
end


---@param entity LuaEntity?
---@return number
function M.get_health_ratio(entity)
  if not (entity and entity.valid) then return 1.0 end
  if entity.type == "entity-ghost" then return 1.0 end
  local max_hp = entity.max_health
  if not max_hp or max_hp <= 0 then return 1.0 end
  return math.max(0.01, math.min(1.0, entity.health / max_hp))
end

---@param entity LuaEntity?
---@param ratio? number
function M.set_health_ratio(entity, ratio)
  if not (entity and entity.valid) then return end
  if entity.type == "entity-ghost" then return end
  if not ratio then return end
  local max_hp = entity.max_health
  if max_hp and max_hp > 0 then
    entity.health = math.max(1, math.min(max_hp, max_hp * ratio))
  end
end


---@param surface_index uint
---@param pos? MapPosition
---@return string?
function M.tile_key(surface_index, pos)
  if not (surface_index and pos) then return nil end
  local px = pos.x or pos[1]
  local py = pos.y or pos[2]
  if not (px and py) then return nil end
  return tostring(surface_index) .. ":" .. tostring(math.floor(px)) .. ":" .. tostring(math.floor(py))
end


---@param idx integer
---@param expected_cat? string
---@return boolean
local function fluidbox_supports_normal_category(ent, idx, expected_cat)
  if not expected_cat then return true end
  local is_gh = (ent.type == "entity-ghost")
  local proto = is_gh and ent.ghost_prototype or ent.prototype
  if not proto then return true end
  local fbp = is_gh and (proto.fluidbox_prototypes and proto.fluidbox_prototypes[idx]) or ent.get_fluid_box_prototype(idx)
  if not fbp then return true end
  local list = (type(fbp) == "table") and fbp or { fbp }
  for _, item in ipairs(list) do
    if item.pipe_connections then
      for _, pc in ipairs(item.pipe_connections) do
        if pc.connection_type == nil or pc.connection_type == "normal" then
          local cat = pc.connection_category
          if cat == nil then
            if expected_cat == "default" then return true end
          elseif type(cat) == "string" then
            if cat == expected_cat then return true end
          elseif type(cat) == "table" then
            for _, v in ipairs(cat) do
              if v == expected_cat then return true end
            end
          end
        end
      end
    end
  end
  return false
end

---@param ename? string
---@param edir? defines.direction
---@param expected_cat? string
---@return CFH.BitMask, table<defines.direction, integer>?, integer
function M.get_ug_ports_for_name_dir(ename, edir, expected_cat)
  ensure_proto_cache()
  if not ename then return 0, nil, 0 end
  local cat_key = expected_cat or "__ALL__"
  local by_name = PROTO_UG_ROTATED[cat_key]
  if not by_name then
    by_name = {}
    PROTO_UG_ROTATED[cat_key] = by_name
  end
  local by_dir = by_name[ename]
  if not by_dir then
    by_dir = {}
    by_name[ename] = by_dir
  end
  local dkey = edir or 0
  local cached = by_dir[dkey]
  if cached ~= nil then
    if cached == false then
      return 0, nil, 0
    end
    return cached.mask, cached.reaches, cached.max_dist
  end

  local port_map = expected_cat and PROTO_UG_PORTS_BY_CAT[expected_cat] or PROTO_UG_PORTS_ALL
  local ports = port_map and port_map[ename] or nil
  if not ports then
    by_dir[dkey] = false
    return 0, nil, 0
  end

  local steps = shared.dir_to_quarter_steps(dkey)
  local mask = 0
  local reaches = {}
  local max_dist = 0
  for i = 1, #ports do
    local pc = ports[i]
    local world_dir = (pc.dir + steps * 4) % 16
    mask = bit32.bor(mask, shared.dir_to_bit(world_dir))
    local d = pc.dist
    if (not reaches[world_dir]) or d > reaches[world_dir] then
      reaches[world_dir] = d
    end
    if d > max_dist then
      max_dist = d
    end
  end
  by_dir[dkey] = { mask = mask, reaches = reaches, max_dist = max_dist }
  return mask, reaches, max_dist
end

-- Return world underground port mask, per-direction reaches map, and max reach
-- using cached prototype underground connection tables (ignoring guide categories).
---@param entity LuaEntity?
---@param expected_cat? string
---@return CFH.BitMask, table<defines.direction, integer>, integer
function M.get_underground_port_reaches(entity, expected_cat)
  if not (entity and entity.valid) then return 0, {}, 0 end
  local mask, reaches, max_dist = M.get_ug_ports_for_name_dir(M.effective_name(entity), entity.direction, expected_cat)
  return mask, reaches or {}, max_dist
end

---@param entity LuaEntity?
---@param expected_cat? string
---@return CFH.BitMask, integer
function M.get_underground_port_mask(entity, expected_cat)
  local mask, _, max_dist = M.get_underground_port_reaches(entity, expected_cat)
  return mask, max_dist
end

---@param entity LuaEntity
---@param world_dir defines.direction
---@return boolean
local function entity_has_live_ug_connection_in_dir(entity, world_dir)
  local cnt = entity.fluids_count
  if not cnt or cnt == 0 then return false end
  for idx = 1, cnt do
    local conns = entity.get_fluid_box_pipe_connections(idx)
    if conns then
      for i = 1, #conns do
        local c = conns[i]
        if c.connection_type == "underground" and c.target and c.target_position and c.position then
          local dx = c.target_position.x - c.position.x
          local dy = c.target_position.y - c.position.y
          local cdir
          if math.abs(dx) >= math.abs(dy) then
            cdir = (dx > 0) and D.east or D.west
          else
            cdir = (dy > 0) and D.south or D.north
          end
          if cdir == world_dir then
            return true
          end
        end
      end
    end
  end
  return false
end

---@param entity LuaEntity?
---@param world_dir defines.direction
---@return boolean
function M.is_fc_side_connected(entity, world_dir)
  if not (entity and entity.valid) or M.is_ghost(entity) then
    return false
  end
  local ename = entity.name
  local gauge_base = shared.CV_PUMP_GAUGE_BASE[ename]
  if gauge_base then
    local surface = entity.surface
    if not (surface and surface.valid) then return false end
    local sfx = (world_dir == entity.direction) and "-output" or ((world_dir == shared.opposite_dir(entity.direction)) and "-input" or nil)
    if not sfx then return false end
    local gname = gauge_base .. sfx
    if not prototypes.entity[gname] then return false end
    local g = surface.find_entity(gname, entity.position)
    if g and g.valid then
      return entity_has_live_ug_connection_in_dir(g, world_dir)
    end
    return false
  end
  return entity_has_live_ug_connection_in_dir(entity, world_dir)
end

---@param entity LuaEntity?
---@param expected_cat? string
---@return CFH.BitMask, table<defines.direction, integer>?, integer
function M.get_ug_ports_for_entity(entity, expected_cat)
  if not (entity and entity.valid) then return 0, nil, 0 end
  local ename = M.effective_name(entity)
  if (not expected_cat) or (not shared.ISOLATE_PIPE_TIERS) then
    return M.get_ug_ports_for_name_dir(ename, entity.direction, expected_cat)
  end
  local fcs = shared.FLOW_CONTROL_SPEC[ename]
  local ginfo = GAUGE_TO_CV_PUMP[ename]
  if not ((fcs and fcs.cross_tier) or (ginfo and ginfo.spec and ginfo.spec.cross_tier)) then
    return M.get_ug_ports_for_name_dir(ename, entity.direction, expected_cat)
  end
  ensure_proto_cache()
  local ports = PROTO_UG_PORTS_ALL[ename]
  if not ports then return 0, nil, 0 end
  local steps = shared.dir_to_quarter_steps(entity.direction)
  local mask = 0
  local reaches = {}
  local max_dist = 0
  for i = 1, #ports do
    local pc = ports[i]
    local world_dir = (pc.dir + steps * 4) % 16
    if (pc.cat == expected_cat) or (not M.is_fc_side_connected(entity, world_dir)) then
      mask = bit32.bor(mask, shared.dir_to_bit(world_dir))
      local d = pc.dist
      if (not reaches[world_dir]) or d > reaches[world_dir] then
        reaches[world_dir] = d
      end
      if d > max_dist then
        max_dist = d
      end
    end
  end
  return mask, reaches, max_dist
end

-- Check if entity has a cached non-guide underground port facing `wanted_world_dir`.
-- Returns `has_port, dist, cat, needs_adapt`.
---@param entity LuaEntity?
---@param wanted_world_dir defines.direction
---@param expected_cat? string
---@return boolean, integer, string?, boolean
function M.entity_has_underground_port(entity, wanted_world_dir, expected_cat)
  if not (entity and entity.valid) then return false, 0, nil, false end
  ensure_proto_cache()
  local ename = M.effective_name(entity)
  local by_name = expected_cat and PROTO_UG_PORTS_BY_CAT[expected_cat] or PROTO_UG_PORTS_ALL
  local ports = by_name and by_name[ename] or nil
  local steps = shared.dir_to_quarter_steps(entity.direction)
  if ports then
    for i = 1, #ports do
      local pc = ports[i]
      if ((pc.dir + steps * 4) % 16) == wanted_world_dir then
        return true, pc.dist, pc.cat or expected_cat or "default", false
      end
    end
  end
  if expected_cat and shared.ISOLATE_PIPE_TIERS then
    local fcs = shared.FLOW_CONTROL_SPEC[ename]
    local ginfo = GAUGE_TO_CV_PUMP[ename]
    if (fcs and fcs.cross_tier) or (ginfo and ginfo.spec and ginfo.spec.cross_tier) then
      local all_ports = PROTO_UG_PORTS_ALL[ename]
      if all_ports then
        for i = 1, #all_ports do
          local pc = all_ports[i]
          if ((pc.dir + steps * 4) % 16) == wanted_world_dir then
            if not M.is_fc_side_connected(entity, wanted_world_dir) then
              return true, pc.dist, pc.cat or "default", true
            end
          end
        end
      end
    end
  end
  return false, 0, nil, false
end

-- Returns bitmask of directions in which `entity` currently has an active connected underground peer.
---@param entity LuaEntity?
---@return CFH.BitMask
function M.get_connected_underground_mask(entity)
  if not (entity and entity.valid) then return 0 end
  local info = shared.parse_entity_name(M.effective_name(entity))
  if info and (info.mask == 0 or info.is_auto or info.is_preview) then
    return 0
  end
  local cnt = entity.fluids_count
  if not cnt or cnt == 0 then return 0 end

  local mask = 0
  for idx = 1, cnt do
    local conns = entity.get_fluid_box_pipe_connections(idx)
    if conns then
      for i = 1, #conns do
        local c = conns[i]
        if c.connection_type == "underground" and c.target and c.target_position and c.position then
          local dx = c.target_position.x - c.position.x
          local dy = c.target_position.y - c.position.y
          if math.abs(dx) >= math.abs(dy) then
            if dx > 0 then mask = bit32.bor(mask, 2)
            elseif dx < 0 then mask = bit32.bor(mask, 8) end
          else
            if dy > 0 then mask = bit32.bor(mask, 4)
            elseif dy < 0 then mask = bit32.bor(mask, 1) end
          end
        end
      end
    end
  end
  return mask
end

---@param surface LuaSurface
---@param ox number
---@param oy number
---@param vec { x: number, y: number }
---@param max_steps integer
---@param expected_cat? string
---@return table<integer, LuaEntity[]>
function M.collect_strip_entities_by_step(surface, ox, oy, vec, max_steps, expected_cat)
  local by_step = {}
  if not (surface and surface.valid and max_steps and max_steps >= 1) then
    return by_step
  end
  local x1, y1 = ox + vec.x, oy + vec.y
  local x2, y2 = ox + vec.x * max_steps, oy + vec.y * max_steps
  local area = {
    { math.min(x1, x2) - 0.35, math.min(y1, y2) - 0.35 },
    { math.max(x1, x2) + 0.35, math.max(y1, y2) + 0.35 },
  }
  for _, e in ipairs(M.find_ug_entities_in_area(surface, area, expected_cat)) do
    if e.valid and not shared.is_transient_entity(M.effective_name(e)) then
      local epos = e.position
      local ex = epos.x
      local ey = epos.y
      local step = math.floor((ex - ox) * vec.x + (ey - oy) * vec.y + 0.5)
      if step >= 1 and step <= max_steps then
        if math.abs(ex - (ox + vec.x * step)) <= 0.35 and math.abs(ey - (oy + vec.y * step)) <= 0.35 then
          local bucket = by_step[step]
          if not bucket then
            bucket = {}
            by_step[step] = bucket
          end
          table.insert(bucket, e)
        end
      end
    end
  end
  return by_step
end


---@type table<string, CFH.UgPipeGuideInfo | false>
local UG_PIPE_GUIDE_CACHE = {}

---@param real_ptg_name? string
---@return CFH.UgPipeGuideInfo?
function M.get_ug_pipe_guide_info(real_ptg_name)
  if type(real_ptg_name) ~= "string" then return nil end
  local cached = UG_PIPE_GUIDE_CACHE[real_ptg_name]
  if cached ~= nil then
    return cached or nil
  end
  local proto = prototypes and prototypes.entity and prototypes.entity[real_ptg_name] or nil
  if not (proto and proto.fluidbox_prototypes) then
    UG_PIPE_GUIDE_CACHE[real_ptg_name] = false
    return nil
  end
  local reach = 0
  local category = nil
  for _, fbp in ipairs(proto.fluidbox_prototypes) do
    local pcs = fbp.pipe_connections
    if pcs then
      for _, pc in ipairs(pcs) do
        if pc.connection_type == "underground" and not is_guide_category(pc.connection_category) then
          local d = pc.max_underground_distance or 0
          if d > reach then
            reach = d
          end
          if not category then
            local cats = extract_non_guide_categories(pc.connection_category)
            category = cats[1] or "default"
          end
        end
      end
    end
  end
  if reach <= 0 then
    UG_PIPE_GUIDE_CACHE[real_ptg_name] = false
    return nil
  end
  category = category or "default"
  local tier = nil
  local guide_tier = nil
  if shared.ISOLATE_PIPE_TIERS then
    for _, t in ipairs(shared.TIERS) do
      if shared.tier_connection_category(t.id) == category then
        tier = t.id
        guide_tier = t.id
        break
      end
    end
  else
    tier = "__ug_pipe:" .. category
    guide_tier = nil
  end
  local info = {
    reach = reach,
    category = category,
    tier = tier,
    guide_tier = guide_tier,
  }
  UG_PIPE_GUIDE_CACHE[real_ptg_name] = info
  return info
end


M.ALL_CFH_GAUGE_NAMES = ALL_CFH_GAUGE_NAMES
M.GAUGE_TO_CV_PUMP = GAUGE_TO_CV_PUMP
M.as_real_player = as_real_player
M.extract_non_guide_categories = extract_non_guide_categories
M.fluidbox_supports_normal_category = fluidbox_supports_normal_category

---@param ename? string
---@return CFH.ProtoUgPort[]?
function M.get_ug_ports_all(ename)
  if not ename then return nil end
  ensure_proto_cache()
  return PROTO_UG_PORTS_ALL[ename]
end

return M
