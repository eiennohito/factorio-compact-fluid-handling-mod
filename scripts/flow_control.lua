-- Underground pump, valve, Configurable Valves gauge, and underground-pipe proxy lifecycle.
-- Depends on shared, scripts.inventory, scripts.ports, scripts.state_snapshot, scripts.fluid_scan, and scripts.overlays.

local util = require("util")
local shared = require("shared")
local inv = require("scripts.inventory")
local ports = require("scripts.ports")
local state_snapshot = require("scripts.state_snapshot")
local fluid_scan = require("scripts.fluid_scan")
local overlays = require("scripts.overlays")

local M = {}

local D = defines.direction
local as_real_player = ports.as_real_player
local ALL_CFH_GAUGE_NAMES = ports.ALL_CFH_GAUGE_NAMES
local GAUGE_TO_CV_PUMP = ports.GAUGE_TO_CV_PUMP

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
  local is_gh = ports.is_ghost(entity)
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
  local ename = ports.effective_name(entity)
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
  local orig_name = ports.effective_name(entity)
  local last_user = entity.last_user
  local is_gh = ports.is_ghost(entity)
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
  overlays.cleanup_entity_state(old_uid)
  local health_ratio = ports.get_health_ratio(entity)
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
      ports.set_health_ratio(restored, health_ratio)
      state_snapshot.restore_entity_fluids(restored, fluid_snap)
      M.restore_pump_state(restored, snap, { restore_cb = true, restore_cv_tracking = true })
      M.sync_cv_pump_gauges(restored)
      overlays.sync_overlays(restored)
    end
    return nil
  end
  if last_user and last_user.valid then
    created.last_user = last_user
  end
  ports.set_health_ratio(created, health_ratio)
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
  overlays.sync_overlays(created)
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
  if ports.effective_name(fc_ent) == target_name then
    return fc_ent, false
  end
  if fcs.kind == "pump" and (ports.is_ghost(fc_ent) or fcs.is_cv) then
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
  local is_gh = ports.is_ghost(fc_ent)
  local health_ratio = ports.get_health_ratio(fc_ent)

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
    overlays.clear_overlays(fc_ent.unit_number)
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
  ports.set_health_ratio(created, health_ratio)
  overlays.sync_overlays(created)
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
  local ename = ports.effective_name(entity)
  ---@type LuaEntity?
  local fc_ent = entity
  local ginfo = GAUGE_TO_CV_PUMP[ename]
  if ginfo then
    local surface = entity.surface
    if not (surface and surface.valid and prototypes.entity[ginfo.cv]) then return entity, false end
    fc_ent = surface.find_entity(ginfo.cv, entity.position)
    if not (fc_ent and fc_ent.valid) then return entity, false end
    ename = ports.effective_name(fc_ent)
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
  if ports.is_fc_side_connected(fc_ent, world_dir) then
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
  local ename = ports.effective_name(entity)
  if shared.is_transient_entity(ename) or shared.FLOW_CONTROL_SPEC[ename] or GAUGE_TO_CV_PUMP[ename] then
    return false
  end
  local ports_list = ports.get_ug_ports_all(ename)
  if not ports_list then return false end
  local surface = entity.surface
  if not (surface and surface.valid) then return false end
  local is_gh = ports.is_ghost(entity)
  local self_fluid = fluid_scan.get_entity_fluid_id(entity)
  local steps = shared.dir_to_quarter_steps(entity.direction)
  local is_mirrored = (entity.mirroring == true)
  local any_adapted = false
  for i = 1, #ports_list do
    local pc = ports_list[i]
    local local_dir = is_mirrored and shared.flip_dir_h(pc.dir) or pc.dir
    local world_dir = (local_dir + steps * 4) % 16
    local cat = pc.cat or "default"
    local hit = fluid_scan.scan_opposing_pipe(surface, entity.position, world_dir, pc.dist, true, cat, is_gh)
    if hit and hit.in_range and hit.needs_adapt and hit.entity and hit.entity.valid then
      if not fluid_scan.check_fluid_conflict(self_fluid, hit.fluid_id) then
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
  local ename = ports.effective_name(entity)
  local fcs = shared.FLOW_CONTROL_SPEC[ename]
  if not (fcs and fcs.cross_tier) then
    return entity, false
  end
  local surface = entity.surface
  if not (surface and surface.valid) then return entity, false end
  local is_gh = ports.is_ghost(entity)
  local out_dir = entity.direction
  local in_dir = shared.opposite_dir(out_dir)

  local new_in = fcs.in_cat
  if not ports.is_fc_side_connected(entity, in_dir) then
    local in_hit = fluid_scan.scan_opposing_pipe(surface, entity.position, in_dir, fcs.distance, true, nil, is_gh)
    if in_hit and in_hit.in_range and in_hit.has_port and in_hit.cat then
      new_in = in_hit.cat
    end
  end
  local new_out = fcs.out_cat
  if not ports.is_fc_side_connected(entity, out_dir) then
    local out_hit = fluid_scan.scan_opposing_pipe(surface, entity.position, out_dir, fcs.distance, true, nil, is_gh)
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
  local ename = ports.effective_name(entity)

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
  local sname = ports.effective_name(src)
  local dname = ports.effective_name(dst)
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
  local fc = shared.FLOW_CONTROL_AUTO_TO_REAL[ports.effective_name(entity)]
  if not fc then return entity, false end

  local surface = entity.surface
  if not (surface and surface.valid) then return entity, false end
  local pos = { x = entity.position.x, y = entity.position.y }
  local dir = entity.direction
  local force = entity.force
  local qual = entity.quality
  local last_user = entity.last_user
  local is_gh = ports.is_ghost(entity)
  local health_ratio = ports.get_health_ratio(entity)

  local orig_name = ports.effective_name(entity)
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
    local out_hit = fluid_scan.scan_opposing_pipe(surface, pos, target_dir, fc.distance, true, expected_cat, is_gh)
    local in_hit  = fluid_scan.scan_opposing_pipe(surface, pos, shared.opposite_dir(target_dir), fc.distance, true, expected_cat, is_gh)
    if (not is_gh)
      and out_hit and out_hit.in_range and out_hit.has_port
      and in_hit and in_hit.in_range and in_hit.has_port
      and fluid_scan.check_fluid_conflict(out_hit.fluid_id, in_hit.fluid_id) then
      entity.destroy()
      if player and player.valid then
        if not inv.player_has_free_build(player) then
          inv.adjust_player_item(player, fc.real, 1, qual)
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
    if player and player.valid and not inv.player_has_free_build(player) then
      inv.adjust_player_item(player, fc.real, 1, qual)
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
  ports.set_health_ratio(created, health_ratio)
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
  overlays.sync_overlays(created)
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
  local orig_name = ports.effective_name(entity)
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
  local is_gh = ports.is_ghost(entity)
  local health_ratio = ports.get_health_ratio(entity)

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
    if player and player.valid and not inv.player_has_free_build(player) then
      local proto = prototypes.entity[real_name]
      local it = proto and proto.items_to_place_this and proto.items_to_place_this[1] or nil
      if it and it.name then
        inv.adjust_player_item(player, it.name, it.count or 1, qual)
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
  ports.set_health_ratio(created, health_ratio)
  state_snapshot.restore_entity_wires_and_cb(created, wire_cb_snap)
  return created, true
end


return M
