-- Directional underground guide manager for Compact Fluid Handling.
-- Spawns invisible exact-length single-direction "cfh-guide" dummy entities on nearby
-- compatible connectors and opposing underground pipes whenever a player holds a CFH
-- connector item/ghost, matching autoconnect clipping, recent-placement shadowing,
-- safe mid-span splitting, and cursor fluid context.

local shared = require("shared")
local core = require("scripts.core")

local M = {}

local D = defines.direction
local band = bit32.band
local bor = bit32.bor
local floor = math.floor
local min = math.min
local max = math.max
local abs = math.abs

local DIR_ORDER = shared.DIR_ORDER
local DIR_TO_BIT = shared.DIR_TO_BIT
local LOCAL_TO_WORLD = shared.LOCAL_TO_WORLD
local OPP_DIR = {
  [D.north] = D.south,
  [D.east]  = D.west,
  [D.south] = D.north,
  [D.west]  = D.east,
}
local SINGLE_BIT_MASK = { [1] = true, [2] = true, [4] = true, [8] = true }

local GRID_STRIDE = 4194304
local GRID_TX_OFF = 1048576
local GRID_STEP = {
  [D.north] = -GRID_STRIDE,
  [D.east]  = 1,
  [D.south] = GRID_STRIDE,
  [D.west]  = -1,
}

M.DEFAULT_SEARCH_RADIUS = 32
local DRAG_TIMEOUT_TICKS = 120

local function get_player_store(player_index)
  storage.guides = storage.guides or {}
  local g = storage.guides[player_index]
  if not g then
    g = { dummies = {}, dummy_map = nil, dummy_surface_index = nil, dummy_force_index = nil, anchor = nil }
    storage.guides[player_index] = g
  end
  return g
end

function M.clear(player_index)
  if not storage.guides then return end
  local g = storage.guides[player_index]
  if not g then return end

  if g.dummies then
    for _, d in ipairs(g.dummies) do
      if d and d.valid then
        d.destroy()
      end
    end
  end
  if g.crossing_renders then
    for _, ro in ipairs(g.crossing_renders) do
      if ro and ro.valid then
        ro.destroy()
      end
    end
    g.crossing_renders = nil
  end
  g.dummies = {}
  g.dummy_map = nil
  g.dummy_surface_index = nil
  g.dummy_force_index = nil
  g.anchor = nil
  g.last_search_rad = nil
  g.last_held_key = nil
  g.last_active_fluid = nil
  g.last_drag_key = nil
end

function M.clear_legacy_crossing_renders()
  if not storage.guides then return end
  for _, g in pairs(storage.guides) do
    if g and g.crossing_renders then
      for _, ro in ipairs(g.crossing_renders) do
        if ro and ro.valid then
          ro.destroy()
        end
      end
      g.crossing_renders = nil
    end
  end
end

function M.get_held_connector(player)
  if not (player and player.valid) then return nil end
  if player.is_cursor_blueprint() then return nil end

  local held_name = nil
  local stack = player.cursor_stack
  if stack and stack.valid and stack.valid_for_read then
    held_name = stack.name
  else
    local cg = player.cursor_ghost
    if cg then
      local raw = (type(cg) == "string") and cg or cg.name
      held_name = (type(raw) == "string") and raw or (raw and raw.name)
    end
  end

  local parsed = shared.parse_item_name(held_name)
  if parsed then
    return {
      tier = parsed.tier,
      kind = parsed.kind,
      reach = shared.tier_distance(parsed.tier, parsed.kind),
      category = shared.tier_connection_category(parsed.tier),
      parsed = parsed,
    }
  end

  local fc = held_name and shared.FLOW_CONTROL_ITEMS[held_name] or nil
  if fc then
    return {
      tier = fc.tier,
      kind = fc.kind,
      reach = fc.distance,
      category = shared.tier_connection_category(fc.tier),
      is_flow_control = true,
      parsed = nil,
    }
  end

  return nil
end

local function tile_recent_rank(recent_set, surface_index, pos)
  if not (recent_set and surface_index and pos) then return 0 end
  local tk = core.tile_key(surface_index, pos)
  return (tk and recent_set[tk]) or 0
end

local function is_fluid_entity_valid(candidate, exclude_entity)
  if not (candidate and candidate.valid and candidate ~= exclude_entity) then
    return false
  end
  local cname = core.effective_name(candidate)
  if not cname or shared.is_transient_entity(cname) then
    return false
  end
  local fc = candidate.fluids_count
  if fc and fc > 0 then
    return true, cname
  end
  if shared.parse_entity_name(cname) then
    return true, cname
  end
  return false
end

local function resolve_conflict_clip_limit(limit, dir, opp_dir, self_fluid, my_pref, my_rank, h_reach, dist, c_fluid, c_pref, c_rank, c_reach, best_perp_pref, best_perp_rank)
  if not core.check_fluid_conflict(self_fluid, c_fluid) then
    return limit
  end
  if best_perp_pref and (not core.is_higher_priority_score(c_pref, c_rank, best_perp_pref, best_perp_rank)) then
    return limit
  end
  local c_eff_reach = math.min(c_reach, h_reach)
  if core.is_higher_priority_score(my_pref, my_rank, c_pref, c_rank) then
    return limit
  elseif core.is_higher_priority_score(c_pref, c_rank, my_pref, my_rank) then
    return math.min(limit, dist - c_eff_reach - 1)
  end
  local opp_wins_tie = shared.DIR_ORDER_INDEX[opp_dir] < shared.DIR_ORDER_INDEX[dir]
  local half_cap = opp_wins_tie and math.floor(dist / 2) or math.floor((dist - 1) / 2)
  local win_cap = math.max(half_cap, dist - c_eff_reach - 1)
  return math.min(limit, win_cap)
