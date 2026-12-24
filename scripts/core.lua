-- Core runtime logic for Compact Fluid Handling:
-- connector lookup, fluid matching, underground scanning, entity replacement,
-- scaled cost accounting, paired toggles, autoconnect, and settings paste.

local util = require("util")
local shared = require("shared")
local inv = require("scripts.inventory")
local state_snapshot = require("scripts.state_snapshot")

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
  if M.is_ghost(entity) or M.player_has_free_build(player) then return false end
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

local MAX_FLUID_BFS_NODES = 64
local MAX_FLUID_BFS_DEPTH = 32

---@param ent LuaEntity
---@param idx integer
---@return string?
local function read_mining_drill_fluid(ent, idx)
  local is_gh = (ent.type == "entity-ghost")
  local proto = is_gh and ent.ghost_prototype or ent.prototype
  if not proto then return nil end

  local fbps = proto.fluidbox_prototypes
  local fbp = fbps and fbps[idx]
  local res = (not is_gh and ent.mining_target and ent.mining_target.valid) and ent.mining_target or nil
  if not res then
    local rad = (proto.get_mining_drill_radius and proto.get_mining_drill_radius(ent.quality)) or proto.mining_drill_radius or 0.5
    local pos = ent.position
    local found = ent.surface.find_entities_filtered({
      type = "resource",
      area = { { pos.x - rad, pos.y - rad }, { pos.x + rad, pos.y + rad } },
      limit = 1,
    })
    res = found and found[1]
  end
  if not (res and res.valid) then return nil end

  local mp = res.prototype and res.prototype.mineable_properties
  if not mp then return nil end

  if fbp and fbp.production_type == "output" then
    if mp.products then
      for _, prod in ipairs(mp.products) do
        if prod.type == "fluid" and prod.name then
          return prod.name
        end
      end
    end
  elseif mp.required_fluid then
    return mp.required_fluid
  end
  return nil
end

---@param ent LuaEntity
---@param idx integer
---@return string?
local function read_special_entity_fluid(ent, idx)
  local is_gh = (ent.type == "entity-ghost")
  local etype = is_gh and ent.ghost_type or ent.type
  if etype == "offshore-pump" then
    if not is_gh then
      local sf = ent.get_fluid_source_fluid()
      if sf and sf ~= "" then return sf end
    end
  elseif etype == "infinity-pipe" then
    if not is_gh then
      local ipf = ent.get_infinity_pipe_filter()
      if ipf and ipf.name then return ipf.name end
    end
  elseif etype == "mining-drill" then
    return read_mining_drill_fluid(ent, idx)
  end
  return nil
end

---@param ent LuaEntity
---@param idx integer
---@param is_gh? boolean
---@return string?
local function read_direct_fluid(ent, idx, is_gh)
  if not (ent and ent.valid) then return nil end
  if is_gh == nil then
    is_gh = (ent.type == "entity-ghost")
  end

  if not is_gh then
    local f = ent.get_fluid(idx)
    if f and f.name then
      return f.name
    end
    if ent.has_fluid_segment(idx) then
      local sf = ent.get_fluid_segment_fluid(idx)
      if sf and sf.name then
        return sf.name
      end
      local sflt = ent.get_fluid_segment_filter(idx)
      if sflt and sflt.name then
        return sflt.name
      end
    end
  end

  local flt = ent.get_fluid_filter(idx)
  if flt and flt.name then
    return flt.name
  end

  local spec = read_special_entity_fluid(ent, idx)
  if spec then
    return spec
  end

  local fbp
  if is_gh then
    local gp = ent.ghost_prototype
    fbp = gp and gp.fluidbox_prototypes and gp.fluidbox_prototypes[idx]
  else
    fbp = ent.get_fluid_box_prototype(idx)
  end
  if fbp and type(fbp) ~= "table" and fbp.filter and fbp.filter.name then
    return fbp.filter.name
  end

  return nil
end

---@param e LuaEntity
---@param idx integer
---@return string | integer
local function fluid_node_key(e, idx)
  local id = e.unit_number
  if id then
    return id * 32 + idx
  end
  return math.floor(e.position.x * 2) .. ":" .. math.floor(e.position.y * 2) .. ":" .. M.effective_name(e) .. "#" .. tostring(idx)
end

