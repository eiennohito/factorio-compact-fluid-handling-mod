-- Core runtime logic for Compact Fluid Handling:
-- connector lookup, fluid matching, underground scanning, entity replacement,
-- scaled cost accounting, paired toggles, autoconnect, and settings paste.

local util = require("util")
local shared = require("shared")
local inv = require("scripts.inventory")
local state_snapshot = require("scripts.state_snapshot")

local M = {}

local D = defines.direction

local ports = require("scripts.ports")
local fluid_scan = require("scripts.fluid_scan")
local overlays = require("scripts.overlays")
local flow_control = require("scripts.flow_control")

local as_real_player = ports.as_real_player
local extract_non_guide_categories = ports.extract_non_guide_categories
local fluidbox_supports_normal_category = ports.fluidbox_supports_normal_category
local ALL_CFH_GAUGE_NAMES = ports.ALL_CFH_GAUGE_NAMES
local GAUGE_TO_CV_PUMP = ports.GAUGE_TO_CV_PUMP

M.get_proto_meta = ports.get_proto_meta
M.get_ug_entity_names = ports.get_ug_entity_names
M.find_ug_entities_in_area_split = ports.find_ug_entities_in_area_split
M.find_ug_entities_in_area = ports.find_ug_entities_in_area
M.get_ug_collision_layers = ports.get_ug_collision_layers
M.get_tier_ug_collision_layers = ports.get_tier_ug_collision_layers
M.max_clear_ug_distance = ports.max_clear_ug_distance
M.is_ghost = ports.is_ghost
M.effective_name = ports.effective_name
M.find_connector_at = ports.find_connector_at
M.get_connector_world_mask = ports.get_connector_world_mask
M.needs_robot_job = ports.needs_robot_job
M.get_planned_world_mask = ports.get_planned_world_mask
M.cancel_connector_upgrade = ports.cancel_connector_upgrade
M.get_health_ratio = ports.get_health_ratio
M.set_health_ratio = ports.set_health_ratio
M.tile_key = ports.tile_key
M.get_ug_ports_for_name_dir = ports.get_ug_ports_for_name_dir
M.get_underground_port_reaches = ports.get_underground_port_reaches
M.get_underground_port_mask = ports.get_underground_port_mask
M.is_fc_side_connected = ports.is_fc_side_connected
M.get_ug_ports_for_entity = ports.get_ug_ports_for_entity
M.entity_has_underground_port = ports.entity_has_underground_port
M.get_connected_underground_mask = ports.get_connected_underground_mask
M.collect_strip_entities_by_step = ports.collect_strip_entities_by_step
M.get_ug_pipe_guide_info = ports.get_ug_pipe_guide_info

M.MAX_RECENT_PLACED = fluid_scan.MAX_RECENT_PLACED
M.RECENT_TTL_TICKS = fluid_scan.RECENT_TTL_TICKS
M.get_entity_fluid_id = fluid_scan.get_entity_fluid_id
M.get_live_pipeline_fluid = fluid_scan.get_live_pipeline_fluid
M.update_cursor_fluid_on_cursor_change = fluid_scan.update_cursor_fluid_on_cursor_change
M.scan_opposing_pipe = fluid_scan.scan_opposing_pipe
M.get_adjacent_surface_fluid = fluid_scan.get_adjacent_surface_fluid
M.is_multi_temp_fluid = fluid_scan.is_multi_temp_fluid
M.format_fluid_id = fluid_scan.format_fluid_id
M.fluid_base_name = fluid_scan.fluid_base_name
M.fluids_compatible = fluid_scan.fluids_compatible
M.merge_fluid_id = fluid_scan.merge_fluid_id
M.check_fluid_conflict = fluid_scan.check_fluid_conflict
M.fluid_preference_score = fluid_scan.fluid_preference_score
M.is_higher_priority_score = fluid_scan.is_higher_priority_score
M.get_planned_fluid_id = fluid_scan.get_planned_fluid_id
M.allow_mid_span_split = fluid_scan.allow_mid_span_split
M.is_span_endpoint_split_eligible = fluid_scan.is_span_endpoint_split_eligible
M.is_perp_shadowed = fluid_scan.is_perp_shadowed
M.record_recent_placed = fluid_scan.record_recent_placed
M.reset_recent_to_entity = fluid_scan.reset_recent_to_entity
M.remove_recent_placed = fluid_scan.remove_recent_placed
M.get_player_recent_set = fluid_scan.get_player_recent_set
M.scan_autoconnect_target = fluid_scan.scan_autoconnect_target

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