end

-- Computes exact valid ray length along `dir` from `origin_pos`:
-- - Clipped before physical axis blockers and closer equal/higher-priority perpendicular connectors,
--   while passing through lower-priority perpendicular connectors.
-- - For auto cursors, also applies 1D Voronoi/priority clipping against opposing conflicting-fluid
--   peers up to `max_range + held_reach` so conflicting guide rays never overlap on ambiguous tiles.
function M.compute_ray_length(surface, origin_pos, dir, max_range, exclude_entity, expected_cat, self_rank, self_fluid, recent_set, active_fluid, held_reach, is_manual)
  local ox = origin_pos.x or origin_pos[1]
  local oy = origin_pos.y or origin_pos[2]
  local vec = shared.DIR_VECTOR[dir]
  if not (ox and oy and vec and surface and surface.valid) then return 0 end

  local h_reach = held_reach or max_range
  local manual = (is_manual == true)
  local my_pref = core.fluid_preference_score(self_fluid, active_fluid)
  local my_rank = self_rank or 0
  local opp_dir = shared.opposite_dir(dir)
  local dir_bit = shared.dir_to_bit(dir)
  local opp_bit = shared.dir_to_bit(opp_dir)
  local sidx = surface.index

  local limit = max_range
  local max_scan = manual and max_range or (max_range + h_reach)
  local best_perp_pref, best_perp_rank = nil, nil
  local fluid_cache = { by_uid = {}, by_seg = {} }
  local by_step = core.collect_strip_entities_by_step(surface, ox, oy, vec, max_scan, expected_cat)

  for dist = 1, max_scan do
    if limit <= 0 then
      return 0
    end
    if dist > limit + h_reach then
      break
    end

    local found = by_step[dist]
    if found then
      local p = { x = ox + vec.x * dist, y = oy + vec.y * dist }
      local c_rank = tile_recent_rank(recent_set, sidx, p)
      local stop_scan = false

      for _, candidate in ipairs(found) do
        local valid_fc, cname = is_fluid_entity_valid(candidate, exclude_entity)
        if valid_fc then
          local cparsed = shared.parse_entity_name(cname)
          if cparsed and (not cparsed.is_preview) and (not cparsed.is_auto) then
            if (not expected_cat) or (shared.tier_connection_category(cparsed.tier) == expected_cat) then
              local c_wmask = core.get_planned_world_mask(candidate)
              local has_opp = shared.has_bit(c_wmask, opp_bit)
              local has_same = shared.has_bit(c_wmask, dir_bit)
              local blocks_axis = has_opp or has_same

              if blocks_axis then
                limit = math.min(limit, dist - 1)
                stop_scan = true
              end

              if not manual then
                local c_fluid = core.get_entity_fluid_id(candidate, false, fluid_cache)
                local c_pref = core.fluid_preference_score(c_fluid, active_fluid)
                local c_reach = shared.tier_distance(cparsed.tier, cparsed.kind)
                local is_blocked_midspan = false
                if has_opp and shared.has_bit(core.get_connected_underground_mask(candidate), opp_bit) then
                  local cp = core.scan_opposing_pipe(surface, p, opp_dir, c_reach, true, expected_cat, true, false, fluid_cache)
                  is_blocked_midspan = not core.is_span_endpoint_split_eligible(c_rank, c_fluid, cp and cp.entity, cp and cp.fluid_id, sidx, recent_set, active_fluid)
                end

                if not is_blocked_midspan then
                  limit = resolve_conflict_clip_limit(limit, dir, opp_dir, self_fluid, my_pref, my_rank, h_reach, dist, c_fluid, c_pref, c_rank, c_reach, best_perp_pref, best_perp_rank)
                end

                if not blocks_axis then
                  if not core.is_higher_priority_score(my_pref, my_rank, c_pref, c_rank) then
                    limit = math.min(limit, dist - 1)
                  end
                  if (not best_perp_pref) or core.is_higher_priority_score(c_pref, c_rank, best_perp_pref, best_perp_rank) then
                    best_perp_pref = c_pref
                    best_perp_rank = c_rank
                  end
                end
              end
            end
          elseif not cparsed then
            local c_mask, c_reaches = core.get_underground_port_reaches(candidate, expected_cat)
            local has_opp = shared.has_bit(c_mask, opp_bit)
            local has_same = shared.has_bit(c_mask, dir_bit)
            if has_opp or has_same then
              local c_reach = c_reaches[opp_dir] or 0
              limit = math.min(limit, dist - 1)
              stop_scan = true
              if has_opp and (not manual) and c_reach > 0 then
                local c_fluid = core.get_entity_fluid_id(candidate, false, fluid_cache)
                local c_pref = core.fluid_preference_score(c_fluid, active_fluid)
                local is_blocked_midspan = false
                if shared.has_bit(core.get_connected_underground_mask(candidate), opp_bit) then
                  local cp = core.scan_opposing_pipe(surface, p, opp_dir, c_reach, true, expected_cat, true, false, fluid_cache)
                  is_blocked_midspan = not core.is_span_endpoint_split_eligible(c_rank, c_fluid, cp and cp.entity, cp and cp.fluid_id, sidx, recent_set, active_fluid)
                end
                if not is_blocked_midspan then
                  limit = resolve_conflict_clip_limit(limit, dir, opp_dir, self_fluid, my_pref, my_rank, h_reach, dist, c_fluid, c_pref, c_rank, c_reach, best_perp_pref, best_perp_rank)
                end
              end
            end
          end
        end
      end

      if stop_scan then
        break
      end
    end
  end

  return math.max(0, limit)