---@param start_ent LuaEntity
---@param start_idx integer
---@param skip_start_direct? boolean
---@param start_dry_seg_id? uint
---@param fluid_cache? CFH.FluidCache
---@return string?, boolean
local function resolve_fluid_from_box(start_ent, start_idx, skip_start_direct, start_dry_seg_id, fluid_cache)
  if not skip_start_direct then
    local direct = read_direct_fluid(start_ent, start_idx)
    if direct then return direct, false end
  end

  local graph = nil
  if fluid_cache then
    graph = fluid_cache.graph
    if not graph then
      graph = {}
      fluid_cache.graph = graph
    end
  end

  local function get_node(e, i)
    if not graph then
      return { e = e, i = i }
    end
    local key = fluid_node_key(e, i)
    local node = graph[key]
    if not node then
      node = { e = e, i = i }
      graph[key] = node
    end
    return node
  end

  local has_dry_seg = (start_dry_seg_id ~= nil)
  local exhausted = false

  if graph then
    local root = get_node(start_ent, start_idx)
    local visited = { [root] = true }
    local queue = { { node = root, depth = 0 } }
    local head = 1

    while head <= #queue do
      local cur = queue[head]
      head = head + 1
      local node = cur.node
      local next_depth = cur.depth + 1
      local nbrs = node.list
      if not nbrs then
        nbrs = {}
        local ce = node.e
        if ce and ce.valid and node.i then
          local raw = ce.get_fluid_box_neighbours(node.i)
          if raw then
            for ri = 1, #raw do
              local nb = raw[ri]
              if nb.entity and nb.entity.valid and nb.index then
                nbrs[#nbrs + 1] = get_node(nb.entity, nb.index)
              end
            end
          end
        end
        node.list = nbrs
      end

      for i = 1, #nbrs do
        local m = nbrs[i]
        if not visited[m] then
          visited[m] = true
          if m.seg == nil then
            local me = m.e
            if me and me.valid then
              local mt = me.type
              if (mt == "pipe" or mt == "pipe-to-ground" or mt == "storage-tank") and me.has_fluid_segment(m.i) then
                m.seg = me.get_fluid_segment_id(m.i) or false
              else
                m.seg = false
              end
            else
              m.seg = false
            end
          end
          local same_dry_seg = has_dry_seg and m.seg == start_dry_seg_id
          if not same_dry_seg then
            if m.direct == nil then
              m.direct = read_direct_fluid(m.e, m.i) or false
            end
            if m.direct then
              return m.direct --[[@as string]], false
            end
          end
          if next_depth > MAX_FLUID_BFS_DEPTH then
            exhausted = true
          elseif #queue < MAX_FLUID_BFS_NODES then
            queue[#queue + 1] = { node = m, depth = next_depth }
          else
            exhausted = true
          end
        end
      end
    end
    return nil, exhausted
  end

  local visited = {}
  local queue = { { ent = start_ent, idx = start_idx, depth = 0 } }
  local head = 1
  visited[fluid_node_key(start_ent, start_idx)] = true

  while head <= #queue and head <= MAX_FLUID_BFS_NODES do
    local cur = queue[head]
    head = head + 1
    local ce = cur.ent
    local next_depth = cur.depth + 1
    if ce and ce.valid and cur.idx then
      local nbrs = ce.get_fluid_box_neighbours(cur.idx)
      if nbrs then
        for i = 1, #nbrs do
          local nb = nbrs[i]
          local ne = nb.entity
          local nidx = nb.index
          if ne and ne.valid and nidx then
            local key = fluid_node_key(ne, nidx)
            if not visited[key] then
              visited[key] = true
              local ntype = ne.type
              local same_dry_seg = has_dry_seg
                and (ntype == "pipe" or ntype == "pipe-to-ground" or ntype == "storage-tank")
                and ne.has_fluid_segment(nidx)
                and (ne.get_fluid_segment_id(nidx) == start_dry_seg_id)
              if not same_dry_seg then
                local fn = read_direct_fluid(ne, nidx)
                if fn then return fn, false end
              end
              if next_depth > MAX_FLUID_BFS_DEPTH then
                exhausted = true
              elseif #queue < MAX_FLUID_BFS_NODES then
                queue[#queue + 1] = { ent = ne, idx = nidx, depth = next_depth }
              else
                exhausted = true
              end
            end
          end
        end
      end
    end
  end
  if head <= #queue then
    exhausted = true
  end
  return nil, exhausted
end

---@param entity LuaEntity?
---@param skip_ghost_scan? boolean
---@param fluid_cache? CFH.FluidCache
---@return string?
function M.get_entity_fluid_id(entity, skip_ghost_scan, fluid_cache)
  if not (entity and entity.valid) then return nil end
  local uid = fluid_cache and entity.unit_number or nil
  if uid and fluid_cache and fluid_cache.by_uid[uid] ~= nil then
    return fluid_cache.by_uid[uid] or nil
  end

  local cnt = entity.fluids_count
  if not cnt or cnt == 0 then
    local sp = read_special_entity_fluid(entity, 1)
    if uid and fluid_cache and (sp ~= nil or not skip_ghost_scan) then
      fluid_cache.by_uid[uid] = sp or false
    end
    return sp
  end

  local is_gh = (entity.type == "entity-ghost")
  if (not is_gh) and cnt == 1 then
    local f = entity.get_fluid(1)
    if f and f.name then
      if uid and fluid_cache then fluid_cache.by_uid[uid] = f.name end
      return f.name
    end

    local has_seg = entity.has_fluid_segment(1)
    local seg_id = (has_seg and fluid_cache) and entity.get_fluid_segment_id(1) or nil
    if seg_id and fluid_cache and fluid_cache.by_seg[seg_id] ~= nil then
      local cached = fluid_cache.by_seg[seg_id] or nil
      if uid and fluid_cache then fluid_cache.by_uid[uid] = cached or false end
      return cached
    end

    local fn = nil
    if has_seg then
      local sf = entity.get_fluid_segment_fluid(1)
      if sf and sf.name then
        fn = sf.name
      else
        local sflt = entity.get_fluid_segment_filter(1)
        if sflt and sflt.name then
          fn = sflt.name
        end
      end
    end
    if not fn then
      local flt = entity.get_fluid_filter(1)
      if flt and flt.name then
        fn = flt.name
      else
        local etype = entity.type
        if etype ~= "pipe" and etype ~= "pipe-to-ground" then
          fn = read_special_entity_fluid(entity, 1)
          if not fn then
            local fbp = entity.get_fluid_box_prototype(1)
            if fbp and type(fbp) ~= "table" and fbp.filter and fbp.filter.name then
              fn = fbp.filter.name
            end
          end
        end
      end
    end
    local exhausted = false
    if not fn then
      fn, exhausted = resolve_fluid_from_box(entity, 1, true, seg_id, fluid_cache)
    end
    if fn then
      if uid and fluid_cache then fluid_cache.by_uid[uid] = fn end
      if seg_id and fluid_cache then fluid_cache.by_seg[seg_id] = fn end
      return fn
    end
    if uid and fluid_cache and not skip_ghost_scan and not exhausted then
      fluid_cache.by_uid[uid] = false
    end
    if seg_id and fluid_cache and not skip_ghost_scan and not exhausted then
      fluid_cache.by_seg[seg_id] = false
    end
    return nil
  end

  for i = 1, cnt do
    local fn = read_direct_fluid(entity, i, is_gh)
    if fn then
      if fluid_cache then
        if uid then fluid_cache.by_uid[uid] = fn end
        if (not is_gh) and cnt == 1 and entity.has_fluid_segment(i) then
          local seg_id = entity.get_fluid_segment_id(i)
          if seg_id then fluid_cache.by_seg[seg_id] = fn end
        end
      end
      return fn
    end
  end

  local any_exhausted = false
  for i = 1, cnt do
    local seg_id = (not is_gh and fluid_cache and entity.has_fluid_segment(i)) and entity.get_fluid_segment_id(i) or nil
    local fn, ex
    if seg_id and fluid_cache and fluid_cache.by_seg[seg_id] ~= nil then
      fn = fluid_cache.by_seg[seg_id] or nil
    else
      fn, ex = resolve_fluid_from_box(entity, i, true, seg_id, fluid_cache)
      if ex then
        any_exhausted = true
      end
      if seg_id and fluid_cache and not ex then
        fluid_cache.by_seg[seg_id] = fn or false
      end
    end
    if fn then
      if uid and fluid_cache then fluid_cache.by_uid[uid] = fn end
      return fn
    end
  end

  local info = shared.parse_entity_name(M.effective_name(entity))
  if info then
    local self_cat = shared.tier_connection_category(info.tier)
    if info.kind == "gtu" then
      local adj = M.get_adjacent_surface_fluid(entity.surface, entity.position, entity.direction, self_cat)
      if adj then
        if uid and fluid_cache then fluid_cache.by_uid[uid] = adj end
        return adj
      end
    end
    if (not skip_ghost_scan) and is_gh and entity.surface and entity.surface.valid then
      local wmask = M.get_connector_world_mask(entity)
      local reach = shared.tier_distance(info.tier, info.kind)
      for _, dir in ipairs(shared.DIR_ORDER) do
        if shared.has_bit(wmask, shared.dir_to_bit(dir)) then
          local hit = M.scan_opposing_pipe(entity.surface, entity.position, dir, reach, true, self_cat, false, true, fluid_cache)
          if hit and hit.in_range and hit.fluid_id then
            if uid and fluid_cache then fluid_cache.by_uid[uid] = hit.fluid_id end
            return hit.fluid_id
          end
        end
      end
    end
  end
  if uid and fluid_cache and not skip_ghost_scan and not any_exhausted then
    fluid_cache.by_uid[uid] = false
  end
  return nil
end

local LIVE_PIPELINE_TYPES = {
  ["pipe"] = true,
  ["pipe-to-ground"] = true,
  ["valve"] = true,
  ["pump"] = true,
  ["storage-tank"] = true,
}

---@param entity LuaEntity?
---@return string?
function M.get_live_pipeline_fluid(entity)
  if not (entity and entity.valid) then return nil end
  if entity.type == "entity-ghost" or not LIVE_PIPELINE_TYPES[entity.type] then return nil end
  if shared.is_transient_entity(entity.name) then return nil end
  local cnt = entity.fluids_count
  if not cnt or cnt == 0 then return nil end

  local found = nil
  for i = 1, cnt do
    local fname = nil
    local f = entity.get_fluid(i)
    if f and f.name and (f.amount or 0) > 0 then
      fname = f.name
    elseif entity.has_fluid_segment(i) then
      local sf = entity.get_fluid_segment_fluid(i)
      if sf and sf.name and (sf.amount or 0) > 0 then
        fname = sf.name
      end
    end
    if fname then
      if found and found ~= fname then
        return nil
      end
      found = fname
    end
  end
  return found
end

---@param player LuaPlayer?
---@param held CFH.HeldConnector?
---@param prev_key? string | false
function M.update_cursor_fluid_on_cursor_change(player, held, prev_key)
  if not (player and player.valid and player.index) then return end
  storage.cursor_fluid = storage.cursor_fluid or {}
  storage.cursor_tier = storage.cursor_tier or {}
  if (not held) or (storage.cursor_tier[player.index] and storage.cursor_tier[player.index] ~= held.tier) then
    storage.cursor_fluid[player.index] = nil
  end
  local prev_was_proxy = (type(prev_key) == "string") and (prev_key:find("%-cursor@", 1) ~= nil)
  if held and storage.cursor_fluid[player.index] == nil and (not prev_was_proxy)
    and ((held.parsed ~= nil and held.parsed.is_auto) or held.is_ug_pipe) then
    local hovered_fluid = M.get_live_pipeline_fluid(player.selected)
    if hovered_fluid then
      storage.cursor_fluid[player.index] = hovered_fluid
    end
  end
  storage.cursor_tier[player.index] = held and held.tier or nil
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

-- =========================================================================
-- Scaled inventory cost accounting (delegated to scripts.inventory)
-- =========================================================================

M.normalize_quality = inv.normalize_quality
M.entity_quality = inv.entity_quality
M.cursor_quality = inv.cursor_quality
M.make_item_key = inv.make_item_key
M.parse_item_key = inv.parse_item_key
M.player_has_free_build = inv.player_has_free_build
M.count_player_item = inv.count_player_item
M.adjust_player_item = inv.adjust_player_item
M.add_delta = inv.add_delta
M.can_afford_deltas = inv.can_afford_deltas
M.apply_cost_deltas = inv.apply_cost_deltas
M.notify_insufficient = inv.notify_insufficient
M.safe_return_cursor_to_inventory = inv.safe_return_cursor_to_inventory
M.restore_cursor_to_user_item = inv.restore_cursor_to_user_item

-- =========================================================================
-- Cached prototype fluidbox inspection & underground scanning
-- =========================================================================

---@param ent LuaEntity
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

---@param ents LuaEntity[]?
---@param wanted_world_dir defines.direction
---@param max_dist_from_origin integer
---@param dist_used integer
---@param require_port? boolean
---@param expected_cat? string
---@param use_planned? boolean
---@param skip_ghost_scan? boolean
---@param fluid_cache? CFH.FluidCache
---@param blocked_cats? table<string, boolean>
---@return CFH.ScanOpposingResult?
local function match_underground_port_in_list(ents, wanted_world_dir, max_dist_from_origin, dist_used, require_port, expected_cat, use_planned, skip_ghost_scan, fluid_cache, blocked_cats)
  if not ents then return nil end
  for _, e in ipairs(ents) do
    if e.valid and not shared.is_transient_entity(M.effective_name(e)) then
      local ename = M.effective_name(e)
      local info = shared.parse_entity_name(ename)
      if info and (not info.is_preview) and (not info.is_auto) then
        local peer_cat = shared.tier_connection_category(info.tier)
        if ((not expected_cat) or (peer_cat == expected_cat)) and (not (blocked_cats and blocked_cats[peer_cat])) then
          local wmask = use_planned and M.get_planned_world_mask(e) or M.get_connector_world_mask(e)
          local has_port = shared.has_bit(wmask, shared.dir_to_bit(wanted_world_dir))
          if (not require_port) or has_port then
            local peer_reach = shared.tier_distance(info.tier, info.kind)
            return {
              entity = e,
              is_cfh = true,
              cfh_info = info,
              world_mask = wmask,
              has_port = has_port,
              reach = peer_reach,
              cat = peer_cat,
              in_range = (dist_used <= math.min(max_dist_from_origin, peer_reach)),
              fluid_id = (use_planned and not skip_ghost_scan)
                and M.get_planned_fluid_id(e, fluid_cache)
                or M.get_entity_fluid_id(e, skip_ghost_scan, fluid_cache),
            }
          end
        end
      elseif e.type ~= "entity-ghost" or (e.ghost_type == "pipe-to-ground" or e.ghost_type == "pump" or e.ghost_type == "valve" or e.ghost_type == "storage-tank") then
        local has_port, peer_reach, peer_cat, needs_adapt = M.entity_has_underground_port(e, wanted_world_dir, expected_cat)
        if has_port and (not (blocked_cats and blocked_cats[peer_cat or "default"])) then
          return {
            entity = e,
            is_cfh = false,
            has_port = true,
            reach = peer_reach,
            cat = peer_cat,
            needs_adapt = needs_adapt,
            in_range = (dist_used <= math.min(max_dist_from_origin, peer_reach)),
            fluid_id = M.get_entity_fluid_id(e, skip_ghost_scan, fluid_cache),
          }
        end
      end
    end
  end
  return nil
end

-- Scan outward from `origin` along `scan_dir` up to `origin_reach` tiles.
-- Passes through perpendicular pipes just like Factorio's underground line-of-sight rules.
-- When `active_only` is true, skips CFH connectors that don't have an opposing port facing `origin`.
---@param surface LuaSurface
---@param origin MapPosition
---@param scan_dir defines.direction
---@param origin_reach integer
---@param active_only? boolean
---@param expected_cat? string
---@param use_planned? boolean
---@param skip_ghost_scan? boolean
---@param fluid_cache? CFH.FluidCache
---@param collision_layers? string[]
---@return CFH.ScanOpposingResult?
function M.scan_opposing_pipe(surface, origin, scan_dir, origin_reach, active_only, expected_cat, use_planned, skip_ghost_scan, fluid_cache, collision_layers)
  local ox = origin.x or origin[1]
  local oy = origin.y or origin[2]
  local vec = shared.DIR_VECTOR[scan_dir]
  if not (ox and oy and vec and surface and surface.valid) then return nil end
  local eff_reach = M.max_clear_ug_distance(surface, origin, scan_dir, origin_reach, collision_layers)
  if eff_reach <= 0 then return nil end
  local wanted_peer_dir = shared.opposite_dir(scan_dir)
  local scan_bit = shared.dir_to_bit(scan_dir)
  local peer_bit = shared.dir_to_bit(wanted_peer_dir)
  local by_step = M.collect_strip_entities_by_step(surface, ox, oy, vec, eff_reach, expected_cat)
  local blocked_cats = (expected_cat == nil) and {} or nil

  for step = 1, eff_reach do
    local ents = by_step[step]
    if ents then
      local hit = match_underground_port_in_list(ents, wanted_peer_dir, origin_reach, step, active_only, expected_cat, use_planned, skip_ghost_scan, fluid_cache, blocked_cats)
      if hit then
        hit.distance = step
        return hit
      end

      -- Check if an intervening pipe facing the SAME direction blocks line of sight
      for _, e in ipairs(ents) do
        if e.valid and not shared.is_transient_entity(M.effective_name(e)) then
          local info = shared.parse_entity_name(M.effective_name(e))
          if info and (not info.is_preview) and (not info.is_auto) then
            local peer_cat = shared.tier_connection_category(info.tier)
            if (not expected_cat) or (peer_cat == expected_cat) then
              local wmask = use_planned and M.get_planned_world_mask(e) or M.get_connector_world_mask(e)
              if shared.has_bit(wmask, scan_bit) and not shared.has_bit(wmask, peer_bit) then
                if blocked_cats then
                  blocked_cats[peer_cat] = true
                else
                  return nil
                end
              end
            end
          else
            local same_dir_port, _, same_cat, same_needs_adapt = M.entity_has_underground_port(e, scan_dir, expected_cat)
            if same_dir_port and not same_needs_adapt then
              if blocked_cats then
                blocked_cats[same_cat or "default"] = true
              else
                return nil
              end
            end
          end
        end
      end
    end
  end
  return nil
end

---@param surface LuaSurface
---@param pos MapPosition
---@param surface_dir defines.direction
---@param expected_cat? string
---@return string?
function M.get_adjacent_surface_fluid(surface, pos, surface_dir, expected_cat)
  local px = pos.x or pos[1]
  local py = pos.y or pos[2]
  local vec = shared.DIR_VECTOR[surface_dir]
  if not (px and py and vec and surface and surface.valid) then return nil end

  local tx = math.floor(px)
  local ty = math.floor(py)
  local adj_pos = { x = tx + 0.5 + vec.x, y = ty + 0.5 + vec.y }
  -- Use a 1x1 tile box so entities with shrunk collision boxes (e.g. squeak-through-2) are still found
  local adj_area = { { adj_pos.x - 0.5, adj_pos.y - 0.5 }, { adj_pos.x + 0.5, adj_pos.y + 0.5 } }
  local adj_list = surface.find_entities_filtered({ area = adj_area })
  for _, adj in ipairs(adj_list) do
    if adj.valid and not shared.is_transient_entity(M.effective_name(adj)) then
      local cnt = adj.fluids_count
      if cnt and cnt > 0 then
        for idx = 1, cnt do
          if fluidbox_supports_normal_category(adj, idx, expected_cat) then
            local conns = adj.get_fluid_box_pipe_connections(idx)
            if conns then
              for _, c in ipairs(conns) do
                if c.connection_type == "normal" and c.target_position
                  and math.floor(c.target_position.x) == tx
                  and math.floor(c.target_position.y) == ty then
                  local fn = resolve_fluid_from_box(adj, idx)
                  if fn then return fn end
                end
              end
            end
          end
        end
      end
    end
  end
  return nil
end

---@param fluid_a? string
---@param fluid_b? string
---@return boolean
function M.check_fluid_conflict(fluid_a, fluid_b)
  return fluid_a ~= nil and fluid_b ~= nil and fluid_a ~= fluid_b
end

---@param peer_fluid? string
---@param preferred_fluid? string
---@return integer
function M.fluid_preference_score(peer_fluid, preferred_fluid)
  if not preferred_fluid then
    return 1
  end
  if peer_fluid == preferred_fluid then
    return 2
  end
  if peer_fluid == nil then
    return 1
  end
  return 0
end

---@param pref_a integer
---@param rank_a integer
---@param pref_b integer
---@param rank_b integer
---@return boolean
function M.is_higher_priority_score(pref_a, rank_a, pref_b, rank_b)
  if pref_a ~= pref_b then
    return pref_a > pref_b
  end
  return (rank_a or 0) > (rank_b or 0)
end

---@param entity LuaEntity?
---@param fluid_cache? CFH.FluidCache
---@return string?
function M.get_planned_fluid_id(entity, fluid_cache)
  if not (entity and entity.valid) then return nil end
  local cache = fluid_cache or { by_uid = {}, by_seg = {} }
  local uid = entity.unit_number
  if uid and cache.planned_by_uid and cache.planned_by_uid[uid] ~= nil then
    return cache.planned_by_uid[uid] or nil
  end
  if uid and cache.planned_visiting and cache.planned_visiting[uid] then
    return nil
  end

  local f = M.get_entity_fluid_id(entity, false, cache)
  if f then
    if uid then
      cache.planned_by_uid = cache.planned_by_uid or {}
      cache.planned_by_uid[uid] = f
    end
    return f
  end
  if M.is_ghost(entity) then return nil end

  local pw, pinfo, has_upgrade = M.get_planned_world_mask(entity)
  if has_upgrade and pinfo and entity.surface and entity.surface.valid then
    if uid then
      cache.planned_visiting = cache.planned_visiting or {}
      cache.planned_visiting[uid] = true
    end
    local self_cat = shared.tier_connection_category(pinfo.tier)
    local reach = shared.tier_distance(pinfo.tier, pinfo.kind)
    local found_fluid = nil
    for _, dir in ipairs(shared.DIR_ORDER) do
      if shared.has_bit(pw, shared.dir_to_bit(dir)) then
        local hit = M.scan_opposing_pipe(entity.surface, entity.position, dir, reach, true, self_cat, true, false, cache)
        if hit and hit.in_range and hit.fluid_id then
          found_fluid = hit.fluid_id
          break
        end
      end
    end
    if uid then
      cache.planned_visiting[uid] = nil
      cache.planned_by_uid = cache.planned_by_uid or {}
      cache.planned_by_uid[uid] = found_fluid or false
    end
    return found_fluid
  end
  if uid then
    cache.planned_by_uid = cache.planned_by_uid or {}
    cache.planned_by_uid[uid] = false
  end
  return nil
end

---@param recent_rank integer
---@param _source_fluid? string
---@param preferred_fluid? string
---@param peer_fluid? string
---@return boolean
function M.allow_mid_span_split(recent_rank, _source_fluid, preferred_fluid, peer_fluid)
  if (recent_rank or 0) > 0 then
    return true
  end
  -- Intentionally uses preferred_fluid (active cursor fluid) rather than per-tile source_fluid
  -- so mid-span auto-splitting preserves 1:1 parity with guides.lua (Rule of Guides #1, tested by V36c).
  return preferred_fluid ~= nil and peer_fluid ~= nil and preferred_fluid == peer_fluid
end

-- Check whether a connected span endpoint is eligible to split mid-span (symmetrically from either end).
---@param self_rank integer
---@param self_fluid? string
---@param peer_entity LuaEntity?
---@param peer_fluid? string
---@param surface_index uint
---@param recent_set? table<string, integer>
---@param preferred_fluid? string
---@return boolean
function M.is_span_endpoint_split_eligible(self_rank, self_fluid, peer_entity, peer_fluid, surface_index, recent_set, preferred_fluid)
  if M.allow_mid_span_split(self_rank, nil, preferred_fluid, self_fluid) then
    return true
  end
  if peer_entity and peer_entity.valid then
    local peer_rank = 0
    if recent_set and surface_index then
      local tk = M.tile_key(surface_index, peer_entity.position)
      peer_rank = (tk and recent_set[tk]) or 0
    end
    local pf = peer_fluid or self_fluid
    if M.allow_mid_span_split(peer_rank, nil, preferred_fluid, pf) then
      return true
    end
  end
  return false
end

-- Check whether a perpendicular connector's underground ray along `axis_dir` is shadowed
-- by a closer higher-priority peer behind `pos` (mirrors guides.lua `is_shadowed_indexed`).
---@param surface LuaSurface
---@param pos MapPosition
---@param axis_dir defines.direction
---@param held_reach integer
---@param self_pref integer
---@param self_rank integer
---@param expected_cat? string
---@param recent_set? table<string, integer>
---@param active_fluid? string
---@param fluid_cache? CFH.FluidCache
---@param ignore_tx? number
---@param ignore_ty? number
---@param collision_layers? string[]
---@return boolean
function M.is_perp_shadowed(surface, pos, axis_dir, held_reach, self_pref, self_rank, expected_cat, recent_set, active_fluid, fluid_cache, ignore_tx, ignore_ty, collision_layers)
  if ((not recent_set) and (not active_fluid)) or (not held_reach) or held_reach <= 1 then
    return false
  end
  local px = pos.x or pos[1]
  local py = pos.y or pos[2]
  local back_dir = shared.opposite_dir(axis_dir)
  local vec = shared.DIR_VECTOR[back_dir]
  if not (px and py and vec and surface and surface.valid) then
    return false
  end
  local max_back = M.max_clear_ug_distance(surface, pos, back_dir, held_reach - 1, collision_layers)
  if max_back <= 0 then
    return false
  end

  local dir_bit = shared.dir_to_bit(axis_dir)
  local back_bit = shared.dir_to_bit(back_dir)
  local sidx = surface.index
  local by_step = M.collect_strip_entities_by_step(surface, px, py, vec, max_back, expected_cat)

  for dist = 1, max_back do
    local ents = by_step[dist]
    local cx = px + vec.x * dist
    local cy = py + vec.y * dist
    if ents and not (ignore_tx ~= nil and math.floor(cx) == ignore_tx and math.floor(cy) == ignore_ty) then
      local c_rank = 0
      if recent_set then
        local tk = M.tile_key(sidx, { x = cx, y = cy })
        c_rank = (tk and recent_set[tk]) or 0
      end
      for _, cand in ipairs(ents) do
        if cand.valid and not shared.is_transient_entity(M.effective_name(cand)) then
          local cname = M.effective_name(cand)
          local cinfo = shared.parse_entity_name(cname)
          if cinfo and (not cinfo.is_preview) and (not cinfo.is_auto) then
            if (not expected_cat) or (shared.tier_connection_category(cinfo.tier) == expected_cat) then
              local cwmask = M.get_planned_world_mask(cand)
              local blocks_axis = shared.has_bit(cwmask, back_bit) or shared.has_bit(cwmask, dir_bit)
              local c_fluid = M.get_planned_fluid_id(cand, fluid_cache)
              local c_pref = M.fluid_preference_score(c_fluid, active_fluid)
              local c_reach = shared.tier_distance(cinfo.tier, cinfo.kind)
              if M.is_higher_priority_score(c_pref, c_rank, self_pref, self_rank) then
                local port_usable = not shared.has_bit(M.get_connected_underground_mask(cand), dir_bit)
                if not port_usable then
                  local cp = M.scan_opposing_pipe(surface, cand.position, axis_dir, c_reach, true, expected_cat, true, false, fluid_cache, collision_layers)
                  port_usable = M.is_span_endpoint_split_eligible(c_rank, c_fluid, cp and cp.entity, cp and cp.fluid_id, sidx, recent_set, active_fluid)
                end
                if dist < math.min(c_reach, held_reach) and port_usable then
                  return true
                end
              end
              if blocks_axis then
                return false
              end
            end
          elseif not cinfo then
            local ug_mask, reaches = M.get_underground_port_reaches(cand, expected_cat)
            if shared.has_bit(ug_mask, dir_bit) or shared.has_bit(ug_mask, back_bit) then
              if shared.has_bit(ug_mask, dir_bit) then
                local c_reach = reaches[axis_dir] or 0
                if dist < math.min(c_reach, held_reach) then
                  local c_fluid = M.get_entity_fluid_id(cand, false, fluid_cache)
                  local c_pref = M.fluid_preference_score(c_fluid, active_fluid)
                  if M.is_higher_priority_score(c_pref, c_rank, self_pref, self_rank) then
                    local port_usable = not shared.has_bit(M.get_connected_underground_mask(cand), dir_bit)
                    if not port_usable then
                      local cp = M.scan_opposing_pipe(surface, cand.position, axis_dir, c_reach, true, expected_cat, true, false, fluid_cache, collision_layers)
                      port_usable = M.is_span_endpoint_split_eligible(c_rank, c_fluid, cp and cp.entity, cp and cp.fluid_id, sidx, recent_set, active_fluid)
                    end
                    if port_usable then
                      return true
                    end
                  end
                end
              end
              return false
            end
          end
        end
      end
    end
  end
  return false
end

-- =========================================================================
-- Recent-placement tracking (bias autoconnect toward recently placed peers)
-- =========================================================================

M.MAX_RECENT_PLACED = 16
M.RECENT_TTL_TICKS = 3600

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

---@param tbl CFH.RecentEntry[]
---@param now_tick uint
local function prune_player_recent(tbl, now_tick)
  local pruned = false
  for k, entry in pairs(tbl) do
    if (now_tick - (entry.tick or 0)) > M.RECENT_TTL_TICKS then
      tbl[k] = nil
      pruned = true
    end
  end
  return pruned
end

---@param player LuaPlayer?
---@param entity LuaEntity?
---@return boolean
function M.record_recent_placed(player, entity)
  if not (player and player.valid and player.index and entity and entity.valid) then return false end
  local surface = entity.surface
  if not (surface and surface.valid) then return false end
  local tkey = M.tile_key(surface.index, entity.position)
  if not tkey then return false end

  storage.recent_placed = storage.recent_placed or {}
  storage.recent_seq = (storage.recent_seq or 0) + 1
  local tbl = storage.recent_placed[player.index]
  if not tbl then
    tbl = {}
    storage.recent_placed[player.index] = tbl
  end

  local now = game and game.tick or 0
  local evicted = prune_player_recent(tbl, now)
  tbl[tkey] = { seq = storage.recent_seq, tick = now }

  local count = 0
  for _ in pairs(tbl) do
    count = count + 1
  end
  while count > M.MAX_RECENT_PLACED do
    local oldest_k = nil
    local oldest_seq = math.huge
    for k, entry in pairs(tbl) do
      if (entry.seq or 0) < oldest_seq then
        oldest_seq = entry.seq or 0
        oldest_k = k
      end
    end
    if oldest_k then
      tbl[oldest_k] = nil
      count = count - 1
      evicted = true
    else
      break
    end
  end
  return evicted
end

---@param player LuaPlayer?
---@param entity LuaEntity?
function M.reset_recent_to_entity(player, entity)
  if not (player and player.valid and player.index) then return end
  storage.recent_placed = storage.recent_placed or {}
  storage.recent_placed[player.index] = nil
  if entity and entity.valid then
    M.record_recent_placed(player, entity)
  end
end

---@param surface_index uint
---@param pos MapPosition
function M.remove_recent_placed(surface_index, pos)
  if not (storage and storage.recent_placed and next(storage.recent_placed)) then return end
  local tkey = M.tile_key(surface_index, pos)
  if not tkey then return end
  for _, tbl in pairs(storage.recent_placed) do
    tbl[tkey] = nil
  end
end

---@param player LuaPlayer?
---@return table<string, integer>?
function M.get_player_recent_set(player)
  if not (player and player.valid and player.index and storage and storage.recent_placed) then
    return nil
  end
  local tbl = storage.recent_placed[player.index]
  if not tbl then return nil end

  local now = game and game.tick or 0
  prune_player_recent(tbl, now)

  local set = nil
  for k, entry in pairs(tbl) do
    set = set or {}
    set[k] = entry.seq or 0
  end
  return set
end

-- Check if a compatible peer (CFH connector or passive opposing underground port) is reachable along `scan_dir`.
-- Prefers matching `preferred_fluid` and higher `recent_rank`, then falls back to the nearest valid target.
-- Continues past non-blocking perpendicular connectors unless stopped by an active axis port.
---@param surface LuaSurface
---@param origin MapPosition
---@param scan_dir defines.direction
---@param origin_reach integer
---@param source_fluid? string
---@param expected_cat? string
---@param recent_set? table<string, integer>
---@param preferred_fluid? string
---@param fluid_cache? CFH.FluidCache
---@param expected_force? ForceID
---@param collision_layers? string[]
---@return CFH.AutoconnectTarget?
function M.scan_autoconnect_target(surface, origin, scan_dir, origin_reach, source_fluid, expected_cat, recent_set, preferred_fluid, fluid_cache, expected_force, collision_layers)
  local ox = origin.x or origin[1]
  local oy = origin.y or origin[2]
  local vec = shared.DIR_VECTOR[scan_dir]
  if not (ox and oy and vec and surface and surface.valid) then return nil end
  local eff_reach = M.max_clear_ug_distance(surface, origin, scan_dir, origin_reach, collision_layers)
  if eff_reach <= 0 then return nil end
  local origin_tx, origin_ty = math.floor(ox), math.floor(oy)
  local opp_dir = shared.opposite_dir(scan_dir)
  local opp_bit = shared.dir_to_bit(opp_dir)
  local scan_bit = shared.dir_to_bit(scan_dir)
  local sidx = surface.index

  local eff_preferred = preferred_fluid
  local max_possible_pref = eff_preferred and 2 or 1
  local best = nil

  local function consider(cand)
    cand.pref_score = M.fluid_preference_score(cand.fluid_id, eff_preferred)
    if (not best)
      or M.is_higher_priority_score(cand.pref_score, cand.recent_rank, best.pref_score, best.recent_rank)
      or (cand.pref_score == best.pref_score and (cand.recent_rank or 0) == (best.recent_rank or 0) and cand.distance < best.distance) then
      best = cand
    end
  end

  local by_step = M.collect_strip_entities_by_step(surface, ox, oy, vec, eff_reach, expected_cat)
  for step = 1, eff_reach do
    local ents = by_step[step]
    if ents then
      local p = { x = ox + vec.x * step, y = oy + vec.y * step }
      local recent_rank = 0
      if recent_set then
        local tk = M.tile_key(sidx, p)
        recent_rank = (tk and recent_set[tk]) or 0
      end
      local stop_ray = false

      for _, e in ipairs(ents) do
        if e.valid and not shared.is_transient_entity(M.effective_name(e)) then
          local ename = M.effective_name(e)
          local info = shared.parse_entity_name(ename)

          if info and not info.is_preview then
            local peer_cat = shared.tier_connection_category(info.tier)
            if (not expected_cat) or (peer_cat == expected_cat) then
              local peer_reach = shared.tier_distance(info.tier, info.kind)
              local peer_wmask = M.get_planned_world_mask(e)
              local has_opp = shared.has_bit(peer_wmask, opp_bit)
              local peer_fluid = M.get_planned_fluid_id(e, fluid_cache)
              local conflict = M.check_fluid_conflict(source_fluid, peer_fluid)

              if has_opp then
                stop_ray = true
                if (not conflict) and step <= math.min(origin_reach, peer_reach) then
                  local closer = M.scan_opposing_pipe(surface, p, opp_dir, peer_reach, true, expected_cat or peer_cat, true, false, fluid_cache, collision_layers)
                  local shadowed = closer and (not closer.needs_adapt) and closer.distance and closer.distance < step
                  local is_mid_span = (not shadowed) and shared.has_bit(M.get_connected_underground_mask(e), opp_bit)
                  local allow_split = M.is_span_endpoint_split_eligible(
                    recent_rank, peer_fluid, closer and closer.entity, closer and closer.fluid_id, sidx, recent_set, preferred_fluid
                  )
                  if (not shadowed) and ((not is_mid_span) or allow_split) then
                    consider({
                      entity = e,
                      is_cfh = true,
                      cfh_info = info,
                      need_open_peer = false,
                      distance = step,
                      fluid_id = peer_fluid,
                      recent_rank = recent_rank,
                    })
                  end
                end
              elseif shared.has_bit(peer_wmask, scan_bit) then
                -- Same-dir port blocks ray beyond this tile unless we can also open opp_bit without conflict
                stop_ray = true
                if (not conflict) and step <= math.min(origin_reach, peer_reach)
                  and ((not expected_force) or e.force == expected_force) then
                  consider({
                    entity = e,
                    is_cfh = true,
                    cfh_info = info,
                    need_open_peer = true,
                    peer_bit = opp_bit,
                    distance = step,
                    fluid_id = peer_fluid,
                    recent_rank = recent_rank,
                  })
                end
              elseif (not conflict) and step <= math.min(origin_reach, peer_reach)
                and ((not expected_force) or e.force == expected_force) then
                local peer_pref = M.fluid_preference_score(peer_fluid, eff_preferred)
                local p_cat = expected_cat or peer_cat
                local perp_shadowed = M.is_perp_shadowed(surface, p, opp_dir, origin_reach, peer_pref, recent_rank, p_cat, recent_set, eff_preferred, fluid_cache, origin_tx, origin_ty, collision_layers)
                  or M.is_perp_shadowed(surface, p, scan_dir, origin_reach, peer_pref, recent_rank, p_cat, recent_set, eff_preferred, fluid_cache, origin_tx, origin_ty, collision_layers)
                if not perp_shadowed then
                  consider({
                    entity = e,
                    is_cfh = true,
                    cfh_info = info,
                    need_open_peer = true,
                    peer_bit = opp_bit,
                    distance = step,
                    fluid_id = peer_fluid,
                    recent_rank = recent_rank,
                  })
                end
              end
            end
          else
            -- Vanilla / Nullius pipe-to-ground, pump, valve, or hidden gauge
            local has_opp, peer_reach, _, needs_adapt = M.entity_has_underground_port(e, opp_dir, expected_cat)
            if has_opp then
              if not needs_adapt then
                stop_ray = true
              end
              local can_use_peer = (not needs_adapt) or (not expected_force) or (e.force == expected_force)
              local peer_fluid = can_use_peer and M.get_entity_fluid_id(e, false, fluid_cache) or nil
              if can_use_peer and (not M.check_fluid_conflict(source_fluid, peer_fluid)) and step <= math.min(origin_reach, peer_reach) then
                local opp_bit_noncfh = shared.dir_to_bit(opp_dir)
                local closer = M.scan_opposing_pipe(surface, p, opp_dir, peer_reach, true, expected_cat, true, false, fluid_cache, collision_layers)
                local shadowed = closer and (not closer.needs_adapt) and closer.distance and closer.distance < step
                local is_mid_span = (not shadowed) and shared.has_bit(M.get_connected_underground_mask(e), opp_bit_noncfh)
                local allow_split = M.is_span_endpoint_split_eligible(
                  recent_rank, peer_fluid, closer and closer.entity, closer and closer.fluid_id, sidx, recent_set, preferred_fluid
                )
                if (not shadowed) and ((not is_mid_span) or allow_split) then
                  consider({
                    entity = e,
                    is_cfh = false,
                    need_open_peer = false,
                    needs_adapt = needs_adapt,
                    distance = step,
                    fluid_id = peer_fluid,
                    recent_rank = recent_rank,
                  })
                end
              end
            else
              local has_same, _, _, same_needs_adapt = M.entity_has_underground_port(e, scan_dir, expected_cat)
              if has_same and not same_needs_adapt then
                stop_ray = true
              end
            end
          end
        end
      end

      if stop_ray or ((not recent_set) and best ~= nil and best.pref_score >= max_possible_pref) then
        return best
      end
    end
  end

  return best
end

-- =========================================================================
-- Higher-object-above chevron overlays for port-occluded directions
-- =========================================================================

local DIR_BIT_OVERLAY = {
  { bit = 1, sfx = "n" },
  { bit = 2, sfx = "e" },
  { bit = 4, sfx = "s" },
  { bit = 8, sfx = "w" },
}

local QUEUED_ADD_TINT = { r = 0.45, g = 0.95, b = 1.0, a = 0.65 }
local QUEUED_REMOVE_TINT = { r = 1.0, g = 0.30, b = 0.30, a = 0.70 }

---@param unit_number? uint
function M.clear_overlays(unit_number)
  if not unit_number or not storage.overlays then return end
  local objs = storage.overlays[unit_number]
  if objs then
    for _, obj in ipairs(objs) do
      if obj and obj.valid then
        obj.destroy()
      end
    end
    storage.overlays[unit_number] = nil
  end
  if storage.overlay_pos_for_uid then
    local pkey = storage.overlay_pos_for_uid[unit_number]
    storage.overlay_pos_for_uid[unit_number] = nil
    if pkey and storage.overlays_by_pos and storage.overlays_by_pos[pkey] == unit_number then
      storage.overlays_by_pos[pkey] = nil
    end
  end
end

---@param entity LuaEntity?
function M.sync_overlays(entity)
  if not (rendering and rendering.draw_sprite) then return end
  if not (entity and entity.valid and entity.unit_number) then return end

  local uid = entity.unit_number
  local surface = entity.surface
  local pkey = (surface and surface.valid) and M.tile_key(surface.index, entity.position) or nil
  if pkey and storage.overlays_by_pos then
    local prev_uid = storage.overlays_by_pos[pkey]
    if prev_uid and prev_uid ~= uid then
      M.clear_overlays(prev_uid)
    end
  end
  M.clear_overlays(uid)

  if M.is_ghost(entity) then return end
  local ename = entity.name
  if not (surface and surface.valid) then return end

  local draw_specs = {}
  local info = shared.parse_entity_name(ename)
  if info and not info.is_auto and not info.is_preview and not info.is_bp then
    local actual_wmask = M.get_connector_world_mask(entity)
    local target_offset = (info.kind == "gtu") and shared.GTU_PLATE_SHIFT[entity.direction] or nil
    if info.kind == "gtu" then
      local port_bit = shared.dir_to_bit(entity.direction)
      if shared.has_bit(actual_wmask, port_bit) then
        for _, spec in ipairs(DIR_BIT_OVERLAY) do
          if spec.bit == port_bit then
            table.insert(draw_specs, { sprite = "cfh-ov-" .. info.tier .. "-" .. spec.sfx, offset = target_offset })
            break
          end
        end
      end
    end

    if entity.to_be_upgraded and entity.to_be_upgraded() then
      local planned_wmask, _, has_plan = M.get_planned_world_mask(entity)
      if has_plan and planned_wmask ~= actual_wmask then
        for _, spec in ipairs(DIR_BIT_OVERLAY) do
          local has_act = shared.has_bit(actual_wmask, spec.bit)
          local has_pln = shared.has_bit(planned_wmask, spec.bit)
          if has_pln and not has_act then
            table.insert(draw_specs, { sprite = "cfh-ov-" .. info.tier .. "-" .. spec.sfx, tint = QUEUED_ADD_TINT, offset = target_offset })
          elseif has_act and not has_pln then
            table.insert(draw_specs, { sprite = "cfh-ov-" .. info.tier .. "-" .. spec.sfx, tint = QUEUED_REMOVE_TINT, offset = target_offset })
          end
        end
      end
    end
  end

  if #draw_specs == 0 then return end
  storage.overlays = storage.overlays or {}
  storage.overlays_by_pos = storage.overlays_by_pos or {}
  storage.overlay_pos_for_uid = storage.overlay_pos_for_uid or {}
  local created_objs = {}
  for _, spec in ipairs(draw_specs) do
    local target = spec.offset and { entity = entity, offset = spec.offset } or entity
    local obj = rendering.draw_sprite({
      sprite = spec.sprite,
      target = target,
      surface = surface,
      render_layer = "higher-object-above",
      tint = spec.tint,
    })
    if obj then
      table.insert(created_objs, obj)
    end
  end
  if #created_objs > 0 and uid then
    storage.overlays[uid] = created_objs
    if pkey then
      storage.overlays_by_pos[pkey] = uid
      storage.overlay_pos_for_uid[uid] = pkey
    end
  end
end

function M.sync_all_overlays()
  if not (rendering and rendering.draw_sprite) then return end
  if storage.overlays then
    for uid, _ in pairs(storage.overlays) do
      M.clear_overlays(uid)
    end
  end
  storage.overlays = {}
  storage.overlays_by_pos = {}
  storage.overlay_pos_for_uid = {}

  local target_names = {}
  for _, t in ipairs(shared.TIERS) do
    for _, k in ipairs({ "gtu", "utu" }) do
      for m = 0, 15 do
        for _, rname in ipairs(shared.all_real_entity_names(t.id, k, m)) do
          if prototypes.entity[rname] then
            table.insert(target_names, rname)
          end
        end
      end
    end
  end
  if shared.HAS_UG_VALVE then
    for vname, _ in pairs(shared.VALVE_NAMES) do
      if prototypes.entity[vname] then
        table.insert(target_names, vname)
      end
    end
  end
  for pname, _ in pairs(shared.PUMP_NAMES) do
    if prototypes.entity[pname] then
      table.insert(target_names, pname)
    end
  end
  if #target_names == 0 then return end

  for _, surface in pairs(game.surfaces) do
    if surface and surface.valid then
      local found = surface.find_entities_filtered({ name = target_names })
      for _, ent in ipairs(found) do
        M.sync_overlays(ent)
      end
    end
  end
end

---@param unit_number? uint
function M.cleanup_entity_state(unit_number)
  if not unit_number then return end
  M.clear_overlays(unit_number)
  if storage.cv_pump_was_one_way then
    storage.cv_pump_was_one_way[unit_number] = nil
  end
  if storage.cv_pump_cycle_steps then
    storage.cv_pump_cycle_steps[unit_number] = nil
  end
end

-- =========================================================================
-- Hover underground connection lines for flow-control entities (pumps/valves)
-- =========================================================================

---@param player_index integer
function M.clear_hover_lines(player_index)
  if not (player_index and storage.hover_lines) then return end
  local entry = storage.hover_lines[player_index]
  if entry and entry.objs then
    for _, obj in ipairs(entry.objs) do
      if obj and obj.valid then
        obj.destroy()
      end
    end
  end
  storage.hover_lines[player_index] = nil
end

function M.clear_all_hover_lines()
  if not storage.hover_lines then return end
  for pid, _ in pairs(storage.hover_lines) do
    M.clear_hover_lines(pid)
  end
  storage.hover_lines = {}
end

---@param player LuaPlayer?
---@param target_override? LuaEntity
function M.sync_hover_lines(player, target_override)
  if not (player and player.valid and player.index) then return 0 end
  M.clear_hover_lines(player.index)

  local entity = target_override
  if entity == nil then
    entity = player.selected
  end
  if not (entity and entity.valid) or not (rendering and rendering.draw_sprite) then
    return 0
  end
  local surface = entity.surface
  if not (surface and surface.valid) then
    return 0
  end

  local ename = M.effective_name(entity)
  if not shared.CV_TO_PUMP[ename] then
    return 0
  end

  local spec = shared.PUMP_NAMES[ename]
  if not spec then return 0 end

  local self_cat = (not spec.cross_tier) and shared.tier_connection_category(spec.tier) or nil
  local links = {}

  if M.is_ghost(entity) then
    for _, dir in ipairs({ entity.direction, shared.opposite_dir(entity.direction) }) do
      local hit = M.scan_opposing_pipe(surface, entity.position, dir, spec.distance, true, self_cat, true)
      if hit and hit.in_range and hit.has_port and hit.distance and hit.distance >= 1 then
        local vec = shared.DIR_VECTOR[dir]
        table.insert(links, {
          from = entity.position,
          to = { x = entity.position.x + vec.x * hit.distance, y = entity.position.y + vec.y * hit.distance },
          max_dist = math.min(spec.distance, hit.reach or spec.distance),
        })
      end
    end
  else
    local sources = {}
    local gauge_base = shared.CV_PUMP_GAUGE_BASE[ename]
    if gauge_base then
      for _, sfx in ipairs({ "-input", "-output" }) do
        local gname = gauge_base .. sfx
        if prototypes.entity[gname] then
          local g = surface.find_entity(gname, entity.position)
          if g and g.valid then
            table.insert(sources, g)
          end
        end
      end
    else
      table.insert(sources, entity)
    end

    for _, src in ipairs(sources) do
      if src and src.valid then
        local conns = src.get_fluid_box_pipe_connections(1)
        if conns then
          for _, c in ipairs(conns) do
            if c.connection_type == "underground" and c.target and c.position and c.target_position then
              local dx = c.target_position.x - c.position.x
              local dy = c.target_position.y - c.position.y
              local opp_dir, ux, uy
              if math.abs(dx) >= math.abs(dy) then
                ux = (dx > 0) and 1 or -1
                uy = 0
                opp_dir = (dx > 0) and D.west or D.east
              else
                ux = 0
                uy = (dy > 0) and 1 or -1
                opp_dir = (dy > 0) and D.north or D.south
              end
              local peer_ent = c.target_owner or c.target
              local peer_reach = spec.distance
              local to_pos = c.target_position
              if peer_ent and peer_ent.valid then
                to_pos = peer_ent.position
                local p_cnt = peer_ent.fluids_count or 0
                for fb_i = 1, p_cnt do
                  local p_conns = peer_ent.get_fluid_box_pipe_connections(fb_i)
                  if p_conns then
                    local matched = false
                    for _, rc in ipairs(p_conns) do
                      if rc.connection_type == "underground" and (rc.target_owner or rc.target) == src and rc.position then
                        local rdx = rc.position.x - c.position.x
                        local rdy = rc.position.y - c.position.y
                        if (ux ~= 0 and math.abs(rdy) < 0.25 and rdx * ux > 0)
                          or (uy ~= 0 and math.abs(rdx) < 0.25 and rdy * uy > 0) then
                          to_pos = rc.position
                          matched = true
                          break
                        end
                      end
                    end
                    if matched then break end
                  end
                end
                local has_p, p_r = M.entity_has_underground_port(peer_ent, opp_dir, self_cat)
                if has_p and p_r and p_r > 0 then
                  peer_reach = p_r
                end
              end
              table.insert(links, {
                from = c.position,
                to = to_pos,
                max_dist = math.min(spec.distance, peer_reach),
              })
            end
          end
        end
      end
    end
  end

  if #links == 0 then
    return 0
  end

  local real_p = as_real_player(player)
  local players_opt = real_p and { real_p } or nil
  local objs = {}

  for _, link in ipairs(links) do
    local fx = link.from.x or link.from[1]
    local fy = link.from.y or link.from[2]
    local tx = link.to.x or link.to[1]
    local ty = link.to.y or link.to[2]
    local dx = tx - fx
    local dy = ty - fy
    local dist = math.floor(math.max(math.abs(dx), math.abs(dy)) + 0.5)
    local ux, uy, orientation = 0, 0, 0
    if math.abs(dx) >= math.abs(dy) then
      orientation = 0.25
      ux = (dx > 0) and 1 or -1
    else
      orientation = 0
      uy = (dy > 0) and 1 or -1
    end
    local tint = (link.max_dist and dist >= link.max_dist) and { r = 0, g = 1, b = 0, a = 1 } or nil

    if dist >= 2 then
      for step = 1, dist - 1 do
        local obj = rendering.draw_sprite({
          sprite = "utility/underground_pipe_connection",
          target = { fx + ux * step, fy + uy * step },
          surface = surface,
          orientation = orientation,
          tint = tint,
          render_layer = "arrow",
          players = players_opt,
        })
        if obj then
          table.insert(objs, obj)
        end
      end
    elseif dist == 1 then
      local obj = rendering.draw_sprite({
        sprite = "utility/underground_pipe_connection",
        target = { fx + ux * 0.5, fy + uy * 0.5 },
        surface = surface,
        orientation = orientation,
        tint = tint,
        y_scale = 0.45,
        render_layer = "arrow",
        players = players_opt,
      })
      if obj then
        table.insert(objs, obj)
      end
    end
  end

  if #objs > 0 then
    storage.hover_lines = storage.hover_lines or {}
    storage.hover_lines[player.index] = {
      objs = objs,
      surface_index = surface.index,
      entity = entity,
    }
  end
  return #objs
end

---@param surface LuaSurface?
function M.refresh_hover_lines_on_surface(surface)
  if not (storage.hover_lines and next(storage.hover_lines)) then return end
  if not (surface and surface.valid) then return end
  local sidx = surface.index
  local to_refresh = {}
  for pid, entry in pairs(storage.hover_lines) do
    if entry and entry.surface_index == sidx then
      table.insert(to_refresh, pid)
    end
  end
  for _, pid in ipairs(to_refresh) do
    local p = game.get_player(pid)
    if p and p.valid then
      M.sync_hover_lines(p)
    else
      M.clear_hover_lines(pid)
    end
  end
end

---@param surface LuaSurface?
function M.schedule_hover_lines_refresh_on_surface(surface)
  if not (storage.hover_lines and next(storage.hover_lines)) then return end
  if not (surface and surface.valid) then return end
  local sidx = surface.index
  for _, entry in pairs(storage.hover_lines) do
    if entry and entry.surface_index == sidx then
      storage.pending_hover_refresh = storage.pending_hover_refresh or {}
      storage.pending_hover_refresh[sidx] = true
      return
    end
  end
end

---@return boolean
function M.has_pending_hover_refresh()
  return (storage.pending_hover_refresh ~= nil and next(storage.pending_hover_refresh) ~= nil)
end

function M.flush_scheduled_hover_lines()
  local pending = storage.pending_hover_refresh
  if not (pending and next(pending)) then return end
  storage.pending_hover_refresh = nil
  for sidx in pairs(pending) do
    local surf = game and game.surfaces and game.get_surface(sidx) or nil
    if surf and surf.valid then
      M.refresh_hover_lines_on_surface(surf)
    end
  end
end

-- =========================================================================
-- Safe entity replacement (bridge through *-auto pipe to detach stale links cleanly)
-- =========================================================================

---@param entity LuaEntity?
---@param tier_id string
---@param kind CFH.ConnectorKind
---@param target_world_mask CFH.BitMask
---@param desired_surface_dir? defines.direction
---@param override_quality? CFH.QualityInput
---@return LuaEntity?
function M.replace_connector(entity, tier_id, kind, target_world_mask, desired_surface_dir, override_quality)
  if not (entity and entity.valid) then return nil end

  local surface = entity.surface
  local pos = { x = entity.position.x, y = entity.position.y }
  local force = entity.force
  local player_last = entity.last_user
  local is_gh = (entity.type == "entity-ghost")
  local old_uid = (not is_gh) and entity.unit_number or nil

  local health_ratio = M.get_health_ratio(entity)
  local current_info = shared.parse_entity_name(M.effective_name(entity))
  local use_dir
  local local_mask

  if kind == "gtu" then
    use_dir = desired_surface_dir or entity.direction
    local_mask = shared.world_to_local(target_world_mask, use_dir)
  else
    local canon = shared.canonical_for_world_mask("utu", target_world_mask)
    use_dir = canon.dir
    local_mask = canon.local_mask
  end

  local final_name = shared.entity_name(tier_id, kind, local_mask, use_dir)
  local qual = override_quality or entity.quality
  local same_qual = (not override_quality) or (inv.normalize_quality(override_quality) == inv.normalize_quality(entity.quality))

  -- If already exact entity + dir + unmirrored + quality, nothing to replace
  if same_qual and not is_gh and not entity.mirroring and entity.name == final_name and entity.direction == use_dir then
    M.sync_overlays(entity)
    return entity
  end
  if same_qual and is_gh and not entity.mirroring and entity.ghost_name == final_name and entity.direction == use_dir then
    return entity
  end

  if is_gh then
    local old_inner = entity.ghost_name
    local old_dir = entity.direction
    local old_mirror = entity.mirroring
    local old_qual = entity.quality
    entity.destroy()
    local created = surface.create_entity({
      name = "entity-ghost",
      inner_name = final_name,
      position = pos,
      direction = use_dir,
      force = force,
      quality = qual,
      player = player_last,
      raise_built = false,
    })
    if not (created and created.valid) then
      local restored = surface.create_entity({
        name = "entity-ghost",
        inner_name = old_inner,
        position = pos,
        direction = old_dir,
        force = force,
        quality = old_qual,
        player = player_last,
        raise_built = false,
        create_build_effect_smoke = false,
      })
      if restored and restored.valid and old_mirror then
        restored.mirroring = old_mirror
      end
      return nil
    end
    return created
  end

  local old_name = entity.name
  local old_dir = entity.direction
  local old_mirror = entity.mirroring
  local old_qual = entity.quality

  -- Only bridge when replacing a real (non-auto, non-preview) connector
  -- that removes ports, changes orientation/tier/kind, or is mirrored, so stale
  -- underground links detach cleanly while pure port additions preserve state via direct fast_replace.
  local same_ports_or_superset = current_info and (not current_info.is_auto) and (not current_info.is_preview) and (not current_info.is_bp)
    and (not entity.mirroring) and (current_info.tier == tier_id) and (current_info.kind == kind)
    and (entity.direction == use_dir)
    and (bit32.band(current_info.mask or 0, local_mask) == (current_info.mask or 0))
  local is_real_connector = current_info and (not current_info.is_auto) and (not current_info.is_preview)
  local fluid_snap = is_real_connector and state_snapshot.snapshot_entity_fluids(entity) or nil
  local wire_cb_snap = is_real_connector and state_snapshot.snapshot_entity_wires_and_cb(entity) or nil
  local bridge = nil
  local bridge_name = shared.entity_name(tier_id, "utu", 0)
  local needs_bridge = is_real_connector and (not same_ports_or_superset) and (entity.name ~= bridge_name)
  if needs_bridge then
    bridge = surface.create_entity({
      name = bridge_name,
      position = pos,
      direction = D.north,
      force = force,
      quality = qual,
      fast_replace = true,
      spill = false,
      create_build_effect_smoke = false,
      raise_built = false,
    })
    if bridge and bridge.valid then
      M.set_health_ratio(bridge, health_ratio)
    end
  end

  local created = surface.create_entity({
    name = final_name,
    position = pos,
    direction = use_dir,
    force = force,
    quality = qual,
    fast_replace = true,
    spill = false,
    create_build_effect_smoke = false,
    raise_built = false,
  })
  if not (created and created.valid) then
    if bridge and bridge.valid then
      local restored = surface.create_entity({
        name = old_name,
        position = pos,
        direction = old_dir,
        force = force,
        quality = old_qual,
        fast_replace = true,
        spill = false,
        create_build_effect_smoke = false,
        raise_built = false,
      })
      if restored and restored.valid then
        restored.mirroring = old_mirror
        if player_last and player_last.valid then
          restored.last_user = player_last
        end
        M.set_health_ratio(restored, health_ratio)
        state_snapshot.restore_entity_fluids(restored, fluid_snap)
        state_snapshot.restore_entity_wires_and_cb(restored, wire_cb_snap)
        M.sync_overlays(restored)
        if bridge.valid and bridge ~= restored then
          M.clear_overlays(bridge.unit_number)
          bridge.destroy()
        end
      end
    end
    return nil
  end
  if bridge and bridge.valid and bridge ~= created then
    M.clear_overlays(bridge.unit_number)
    bridge.destroy()
  end
  if old_uid and created.unit_number ~= old_uid then
    M.clear_overlays(old_uid)
  end
  if entity.valid and entity ~= created then
    entity.destroy()
  end
  created.mirroring = false
  if player_last and player_last.valid then
    created.last_user = player_last
  end
  M.set_health_ratio(created, health_ratio)
  state_snapshot.restore_entity_fluids(created, fluid_snap)
  state_snapshot.restore_entity_wires_and_cb(created, wire_cb_snap)
  M.sync_overlays(created)
  return created
end

--- Apply or queue a connector mutation on a real entity via native construction-robot upgrade.
--- Zero-cost changes (and same-cost toggles) execute immediately; cost-changing mutations use `order_upgrade`.
---@param entity LuaEntity?
---@param tier_id string
---@param kind CFH.ConnectorKind
---@param target_world_mask CFH.BitMask
---@param player? LuaPlayer
---@return LuaEntity?, boolean
function M.queue_connector_upgrade(entity, tier_id, kind, target_world_mask, player)
  if not (entity and entity.valid) or M.is_ghost(entity) then return entity, false end

  local actual_wmask, actual_info = M.get_connector_world_mask(entity)
  local actual_cost = (actual_info and actual_info.is_auto) and 1 or shared.item_cost(kind, actual_wmask)
  local target_cost = shared.item_cost(kind, target_world_mask)
  local real_player = as_real_player(player)

  if actual_info and (not actual_info.is_auto) and target_world_mask == actual_wmask then
    M.cancel_connector_upgrade(entity, real_player)
    M.sync_overlays(entity)
    return entity, true
  end

  if target_cost == actual_cost then
    M.cancel_connector_upgrade(entity, real_player)
    local surface_dir = (kind == "gtu") and entity.direction or nil
    local new_e = M.replace_connector(entity, tier_id, kind, target_world_mask, surface_dir)
    return new_e, (new_e ~= nil and new_e.valid)
  end

  local target_local_mask = shared.world_to_local(target_world_mask, entity.direction)
  local target_name = shared.entity_name(tier_id, kind, target_local_mask, entity.direction)
  M.cancel_connector_upgrade(entity, real_player)
  local ok = entity.order_upgrade({
    force = entity.force,
    target = { name = target_name, quality = entity.quality },
    player = real_player,
  })
  M.sync_overlays(entity)
  return entity, ok
end

-- =========================================================================
-- Hover port toggle (with paired peer toggle & cost delta check)
-- =========================================================================

---@param entity LuaEntity?
---@param toggle_world_bit CFH.BitMask
---@param player? LuaPlayer
---@return LuaEntity?, boolean
function M.mutate_entity(entity, toggle_world_bit, player)
  if not (entity and entity.valid) then return nil, false end
  local cur_wmask, info = M.get_planned_world_mask(entity)
  if not info or info.is_preview then return entity, false end
  local actual_wmask, actual_info = M.get_connector_world_mask(entity)

  local new_wmask = shared.toggle_bit(cur_wmask, toggle_world_bit)
  local toggling_on = shared.has_bit(new_wmask, toggle_world_bit)
  local is_gh = M.is_ghost(entity)

  -- Check opposing peer in `toggle_world_bit` direction
  local toggle_dir = shared.BIT_TO_DIR[toggle_world_bit]
  local reach = shared.tier_distance(info.tier, info.kind)
  local self_cat = shared.tier_connection_category(info.tier)
  local peer_mutation = nil
  local adapt_peer = nil

  local self_layers = M.get_tier_ug_collision_layers(info.tier, info.kind)
  if toggling_on then
    -- Autopair only with a fluid-compatible peer (and skip incompatible perpendicular connectors);
    -- opening `entity`'s own `toggle_world_bit` stays allowed so manual pairing works if needed.
    local self_fluid = M.get_planned_fluid_id(entity)
    local target = M.scan_autoconnect_target(entity.surface, entity.position, toggle_dir, reach, self_fluid, self_cat, nil, nil, nil, entity.force, self_layers)
    if target and target.entity and target.entity.valid then
      if target.is_cfh and target.need_open_peer then
        local pe = target.entity
        if M.is_ghost(pe) == is_gh then
          local peer_planned_fluid = M.get_planned_fluid_id(pe)
          if not M.check_fluid_conflict(self_fluid, peer_planned_fluid) then
            local p_actual_wmask, p_actual_info = M.get_connector_world_mask(pe)
            local p_cur_wmask = M.get_planned_world_mask(pe)
            peer_mutation = {
              entity = pe,
              info = target.cfh_info,
              actual_info = p_actual_info,
              actual_wmask = p_actual_wmask,
              new_wmask = shared.set_bit(p_cur_wmask, target.peer_bit),
            }
          end
        end
      elseif (not target.is_cfh) and target.needs_adapt then
        adapt_peer = {
          entity = target.entity,
          world_dir = shared.opposite_dir(toggle_dir),
          cat = self_cat,
        }
      end
    end
  else
    local opp_bit = shared.dir_to_bit(shared.opposite_dir(toggle_dir))
    local peer_hit = M.scan_opposing_pipe(entity.surface, entity.position, toggle_dir, reach, true, self_cat, true)
    if peer_hit and peer_hit.entity and peer_hit.entity.valid and peer_hit.is_cfh and peer_hit.in_range then
      local pe = peer_hit.entity
      local p_actual_wmask, p_actual_info = M.get_connector_world_mask(pe)
      local p_planned_wmask = M.get_planned_world_mask(pe)
      if M.is_ghost(pe) == is_gh and (peer_hit.has_port or shared.has_bit(p_planned_wmask, opp_bit)) then
        peer_mutation = {
          entity = pe,
          info = peer_hit.cfh_info,
          actual_info = p_actual_info,
          actual_wmask = p_actual_wmask,
          new_wmask = shared.clear_bit(p_planned_wmask, opp_bit),
        }
      end
    end
  end

  local self_robot = (not is_gh) and M.needs_robot_job(player, entity)
  local peer_robot = peer_mutation and (not M.is_ghost(peer_mutation.entity)) and M.needs_robot_job(player, peer_mutation.entity)

  -- Check hand inventory affordability ONLY for real entities modified directly in reach
  local hand_deltas = {}
  local self_item, self_delta, self_qual
  if (not is_gh) and (not self_robot) then
    self_item = shared.user_item_name(info.tier, info.kind)
    self_qual = inv.entity_quality(entity)
    local self_old_cost = (actual_info and actual_info.is_auto) and 1 or shared.item_cost(info.kind, actual_wmask)
    local self_new_cost = shared.item_cost(info.kind, new_wmask)
    self_delta = self_old_cost - self_new_cost
    M.add_delta(hand_deltas, self_item, self_delta, self_qual)
  end
  local peer_item, peer_delta, peer_qual
  local pm_info = peer_mutation and peer_mutation.info or nil
  if peer_mutation and pm_info and (not M.is_ghost(peer_mutation.entity)) and (not peer_robot) then
    peer_item = shared.user_item_name(pm_info.tier, pm_info.kind)
    peer_qual = inv.entity_quality(peer_mutation.entity)
    local p_old_cost = (peer_mutation.actual_info and peer_mutation.actual_info.is_auto) and 1 or shared.item_cost(pm_info.kind, peer_mutation.actual_wmask)
    local p_new_cost = shared.item_cost(pm_info.kind, peer_mutation.new_wmask)
    peer_delta = p_old_cost - p_new_cost
    M.add_delta(hand_deltas, peer_item, peer_delta, peer_qual)
  end

  local ok, missing_item, need, have = M.can_afford_deltas(player, hand_deltas)
  if not ok then
    M.notify_insufficient(player, entity.position, missing_item, need, have)
    return entity, false
  end

  local new_self
  if self_robot then
    local queued_e, q_ok = M.queue_connector_upgrade(entity, info.tier, info.kind, new_wmask, player)
    if not q_ok then
      return entity, false
    end
    new_self = queued_e
  else
    M.cancel_connector_upgrade(entity, player)
    local surface_dir = (info.kind == "gtu") and entity.direction or nil
    new_self = M.replace_connector(entity, info.tier, info.kind, new_wmask, surface_dir)
    if not (new_self and new_self.valid) then
      return entity.valid and entity or nil, false
    end
  end

  local peer_ok = false
  if peer_mutation and pm_info and peer_mutation.entity.valid then
    if peer_robot then
      local _, q_ok = M.queue_connector_upgrade(peer_mutation.entity, pm_info.tier, pm_info.kind, peer_mutation.new_wmask, player)
      peer_ok = (q_ok == true)
    else
      M.cancel_connector_upgrade(peer_mutation.entity, player)
      local p_sdir = (pm_info.kind == "gtu") and peer_mutation.entity.direction or nil
      local new_peer = M.replace_connector(peer_mutation.entity, pm_info.tier, pm_info.kind, peer_mutation.new_wmask, p_sdir)
      peer_ok = (new_peer ~= nil and new_peer.valid)
    end
  end

  local committed_deltas = {}
  if self_item and self_delta and self_delta ~= 0 then
    M.add_delta(committed_deltas, self_item, self_delta, self_qual)
  end
  if peer_ok and peer_item and peer_delta and peer_delta ~= 0 then
    M.add_delta(committed_deltas, peer_item, peer_delta, peer_qual)
  end
  M.apply_cost_deltas(player, committed_deltas)
  if adapt_peer and adapt_peer.entity and adapt_peer.entity.valid then
    M.adapt_flow_control_side(adapt_peer.entity, adapt_peer.world_dir, adapt_peer.cat, player)
  end
  return new_self, true
end

-- =========================================================================
-- Projected autoconnect mask (shared between cursor default preview & on_built)
-- =========================================================================

---@param a CFH.AutoconnectCandidate
---@param b CFH.AutoconnectCandidate
---@return boolean
local function cand_priority_less(a, b)
  local pa = (a.target and a.target.pref_score) or 1
  local pb = (b.target and b.target.pref_score) or 1
  if pa ~= pb then
    return pa > pb
  end
  local ra = (a.target and a.target.recent_rank) or 0
  local rb = (b.target and b.target.recent_rank) or 0
  if ra ~= rb then
    return ra > rb
  end
  local da = (a.target and a.target.distance) or math.huge
  local db = (b.target and b.target.distance) or math.huge
  if da ~= db then
    return da < db
  end
  return (a.order_idx or 9) < (b.order_idx or 9)
end

---@param cands CFH.AutoconnectCandidate[]
---@param source_fluid? string
---@return CFH.AutoconnectCandidate[], string?
local function select_autoconnect_candidates(cands, source_fluid)
  table.sort(cands, cand_priority_less)

  -- Detect equal-priority 2D perpendicular fluid conflict when `source_fluid` is nil:
  -- e.g. North = Oil (pref=1, rank=0) and East = Water (pref=1, rank=0) -> connect neither conflicting fluid.
  local skip_top_ambiguous = false
  local top_pref, top_rank = nil, nil
  if (not source_fluid) and #cands >= 2 then
    local first_f = nil
    for _, c in ipairs(cands) do
      local t = c.target
      if t and t.fluid_id then
        local cp = t.pref_score or 1
        local cr = t.recent_rank or 0
        if not top_pref then
          top_pref = cp
          top_rank = cr
          first_f = c
        elseif cp == top_pref and cr == top_rank and first_f and first_f.target then
          if M.check_fluid_conflict(first_f.target.fluid_id, t.fluid_id)
            and c.dir ~= shared.opposite_dir(first_f.dir) then
            skip_top_ambiguous = true
            break
          end
        else
          break
        end
      end
    end
  end

  local locked_fluid = source_fluid
  local accepted = {}
  for _, c in ipairs(cands) do
    local t = c.target
    local is_ambiguous_cand = skip_top_ambiguous
      and t.fluid_id ~= nil
      and (t.pref_score or 1) == top_pref
      and (t.recent_rank or 0) == top_rank
    if not is_ambiguous_cand then
      if (not skip_top_ambiguous) or (t.fluid_id == nil) then
        if not M.check_fluid_conflict(locked_fluid, t.fluid_id) then
          if (not locked_fluid) and t.fluid_id then
            locked_fluid = t.fluid_id
          end
          accepted[#accepted + 1] = c
        end
      end
    end
  end

  return accepted, locked_fluid
end

-- Scan all 4 cardinal directions, prioritizing preferred fluid and recent placements over closer non-matching ones,
-- and refusing equal-priority 2D perpendicular fluid ambiguity conservatively (falls back to m0 / safe dry directions).
---@param surface LuaSurface
---@param pos MapPosition
---@param reach integer
---@param source_fluid? string
---@param self_cat? string
---@param recent_set? table<string, integer>
---@param preferred_fluid? string
---@param expected_force? ForceID
---@param collision_layers? string[]
---@return CFH.BitMask, CFH.AutoconnectCandidate[], string?
local function scan_autoconnect_directions(surface, pos, reach, source_fluid, self_cat, recent_set, preferred_fluid, expected_force, collision_layers)
  local fluid_cache = { by_uid = {}, by_seg = {} }
  local cands = {}
  local had_cand_dir = {}
  for idx, dir in ipairs(shared.DIR_ORDER) do
    local target = M.scan_autoconnect_target(surface, pos, dir, reach, source_fluid, self_cat, recent_set, preferred_fluid, fluid_cache, expected_force, collision_layers)
    if target then
      had_cand_dir[dir] = true
      table.insert(cands, {
        dir = dir,
        bit = shared.dir_to_bit(dir),
        target = target,
        order_idx = idx,
      })
    end
  end

  local peers, locked_fluid = select_autoconnect_candidates(cands, source_fluid)
  local wmask = 0
  for _, pr in ipairs(peers) do
    wmask = shared.set_bit(wmask, pr.bit)
  end

  if wmask ~= 0 and locked_fluid ~= nil then
    for _, dir in ipairs(shared.DIR_ORDER) do
      local bit = shared.dir_to_bit(dir)
      if not shared.has_bit(wmask, bit) then
        local rescan = M.scan_autoconnect_target(surface, pos, dir, reach, locked_fluid, self_cat, recent_set, locked_fluid, fluid_cache, expected_force, collision_layers)
        if rescan and (not M.check_fluid_conflict(locked_fluid, rescan.fluid_id))
          and (had_cand_dir[dir] or rescan.fluid_id == locked_fluid) then
          wmask = shared.set_bit(wmask, bit)
          table.insert(peers, { dir = dir, bit = bit, target = rescan })
        end
      end
    end
  end

  return wmask, peers, locked_fluid
end

---@param surface LuaSurface
---@param pos MapPosition
---@param tier_id string
---@param kind CFH.ConnectorKind
---@param build_dir? defines.direction
---@param recent_set? table<string, integer>
---@param preferred_fluid? string
---@param expected_force? ForceID
---@return CFH.BitMask, CFH.AutoconnectCandidate[]
function M.compute_projected_mask(surface, pos, tier_id, kind, build_dir, recent_set, preferred_fluid, expected_force)
  local reach = shared.tier_distance(tier_id, kind)
  local self_cat = shared.tier_connection_category(tier_id)
  local source_fluid = nil
  if kind == "gtu" and build_dir then
    source_fluid = M.get_adjacent_surface_fluid(surface, pos, build_dir, self_cat)
  end

  local collision_layers = M.get_tier_ug_collision_layers(tier_id, kind)
  local wmask, peers = scan_autoconnect_directions(surface, pos, reach, source_fluid, self_cat, recent_set, preferred_fluid, expected_force, collision_layers)

  -- Conservative m0 fallback when no safe guided connection is found
  return wmask, peers
end

---@param pe LuaEntity
---@param _pinfo CFH.ParsedEntity
---@param open_bit CFH.BitMask
---@return CFH.BitMask
local function compute_peer_opened_mask(pe, _pinfo, open_bit)
  local pw_old = M.get_planned_world_mask(pe)
  return shared.set_bit(pw_old, open_bit)
end

---@param pr CFH.AutoconnectCandidate
---@param is_gh_actor boolean
---@param player LuaPlayer?
---@param actor_force? ForceID
---@param free_build boolean
---@param get_avail? fun(item: string, qual: string): integer, string
---@param avail_cache? table<string, integer>
---@param self_key? string
---@param self_extra? integer
---@return boolean, table?
local function plan_peer_expansion(pr, is_gh_actor, player, actor_force, free_build, get_avail, avail_cache, self_key, self_extra)
  local target = pr.target
  local pe = target and target.entity
  if not (target and pe and pe.valid) then
    return true, nil
  end
  local pinfo = target.cfh_info
  local pbit = target.peer_bit
  if target.need_open_peer and pinfo and pbit then
    if actor_force and pe.force ~= actor_force then
      return false, nil
    end
    local pw_new = compute_peer_opened_mask(pe, pinfo, pbit)
    local p_sdir = (pinfo.kind == "gtu") and pe.direction or nil
    if M.is_ghost(pe) then
      return true, {
        mode = "ghost_replace",
        entity = pe,
        info = pinfo,
        pw_new = pw_new,
        surface_dir = p_sdir,
        peer_extra = 0,
      }
    end
    if is_gh_actor or M.needs_robot_job(player, pe) then
      return true, {
        mode = "robot_queue",
        entity = pe,
        info = pinfo,
        pw_new = pw_new,
        surface_dir = p_sdir,
        peer_extra = 0,
      }
    end
    local peer_item = shared.user_item_name(pinfo.tier, pinfo.kind)
    local peer_qual = inv.entity_quality(pe)
    local pw_old = M.get_connector_world_mask(pe)
    local peer_extra = shared.item_cost(pinfo.kind, pw_new) - shared.item_cost(pinfo.kind, pw_old)
    if peer_extra > 0 and (not free_build) and get_avail and avail_cache then
      local avail_p, pk = get_avail(peer_item, peer_qual)
      local eff_avail = (pk == self_key and self_extra) and (avail_p - self_extra) or avail_p
      if eff_avail < peer_extra then
        return false, nil
      end
      avail_cache[pk] = avail_p - peer_extra
    end
    return true, {
      mode = "real_replace",
      entity = pe,
      info = pinfo,
      pw_new = pw_new,
      surface_dir = p_sdir,
      peer_item = peer_item,
      peer_qual = peer_qual,
      peer_extra = peer_extra,
    }
  elseif (not target.is_cfh) and target.needs_adapt then
    if actor_force and pe.force ~= actor_force then
      return false, nil
    end
    return true, {
      mode = "adapt_fc",
      entity = pe,
      world_dir = shared.opposite_dir(pr.dir),
    }
  end
  return true, nil
end

---@param plan? table
---@param player LuaPlayer?
---@param deltas? table
---@param free_build boolean
---@param self_cat? string
---@return boolean
local function execute_peer_plan(plan, player, deltas, free_build, self_cat)
  if not plan then return false end
  local pe = plan.entity
  if not (pe and pe.valid) then return false end
  if plan.mode == "ghost_replace" then
    local new_peer = M.replace_connector(pe, plan.info.tier, plan.info.kind, plan.pw_new, plan.surface_dir)
    return (new_peer ~= nil and new_peer.valid)
  elseif plan.mode == "robot_queue" then
    local _, q_ok = M.queue_connector_upgrade(pe, plan.info.tier, plan.info.kind, plan.pw_new, player)
    return (q_ok == true)
  elseif plan.mode == "real_replace" then
    M.cancel_connector_upgrade(pe, player)
    local new_peer = M.replace_connector(pe, plan.info.tier, plan.info.kind, plan.pw_new, plan.surface_dir)
    local peer_ok = (new_peer ~= nil and new_peer.valid)
    if peer_ok and deltas and (not free_build) and plan.peer_item and plan.peer_extra and plan.peer_extra ~= 0 then
      M.add_delta(deltas, plan.peer_item, -plan.peer_extra, plan.peer_qual)
    end
    return peer_ok
  elseif plan.mode == "adapt_fc" then
    if self_cat then
      M.adapt_flow_control_side(pe, plan.world_dir, self_cat, player)
      return true
    end
  end
  return false
end

---@param player LuaPlayer?
---@return boolean
function M.is_ug_pipe_autoconnect_enabled(player)
  if player and player.valid then
    local ms = player.mod_settings and player.mod_settings["cfh-autoconnect-underground-pipes"]
    if ms ~= nil then
      return ms.value == true
    end
  end
  local pd = settings.player_default and settings.player_default["cfh-autoconnect-underground-pipes"]
  return pd == nil or pd.value == true
end

---@param entity LuaEntity
---@param fallback_cat? string
---@param fluid_cache? CFH.FluidCache
---@return string?
local function get_ug_pipe_surface_fluid(entity, fallback_cat, fluid_cache)
  local is_gh = M.is_ghost(entity)
  local proto = is_gh and entity.ghost_prototype or entity.prototype
  local surface = entity.surface
  local pos = entity.position
  if proto and proto.fluidbox_prototypes and surface and surface.valid then
    local steps = shared.dir_to_quarter_steps(entity.direction)
    local is_mirrored = (entity.mirroring == true)
    for _, fbp in ipairs(proto.fluidbox_prototypes) do
      local pcs = fbp.pipe_connections
      if pcs then
        for _, pc in ipairs(pcs) do
          if pc.connection_type == nil or pc.connection_type == "normal" then
            local local_dir = is_mirrored and shared.flip_dir_h(pc.direction) or pc.direction
            local world_dir = (local_dir + steps * 4) % 16
            local cats = extract_non_guide_categories(pc.connection_category)
            if #cats == 0 then
              cats = { fallback_cat or "default" }
            end
            for _, cat in ipairs(cats) do
              local fn = M.get_adjacent_surface_fluid(surface, pos, world_dir, cat)
              if fn then
                return fn
              end
            end
          end
        end
      end
    end
  end
  if not is_gh then
    return M.get_entity_fluid_id(entity, false, fluid_cache)
  end
  return nil
end

---@param entity LuaEntity?
---@param player LuaPlayer?
---@param recent_set? table<string, integer>
---@param preferred_fluid? string
---@return boolean, string?, boolean
function M.autoconnect_underground_pipe(entity, player, recent_set, preferred_fluid)
  if not (entity and entity.valid) then return false, nil, false end
  if not M.is_ug_pipe_autoconnect_enabled(player) then return false, nil, false end
  local is_gh = M.is_ghost(entity)
  local etype = is_gh and entity.ghost_type or entity.type
  if etype ~= "pipe-to-ground" then return false, nil, false end
  local ename = M.effective_name(entity)
  if (not ename) or shared.parse_entity_name(ename) ~= nil or shared.is_transient_entity(ename) then
    return false, nil, false
  end
  local surface = entity.surface
  if not (surface and surface.valid) then return false, nil, false end
  ensure_proto_cache()
  local ports = PROTO_UG_PORTS_ALL[ename]
  if not (ports and #ports > 0) then return false, nil, false end

  local pos = entity.position
  local steps = shared.dir_to_quarter_steps(entity.direction)
  local is_mirrored = (entity.mirroring == true)
  local conn_mask = (not is_gh) and M.get_connected_underground_mask(entity) or 0
  local fluid_cache = { by_uid = {}, by_seg = {} }
  local ug_layers = M.get_ug_collision_layers(ename)
  local source_fluid = get_ug_pipe_surface_fluid(entity, ports[1].cat, fluid_cache)

  local seen_dirs = {}
  local cands = {}
  for i = 1, #ports do
    local pc = ports[i]
    local local_dir = is_mirrored and shared.flip_dir_h(pc.dir) or pc.dir
    local world_dir = (local_dir + steps * 4) % 16
    if not seen_dirs[world_dir] then
      seen_dirs[world_dir] = true
      local dir_bit = shared.dir_to_bit(world_dir)
      if not ((not is_gh) and shared.has_bit(conn_mask, dir_bit)) then
        local reach = pc.dist
        local cats = pc.cats or { pc.cat or "default" }
        local already_has_open = false
        for ci = 1, #cats do
          local cat = cats[ci]
          local hit = M.scan_opposing_pipe(surface, pos, world_dir, reach, true, cat, true, false, fluid_cache, ug_layers)
          if hit and hit.in_range and hit.has_port and (not hit.needs_adapt)
            and (not M.check_fluid_conflict(source_fluid, hit.fluid_id)) then
            already_has_open = true
            break
          end
        end
        if not already_has_open then
          local best_target = nil
          for ci = 1, #cats do
            local t = M.scan_autoconnect_target(surface, pos, world_dir, reach, source_fluid, cats[ci], recent_set, preferred_fluid, fluid_cache, entity.force, ug_layers)
            if t then
              if (not best_target)
                or M.is_higher_priority_score(t.pref_score or 1, t.recent_rank or 0, best_target.pref_score or 1, best_target.recent_rank or 0)
                or ((t.pref_score or 1) == (best_target.pref_score or 1) and (t.recent_rank or 0) == (best_target.recent_rank or 0) and (t.distance or math.huge) < (best_target.distance or math.huge)) then
                best_target = t
              end
            end
          end
          if best_target
            and best_target.is_cfh
            and best_target.need_open_peer
            and best_target.entity
            and best_target.entity.valid
            and best_target.cfh_info
            and (not best_target.cfh_info.is_auto)
            and (not best_target.cfh_info.is_bp)
            and best_target.peer_bit
            and best_target.entity.force == entity.force then
            cands[#cands + 1] = {
              dir = world_dir,
              bit = dir_bit,
              target = best_target,
              order_idx = shared.DIR_ORDER_INDEX[world_dir] or 9,
            }
          end
        end
      end
    end
  end

  if #cands == 0 then
    return false, source_fluid, false
  end

  local accepted = select_autoconnect_candidates(cands, source_fluid)
  if #accepted == 0 then
    return false, source_fluid, false
  end

  local changed = false
  local avail_cache = {}
  local free_build = M.player_has_free_build(player)
  local deltas = {}
  local executed_peers = {}

  local function get_avail(item, qual)
    local k = inv.make_item_key(item, qual)
    if avail_cache[k] == nil then
      avail_cache[k] = M.count_player_item(player, item, qual)
    end
    return avail_cache[k], k
  end

  for _, c in ipairs(accepted) do
    local can_peer, plan = plan_peer_expansion(c, is_gh, player, entity.force, free_build, get_avail, avail_cache)
    if can_peer and plan then
      local peer_ok = execute_peer_plan(plan, player, deltas, free_build)
      if peer_ok then
        changed = true
        executed_peers[#executed_peers + 1] = c
      end
    end
  end

  if next(deltas) ~= nil then
    M.apply_cost_deltas(player, deltas)
  end

  local effective_locked_fluid = source_fluid
  if not effective_locked_fluid then
    for _, c in ipairs(executed_peers) do
      if c.target and c.target.fluid_id then
        effective_locked_fluid = c.target.fluid_id
        break
      end
    end
  end
  local fluid_propagated = false
  if effective_locked_fluid ~= nil then
    for _, c in ipairs(executed_peers) do
      if c.target and c.target.fluid_id == nil then
        fluid_propagated = true
        break
      end
    end
  end

  return changed, effective_locked_fluid, fluid_propagated
end

---@param entity LuaEntity?
---@param player? LuaPlayer
---@param cursor_info? CFH.CursorInfo
---@param replaced? CFH.ReplacedConnector
---@param recent_set? table<string, integer>
---@param preferred_fluid? string
---@return LuaEntity?, string?, boolean?
function M.apply_on_built(entity, player, cursor_info, replaced, recent_set, preferred_fluid)
  if not (entity and entity.valid) then return entity end
  local is_gh = M.is_ghost(entity)
  local ename = M.effective_name(entity)
  local info = shared.parse_entity_name(ename)
  if not info then return entity end

  local surface = entity.surface
  local pos = { x = entity.position.x, y = entity.position.y }
  local tier_id = info.tier
  local kind = info.kind
  local user_item = shared.user_item_name(tier_id, kind)
  local self_qual = inv.entity_quality(entity)

  -- Determine what C++ already consumed/refunded for this build
  -- If `cursor_info` had `is_auto == false` (hidden *-cursor item), C++ consumed 0 of `user_item`.
  -- If `cursor_info` was regular `user_item` (or pipette/ghost), C++ placed `*-auto` (placeable_by count=1),
  -- consuming 1 `user_item`.
  local cpp_consumed_user = 0
  if not is_gh and cursor_info and cursor_info.is_auto then
    cpp_consumed_user = 1
  end

  -- Case 1: Replacing an existing real CFH connector (e.g. tier upgrade T1 -> T2)
  -- OR manually clicking over an existing CFH ghost (revive verbatim with zero autoconnections).
  if replaced and replaced.tier and replaced.kind == kind then
    local preserve_wmask = replaced.wmask
    local use_dir = (kind == "gtu") and ((replaced.kind == "gtu") and replaced.dir or entity.direction) or nil
    local target_cost = shared.item_cost(kind, preserve_wmask)
    local old_qual = replaced.quality or self_qual

    local deltas = {}
    if not is_gh then
      -- Real entity fast_replace refunds replaced.old_cost; ghost replacement refunds 0.
      M.add_delta(deltas, user_item, cpp_consumed_user - target_cost, self_qual)

      local ok, missing_item, need, have = M.can_afford_deltas(player, deltas)
      if not ok then
        if cpp_consumed_user > 0 then
          M.adjust_player_item(player, user_item, cpp_consumed_user, self_qual)
        end
        if replaced.was_ghost then
          local g_force = entity.force
          local g_qual = old_qual
          local g_player = entity.last_user or as_real_player(player)
          entity.destroy()
          local restored_gh = surface.create_entity({
            name = "entity-ghost",
            inner_name = shared.entity_name(replaced.tier, replaced.kind, replaced.old_local_mask, replaced.dir),
            position = pos,
            direction = replaced.dir,
            force = g_force,
            quality = g_qual,
            player = g_player,
            raise_built = false,
            create_build_effect_smoke = false,
          })
          M.notify_insufficient(player, pos, missing_item, need, have)
          return restored_gh
        end
        -- Roll back upgrade on real entity
        local restored = M.replace_connector(entity, replaced.tier, replaced.kind, replaced.wmask, replaced.dir, old_qual)
        if restored and replaced.health_ratio then
          M.set_health_ratio(restored, replaced.health_ratio)
        end
        local old_item = shared.user_item_name(replaced.tier, replaced.kind)
        M.adjust_player_item(player, old_item, -(replaced.old_cost or 1), old_qual)
        M.notify_insufficient(player, pos, missing_item, need, have)
        return restored
      end
    end

    local new_e = M.replace_connector(entity, tier_id, kind, preserve_wmask, use_dir)
    if not (new_e and new_e.valid) then
      if (not is_gh) and cpp_consumed_user > 0 then
        M.adjust_player_item(player, user_item, cpp_consumed_user, self_qual)
      end
      return nil, nil, false
    end
    if not is_gh then
      M.apply_cost_deltas(player, deltas)
    end
    if replaced.health_ratio and not replaced.was_ghost then
      M.set_health_ratio(new_e, replaced.health_ratio)
    end
    if shared.ISOLATE_PIPE_TIERS then
      M.adapt_facing_flow_controls(new_e, player)
    end
    return new_e, nil, (preserve_wmask ~= 0)
  end

  -- Case 2: Explicit cursor item (`cfh-<tier>-<kind>-m<M>-cursor`, user manually toggled ports)
  if cursor_info and (not cursor_info.is_auto) and cursor_info.mask ~= nil then
    local lm = cursor_info.mask ---@type integer
    if entity.mirroring then
      lm = shared.flip_mask_h(lm)
    end
    local explicit_wmask = shared.local_to_world(lm, entity.direction)
    local need_cost = shared.item_cost(kind, explicit_wmask)
    local use_dir = (kind == "gtu") and entity.direction or nil

    local deltas = {}
    if not is_gh then
      M.add_delta(deltas, user_item, cpp_consumed_user - need_cost, self_qual)
      local ok, missing_item, need, have = M.can_afford_deltas(player, deltas)
      if not ok then
        -- Cancel build cleanly
        if cpp_consumed_user > 0 then
          M.adjust_player_item(player, user_item, cpp_consumed_user, self_qual)
        end
        entity.destroy()
        M.notify_insufficient(player, pos, missing_item, need, have)
        return nil, nil, false
      end
    end

    local new_e = M.replace_connector(entity, tier_id, kind, explicit_wmask, use_dir)
    if not (new_e and new_e.valid) then
      if (not is_gh) and cpp_consumed_user > 0 then
        M.adjust_player_item(player, user_item, cpp_consumed_user, self_qual)
      end
      return nil, nil, false
    end
    if not is_gh then
      M.apply_cost_deltas(player, deltas)
    end
    if shared.ISOLATE_PIPE_TIERS then
      M.adapt_facing_flow_controls(new_e, player)
    end
    return new_e, nil, (explicit_wmask ~= 0)
  end

  -- Case 3: Auto-connect build (`*-auto`, placed with regular `user_item` or bot ghost)
  local reach = shared.tier_distance(tier_id, kind)
  local self_cat = shared.tier_connection_category(tier_id)
  local source_fluid = nil
  if kind == "gtu" then
    source_fluid = M.get_adjacent_surface_fluid(surface, pos, entity.direction, self_cat)
    if not source_fluid and not is_gh then
      source_fluid = M.get_entity_fluid_id(entity)
    end
  end
  local actor_force = entity.force
  local collision_layers = M.get_tier_ug_collision_layers(tier_id, kind)
  local any_peer_mask, peers = scan_autoconnect_directions(surface, pos, reach, source_fluid, self_cat, recent_set, preferred_fluid, actor_force, collision_layers)

  local use_dir = (kind == "gtu") and entity.direction or nil

  if is_gh then
    local new_e = M.replace_connector(entity, tier_id, kind, any_peer_mask, use_dir)
    if not (new_e and new_e.valid) then
      return nil, nil, false
    end
    local effective_locked_fluid = source_fluid
    if not effective_locked_fluid then
      for _, pr in ipairs(peers) do
        if pr.target and pr.target.fluid_id then
          effective_locked_fluid = pr.target.fluid_id
          break
        end
      end
    end
    local fluid_propagated = false
    for _, pr in ipairs(peers) do
      if effective_locked_fluid ~= nil and pr.target.fluid_id == nil then
        fluid_propagated = true
      end
      local can_peer, plan = plan_peer_expansion(pr, true, player, actor_force, true)
      if can_peer and plan then
        execute_peer_plan(plan, player, nil, true, self_cat)
      end
    end
    return new_e, effective_locked_fluid, fluid_propagated
  end

  -- Real player auto-build: respect available inventory budget for self AND peer expansions!
  local avail_cache = {}
  local function get_avail(item, qual)
    local k = inv.make_item_key(item, qual)
    if avail_cache[k] == nil then
      avail_cache[k] = M.count_player_item(player, item, qual)
    end
    return avail_cache[k], k
  end

  local free_build = M.player_has_free_build(player)
  local accepted_wmask = 0
  local accepted_peers = {}
  local self_avail, self_key = get_avail(user_item, self_qual)

  local base_needed = math.max(0, shared.item_cost(kind, 0) - cpp_consumed_user)
  if (not free_build) and self_avail < base_needed then
    if cpp_consumed_user > 0 then
      M.adjust_player_item(player, user_item, cpp_consumed_user, self_qual)
    end
    entity.destroy()
    M.notify_insufficient(player, pos, user_item, shared.item_cost(kind, 0), self_avail)
    return nil
  end
  avail_cache[self_key] = self_avail - base_needed

  for _, pr in ipairs(peers) do
    local cand_wmask = shared.set_bit(accepted_wmask, pr.bit)
    local self_extra = shared.item_cost(kind, cand_wmask) - shared.item_cost(kind, accepted_wmask)
    local cur_self_avail = avail_cache[self_key]
    local can_self = free_build or (cur_self_avail >= self_extra)

    if can_self then
      local can_peer, plan = plan_peer_expansion(pr, false, player, actor_force, free_build, get_avail, avail_cache, self_key, self_extra)
      if can_peer then
        accepted_wmask = cand_wmask
        avail_cache[self_key] = avail_cache[self_key] - self_extra
        accepted_peers[#accepted_peers + 1] = { pr = pr, plan = plan }
      end
    end
  end

  local new_e = M.replace_connector(entity, tier_id, kind, accepted_wmask, use_dir)
  if not (new_e and new_e.valid) then
    if cpp_consumed_user > 0 then
      M.adjust_player_item(player, user_item, cpp_consumed_user, self_qual)
    end
    return nil, nil, false
  end

  local deltas = {}
  M.add_delta(deltas, user_item, cpp_consumed_user - shared.item_cost(kind, accepted_wmask), self_qual)

  local effective_locked_fluid = source_fluid
  if not effective_locked_fluid then
    for _, ap in ipairs(accepted_peers) do
      if ap.pr.target and ap.pr.target.fluid_id then
        effective_locked_fluid = ap.pr.target.fluid_id
        break
      end
    end
  end
  local fluid_propagated = false
  for _, ap in ipairs(accepted_peers) do
    if effective_locked_fluid ~= nil and ap.pr.target.fluid_id == nil then
      fluid_propagated = true
    end
    if ap.plan then
      execute_peer_plan(ap.plan, player, deltas, free_build, self_cat)
    end
  end

  M.apply_cost_deltas(player, deltas)
  return new_e, effective_locked_fluid, fluid_propagated
end

-- =========================================================================
-- Copy/Paste Entity Settings (Shift+RMB -> Shift+LMB)
-- =========================================================================

---@param cinfo CFH.CursorInfo
---@param surface LuaSurface
---@param gpos MapPosition
---@param build_dir defines.direction
---@param toggle_world_bit CFH.BitMask
---@param is_mirrored? boolean
---@param recent_set? table<string, integer>
---@param preferred_fluid? string
---@return CFH.BitMask, defines.direction
function M.compute_toggled_cursor_mask(cinfo, surface, gpos, build_dir, toggle_world_bit, is_mirrored, recent_set, preferred_fluid)
  local cur_wmask
  if cinfo.is_auto then
    cur_wmask = M.compute_projected_mask(surface, gpos, cinfo.tier, cinfo.kind, build_dir, recent_set, preferred_fluid)
  else
    local lm = is_mirrored and shared.flip_mask_h(cinfo.mask or 0) or (cinfo.mask or 0)
    cur_wmask = shared.local_to_world(lm, build_dir)
  end
  local new_wmask = shared.toggle_bit(cur_wmask, toggle_world_bit)
  -- Always compute local_mask relative to C++ cursor `build_dir` for both GTU and UTU
  -- so rotated or pipetted UTU cursors toggle exact world WASD directions.
  local local_mask = shared.world_to_local(new_wmask, build_dir)
  return local_mask, new_wmask
end

---@param src LuaEntity?
---@param dst LuaEntity?
---@param player? LuaPlayer
function M.handle_settings_paste(src, dst, player)
  if not (src and src.valid and dst and dst.valid) then return end
  if M.handle_pump_settings_paste(src, dst, player) then
    return
  end
  local src_wmask, src_info = M.get_planned_world_mask(src)
  local dst_wmask, dst_info = M.get_connector_world_mask(dst)
  if not src_info or not dst_info or src_info.is_preview or dst_info.is_preview then return end

  local dst_is_gh = M.is_ghost(dst)
  if (not dst_is_gh) and M.needs_robot_job(player, dst) then
    if dst_info.kind == "gtu" and src.direction ~= dst.direction then
      local dst_old_cost = dst_info.is_auto and 1 or shared.item_cost(dst_info.kind, dst_wmask)
      local dst_new_cost = shared.item_cost(dst_info.kind, src_wmask)
      if dst_old_cost == dst_new_cost then
        M.cancel_connector_upgrade(dst, player)
        local new_dst = M.replace_connector(dst, dst_info.tier, dst_info.kind, src_wmask, src.direction)
        if shared.ISOLATE_PIPE_TIERS and new_dst and new_dst.valid then
          M.adapt_facing_flow_controls(new_dst, player)
        end
        return
      end
      local rotated = M.replace_connector(dst, dst_info.tier, dst_info.kind, shared.local_to_world(dst_info.mask or 0, src.direction), src.direction)
      if rotated and rotated.valid then
        M.queue_connector_upgrade(rotated, dst_info.tier, dst_info.kind, src_wmask, player)
      end
      return
    end
    M.queue_connector_upgrade(dst, dst_info.tier, dst_info.kind, src_wmask, player)
    return
  end

  local deltas = nil
  if not dst_is_gh then
    local dst_item = shared.user_item_name(dst_info.tier, dst_info.kind)
    local dst_qual = inv.entity_quality(dst)
    local old_cost = dst_info.is_auto and 1 or shared.item_cost(dst_info.kind, dst_wmask)
    local new_cost = shared.item_cost(dst_info.kind, src_wmask)
    deltas = {}
    M.add_delta(deltas, dst_item, old_cost - new_cost, dst_qual)
    local ok, missing_item, need, have = M.can_afford_deltas(player, deltas)
    if not ok then
      M.notify_insufficient(player, dst.position, missing_item, need, have)
      return
    end
  end

  M.cancel_connector_upgrade(dst, player)
  local dst_sdir = (dst_info.kind == "gtu") and src.direction or nil
  local new_dst = M.replace_connector(dst, dst_info.tier, dst_info.kind, src_wmask, dst_sdir)
  if new_dst and new_dst.valid then
    if deltas then
      M.apply_cost_deltas(player, deltas)
    end
    if shared.ISOLATE_PIPE_TIERS then
      M.adapt_facing_flow_controls(new_dst, player)
    end
  end
end

-- =========================================================================
-- Mirror normalization, in-place chiral flip & blueprint proxy conversion
-- =========================================================================

---@param entity LuaEntity?
---@return LuaEntity?
function M.normalize_connector(entity)
  if not (entity and entity.valid) then return entity end
  local info = shared.parse_entity_name(M.effective_name(entity))
  if not info or info.is_preview or info.is_auto then return entity end
  if (not entity.mirroring) and (not info.is_bp) and (not shared.needs_gtu_icon_normalization(info, entity.direction)) then
    return entity
  end
  local wmask = M.get_connector_world_mask(entity)
  local sdir = (info.kind == "gtu") and entity.direction or nil
  local up_target_name = nil
  local up_quality = nil
  if (not M.is_ghost(entity)) and entity.to_be_upgraded and entity.to_be_upgraded() then
    local up_proto = entity.get_upgrade_target()
    if up_proto then
      up_target_name = up_proto.name
      up_quality = entity.quality
      local up_info = shared.parse_entity_name(up_target_name)
      if up_info and up_info.kind == "gtu" and not up_info.is_auto and not up_info.is_preview and not up_info.is_bp then
        up_target_name = shared.entity_name(up_info.tier, up_info.kind, up_info.mask, sdir)
      end
    end
  end
  local new_e = M.replace_connector(entity, info.tier, info.kind, wmask, sdir)
  if up_target_name and new_e and new_e.valid and new_e.type ~= "entity-ghost" then
    new_e.order_upgrade({
      force = new_e.force,
      target = { name = up_target_name, quality = up_quality },
    })
    M.sync_overlays(new_e)
  end
  return new_e
end

M.normalize_mirrored = M.normalize_connector

--- Flip a placed real/ghost chiral connector in place when Factorio's native flip skips it (`allows_flipping == false`).
---@param entity LuaEntity?
---@param is_horizontal boolean
---@return LuaEntity?, boolean
function M.flip_entity_in_place(entity, is_horizontal)
  if not (entity and entity.valid) then return entity, false end
  local info = shared.parse_entity_name(M.effective_name(entity))
  if not info or info.is_preview or info.is_auto then return entity, false end

  local proto = (entity.type == "entity-ghost") and entity.ghost_prototype or entity.prototype
  if proto and proto.allows_flipping then
    return entity, false
  end

  local cur_wmask = M.get_connector_world_mask(entity)
  local new_wmask = is_horizontal and shared.flip_mask_h(cur_wmask) or shared.flip_mask_v(cur_wmask)
  local new_dir = (info.kind == "gtu")
    and (is_horizontal and shared.flip_dir_h(entity.direction) or shared.flip_dir_v(entity.direction))
    or nil

  local new_e = M.replace_connector(entity, info.tier, info.kind, new_wmask, new_dir)
  return new_e, (new_e ~= nil and new_e.valid)
end

--- Rewrite chiral GTU entities inside a blueprint or blueprint record to their `-bp` furnace proxies
--- so Factorio allows flipping the entire blueprint horizontally or vertically.
---@param bp LuaItemStack | LuaRecord | nil
---@return boolean
function M.convert_blueprint_chiral_gtus(bp)
  if not (bp and bp.valid) then return false end
  local ok_setup, is_setup = pcall(function() return bp.is_blueprint_setup() end)
  if not ok_setup or not is_setup then return false end
  local ok_get, ents = pcall(function() return bp.get_blueprint_entities() end)
  if not ok_get or type(ents) ~= "table" then return false end

  local changed = false
  for _, be in ipairs(ents) do
    local info = be and be.name and shared.parse_entity_name(be.name)
    if info and info.kind == "gtu" and (not info.is_auto) and (not info.is_preview) and (not info.is_bp)
      and info.mask and shared.is_chiral_gtu_mask(info.mask) then
      local bp_name = shared.bp_entity_name(info.tier, info.mask)
      if prototypes.entity[bp_name] then
        be.name = bp_name
        changed = true
      end
    end
  end

  if changed then
    local ok_set = pcall(function() bp.set_blueprint_entities(ents) end)
    return ok_set
  end
  return false
end

---@param entity LuaEntity?
function M.sync_cv_pump_gauges(entity)
  if not (entity and entity.valid and entity.type ~= "entity-ghost") then return end
  local base = shared.CV_PUMP_GAUGE_BASE[entity.name]
  if not base then return end
  local surface = entity.surface
  if not (surface and surface.valid) then return end
  for _, sfx in ipairs({ "-input", "-output" }) do
    local gname = base .. sfx
    if prototypes.entity[gname] then
      local g = surface.find_entity(gname, entity.position)
      if g and g.valid and g.direction ~= entity.direction then
        g.direction = entity.direction
      end
    end
  end
end

function M.sync_all_cv_pump_gauges()
  if not game then return end
  local cv_names = {}
  for cv_name in pairs(shared.CV_PUMP_GAUGE_BASE) do
    if prototypes.entity[cv_name] then
      table.insert(cv_names, cv_name)
    end
  end
  if #cv_names == 0 then return end
  for _, surf in pairs(game.surfaces) do
    if surf and surf.valid then
      for _, p in ipairs(surf.find_entities_filtered({ name = cv_names })) do
        M.sync_cv_pump_gauges(p)
      end
    end
  end
end

---@return table<uint, table>?
local function get_cv_valves_registry()
  local md = prototypes and prototypes.mod_data and prototypes.mod_data["mod-configurable-valves"]
  ---@type any
  local data_tbl = md and md.data or nil
  return data_tbl and data_tbl.valves or nil
end

---@param tc LuaEntity
---@param cv_valves table<uint, table>?
---@return boolean
local function is_combinator_wired_to_live_cv(tc, cv_valves)
  if not (tc and tc.valid and tc.type ~= "entity-ghost" and cv_valves) then
    return false
  end
  local conn = tc.get_wire_connector(defines.wire_connector_id.combinator_output_green, false)
  if not (conn and conn.valid) then
    return false
  end
  for _, wc in ipairs(conn.connections or {}) do
    local target = wc.target
    local owner = target and target.valid and target.owner
    if owner and owner.valid and owner.type ~= "entity-ghost" and cv_valves[owner.name] then
      return true
    end
  end
  return false
end

local GAUGE_PROTO_CACHE_READY = false
---@type string[]
local VALID_CFH_GAUGE_NAMES = {}
---@type string[]
local VALID_TINY_COMB_NAMES = {}
---@type table<string, string[]>
local GAUGE_NAMES_EXCLUDING_BASE = {}

local function ensure_gauge_proto_cache()
  if GAUGE_PROTO_CACHE_READY then return end
  GAUGE_PROTO_CACHE_READY = true
  if not (prototypes and prototypes.entity) then return end
  for _, gn in ipairs(ALL_CFH_GAUGE_NAMES) do
    if prototypes.entity[gn] then
      VALID_CFH_GAUGE_NAMES[#VALID_CFH_GAUGE_NAMES + 1] = gn
    end
  end
  for _, tc_name in ipairs({ "valves-tiny-combinator-input", "valves-tiny-combinator-output" }) do
    if prototypes.entity[tc_name] then
      VALID_TINY_COMB_NAMES[#VALID_TINY_COMB_NAMES + 1] = tc_name
    end
  end
end

---@param surface LuaSurface?
---@param pos MapPosition
---@param active_cv_name? string
function M.cleanup_mismatched_pump_gauges_at(surface, pos, active_cv_name)
  if not (surface and surface.valid and pos) then return 0 end
  ensure_gauge_proto_cache()
  if #VALID_CFH_GAUGE_NAMES == 0 then return 0 end
  local keep_base = active_cv_name and shared.CV_PUMP_GAUGE_BASE[active_cv_name] or nil
  local existing_gauges
  if not keep_base then
    existing_gauges = VALID_CFH_GAUGE_NAMES
  else
    existing_gauges = GAUGE_NAMES_EXCLUDING_BASE[keep_base]
    if not existing_gauges then
      local keep_in = keep_base .. "-input"
      local keep_out = keep_base .. "-output"
      existing_gauges = {}
      for _, gn in ipairs(VALID_CFH_GAUGE_NAMES) do
        if gn ~= keep_in and gn ~= keep_out then
          existing_gauges[#existing_gauges + 1] = gn
        end
      end
      GAUGE_NAMES_EXCLUDING_BASE[keep_base] = existing_gauges
    end
  end
  local removed_cfh = 0
  if #existing_gauges > 0 then
    for _, g in ipairs(surface.find_entities_filtered({ name = existing_gauges, position = pos })) do
      if g and g.valid then
        g.destroy()
        removed_cfh = removed_cfh + 1
      end
    end
  end
  local removed = removed_cfh
  if removed_cfh > 0 and #VALID_TINY_COMB_NAMES > 0 then
    local cv_valves = (active_cv_name == nil) and get_cv_valves_registry() or nil
    for _, tc in ipairs(surface.find_entities_filtered({ name = VALID_TINY_COMB_NAMES, position = pos })) do
      if tc and tc.valid then
        local orphaned
        if active_cv_name == nil then
          orphaned = not is_combinator_wired_to_live_cv(tc, cv_valves)
        else
          local in_conn = tc.get_wire_connector(defines.wire_connector_id.combinator_input_green, false)
          orphaned = (not in_conn) or (not in_conn.valid) or (in_conn.connection_count == 0)
        end
        if orphaned then
          tc.destroy()
          removed = removed + 1
        end
      end
    end
  end
  return removed
end

---@param entity LuaEntity?
---@return CFH.PumpStateSnapshot?
function M.snapshot_pump_state(entity)
  if not (entity and entity.valid) then return nil end
  local is_gh = M.is_ghost(entity)
  local uid = (not is_gh) and entity.unit_number or nil
  local snap = {
    fluid_filter = nil,
    has_cb = false,
    circuit_enable_disable = nil,
    circuit_condition = nil,
    connect_to_logistic_network = nil,
    logistic_condition = nil,
    set_filter = nil,
    wires = nil,
    was_one_way = uid and storage.cv_pump_was_one_way and storage.cv_pump_was_one_way[uid] or nil,
    cycle_steps = uid and storage.cv_pump_cycle_steps and storage.cv_pump_cycle_steps[uid] or nil,
  }

  if entity.fluids_count and entity.fluids_count >= 1 then
    local ok_f, ff = pcall(entity.get_fluid_filter, 1)
    if ok_f and ff and ff.name then
      snap.fluid_filter = ff.name
    end
  end

  local cb = entity.get_control_behavior()
  if cb and cb.valid then
    ---@cast cb LuaPumpControlBehavior
    snap.has_cb = true
    snap.circuit_enable_disable = cb.circuit_enable_disable
    snap.circuit_condition = cb.circuit_condition and util.table.deepcopy(cb.circuit_condition) or nil
    snap.connect_to_logistic_network = cb.connect_to_logistic_network
    snap.logistic_condition = cb.logistic_condition and util.table.deepcopy(cb.logistic_condition) or nil
    snap.set_filter = cb.set_filter
  end

  for _, cid in ipairs({ defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green }) do
    local conn = entity.get_wire_connector(cid, false)
    if conn and conn.valid then
      for _, wc in ipairs(conn.connections or {}) do
        local tgt = wc.target
        local owner = tgt and tgt.valid and tgt.owner
        if owner and owner.valid
          and owner.name ~= "valves-tiny-combinator-input"
          and owner.name ~= "valves-tiny-combinator-output" then
          snap.wires = snap.wires or {}
          snap.wires[#snap.wires + 1] = {
            cid = cid,
            target_entity = owner,
            target_cid = tgt.wire_connector_id,
            origin = wc.origin,
          }
        end
      end
    end
  end

  return snap
end

---@param entity LuaEntity?
---@param snap? CFH.PumpStateSnapshot
---@param opts? { restore_cb?: boolean, restore_cv_tracking?: boolean, preset_cond?: CircuitConditionDefinition }
function M.restore_pump_state(entity, snap, opts)
  if not (entity and entity.valid and snap) then return end
  opts = opts or {}
  local restore_cb = (opts.restore_cb ~= false)
  local restore_cv_tracking = (opts.restore_cv_tracking == true)
  local preset_cond = opts.preset_cond

  if snap.fluid_filter and entity.fluids_count and entity.fluids_count >= 1 then
    pcall(entity.set_fluid_filter, 1, snap.fluid_filter)
  end

  if preset_cond ~= nil then
    local cb = entity.get_or_create_control_behavior()
    if cb then
      ---@cast cb LuaPumpControlBehavior
      cb.circuit_enable_disable = true
      cb.circuit_condition = util.table.deepcopy(preset_cond)
      if snap.connect_to_logistic_network ~= nil then
        cb.connect_to_logistic_network = snap.connect_to_logistic_network
      end
      if snap.logistic_condition ~= nil then
        cb.logistic_condition = util.table.deepcopy(snap.logistic_condition)
      end
      if snap.set_filter ~= nil then
        cb.set_filter = snap.set_filter
      end
    end
  elseif restore_cb and snap.has_cb then
    local cb = entity.get_or_create_control_behavior()
    if cb then
      ---@cast cb LuaPumpControlBehavior
      if snap.circuit_enable_disable ~= nil then
        cb.circuit_enable_disable = snap.circuit_enable_disable
      end
      if snap.circuit_condition ~= nil then
        cb.circuit_condition = util.table.deepcopy(snap.circuit_condition)
      end
      if snap.connect_to_logistic_network ~= nil then
        cb.connect_to_logistic_network = snap.connect_to_logistic_network
      end
      if snap.logistic_condition ~= nil then
        cb.logistic_condition = util.table.deepcopy(snap.logistic_condition)
      end
      if snap.set_filter ~= nil then
        cb.set_filter = snap.set_filter
      end
    end
  elseif snap.connect_to_logistic_network or snap.logistic_condition or snap.set_filter then
    local cb = entity.get_or_create_control_behavior()
    if cb then
      ---@cast cb LuaPumpControlBehavior
      if snap.connect_to_logistic_network ~= nil then
        cb.connect_to_logistic_network = snap.connect_to_logistic_network
      end
      if snap.logistic_condition ~= nil then
        cb.logistic_condition = util.table.deepcopy(snap.logistic_condition)
      end
      if snap.set_filter ~= nil then
        cb.set_filter = snap.set_filter
      end
    end
  end

  if snap.wires then
    for _, w in ipairs(snap.wires) do
      if w.target_entity and w.target_entity.valid then
        local dst_conn = entity.get_wire_connector(w.cid, true)
        local tgt_conn = w.target_entity.get_wire_connector(w.target_cid, false)
        if dst_conn and dst_conn.valid and tgt_conn and tgt_conn.valid then
          pcall(dst_conn.connect_to, tgt_conn, false, w.origin or defines.wire_origin.player)
        end
      end
    end
  end

  if restore_cv_tracking and entity.unit_number then
    if snap.was_one_way then
      storage.cv_pump_was_one_way = storage.cv_pump_was_one_way or {}
      storage.cv_pump_was_one_way[entity.unit_number] = true
    end
    if snap.cycle_steps then
      storage.cv_pump_cycle_steps = storage.cv_pump_cycle_steps or {}
      storage.cv_pump_cycle_steps[entity.unit_number] = snap.cycle_steps
    end
  end
end

---@param entity LuaEntity?
function M.sync_cv_pump_one_way_state(entity)
  if not (entity and entity.valid) then return end
  local ename = M.effective_name(entity)
  if not shared.CV_TO_PUMP[ename] or not entity.unit_number then return end
  local cb = entity.get_control_behavior()
  ---@cast cb LuaPumpControlBehavior?
  local cond = cb and cb.circuit_condition
  storage.cv_pump_was_one_way = storage.cv_pump_was_one_way or {}
  if cond and cond.comparator == ">"
    and cond.first_signal and cond.first_signal.name == "signal-I"
    and cond.second_signal and cond.second_signal.name == "signal-O" then
    storage.cv_pump_was_one_way[entity.unit_number] = true
  else
    storage.cv_pump_was_one_way[entity.unit_number] = nil
  end
end

---@param entity LuaEntity?
---@param target_name string
---@param player? LuaPlayer
---@param preset_cond? CircuitConditionDefinition
---@param opts? { preserve_cb?: boolean }
---@return LuaEntity?
local function swap_ug_pump_variant(entity, target_name, player, preset_cond, opts)
  if not (entity and entity.valid and prototypes.entity[target_name]) then return entity end
  local surface = entity.surface
  local pos = { x = entity.position.x, y = entity.position.y }
  local dir = entity.direction
  local force = entity.force
  local qual = entity.quality
  local orig_name = M.effective_name(entity)
  local last_user = entity.last_user
  local is_gh = M.is_ghost(entity)
  local preserve_cb = opts and opts.preserve_cb

  local snap = M.snapshot_pump_state(entity)

  if is_gh then
    local gh_player = as_real_player(last_user)
    entity.destroy({ raise_destroy = true })
    local created = surface.create_entity({
      name = "entity-ghost",
      inner_name = target_name,
      position = pos,
      direction = dir,
      force = force,
      quality = qual,
      player = gh_player,
      raise_built = true,
      create_build_effect_smoke = false,
    })
    if not (created and created.valid) then
      local restored = surface.create_entity({
        name = "entity-ghost",
        inner_name = orig_name,
        position = pos,
        direction = dir,
        force = force,
        quality = qual,
        player = gh_player,
        raise_built = false,
        create_build_effect_smoke = false,
      })
      if restored and restored.valid then
        M.restore_pump_state(restored, snap, { restore_cb = true, restore_cv_tracking = false })
      end
      return nil
    end
    M.restore_pump_state(created, snap, {
      preset_cond = preset_cond,
      restore_cb = (preserve_cb == true),
      restore_cv_tracking = false,
    })
    if preset_cond or preserve_cb then
      M.sync_cv_pump_one_way_state(created)
    end
    return created
  end

  local old_uid = entity.unit_number
  M.cleanup_entity_state(old_uid)
  local health_ratio = M.get_health_ratio(entity)
  local fluid_snap = state_snapshot.snapshot_entity_fluids(entity)
  entity.destroy({ raise_destroy = true })

  local created_player = as_real_player(player) or as_real_player(last_user)

  if not target_name then return nil end
  local created = surface.create_entity({
    name = target_name,
    position = pos,
    direction = dir,
    force = force,
    quality = qual,
    player = created_player,
    raise_built = true,
    create_build_effect_smoke = false,
  })
  if not (created and created.valid) then
    local restored = orig_name and surface.create_entity({
      name = orig_name,
      position = pos,
      direction = dir,
      force = force,
      quality = qual,
      player = created_player,
      raise_built = false,
      create_build_effect_smoke = false,
    })
    if restored and restored.valid then
      if last_user and last_user.valid then
        restored.last_user = last_user
      end
      M.set_health_ratio(restored, health_ratio)
      state_snapshot.restore_entity_fluids(restored, fluid_snap)
      M.restore_pump_state(restored, snap, { restore_cb = true, restore_cv_tracking = true })
      M.sync_cv_pump_gauges(restored)
      M.sync_overlays(restored)
    end
    return nil
  end
  if last_user and last_user.valid then
    created.last_user = last_user
  end
  M.set_health_ratio(created, health_ratio)
  state_snapshot.restore_entity_fluids(created, fluid_snap)
  M.restore_pump_state(created, snap, {
    preset_cond = preset_cond,
    restore_cb = (preserve_cb == true),
    restore_cv_tracking = (preserve_cb == true),
  })
  if preset_cond or preserve_cb then
    M.sync_cv_pump_one_way_state(created)
  end
  M.cleanup_mismatched_pump_gauges_at(surface, pos, target_name)
  M.sync_cv_pump_gauges(created)
  M.sync_overlays(created)
  return created
end

---@param fc_ent LuaEntity?
---@param fcs CFH.FlowControlSpec
---@param target_name string
---@param player? LuaPlayer
---@return LuaEntity?, boolean
local function swap_fc_category_variant(fc_ent, fcs, target_name, player)
  if not (fc_ent and fc_ent.valid and prototypes.entity[target_name]) then
    return fc_ent, false
  end
  if M.effective_name(fc_ent) == target_name then
    return fc_ent, false
  end
  if fcs.kind == "pump" and (M.is_ghost(fc_ent) or fcs.is_cv) then
    local created = swap_ug_pump_variant(fc_ent, target_name, player, nil, { preserve_cb = true })
    if created and created.valid then
      return created, true
    end
    return nil, false
  end

  local surface = fc_ent.surface
  if not (surface and surface.valid) then return fc_ent, false end
  local pos = { x = fc_ent.position.x, y = fc_ent.position.y }
  local dir = fc_ent.direction
  local force = fc_ent.force
  local qual = fc_ent.quality
  local last_user = fc_ent.last_user
  local is_gh = M.is_ghost(fc_ent)
  local health_ratio = M.get_health_ratio(fc_ent)

  if is_gh then
    local gh_player = as_real_player(player) or as_real_player(last_user)
    fc_ent.destroy()
    local created = surface.create_entity({
      name = "entity-ghost",
      inner_name = target_name,
      position = pos,
      direction = dir,
      force = force,
      quality = qual,
      player = gh_player,
      raise_built = false,
      create_build_effect_smoke = false,
    })
    return created, (created ~= nil and created.valid)
  end

  local saved_threshold = nil
  if fcs.kind == "valve" and (not is_gh) and fc_ent.type == "valve" and fc_ent.prototype.valve_mode ~= "one-way" then
    saved_threshold = fc_ent.valve_threshold_override
  end
  if fc_ent.unit_number then
    M.clear_overlays(fc_ent.unit_number)
  end
  if not target_name then return nil, false end
  local created = surface.create_entity({
    name = target_name,
    position = pos,
    direction = dir,
    force = force,
    quality = qual,
    fast_replace = true,
    spill = false,
    create_build_effect_smoke = false,
  })
  if not (created and created.valid) then
    return nil, false
  end
  if fc_ent.valid and fc_ent ~= created then
    fc_ent.destroy()
  end
  if saved_threshold ~= nil and created.type == "valve" and created.prototype.valve_mode ~= "one-way" then
    created.valve_threshold_override = saved_threshold
  end
  local real_lu = as_real_player(last_user)
  local real_pl = as_real_player(player)
  if real_lu then
    created.last_user = real_lu
  elseif real_pl then
    created.last_user = real_pl
  end
  M.set_health_ratio(created, health_ratio)
  M.sync_overlays(created)
  return created, true
end

---@param entity LuaEntity?
---@param world_dir defines.direction
---@param desired_cat string
---@param player? LuaPlayer
---@return LuaEntity?, boolean
function M.adapt_flow_control_side(entity, world_dir, desired_cat, player)
  if not (shared.ISOLATE_PIPE_TIERS and entity and entity.valid and desired_cat) then
    return entity, false
  end
  local ename = M.effective_name(entity)
  ---@type LuaEntity?
  local fc_ent = entity
  local ginfo = GAUGE_TO_CV_PUMP[ename]
  if ginfo then
    local surface = entity.surface
    if not (surface and surface.valid and prototypes.entity[ginfo.cv]) then return entity, false end
    fc_ent = surface.find_entity(ginfo.cv, entity.position)
    if not (fc_ent and fc_ent.valid) then return entity, false end
    ename = M.effective_name(fc_ent)
  end
  local fcs = shared.FLOW_CONTROL_SPEC[ename]
  if not (fcs and fcs.cross_tier and fc_ent) then
    return fc_ent, false
  end
  local side = (world_dir == fc_ent.direction) and "out" or ((world_dir == shared.opposite_dir(fc_ent.direction)) and "in" or nil)
  if not side then return fc_ent, false end
  if (side == "in" and fcs.in_cat == desired_cat) or (side == "out" and fcs.out_cat == desired_cat) then
    return fc_ent, false
  end
  if M.is_fc_side_connected(fc_ent, world_dir) then
    return fc_ent, false
  end
  local new_in = (side == "in") and desired_cat or fcs.in_cat
  local new_out = (side == "out") and desired_cat or fcs.out_cat
  local target_name = shared.flow_control_variant_name(fcs.base_name, new_in, new_out, fcs.is_cv)
  return swap_fc_category_variant(fc_ent, fcs, target_name, player)
end

---@param entity LuaEntity?
---@param player? LuaPlayer
---@return boolean
function M.adapt_facing_flow_controls(entity, player)
  if not (shared.ISOLATE_PIPE_TIERS and entity and entity.valid) then return false end
  local ename = M.effective_name(entity)
  if shared.is_transient_entity(ename) or shared.FLOW_CONTROL_SPEC[ename] or GAUGE_TO_CV_PUMP[ename] then
    return false
  end
  ensure_proto_cache()
  local ports = PROTO_UG_PORTS_ALL[ename]
  if not ports then return false end
  local surface = entity.surface
  if not (surface and surface.valid) then return false end
  local is_gh = M.is_ghost(entity)
  local self_fluid = M.get_entity_fluid_id(entity)
  local steps = shared.dir_to_quarter_steps(entity.direction)
  local is_mirrored = (entity.mirroring == true)
  local any_adapted = false
  for i = 1, #ports do
    local pc = ports[i]
    local local_dir = is_mirrored and shared.flip_dir_h(pc.dir) or pc.dir
    local world_dir = (local_dir + steps * 4) % 16
    local cat = pc.cat or "default"
    local hit = M.scan_opposing_pipe(surface, entity.position, world_dir, pc.dist, true, cat, is_gh)
    if hit and hit.in_range and hit.needs_adapt and hit.entity and hit.entity.valid then
      if not M.check_fluid_conflict(self_fluid, hit.fluid_id) then
        local _, ok = M.adapt_flow_control_side(hit.entity, shared.opposite_dir(world_dir), cat, player)
        if ok then
          any_adapted = true
        end
      end
    end
  end
  return any_adapted
end

---@param entity LuaEntity?
---@param player? LuaPlayer
---@return LuaEntity?, boolean
function M.reconcile_flow_control_categories(entity, player)
  if not (shared.ISOLATE_PIPE_TIERS and entity and entity.valid) then
    return entity, false
  end
  local ename = M.effective_name(entity)
  local fcs = shared.FLOW_CONTROL_SPEC[ename]
  if not (fcs and fcs.cross_tier) then
    return entity, false
  end
  local surface = entity.surface
  if not (surface and surface.valid) then return entity, false end
  local is_gh = M.is_ghost(entity)
  local out_dir = entity.direction
  local in_dir = shared.opposite_dir(out_dir)

  local new_in = fcs.in_cat
  if not M.is_fc_side_connected(entity, in_dir) then
    local in_hit = M.scan_opposing_pipe(surface, entity.position, in_dir, fcs.distance, true, nil, is_gh)
    if in_hit and in_hit.in_range and in_hit.has_port and in_hit.cat then
      new_in = in_hit.cat
    end
  end
  local new_out = fcs.out_cat
  if not M.is_fc_side_connected(entity, out_dir) then
    local out_hit = M.scan_opposing_pipe(surface, entity.position, out_dir, fcs.distance, true, nil, is_gh)
    if out_hit and out_hit.in_range and out_hit.has_port and out_hit.cat then
      new_out = out_hit.cat
    end
  end
  local target_name = shared.flow_control_variant_name(fcs.base_name, new_in, new_out, fcs.is_cv)
  return swap_fc_category_variant(entity, fcs, target_name, player)
end

function M.reconcile_all_flow_controls()
  if not (shared.ISOLATE_PIPE_TIERS and game) then return 0 end
  local names = {}
  for ename, spec in pairs(shared.FLOW_CONTROL_SPEC) do
    if spec.cross_tier and prototypes.entity[ename] then
      names[#names + 1] = ename
    end
  end
  if #names == 0 then return 0 end
  local adapted = 0
  for _, surf in pairs(game.surfaces) do
    if surf and surf.valid then
      for _, ent in ipairs(surf.find_entities_filtered({ name = names })) do
        if ent.valid then
          local _, changed = M.reconcile_flow_control_categories(ent, nil)
          if changed then adapted = adapted + 1 end
        end
      end
      for _, gh in ipairs(surf.find_entities_filtered({ ghost_name = names })) do
        if gh.valid then
          local _, changed = M.reconcile_flow_control_categories(gh, nil)
          if changed then adapted = adapted + 1 end
        end
      end
    end
  end
  return adapted
end

-- Cycle underground pumps cleanly through 4 states when `configurable-valves` is active:
-- plain "just pump" -> state 1 -> state 2 -> state 3 -> plain "just pump"
-- (or fallback via `was_one_way` for pre-existing / blueprint `-cv` pumps).
---@param entity LuaEntity?
---@param player? LuaPlayer
---@return LuaEntity?, boolean
function M.toggle_pump_cv_mode(entity, player)
  if not (entity and entity.valid) then return nil, false end
  local ename = M.effective_name(entity)

  local cv_target = shared.PUMP_TO_CV[ename]
  if cv_target then
    local created = swap_ug_pump_variant(entity, cv_target, player, nil)
    if created and created.valid then
      M.sync_cv_pump_gauges(created)
      if created.unit_number then
        storage.cv_pump_cycle_steps = storage.cv_pump_cycle_steps or {}
        storage.cv_pump_cycle_steps[created.unit_number] = 1
      end
      if player and player.valid then
        player.selected = created
      end
    end
    return created, true
  end

  local plain_target = shared.CV_TO_PUMP[ename]
  if plain_target then
    storage.cv_pump_was_one_way = storage.cv_pump_was_one_way or {}
    storage.cv_pump_cycle_steps = storage.cv_pump_cycle_steps or {}
    local uid = entity.unit_number
    local steps = uid and storage.cv_pump_cycle_steps[uid] or nil
    if steps and uid then
      if steps >= 3 then
        storage.cv_pump_cycle_steps[uid] = nil
        storage.cv_pump_was_one_way[uid] = nil
        local created = swap_ug_pump_variant(entity, plain_target, player, nil)
        if player and player.valid and created and created.valid then
          player.selected = created
        end
        return created, true
      end
      storage.cv_pump_cycle_steps[uid] = steps + 1
      M.sync_cv_pump_one_way_state(entity)
      return entity, false
    end

    local was_one_way = uid and storage.cv_pump_was_one_way[uid]
    if was_one_way and uid then
      storage.cv_pump_was_one_way[uid] = nil
      local created = swap_ug_pump_variant(entity, plain_target, player, nil)
      if player and player.valid and created and created.valid then
        player.selected = created
      end
      return created, true
    end
    M.sync_cv_pump_one_way_state(entity)
    return entity, false
  end

  return entity, false
end

---@param src LuaEntity?
---@param dst LuaEntity?
---@param player? LuaPlayer
---@return boolean
function M.handle_pump_settings_paste(src, dst, player)
  if not (src and src.valid and dst and dst.valid) then return false end
  local sname = M.effective_name(src)
  local dname = M.effective_name(dst)
  if not (shared.PUMP_NAMES[sname] and shared.PUMP_NAMES[dname]) then
    return false
  end

  local src_is_cv = (shared.CV_TO_PUMP[sname] ~= nil)
  local dst_is_cv = (shared.CV_TO_PUMP[dname] ~= nil)
  local src_cb = src.get_control_behavior()
  ---@cast src_cb LuaPumpControlBehavior?
  local src_cond = (src_is_cv and src_cb and src_cb.circuit_condition) and src_cb.circuit_condition or nil

  if src_is_cv and (not dst_is_cv) then
    local cv_target = shared.PUMP_TO_CV[dname]
    if cv_target then
      swap_ug_pump_variant(dst, cv_target, player, src_cond)
    end
    return true
  elseif (not src_is_cv) and dst_is_cv then
    local plain_target = shared.CV_TO_PUMP[dname]
    if plain_target then
      swap_ug_pump_variant(dst, plain_target, player, nil)
    end
    return true
  elseif src_is_cv and dst_is_cv then
    M.sync_cv_pump_one_way_state(dst)
    return true
  end
  return true
end

function M.cleanup_legacy_pump_gauges()
  if not game then return 0 end
  local plain_pumps = {}
  local gauge_candidates = {
    "valves-tiny-combinator-input",
    "valves-tiny-combinator-output",
  }
  for pname, spec in pairs(shared.PUMP_NAMES) do
    if (not spec.is_cv) and prototypes.entity[pname] then
      table.insert(plain_pumps, pname)
    end
  end
  for _, gname in ipairs(ALL_CFH_GAUGE_NAMES) do
    table.insert(gauge_candidates, gname)
  end
  if #plain_pumps == 0 then return 0 end

  local stale_parts = {}
  for _, n in ipairs(gauge_candidates) do
    if prototypes.entity[n] then
      table.insert(stale_parts, n)
    end
  end
  if #stale_parts == 0 then return 0 end

  local removed = 0
  local cv_valves = get_cv_valves_registry()
  for _, surf in pairs(game.surfaces) do
    if surf and surf.valid then
      for _, p in ipairs(surf.find_entities_filtered({ name = plain_pumps })) do
        if p.valid and p.type ~= "entity-ghost" then
          for _, sp_name in ipairs(stale_parts) do
            local is_tc = (sp_name == "valves-tiny-combinator-input" or sp_name == "valves-tiny-combinator-output")
            for _, st in ipairs(surf.find_entities_filtered({ name = sp_name, position = p.position })) do
              if st and st.valid and ((not is_tc) or (not is_combinator_wired_to_live_cv(st, cv_valves))) then
                st.destroy()
                removed = removed + 1
              end
            end
          end
        end
      end
    end
  end
  return removed
end

---@param entity LuaEntity?
---@param player? LuaPlayer
---@param replaced_fc? CFH.ReplacedFlowControl
---@return LuaEntity?, boolean
function M.replace_flow_control_auto(entity, player, replaced_fc)
  if not (entity and entity.valid) then return nil, false end
  local fc = shared.FLOW_CONTROL_AUTO_TO_REAL[M.effective_name(entity)]
  if not fc then return entity, false end

  local surface = entity.surface
  if not (surface and surface.valid) then return entity, false end
  local pos = { x = entity.position.x, y = entity.position.y }
  local dir = entity.direction
  local force = entity.force
  local qual = entity.quality
  local last_user = entity.last_user
  local is_gh = M.is_ghost(entity)
  local health_ratio = M.get_health_ratio(entity)

  local orig_name = M.effective_name(entity)
  local target_name = fc.real
  local target_dir = dir
  local is_cv_revive = false
  local has_ghost_replaced = false
  local has_real_replaced = false
  if replaced_fc and replaced_fc.ghost_name then
    if shared.flow_control_base_name(replaced_fc.ghost_name) == fc.real then
      target_name = replaced_fc.ghost_name
      target_dir = replaced_fc.dir or dir
      is_cv_revive = (shared.CV_TO_PUMP[target_name] ~= nil)
      has_ghost_replaced = true
    end
  elseif replaced_fc and replaced_fc.is_ghost == false and replaced_fc.real_name and replaced_fc.kind == fc.kind then
    has_real_replaced = true
    is_cv_revive = (replaced_fc.is_cv == true) and (prototypes.entity[fc.real .. "-cv"] ~= nil)
  end

  if not has_ghost_replaced then
    local expected_cat = (not fc.cross_tier) and shared.tier_connection_category(fc.tier) or nil
    local out_hit = M.scan_opposing_pipe(surface, pos, target_dir, fc.distance, true, expected_cat, is_gh)
    local in_hit  = M.scan_opposing_pipe(surface, pos, shared.opposite_dir(target_dir), fc.distance, true, expected_cat, is_gh)
    if (not is_gh)
      and out_hit and out_hit.in_range and out_hit.has_port
      and in_hit and in_hit.in_range and in_hit.has_port
      and M.check_fluid_conflict(out_hit.fluid_id, in_hit.fluid_id) then
      entity.destroy()
      if player and player.valid then
        if not M.player_has_free_build(player) then
          M.adjust_player_item(player, fc.real, 1, qual)
        end
        if player.create_local_flying_text then
          player.create_local_flying_text({
            text = { "cfh.cannot-mix-fluids" },
            position = { pos.x, pos.y - 0.6 },
            color = { r = 1, g = 0.35, b = 0.3 },
          })
        end
      end
      return nil, true
    end
    if shared.ISOLATE_PIPE_TIERS and fc.cross_tier then
      local home_cat = shared.tier_connection_category(fc.tier)
      local fallback_in = (has_real_replaced and replaced_fc and target_dir == replaced_fc.dir and replaced_fc.in_cat) or home_cat
      local fallback_out = (has_real_replaced and replaced_fc and target_dir == replaced_fc.dir and replaced_fc.out_cat) or home_cat
      local in_cat = (in_hit and in_hit.in_range and in_hit.has_port and in_hit.cat) or fallback_in
      local out_cat = (out_hit and out_hit.in_range and out_hit.has_port and out_hit.cat) or fallback_out
      target_name = shared.flow_control_variant_name(fc.real, in_cat, out_cat, is_cv_revive)
    elseif is_cv_revive then
      target_name = fc.real .. "-cv"
    end
  end

  local real_player = as_real_player(player)
  local undo_stack, stale_action_idx, undo_idx = state_snapshot.find_stale_undo_action(real_player, surface, orig_name, pos)

  local gh_player = real_player or as_real_player(last_user)

  if is_gh then
    entity.destroy()
    local created = surface.create_entity({
      name = "entity-ghost",
      inner_name = target_name,
      position = pos,
      direction = target_dir,
      force = force,
      quality = qual,
      player = (undo_idx ~= nil) and real_player or gh_player,
      undo_index = undo_idx,
      raise_built = false,
      create_build_effect_smoke = false,
    })
    if not (created and created.valid) then
      surface.create_entity({
        name = "entity-ghost",
        inner_name = orig_name,
        position = pos,
        direction = dir,
        force = force,
        quality = qual,
        player = gh_player,
        raise_built = false,
        create_build_effect_smoke = false,
      })
      return nil, false
    end
    state_snapshot.remove_stale_undo_action(undo_stack, stale_action_idx)
    return created, true
  end

  local fluid_snap = state_snapshot.snapshot_entity_fluids(entity)
  M.cleanup_mismatched_pump_gauges_at(surface, pos, nil)
  entity.destroy()

  if not target_name then return nil, false end
  local should_raise_built = is_cv_revive or (fc.kind == "valve" and script.active_mods["valves-lib"] ~= nil)
  local created = surface.create_entity({
    name = target_name,
    position = pos,
    direction = target_dir,
    force = force,
    quality = qual,
    player = (undo_idx ~= nil) and real_player or gh_player,
    undo_index = undo_idx,
    create_build_effect_smoke = false,
    raise_built = should_raise_built,
  })
  if not (created and created.valid) then
    if player and player.valid and not M.player_has_free_build(player) then
      M.adjust_player_item(player, fc.real, 1, qual)
    end
    return nil, false
  end
  state_snapshot.remove_stale_undo_action(undo_stack, stale_action_idx)
  local real_lu = as_real_player(last_user)
  if real_lu then
    created.last_user = real_lu
  elseif real_player then
    created.last_user = real_player
  end
  state_snapshot.restore_entity_fluids(created, fluid_snap)
  M.set_health_ratio(created, health_ratio)
  if replaced_fc and replaced_fc.pump_state then
    M.restore_pump_state(created, replaced_fc.pump_state, {
      restore_cb = true,
      restore_cv_tracking = is_cv_revive,
    })
  end
  if replaced_fc and replaced_fc.valve_threshold_override ~= nil
    and created.type == "valve" and created.prototype.valve_mode ~= "one-way" then
    created.valve_threshold_override = replaced_fc.valve_threshold_override
  end
  if is_cv_revive then
    M.sync_cv_pump_gauges(created)
    M.sync_cv_pump_one_way_state(created)
  end
  M.sync_overlays(created)
  if has_ghost_replaced and shared.ISOLATE_PIPE_TIERS and fc.cross_tier then
    local reconciled = M.reconcile_flow_control_categories(created, player)
    if reconciled and reconciled.valid then
      created = reconciled
    end
  end
  return created, true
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

---@param entity LuaEntity?
---@param player? LuaPlayer
---@return LuaEntity?, boolean
function M.replace_ug_pipe_auto(entity, player)
  if not (entity and entity.valid) then return nil, false end
  local orig_name = M.effective_name(entity)
  local real_name = shared.ptg_real_name(orig_name)
  if not real_name or not (prototypes and prototypes.entity and prototypes.entity[real_name]) then
    return entity, false
  end
  local surface = entity.surface
  if not (surface and surface.valid) then return entity, false end

  local pos = { x = entity.position.x, y = entity.position.y }
  local dir = entity.direction
  local old_mirror = entity.mirroring
  local force = entity.force
  local qual = entity.quality
  local last_user = entity.last_user
  local is_gh = M.is_ghost(entity)
  local health_ratio = M.get_health_ratio(entity)

  local real_player = as_real_player(player)
  local undo_stack, stale_action_idx, undo_idx = state_snapshot.find_stale_undo_action(real_player, surface, orig_name, pos)

  local gh_player = real_player or as_real_player(last_user)

  if is_gh then
    entity.destroy()
    local created = surface.create_entity({
      name = "entity-ghost",
      inner_name = real_name,
      position = pos,
      direction = dir,
      force = force,
      quality = qual,
      player = (undo_idx ~= nil) and real_player or gh_player,
      undo_index = undo_idx,
      raise_built = false,
      create_build_effect_smoke = false,
    })
    if not (created and created.valid) then
      surface.create_entity({
        name = "entity-ghost",
        inner_name = orig_name,
        position = pos,
        direction = dir,
        force = force,
        quality = qual,
        player = gh_player,
        raise_built = false,
        create_build_effect_smoke = false,
      })
      return nil, false
    end
    if old_mirror then
      created.mirroring = old_mirror
    end
    state_snapshot.remove_stale_undo_action(undo_stack, stale_action_idx)
    return created, true
  end

  local fluid_snap = state_snapshot.snapshot_entity_fluids(entity)
  local wire_cb_snap = state_snapshot.snapshot_entity_wires_and_cb(entity)

  entity.destroy()

  local created = surface.create_entity({
    name = real_name,
    position = pos,
    direction = dir,
    force = force,
    quality = qual,
    player = (undo_idx ~= nil) and real_player or gh_player,
    undo_index = undo_idx,
    create_build_effect_smoke = false,
    raise_built = false,
  })
  if not (created and created.valid) then
    if player and player.valid and not M.player_has_free_build(player) then
      local proto = prototypes.entity[real_name]
      local it = proto and proto.items_to_place_this and proto.items_to_place_this[1] or nil
      if it and it.name then
        M.adjust_player_item(player, it.name, it.count or 1, qual)
      end
    end
    return nil, false
  end
  state_snapshot.remove_stale_undo_action(undo_stack, stale_action_idx)
  local real_lu = as_real_player(last_user)
  if real_lu then
    created.last_user = real_lu
  elseif real_player then
    created.last_user = real_player
  end
  if old_mirror then
    created.mirroring = old_mirror
  end
  state_snapshot.restore_entity_fluids(created, fluid_snap)
  M.set_health_ratio(created, health_ratio)
  state_snapshot.restore_entity_wires_and_cb(created, wire_cb_snap)
  return created, true
end

function M.cleanup_orphaned_auto_entities()
  if not game then return 0 end
  local auto_names = {}
  for _, t in ipairs(shared.TIERS) do
    local gtu_auto = shared.auto_name(t.id, "gtu")
    if prototypes.entity[gtu_auto] then
      table.insert(auto_names, gtu_auto)
    end
    local utu_auto = shared.auto_name(t.id, "utu")
    if prototypes.entity[utu_auto] then
      table.insert(auto_names, utu_auto)
    end
  end
  local fc_auto_names = {}
  for auto_name, _ in pairs(shared.FLOW_CONTROL_AUTO_TO_REAL) do
    if prototypes.entity[auto_name] then
      table.insert(fc_auto_names, auto_name)
    end
  end
  local ptg_auto_names = {}
  if prototypes and prototypes.entity then
    for ename, _ in pairs(prototypes.entity) do
      if shared.ptg_real_name(ename) ~= nil then
        table.insert(ptg_auto_names, ename)
      end
    end
  end

  local removed = 0
  for _, surf in pairs(game.surfaces) do
    if surf and surf.valid then
      if #auto_names > 0 then
        for _, ae in ipairs(surf.find_entities_filtered({ name = auto_names })) do
          if ae.valid and ae.type ~= "entity-ghost" then
            local area = {
              { ae.position.x - 0.35, ae.position.y - 0.35 },
              { ae.position.x + 0.35, ae.position.y + 0.35 },
            }
            local has_real_variant = false
            for _, other in ipairs(surf.find_entities_filtered({ area = area })) do
              if other.valid and other ~= ae and other.type ~= "entity-ghost" then
                local oinfo = shared.parse_entity_name(other.name)
                if oinfo and not oinfo.is_auto and not oinfo.is_preview then
                  has_real_variant = true
                  break
                end
              end
            end
            if has_real_variant then
              ae.destroy()
              removed = removed + 1
            end
          end
        end
      end

      if #fc_auto_names > 0 then
        for _, ae in ipairs(surf.find_entities_filtered({ name = fc_auto_names })) do
          if ae.valid and ae.type ~= "entity-ghost" then
            local fc = shared.FLOW_CONTROL_AUTO_TO_REAL[ae.name]
            local area = {
              { ae.position.x - 0.35, ae.position.y - 0.35 },
              { ae.position.x + 0.35, ae.position.y + 0.35 },
            }
            local has_real = false
            for _, other in ipairs(surf.find_entities_filtered({ area = area })) do
              if other.valid and other ~= ae and other.type ~= "entity-ghost" and shared.flow_control_base_name(other.name) == fc.real then
                has_real = true
                break
              end
            end
            if has_real then
              ae.destroy()
              removed = removed + 1
            else
              M.replace_flow_control_auto(ae, nil)
              removed = removed + 1
            end
          end
        end
      end

      if #ptg_auto_names > 0 then
        for _, ae in ipairs(surf.find_entities_filtered({ name = ptg_auto_names })) do
          if ae.valid and ae.type ~= "entity-ghost" then
            M.replace_ug_pipe_auto(ae, nil)
            removed = removed + 1
          end
        end
      end

      for _, e in ipairs(surf.find_entities_filtered({ type = { "pipe-to-ground", "furnace", "entity-ghost" } })) do
        if e.valid then
          local info = shared.parse_entity_name(M.effective_name(e))
          if info and not info.is_auto and not info.is_preview
            and (e.mirroring or info.is_bp or shared.needs_gtu_icon_normalization(info, e.direction)) then
            M.normalize_connector(e)
          end
        end
      end
    end
  end
  return removed
end

return M
