-- Fluid inference, cached BFS, underground ray scanning, shadowing, and recent-placement tracking.
-- Depends only on shared and scripts.ports.

local shared = require("shared")
local ports = require("scripts.ports")

local M = {}

local D = defines.direction
local fluidbox_supports_normal_category = ports.fluidbox_supports_normal_category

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
  return math.floor(e.position.x * 2) .. ":" .. math.floor(e.position.y * 2) .. ":" .. ports.effective_name(e) .. "#" .. tostring(idx)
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

  local info = shared.parse_entity_name(ports.effective_name(entity))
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
      local wmask = ports.get_connector_world_mask(entity)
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


-- =========================================================================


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
    if e.valid and not shared.is_transient_entity(ports.effective_name(e)) then
      local ename = ports.effective_name(e)
      local info = shared.parse_entity_name(ename)
      if info and (not info.is_preview) and (not info.is_auto) then
        local peer_cat = shared.tier_connection_category(info.tier)
        if ((not expected_cat) or (peer_cat == expected_cat)) and (not (blocked_cats and blocked_cats[peer_cat])) then
          local wmask = use_planned and ports.get_planned_world_mask(e) or ports.get_connector_world_mask(e)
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
        local has_port, peer_reach, peer_cat, needs_adapt = ports.entity_has_underground_port(e, wanted_world_dir, expected_cat)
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
  local eff_reach = ports.max_clear_ug_distance(surface, origin, scan_dir, origin_reach, collision_layers)
  if eff_reach <= 0 then return nil end
  local wanted_peer_dir = shared.opposite_dir(scan_dir)
  local scan_bit = shared.dir_to_bit(scan_dir)
  local peer_bit = shared.dir_to_bit(wanted_peer_dir)
  local by_step = ports.collect_strip_entities_by_step(surface, ox, oy, vec, eff_reach, expected_cat)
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
        if e.valid and not shared.is_transient_entity(ports.effective_name(e)) then
          local info = shared.parse_entity_name(ports.effective_name(e))
          if info and (not info.is_preview) and (not info.is_auto) then
            local peer_cat = shared.tier_connection_category(info.tier)
            if (not expected_cat) or (peer_cat == expected_cat) then
              local wmask = use_planned and ports.get_planned_world_mask(e) or ports.get_connector_world_mask(e)
              if shared.has_bit(wmask, scan_bit) and not shared.has_bit(wmask, peer_bit) then
                if blocked_cats then
                  blocked_cats[peer_cat] = true
                else
                  return nil
                end
              end
            end
          else
            local same_dir_port, _, same_cat, same_needs_adapt = ports.entity_has_underground_port(e, scan_dir, expected_cat)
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
    if adj.valid and not shared.is_transient_entity(ports.effective_name(adj)) then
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
  if ports.is_ghost(entity) then return nil end

  local pw, pinfo, has_upgrade = ports.get_planned_world_mask(entity)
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
      local tk = ports.tile_key(surface_index, peer_entity.position)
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
  local max_back = ports.max_clear_ug_distance(surface, pos, back_dir, held_reach - 1, collision_layers)
  if max_back <= 0 then
    return false
  end

  local dir_bit = shared.dir_to_bit(axis_dir)
  local back_bit = shared.dir_to_bit(back_dir)
  local sidx = surface.index
  local by_step = ports.collect_strip_entities_by_step(surface, px, py, vec, max_back, expected_cat)

  for dist = 1, max_back do
    local ents = by_step[dist]
    local cx = px + vec.x * dist
    local cy = py + vec.y * dist
    if ents and not (ignore_tx ~= nil and math.floor(cx) == ignore_tx and math.floor(cy) == ignore_ty) then
      local c_rank = 0
      if recent_set then
        local tk = ports.tile_key(sidx, { x = cx, y = cy })
        c_rank = (tk and recent_set[tk]) or 0
      end
      for _, cand in ipairs(ents) do
        if cand.valid and not shared.is_transient_entity(ports.effective_name(cand)) then
          local cname = ports.effective_name(cand)
          local cinfo = shared.parse_entity_name(cname)
          if cinfo and (not cinfo.is_preview) and (not cinfo.is_auto) then
            if (not expected_cat) or (shared.tier_connection_category(cinfo.tier) == expected_cat) then
              local cwmask = ports.get_planned_world_mask(cand)
              local blocks_axis = shared.has_bit(cwmask, back_bit) or shared.has_bit(cwmask, dir_bit)
              local c_fluid = M.get_planned_fluid_id(cand, fluid_cache)
              local c_pref = M.fluid_preference_score(c_fluid, active_fluid)
              local c_reach = shared.tier_distance(cinfo.tier, cinfo.kind)
              if M.is_higher_priority_score(c_pref, c_rank, self_pref, self_rank) then
                local port_usable = not shared.has_bit(ports.get_connected_underground_mask(cand), dir_bit)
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
            local ug_mask, reaches = ports.get_underground_port_reaches(cand, expected_cat)
            if shared.has_bit(ug_mask, dir_bit) or shared.has_bit(ug_mask, back_bit) then
              if shared.has_bit(ug_mask, dir_bit) then
                local c_reach = reaches[axis_dir] or 0
                if dist < math.min(c_reach, held_reach) then
                  local c_fluid = M.get_entity_fluid_id(cand, false, fluid_cache)
                  local c_pref = M.fluid_preference_score(c_fluid, active_fluid)
                  if M.is_higher_priority_score(c_pref, c_rank, self_pref, self_rank) then
                    local port_usable = not shared.has_bit(ports.get_connected_underground_mask(cand), dir_bit)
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
  local tkey = ports.tile_key(surface.index, entity.position)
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
  local tkey = ports.tile_key(surface_index, pos)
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
  local eff_reach = ports.max_clear_ug_distance(surface, origin, scan_dir, origin_reach, collision_layers)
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

  local by_step = ports.collect_strip_entities_by_step(surface, ox, oy, vec, eff_reach, expected_cat)
  for step = 1, eff_reach do
    local ents = by_step[step]
    if ents then
      local p = { x = ox + vec.x * step, y = oy + vec.y * step }
      local recent_rank = 0
      if recent_set then
        local tk = ports.tile_key(sidx, p)
        recent_rank = (tk and recent_set[tk]) or 0
      end
      local stop_ray = false

      for _, e in ipairs(ents) do
        if e.valid and not shared.is_transient_entity(ports.effective_name(e)) then
          local ename = ports.effective_name(e)
          local info = shared.parse_entity_name(ename)

          if info and not info.is_preview then
            local peer_cat = shared.tier_connection_category(info.tier)
            if (not expected_cat) or (peer_cat == expected_cat) then
              local peer_reach = shared.tier_distance(info.tier, info.kind)
              local peer_wmask = ports.get_planned_world_mask(e)
              local has_opp = shared.has_bit(peer_wmask, opp_bit)
              local peer_fluid = M.get_planned_fluid_id(e, fluid_cache)
              local conflict = M.check_fluid_conflict(source_fluid, peer_fluid)

              if has_opp then
                stop_ray = true
                if (not conflict) and step <= math.min(origin_reach, peer_reach) then
                  local closer = M.scan_opposing_pipe(surface, p, opp_dir, peer_reach, true, expected_cat or peer_cat, true, false, fluid_cache, collision_layers)
                  local shadowed = closer and (not closer.needs_adapt) and closer.distance and closer.distance < step
                  local is_mid_span = (not shadowed) and shared.has_bit(ports.get_connected_underground_mask(e), opp_bit)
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
            local has_opp, peer_reach, _, needs_adapt = ports.entity_has_underground_port(e, opp_dir, expected_cat)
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
                local is_mid_span = (not shadowed) and shared.has_bit(ports.get_connected_underground_mask(e), opp_bit_noncfh)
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
              local has_same, _, _, same_needs_adapt = ports.entity_has_underground_port(e, scan_dir, expected_cat)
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


return M
