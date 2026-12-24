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
  local ports_list = ports.get_ug_ports_all(ename)
  if not ports_list then return false end
  local surface = entity.surface
  if not (surface and surface.valid) then return false end
  local is_gh = M.is_ghost(entity)
  local self_fluid = M.get_entity_fluid_id(entity)
  local steps = shared.dir_to_quarter_steps(entity.direction)
  local is_mirrored = (entity.mirroring == true)
  local any_adapted = false
  for i = 1, #ports_list do
    local pc = ports_list[i]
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