end

function M.build_dummy_specs(surface, center_pos, held, search_radius, exclude_entity, recent_set, active_fluid, drag_state, axis_filter)
  local specs = {}
  if not (surface and surface.valid and center_pos and held) then
    return specs
  end

  local is_flow_control = (held.is_flow_control == true)
  local is_manual = (held.parsed ~= nil and held.parsed.is_auto == false)
  local is_fixed_ports = is_manual or is_flow_control
  local cx = center_pos.x or center_pos[1]
  local cy = center_pos.y or center_pos[2]
  local h_reach = held.reach or 18
  local radius = search_radius or math.max(M.DEFAULT_SEARCH_RADIUS, h_reach + 6)
  local scan_margin = is_manual and (h_reach + 1) or (2 * h_reach + 1)
  local extent = radius + scan_margin
  local sidx = surface.index
  local held_cat = held.category

  local drag_filter_active = false
  local drag_axis_coord = nil
  local drag_trail = nil
  if drag_state and (not is_fixed_ports) and held.kind == "utu"
    and (not drag_state.parallel_bus)
    and drag_state.surface_index == surface.index
    and drag_state.tier == held.tier
    and drag_state.axis
    and drag_state.anchor_entity and drag_state.anchor_entity.valid
    and (not game or (game.tick - (drag_state.last_tick or 0)) <= DRAG_TIMEOUT_TICKS) then
    drag_filter_active = true
    drag_axis_coord = (drag_state.axis == "x") and math.floor(drag_state.anchor_pos.y) or math.floor(drag_state.anchor_pos.x)
    drag_trail = (drag_state.trail_entity and drag_state.trail_entity.valid) and drag_state.trail_entity or nil
  end

  local live_ents, ghost_ents
  if axis_filter then
    local ftx = axis_filter.tx
    local fty = axis_filter.ty
    local h_area = { { cx - extent, fty + 0.01 }, { cx + extent, fty + 0.99 } }
    local v_area = { { ftx + 0.01, cy - extent }, { ftx + 0.99, cy + extent } }
    local hl, hg = core.find_ug_entities_in_area_split(surface, h_area, held_cat)
    local vl, vg = core.find_ug_entities_in_area_split(surface, v_area, held_cat)
    local function merge_axis_lists(a, b)
      if #b == 0 then return a end
      if #a == 0 then return b end
      local seen = {}
      for i = 1, #a do
        local ae = a[i]
        if ae and ae.valid then
          seen[ae.unit_number or ae] = true
        end
      end
      for i = 1, #b do
        local be = b[i]
        if be and be.valid then
          local bk = be.unit_number or be
          if not seen[bk] then
            seen[bk] = true
            a[#a + 1] = be
          end
        end
      end
      return a
    end
    live_ents = merge_axis_lists(hl, vl)
    ghost_ents = merge_axis_lists(hg, vg)
  elseif drag_filter_active then
    local drag_area = (drag_state.axis == "x")
      and { { cx - extent, drag_axis_coord + 0.01 }, { cx + extent, drag_axis_coord + 0.99 } }
      or { { drag_axis_coord + 0.01, cy - extent }, { drag_axis_coord + 0.99, cy + extent } }
    live_ents, ghost_ents = core.find_ug_entities_in_area_split(surface, drag_area, held_cat)
  else
    live_ents, ghost_ents = core.find_ug_entities_in_area_split(surface, {
      { cx - extent, cy - extent },
      { cx + extent, cy + extent },
    }, held_cat)
  end

  local fluid_cache = { by_uid = {}, by_seg = {} }

  local function get_rec_fluid(rec)
    if not rec.fluid_loaded then
      local ent = rec.ent
      if (not rec.is_ghost) and rec.is_single_fb then
        local f = ent.get_fluid(1)
        if f and f.name then
          local fn = f.name
          rec.fluid_id = fn
          rec.pref = (active_fluid == nil) and 1 or ((fn == active_fluid) and 2 or 0)
          rec.fluid_loaded = true
          return fn, rec.pref
        end
      end
      local fn = core.get_entity_fluid_id(ent, false, fluid_cache)
      rec.fluid_id = fn
      rec.pref = (active_fluid == nil) and 1 or ((fn == active_fluid) and 2 or ((fn == nil) and 1 or 0))
      rec.fluid_loaded = true
    end
    return rec.fluid_id, rec.pref
  end

  local view_min_x = cx - radius - 0.5
  local view_max_x = cx + radius + 0.5
  local view_min_y = cy - radius - 0.5
  local view_max_y = cy + radius + 0.5
  local view_min_tx = floor(view_min_x)
  local view_max_tx = floor(view_max_x)
  local view_min_ty = floor(view_min_y)
  local view_max_ty = floor(view_max_y)

  local grid = {}
  local view_recs = {}
  local view_n = 0

  local recent_prefix = recent_set and (tostring(sidx) .. ":") or nil
  local ftx = axis_filter and axis_filter.tx or nil
  local fty = axis_filter and axis_filter.ty or nil

  local function add_entity_rec(ent, is_ghost)
    if (not ent) or ent == exclude_entity or ent == drag_trail then
      return
    end
    local epos = ent.position
    local ex = epos.x
    local ey = epos.y
    local tx = floor(ex)
    local ty = floor(ey)
    local need_row, need_col
    if axis_filter then
      need_row = (ty == fty)
      need_col = (tx == ftx)
    else
      need_row = (ty >= view_min_ty and ty <= view_max_ty)
      need_col = (tx >= view_min_tx and tx <= view_max_tx)
    end
    if not (need_row or need_col) then
      return
    end

    local ename = is_ghost and ent.ghost_name or ent.name
    local pmeta = core.get_proto_meta(ename)
    if not pmeta then
      return
    end

    local in_view = (ex >= view_min_x and ex <= view_max_x and ey >= view_min_y and ey <= view_max_y)
    local rank = 0
    if recent_prefix then
      local tk = recent_prefix .. tostring(tx) .. ":" .. tostring(ty)
      rank = recent_set[tk] or 0
    end

    local gk = ty * GRID_STRIDE + (tx + GRID_TX_OFF)

    if pmeta.is_cfh then
      if held_cat and pmeta.cat ~= held_cat then
        return
      end
      local lm = pmeta.mask
      if pmeta.mirror_sensitive and ent.mirroring then
        lm = shared.flip_mask_h(lm)
      end
      local edir = ent.direction
      local ltw = LOCAL_TO_WORLD[lm]
      local actual_wmask = (ltw and ltw[edir]) or shared.local_to_world(lm, edir)
      local wmask = actual_wmask
      if (not is_ghost) and ent.to_be_upgraded and ent.to_be_upgraded() then
        local up_proto = ent.get_upgrade_target()
        local up_info = up_proto and shared.parse_entity_name(up_proto.name) or nil
        if up_info and (not up_info.is_auto) and (not up_info.is_preview)
          and up_info.tier == pmeta.tier and up_info.kind == pmeta.kind then
          wmask = shared.local_to_world(up_info.mask or 0, edir)
        end
      end
      local rec = {
        is_cfh = true,
        is_ghost = is_ghost,
        is_single_fb = pmeta.is_single_fb,
        single_ug_mask = SINGLE_BIT_MASK[actual_wmask] and actual_wmask or nil,
        ent = ent,
        pos = epos,
        tx = tx,
        ty = ty,
        gk = gk,
        in_view = in_view,
        actual_wmask = actual_wmask,
        wmask = wmask,
        conn_mask = (is_ghost or actual_wmask == 0) and 0 or nil,
        reach = pmeta.reach,
        rank = rank,
      }
      local prev = grid[gk]
      if prev then rec.next_same_tile = prev end
      grid[gk] = rec
      if in_view then
        view_n = view_n + 1
        view_recs[view_n] = rec
      end
    else
      local ug_mask, reach_by_dir, max_dist = core.get_ug_ports_for_name_dir(ename, ent.direction, held_cat)
      if max_dist > 0 then
        local rec = {
          is_cfh = false,
          is_ghost = is_ghost,
          is_single_fb = pmeta.is_single_fb,
          single_ug_mask = SINGLE_BIT_MASK[ug_mask] and ug_mask or nil,
          ent = ent,
          pos = epos,
          tx = tx,
          ty = ty,
          gk = gk,
          in_view = in_view,
          ug_mask = ug_mask,
          conn_mask = is_ghost and 0 or nil,
          reach = max_dist,
          reach_by_dir = reach_by_dir,
          rank = rank,
        }
        local prev = grid[gk]
        if prev then rec.next_same_tile = prev end
        grid[gk] = rec
        if in_view then
          view_n = view_n + 1
          view_recs[view_n] = rec
        end
      end
    end
  end

  for i = 1, #live_ents do
    add_entity_rec(live_ents[i], false)
  end
  for i = 1, #ghost_ents do
    add_entity_rec(ghost_ents[i], true)
  end

  if view_n == 0 then
    return specs
  end

  local has_recent = (recent_set ~= nil and next(recent_set) ~= nil)

  local function get_rec_conn_mask(rec)
    local cm = rec.conn_mask
    if cm ~= nil then
      return cm
    end
    if rec.is_ghost then
      rec.conn_mask = 0
      return 0
    end
    if rec.is_single_fb then
      local conns = rec.ent.get_fluid_box_pipe_connections(1)
      local mask = 0
      if conns then
        local single_bit = rec.single_ug_mask
        if single_bit then
          for i = 1, #conns do
            local c = conns[i]
            if c.connection_type == "underground" and c.target then
              mask = single_bit
              break
            end
          end
        else
          for i = 1, #conns do
            local c = conns[i]
            if c.connection_type == "underground" and c.target and c.target_position and c.position then
              local dx = c.target_position.x - c.position.x
              local dy = c.target_position.y - c.position.y
              if abs(dx) >= abs(dy) then
                if dx > 0 then mask = bor(mask, 2)
                elseif dx < 0 then mask = bor(mask, 8) end
              else
                if dy > 0 then mask = bor(mask, 4)
                elseif dy < 0 then mask = bor(mask, 1) end
              end
            end
          end
        end
      end
      rec.conn_mask = mask
      return mask
    end
    cm = core.get_connected_underground_mask(rec.ent)
    rec.conn_mask = cm
    return cm
  end

  local function find_connected_peer_rec(rec, dir, max_dist)
    local opp_dir = OPP_DIR[dir]
    local opp_bit = DIR_TO_BIT[opp_dir]
    local dir_bit = DIR_TO_BIT[dir]
    local sk = GRID_STEP[dir]
    local k = rec.gk
    for dist = 1, max_dist do
      k = k + sk
      local cand = grid[k]
      while cand do
        if cand.is_cfh then
          local wm = cand.wmask
          if band(wm, opp_bit) ~= 0 then
            local cr = cand.reach
            if max_dist < cr then cr = max_dist end
            return (dist <= cr) and cand or nil
          elseif band(wm, dir_bit) ~= 0 then
            return nil
          end
        else
          local um = cand.ug_mask
          if band(um, opp_bit) ~= 0 then
            local cr = (cand.reach_by_dir and cand.reach_by_dir[opp_dir]) or cand.reach
            if max_dist < cr then cr = max_dist end
            return (dist <= cr) and cand or nil
          elseif band(um, dir_bit) ~= 0 then
            return nil
          end
        end
        cand = cand.next_same_tile
      end
    end
    return nil
  end

  local function is_rec_dir_split_eligible(rec, dir)
    local r_fluid = get_rec_fluid(rec)
    if rec.rank > 0 or (active_fluid ~= nil and r_fluid == active_fluid) then
      return true
    end
    if (not has_recent) and (r_fluid ~= nil) then
      return false
    end
    local r_reach = rec.is_cfh and rec.reach or ((rec.reach_by_dir and rec.reach_by_dir[dir]) or rec.reach)
    local peer = find_connected_peer_rec(rec, dir, r_reach)
    if peer then
      if peer.rank > 0 then
        return true
      end
      if r_fluid == nil and active_fluid ~= nil then
        return get_rec_fluid(peer) == active_fluid
      end
    end
    return false
  end

  local function is_shadowed_indexed(rec, dir, self_pref, self_rank)
    if ((not recent_set) and (not active_fluid)) or h_reach <= 1 then
      return false
    end
    local back_dir = OPP_DIR[dir]
    local dir_bit = DIR_TO_BIT[dir]
    local back_bit = DIR_TO_BIT[back_dir]
    local sk = GRID_STEP[back_dir]
    local k = rec.gk
    local max_d = h_reach - 1

    for dist = 1, max_d do
      k = k + sk
      local cand = grid[k]
      while cand do
        if cand.is_cfh then
          local wm = cand.wmask
          local blocks_axis = band(wm, bor(back_bit, dir_bit)) ~= 0
          local mr = cand.reach
          if h_reach < mr then mr = h_reach end
          if dist < mr and (self_pref < 2 or cand.rank > self_rank) then
            local _, c_pref = get_rec_fluid(cand)
            if (c_pref > self_pref) or (c_pref == self_pref and cand.rank > self_rank) then
              if (band(get_rec_conn_mask(cand), dir_bit) == 0) or is_rec_dir_split_eligible(cand, dir) then
                return true
              end
            end
          end
          if blocks_axis then
            return false
          end
        else
          local um = cand.ug_mask
          if band(um, bor(dir_bit, back_bit)) ~= 0 then
            local c_reach = (cand.reach_by_dir and cand.reach_by_dir[dir]) or cand.reach
            local mr = (c_reach < h_reach) and c_reach or h_reach
            if band(um, dir_bit) ~= 0 and dist < mr and (self_pref < 2 or cand.rank > self_rank) then
              local _, c_pref = get_rec_fluid(cand)
              if (c_pref > self_pref) or (c_pref == self_pref and cand.rank > self_rank) then
                if (band(get_rec_conn_mask(cand), dir_bit) == 0) or is_rec_dir_split_eligible(cand, dir) then
                  return true
                end
              end
            end
            return false
          end
        end
        cand = cand.next_same_tile
      end
    end
    return false
  end

  local function compute_ray_length_indexed(rec, dir, max_range)
    local self_fluid, my_pref = get_rec_fluid(rec)
    local my_rank = rec.rank
    local opp_dir = OPP_DIR[dir]
    local dir_bit = DIR_TO_BIT[dir]
    local opp_bit = DIR_TO_BIT[opp_dir]

    local limit = max_range
    local max_scan = is_manual and max_range or (max_range + h_reach)
    local best_perp_pref, best_perp_rank = nil, nil
    local sk = GRID_STEP[dir]
    local k = rec.gk

    for dist = 1, max_scan do
      if limit <= 0 or dist > limit + h_reach then
        break
      end
      k = k + sk
      local cand = grid[k]
      if cand then
        local stop_scan = false
        while cand do
          if cand.is_cfh then
            local wm = cand.wmask
            local has_opp = band(wm, opp_bit) ~= 0
            local has_same = band(wm, dir_bit) ~= 0
            local blocks_axis = has_opp or has_same

            if blocks_axis then
              if dist - 1 < limit then limit = dist - 1 end
              stop_scan = true
            end

            if not is_manual then
              if (not blocks_axis) or (self_fluid ~= nil) then
                local c_fluid, c_pref = get_rec_fluid(cand)
                local has_conflict = (self_fluid ~= nil and c_fluid ~= nil and self_fluid ~= c_fluid)
                local is_blocked_midspan = false
                if (not is_flow_control) and has_opp and has_conflict then
                  if band(get_rec_conn_mask(cand), opp_bit) ~= 0
                    and (not is_rec_dir_split_eligible(cand, opp_dir)) then
                    is_blocked_midspan = true
                  end
                end
                if has_conflict and (has_opp or not is_flow_control) and (not is_blocked_midspan) then
                  limit = resolve_conflict_clip_limit(limit, dir, opp_dir, self_fluid, my_pref, my_rank, h_reach, dist, c_fluid, c_pref, cand.rank, cand.reach, best_perp_pref, best_perp_rank)
                end
                if (not is_flow_control) and (not blocks_axis) then
                  if not ((my_pref > c_pref) or (my_pref == c_pref and my_rank > cand.rank)) then
                    if dist - 1 < limit then limit = dist - 1 end
                  end
                  if (not best_perp_pref) or (c_pref > best_perp_pref) or (c_pref == best_perp_pref and cand.rank > best_perp_rank) then
                    best_perp_pref = c_pref
                    best_perp_rank = cand.rank
                  end
                end
              end
            end
          else
            local um = cand.ug_mask
            local has_opp = band(um, opp_bit) ~= 0
            local has_same = band(um, dir_bit) ~= 0
            if has_opp or has_same then
              if dist - 1 < limit then limit = dist - 1 end
              stop_scan = true
              if has_opp and (not is_manual) and (self_fluid ~= nil) then
                local c_fluid, c_pref = get_rec_fluid(cand)
                if c_fluid ~= nil and self_fluid ~= c_fluid then
                  local c_reach = (cand.reach_by_dir and cand.reach_by_dir[opp_dir]) or cand.reach
                  local is_blocked_midspan = (not is_flow_control)
                    and (band(get_rec_conn_mask(cand), opp_bit) ~= 0)
                    and (not is_rec_dir_split_eligible(cand, opp_dir))
                  if not is_blocked_midspan then
                    limit = resolve_conflict_clip_limit(limit, dir, opp_dir, self_fluid, my_pref, my_rank, h_reach, dist, c_fluid, c_pref, cand.rank, c_reach, best_perp_pref, best_perp_rank)
                  end
                end
              end
            end
          end
          cand = cand.next_same_tile
        end
        if stop_scan then
          break
        end
      end
    end

    return (limit > 0) and limit or 0
  end

  local passive_by_tile_dir = {}
  local guide_ray_name = shared.guide_ray_name
  local held_tier = held.tier
  for vi = 1, view_n do
    local rec = view_recs[vi]
    local skip_for_drag = false
    if drag_filter_active then
      local rec_coord = (drag_state.axis == "x") and rec.ty or rec.tx
      if rec_coord ~= drag_axis_coord then
        skip_for_drag = true
      end
    end

    if not skip_for_drag then
      local conn_mask = get_rec_conn_mask(rec)

      if rec.is_cfh then
        local self_fluid, self_pref = get_rec_fluid(rec)
        local eff_range = (rec.reach < h_reach) and rec.reach or h_reach
        local rec_wm = rec.wmask
        for di = 1, 4 do
          local dir = DIR_ORDER[di]
          local dir_is_x = (dir == D.east or dir == D.west)
          local axis_ok = true
          if drag_filter_active then
            axis_ok = (drag_state.axis == "x") and dir_is_x or ((drag_state.axis == "y") and (not dir_is_x))
          end
          if axis_ok and axis_filter then
            axis_ok = dir_is_x and (rec.ty == fty) or ((not dir_is_x) and (rec.tx == ftx))
          end

          if axis_ok then
            local bit_val = DIR_TO_BIT[dir]
            local opp_dir = OPP_DIR[dir]
            local opp_bit = DIR_TO_BIT[opp_dir]
            local is_connected = band(conn_mask, bit_val) ~= 0
            local allow_dir = false

            if drag_filter_active then
              if rec.ent == drag_state.anchor_entity then
                allow_dir = (dir == drag_state.drag_dir)
              elseif band(rec_wm, bit_val) ~= 0 and (not is_connected) then
                allow_dir = true
              end
            elseif is_flow_control then
              if band(rec_wm, bit_val) ~= 0 then
                allow_dir = true
              end
            elseif is_manual then
              if band(rec_wm, bit_val) ~= 0 then
                allow_dir = true
              end
            elseif is_connected then
              if is_rec_dir_split_eligible(rec, dir) then
                allow_dir = true
              end
            else
              local is_perp = band(rec_wm, bor(bit_val, opp_bit)) == 0
              if is_perp then
                local sh
                if dir_is_x then
                  sh = rec.perp_sh_x
                  if sh == nil then
                    sh = is_shadowed_indexed(rec, D.east, self_pref, rec.rank)
                      or is_shadowed_indexed(rec, D.west, self_pref, rec.rank)
                    rec.perp_sh_x = sh
                  end
                else
                  sh = rec.perp_sh_y
                  if sh == nil then
                    sh = is_shadowed_indexed(rec, D.north, self_pref, rec.rank)
                      or is_shadowed_indexed(rec, D.south, self_pref, rec.rank)
                    rec.perp_sh_y = sh
                  end
                end
                if not sh then
                  allow_dir = true
                end
              else
                allow_dir = true
              end
            end

            if allow_dir then
              local ray_len = compute_ray_length_indexed(rec, dir, eff_range)
              if ray_len > 0 then
                specs[#specs + 1] = {
                  name = guide_ray_name(held_tier, ray_len),
                  position = rec.pos,
                  direction = dir,
                  mode = "active",
                  world_mask = bit_val,
                  length = ray_len,
                  fluid_id = self_fluid,
                  pref_score = self_pref,
                  recent_rank = rec.rank,
                }
              end
            end
          end
        end
      else
        local tbase = nil
        local rec_um = rec.ug_mask
        for di = 1, 4 do
          local dir = DIR_ORDER[di]
          local dir_is_x = (dir == D.east or dir == D.west)
          local axis_ok = true
          if drag_filter_active then
            axis_ok = (drag_state.axis == "x") and dir_is_x or ((drag_state.axis == "y") and (not dir_is_x))
          end
          if axis_ok and axis_filter then
            axis_ok = dir_is_x and (rec.ty == fty) or ((not dir_is_x) and (rec.tx == ftx))
          end

          local bit_val = DIR_TO_BIT[dir]
          if axis_ok and band(rec_um, bit_val) ~= 0 then
            local dr = (rec.reach_by_dir and rec.reach_by_dir[dir]) or rec.reach
            local eff_range = (dr < h_reach) and dr or h_reach
            local is_connected = band(conn_mask, bit_val) ~= 0
            local allow_dir = false
            if drag_filter_active then
              allow_dir = not is_connected
            else
              allow_dir = is_flow_control
                or is_manual
                or (not is_connected)
                or ((active_fluid ~= nil or rec.rank > 0 or recent_set ~= nil) and is_rec_dir_split_eligible(rec, dir))
            end
            if allow_dir then
              local ray_len = compute_ray_length_indexed(rec, dir, eff_range)
              if ray_len > 0 then
                local self_fluid, self_pref = get_rec_fluid(rec)
                if not tbase then
                  tbase = tostring(floor(rec.pos.x * 2)) .. ":" .. tostring(floor(rec.pos.y * 2))
                end
                local tdkey = tbase .. ":" .. tostring(dir)
                local slot = passive_by_tile_dir[tdkey]
                if not slot then
                  passive_by_tile_dir[tdkey] = {
                    position = { x = rec.pos.x, y = rec.pos.y },
                    direction = dir,
                    world_mask = bit_val,
                    length = ray_len,
                    fluid_id = self_fluid,
                    pref_score = self_pref,
                    recent_rank = rec.rank,
                  }
                elseif ray_len > slot.length then
                  slot.length = ray_len
                end
              end
            end
          end
        end
      end
    end
  end

  for _, slot in pairs(passive_by_tile_dir) do
    specs[#specs + 1] = {
      name = guide_ray_name(held_tier, slot.length),
      position = slot.position,
      direction = slot.direction,
      mode = "passive",
      world_mask = slot.world_mask,
      length = slot.length,
      fluid_id = slot.fluid_id,
      pref_score = slot.pref_score,
      recent_rank = slot.recent_rank,
    }
  end

  return specs
end

function M.spawn_dummies(surface, specs, force)
  local dummies = {}
  if not (surface and surface.valid and specs) then
    return dummies
  end
  for _, s in ipairs(specs) do
    local d = surface.create_entity({
      name = s.name,
      position = s.position,
      direction = s.direction,
      force = force or "player",
      create_build_effect_smoke = false,
      raise_built = false,
    })
    if d and d.valid then
      table.insert(dummies, d)
    end
  end
  return dummies
end

local function spec_key(pos, dir)
  return tostring(math.floor((pos.x or pos[1]) * 2)) .. ":" .. tostring(math.floor((pos.y or pos[2]) * 2)) .. ":" .. tostring(dir)
end

local function held_cache_key(held)
  if not held then return "nil" end
  local is_man = (held.parsed ~= nil and held.parsed.is_auto == false) and "M" or "A"
  local is_fc = held.is_flow_control and "F" or "C"
  return tostring(held.tier) .. ":" .. tostring(held.kind) .. ":" .. is_fc .. ":" .. is_man
end

local function drag_cache_key(drag_state, held, surface_index)
  if not (drag_state and held and held.kind == "utu"
    and (not drag_state.parallel_bus)
    and (not held.is_flow_control) and (held.parsed == nil or held.parsed.is_auto ~= false)
    and drag_state.surface_index == surface_index
    and drag_state.tier == held.tier
    and drag_state.axis
    and drag_state.anchor_entity and drag_state.anchor_entity.valid
    and (not game or (game.tick - (drag_state.last_tick or 0)) <= DRAG_TIMEOUT_TICKS)) then
    return "none"
  end
  local ap = drag_state.anchor_pos
  local ax = ap and math.floor(ap.x) or 0
  local ay = ap and math.floor(ap.y) or 0
  local tid = (drag_state.trail_entity and drag_state.trail_entity.valid and drag_state.trail_entity.unit_number) or 0
  return tostring(ax) .. ":" .. tostring(ay) .. ":" .. tostring(drag_state.axis) .. ":" .. tostring(drag_state.drag_dir) .. ":" .. tostring(tid)
end

function M.refresh_for_player(player, exclude_entity, changed_pos)
  if not (player and player.valid) then return end

  local held = M.get_held_connector(player)
  if not held then
    M.clear(player.index)
    return
  end

  local surface = player.surface
  if not (surface and surface.valid) then
    M.clear(player.index)
    return
  end

  local force = player.force or "player"
  local force_idx = (type(force) == "userdata" and force.index) or force
  local g = get_player_store(player.index)
  if g.dummy_surface_index ~= surface.index or g.dummy_force_index ~= force_idx then
    M.clear(player.index)
    g = get_player_store(player.index)
  end

  local recent_set = core.get_player_recent_set(player)
  local active_fluid = (storage.cursor_fluid and storage.cursor_fluid[player.index]) or nil
  local drag_state = storage.drag and storage.drag[player.index] or nil
  local zoom = (type(player.zoom) == "number" and player.zoom > 0) and player.zoom or 1
  local search_rad = math.max(M.DEFAULT_SEARCH_RADIUS, (held.reach or 18) + 6, math.min(64, math.ceil(36 / math.max(0.25, zoom))))
  local ppos = player.position
  local held_key = held_cache_key(held)
  local fluid_key = active_fluid or false
  local d_key = drag_cache_key(drag_state, held, surface.index)

  local axis_filter = nil
  if changed_pos and g.dummy_map and g.anchor and g.anchor.surface_index == surface.index then
    local dx = ppos.x - g.anchor.x
    local dy = ppos.y - g.anchor.y
    if (dx * dx + dy * dy) <= 64
      and g.last_search_rad == search_rad
      and g.last_held_key == held_key
      and g.last_active_fluid == fluid_key
      and g.last_drag_key == d_key then
      axis_filter = {
        tx = math.floor(changed_pos.x or changed_pos[1]),
        ty = math.floor(changed_pos.y or changed_pos[2]),
      }
    end
  end

  local scan_center = axis_filter and g.anchor or ppos
  local specs = M.build_dummy_specs(surface, scan_center, held, search_rad, exclude_entity, recent_set, active_fluid, drag_state, axis_filter)

  local desired = {}
  for _, s in ipairs(specs) do
    local skey = spec_key(s.position, s.direction)
    local prev = desired[skey]
    if (not prev) or (s.length and prev.length and s.length > prev.length) then
      desired[skey] = s
    end
  end

  local old_map = g.dummy_map or {}
  local new_dummies = {}
  local new_map = {}

  if axis_filter then
    local ftx = axis_filter.tx
    local fty = axis_filter.ty
    for k, old in pairs(old_map) do
      local in_slice = (old.ty == fty and (old.dir == D.east or old.dir == D.west))
        or (old.tx == ftx and (old.dir == D.north or old.dir == D.south))
      if in_slice then
        local want = desired[k]
        if want and old.name == want.name and old.entity and old.entity.valid then
          new_map[k] = old
          new_dummies[#new_dummies + 1] = old.entity
        elseif old.entity and old.entity.valid then
          old.entity.destroy()
        end
      elseif old.entity and old.entity.valid then
        new_map[k] = old
        new_dummies[#new_dummies + 1] = old.entity
      end
    end
  else
    for k, old in pairs(old_map) do
      local want = desired[k]
      if (not want) or (old.name ~= want.name) or (not (old.entity and old.entity.valid)) then
        if old.entity and old.entity.valid then
          old.entity.destroy()
        end
      else
        new_map[k] = old
        new_dummies[#new_dummies + 1] = old.entity
      end
    end
  end

  for k, s in pairs(desired) do
    if not new_map[k] then
      local d = surface.create_entity({
        name = s.name,
        position = s.position,
        direction = s.direction,
        force = force,
        create_build_effect_smoke = false,
        raise_built = false,
      })
      if d and d.valid then
        new_dummies[#new_dummies + 1] = d
        new_map[k] = {
          entity = d,
          name = s.name,
          tx = math.floor(s.position.x),
          ty = math.floor(s.position.y),
          dir = s.direction,
        }
      end
    end
  end

  g.dummies = new_dummies
  g.dummy_map = new_map
  g.dummy_surface_index = surface.index
  g.dummy_force_index = force_idx
  g.last_search_rad = search_rad
  g.last_held_key = held_key
  g.last_active_fluid = fluid_key
  g.last_drag_key = d_key
  if not axis_filter then
    g.anchor = {
      x = ppos.x,
      y = ppos.y,
      surface_index = surface.index,
    }
  end
end

function M.refresh_on_surface(surface, exclude_entity, changed_pos)
  if not (storage.guides and surface and surface.valid) then return end
  local sidx = surface.index
  for pid, g in pairs(storage.guides) do
    if g.anchor and g.anchor.surface_index == sidx then
      local p = game.get_player(pid)
      if p and p.valid then
        M.refresh_for_player(p, exclude_entity, changed_pos)
      else
        M.clear(pid)
      end
    end
  end
end

return M