M.clear_overlays = overlays.clear_overlays
M.sync_overlays = overlays.sync_overlays
M.sync_all_overlays = overlays.sync_all_overlays
M.cleanup_entity_state = overlays.cleanup_entity_state
M.clear_hover_lines = overlays.clear_hover_lines
M.clear_all_hover_lines = overlays.clear_all_hover_lines
M.sync_hover_lines = overlays.sync_hover_lines
M.refresh_hover_lines_on_surface = overlays.refresh_hover_lines_on_surface
M.schedule_hover_lines_refresh_on_surface = overlays.schedule_hover_lines_refresh_on_surface
M.has_pending_hover_refresh = overlays.has_pending_hover_refresh
M.flush_scheduled_hover_lines = overlays.flush_scheduled_hover_lines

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
    local top_fluid = nil
    local top_fluid_dir = nil
    for _, c in ipairs(cands) do
      local t = c.target
      if t and t.fluid_id then
        local cp = t.pref_score or 1
        local cr = t.recent_rank or 0
        if not top_pref then
          top_pref = cp
          top_rank = cr
          top_fluid = t.fluid_id
          top_fluid_dir = c.dir
        elseif cp == top_pref and cr == top_rank and top_fluid and top_fluid_dir then
          if M.check_fluid_conflict(top_fluid, t.fluid_id)
            and c.dir ~= shared.opposite_dir(top_fluid_dir) then
            skip_top_ambiguous = true
            break
          end
          local merged = M.merge_fluid_id(top_fluid, t.fluid_id)
          if merged ~= top_fluid then
            top_fluid = merged
            top_fluid_dir = c.dir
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
          locked_fluid = M.merge_fluid_id(locked_fluid, t.fluid_id)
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
          and (had_cand_dir[dir] or M.fluids_compatible(locked_fluid, rescan.fluid_id)) then
          locked_fluid = M.merge_fluid_id(locked_fluid, rescan.fluid_id)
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
  local ports_list = ports.get_ug_ports_all(ename)
  if not (ports_list and #ports_list > 0) then return false, nil, false end

  local pos = entity.position
  local steps = shared.dir_to_quarter_steps(entity.direction)
  local is_mirrored = (entity.mirroring == true)
  local conn_mask = (not is_gh) and M.get_connected_underground_mask(entity) or 0
  local fluid_cache = { by_uid = {}, by_seg = {} }
  local ug_layers = M.get_ug_collision_layers(ename)
  local source_fluid = get_ug_pipe_surface_fluid(entity, ports_list[1].cat, fluid_cache)

  local seen_dirs = {}
  local cands = {}
  for i = 1, #ports_list do
    local pc = ports_list[i]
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
  for _, c in ipairs(executed_peers) do
    if c.target and c.target.fluid_id then
      effective_locked_fluid = M.merge_fluid_id(effective_locked_fluid, c.target.fluid_id)
    end
  end
  local fluid_propagated = false
  if effective_locked_fluid ~= nil then
    for _, c in ipairs(executed_peers) do
      if c.target and c.target.fluid_id ~= effective_locked_fluid then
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
    for _, pr in ipairs(peers) do
      if pr.target and pr.target.fluid_id then
        effective_locked_fluid = M.merge_fluid_id(effective_locked_fluid, pr.target.fluid_id)
      end
    end
    local fluid_propagated = false
    for _, pr in ipairs(peers) do
      if effective_locked_fluid ~= nil and pr.target.fluid_id ~= effective_locked_fluid then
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
  for _, ap in ipairs(accepted_peers) do
    if ap.pr.target and ap.pr.target.fluid_id then
      effective_locked_fluid = M.merge_fluid_id(effective_locked_fluid, ap.pr.target.fluid_id)
    end
  end
  local fluid_propagated = false
  for _, ap in ipairs(accepted_peers) do
    if effective_locked_fluid ~= nil and ap.pr.target.fluid_id ~= effective_locked_fluid then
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

M.sync_cv_pump_gauges = flow_control.sync_cv_pump_gauges
M.sync_all_cv_pump_gauges = flow_control.sync_all_cv_pump_gauges
M.cleanup_mismatched_pump_gauges_at = flow_control.cleanup_mismatched_pump_gauges_at
M.snapshot_pump_state = flow_control.snapshot_pump_state
M.restore_pump_state = flow_control.restore_pump_state
M.sync_cv_pump_one_way_state = flow_control.sync_cv_pump_one_way_state
M.adapt_flow_control_side = flow_control.adapt_flow_control_side
M.adapt_facing_flow_controls = flow_control.adapt_facing_flow_controls
M.reconcile_flow_control_categories = flow_control.reconcile_flow_control_categories
M.reconcile_all_flow_controls = flow_control.reconcile_all_flow_controls
M.toggle_pump_cv_mode = flow_control.toggle_pump_cv_mode
M.handle_pump_settings_paste = flow_control.handle_pump_settings_paste
M.cleanup_legacy_pump_gauges = flow_control.cleanup_legacy_pump_gauges
M.replace_flow_control_auto = flow_control.replace_flow_control_auto
M.replace_ug_pipe_auto = flow_control.replace_ug_pipe_auto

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
