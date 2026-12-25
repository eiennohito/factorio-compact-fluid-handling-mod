-- Control stage entry point for Compact Fluid Handling.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local HAS_TESTS = pcall(require, "tests.manifest")
local DEV_TOOLS_ENABLED = HAS_TESTS and settings.startup["cfh-enable-dev-tools"] and settings.startup["cfh-enable-dev-tools"].value == true
local test_runner = nil
if HAS_TESTS and script.active_mods["workspace-test-harness"] then
  test_runner = require("__workspace-test-harness__.runner").register({
    mod_name = "compact-fluid-handling",
    tag = "CFH-TEST",
    extra_summary = function()
      return string.format(
        "pack=%s cv=%s",
        tostring(shared.PACK_ID),
        tostring(script.active_mods["configurable-valves"] ~= nil)
      )
    end,
  })
end

local D = defines.direction

local INPUT_TO_BIT = {
  ["cfh-toggle-n"] = 1,
  ["cfh-toggle-e"] = 2,
  ["cfh-toggle-s"] = 4,
  ["cfh-toggle-w"] = 8,
}

local PIPE_RELATED_TYPES = {
  ["pipe"] = true,
  ["pipe-to-ground"] = true,
  ["valve"] = true,
  ["pump"] = true,
  ["storage-tank"] = true,
}

---@param entity LuaEntity?
---@return boolean
local function is_pipe_related_entity(entity)
  if not (entity and entity.valid) then return false end
  local inner = core.effective_name(entity)
  if shared.is_transient_entity(inner) then return false end
  local etype = (entity.type == "entity-ghost") and entity.ghost_type or entity.type
  if PIPE_RELATED_TYPES[etype] then
    return true
  end
  local fc = entity.fluids_count
  return fc ~= nil and fc > 0
end

local function init_storage()
  storage.cursors = storage.cursors or {}
  storage.replaced = storage.replaced or {}
  storage.replaced_fc = storage.replaced_fc or {}
  storage.guides = storage.guides or {}
  storage.cv_pump_was_one_way = storage.cv_pump_was_one_way or {}
  storage.cv_pump_cycle_steps = storage.cv_pump_cycle_steps or {}
  storage.recent_placed = storage.recent_placed or {}
  storage.recent_seq = storage.recent_seq or 0
  storage.cursor_fluid = storage.cursor_fluid or {}
  storage.cursor_tier = storage.cursor_tier or {}
  storage.cursor_item_key = storage.cursor_item_key or {}
  storage.had_cursor_proxy = storage.had_cursor_proxy or {}
  storage.pending_guide_refresh = storage.pending_guide_refresh or {}
  storage.pending_hover_refresh = storage.pending_hover_refresh or {}
  storage.overlays = storage.overlays or {}
  storage.overlays_by_pos = storage.overlays_by_pos or {}
  storage.overlay_pos_for_uid = storage.overlay_pos_for_uid or {}
  storage.hover_lines = storage.hover_lines or {}
end

local function on_guide_refresh_tick()
  guides.flush_scheduled_refreshes()
  core.flush_scheduled_hover_lines()
  if not guides.has_pending_refreshes() and not core.has_pending_hover_refresh() then
    script.on_event(defines.events.on_tick, nil)
  end
end

local function ensure_guide_tick()
  if guides.has_pending_refreshes() or core.has_pending_hover_refresh() then
    script.on_event(defines.events.on_tick, on_guide_refresh_tick)
  end
end

script.on_load(function()
  if guides.has_pending_refreshes() or core.has_pending_hover_refresh() then
    script.on_event(defines.events.on_tick, on_guide_refresh_tick)
  end
end)

---@param entity LuaEntity
---@param ename string?
---@param player LuaPlayer?
---@return LuaEntity, string?, boolean
local function finalize_non_cfh_built(entity, ename, player)
  local pipe_rel = is_pipe_related_entity(entity)
  if shared.CV_TO_PUMP[ename] then
    core.sync_cv_pump_gauges(entity)
    core.sync_cv_pump_one_way_state(entity)
    if entity.type ~= "entity-ghost" then
      core.cleanup_mismatched_pump_gauges_at(entity.surface, entity.position, ename)
    end
  elseif entity.type ~= "entity-ghost" and pipe_rel then
    core.cleanup_mismatched_pump_gauges_at(entity.surface, entity.position, nil)
  end
  if shared.PUMP_NAMES[ename] or shared.CV_TO_PUMP[ename] or (shared.HAS_UG_VALVE and shared.VALVE_NAMES[ename]) then
    core.sync_overlays(entity)
  end
  if shared.ISOLATE_PIPE_TIERS then
    if shared.is_flow_control_entity(ename) then
      local reconciled = core.reconcile_flow_control_categories(entity, player)
      if reconciled and reconciled.valid then
        entity = reconciled
        ename = core.effective_name(entity)
        pipe_rel = is_pipe_related_entity(entity)
      end
    elseif pipe_rel then
      core.adapt_facing_flow_controls(entity, player)
    end
  end
  return entity, ename, pipe_rel
end

---@param player LuaPlayer?
---@param entity LuaEntity?
---@param tier_override? string
---@param fallback_fluid? string
local function update_cursor_fluid_from_entity(player, entity, tier_override, fallback_fluid)
  if not (player and player.valid and player.index) then return end
  storage.cursor_fluid = storage.cursor_fluid or {}
  storage.cursor_tier = storage.cursor_tier or {}
  if entity and entity.valid then
    local ef = core.get_entity_fluid_id(entity)
    if ef and fallback_fluid and not core.check_fluid_conflict(ef, fallback_fluid) then
      storage.cursor_fluid[player.index] = core.merge_fluid_id(ef, fallback_fluid)
    else
      storage.cursor_fluid[player.index] = ef or fallback_fluid
    end
  else
    storage.cursor_fluid[player.index] = fallback_fluid
  end
  if tier_override ~= nil then
    storage.cursor_tier[player.index] = tier_override
  end
end

script.on_init(function()
  init_storage()
end)

script.on_configuration_changed(function()
  init_storage()
  guides.clear_legacy_crossing_renders()
  core.cleanup_orphaned_auto_entities()
  if shared.ISOLATE_PIPE_TIERS then
    core.reconcile_all_flow_controls()
  end
  core.cleanup_legacy_pump_gauges()
  core.sync_all_cv_pump_gauges()
  core.sync_all_overlays()
  core.clear_all_hover_lines()
  storage.drag = nil
  storage.drag_debug = nil
  storage.pre_build = nil
end)

-- =========================================================================
-- Cursor tracking & switching between `*-auto` and `*-m<M>-cursor`
-- =========================================================================

---@param player LuaPlayer?
---@return string?
local function get_cursor_held_name(player)
  if not (player and player.valid) then return nil end
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read then
    return cs.name
  end
  local cg = player.cursor_ghost
  if cg then
    local raw = (type(cg) == "string") and cg or cg.name
    if type(raw) == "string" then
      return raw
    end
    return raw and raw.name or nil
  end
  return nil
end

---@param player LuaPlayer?
---@return CFH.CursorInfo?
local function get_cursor_info(player)
  local name = get_cursor_held_name(player)
  local parsed = name and shared.parse_item_name(name) or nil
  if not parsed then return nil end
  return {
    tier = parsed.tier,
    kind = parsed.kind,
    is_auto = parsed.is_auto,
    mask = parsed.mask,
    user_item = parsed.user_item,
    quality = core.cursor_quality(player),
  }
end

---@param player LuaPlayer?
---@return string | false
local function get_cursor_identity_key(player)
  if not (player and player.valid) then return false end
  if player.is_cursor_blueprint() then return "bp" end
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read then
    if cs.is_blueprint or cs.is_blueprint_book then
      return "bp"
    end
    return "s:" .. cs.name .. "@" .. core.cursor_quality(player)
  end
  local cg = player.cursor_ghost
  if cg then
    local raw = (type(cg) == "string") and cg or cg.name
    local name = (type(raw) == "string") and raw or (raw and raw.name)
    if name then
      return "g:" .. name .. "@" .. core.cursor_quality(player)
    end
  end
  return false
end

---@param player LuaPlayer
---@param toggle_world_bit CFH.BitMask
---@param event? CustomInputEvent
---@return boolean
local function try_mutate_cursor(player, toggle_world_bit, event)
  local cinfo = get_cursor_info(player)
  if not cinfo then return false end

  local st = storage.cursors[player.index]
  local raw_pos = (event and (not event.in_gui) and event.cursor_position) or (st and st.last_pos) or player.position
  local gx = raw_pos.x or raw_pos[1]
  local gy = raw_pos.y or raw_pos[2]
  local gpos = { x = math.floor(gx) + 0.5, y = math.floor(gy) + 0.5 }
  local build_dir = (event and event.cursor_direction) or (st and st.dir) or D.north
  local qual = cinfo.quality or core.cursor_quality(player)

  local preferred_fluid = (storage.cursor_fluid and storage.cursor_fluid[player.index]) or nil
  local local_mask = core.compute_toggled_cursor_mask(cinfo, player.surface, gpos, build_dir, toggle_world_bit, st and st.mirrored, core.get_player_recent_set(player), preferred_fluid)

  local cursor_item_name = shared.cursor_item_name(cinfo.tier, cinfo.kind, local_mask)
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read then
    if not core.safe_return_cursor_to_inventory(player) then
      return false
    end
    cs.set_stack({ name = cursor_item_name, count = 1, quality = qual })
  else
    player.cursor_ghost = { name = cursor_item_name, quality = qual }
  end

  storage.had_cursor_proxy = storage.had_cursor_proxy or {}
  storage.had_cursor_proxy[player.index] = true
  storage.cursors[player.index] = {
    user_item = cinfo.user_item,
    tier = cinfo.tier,
    kind = cinfo.kind,
    dir = build_dir,
    last_pos = gpos,
    mirrored = false,
    quality = qual,
  }
  guides.refresh_for_player(player)
  return true
end

---@param player LuaPlayer
---@param toggle_world_bit CFH.BitMask
---@param cursor_pos? MapPosition
---@return boolean
local function try_mutate_hovered(player, toggle_world_bit, cursor_pos)
  local target = player.selected
  local is_ours = target and target.valid and shared.parse_entity_name(core.effective_name(target)) ~= nil
  if (not is_ours) and cursor_pos and player.surface and player.surface.valid then
    local found = core.find_connector_at(player.surface, cursor_pos)
    if found and found.valid then
      target = found
    end
  end
  if not (target and target.valid) then return false end

  local info = shared.parse_entity_name(core.effective_name(target))
  if not info or info.is_preview then return false end

  local new_e, changed = core.mutate_entity(target, toggle_world_bit, player)
  if changed and new_e and new_e.valid then
    player.selected = new_e
    guides.schedule_refresh_on_surface(new_e.surface, new_e.position)
    core.schedule_hover_lines_refresh_on_surface(new_e.surface)
    ensure_guide_tick()
  end
  return true
end

for input_name, bit_val in pairs(INPUT_TO_BIT) do
  script.on_event(input_name, ---@param event CustomInputEvent
  function(event)
    local player = game.get_player(event.player_index)
    if not (player and player.valid) then return end

    storage.cursors[player.index] = storage.cursors[player.index] or {}
    if event.cursor_position then
      storage.cursors[player.index].last_pos = event.cursor_position
    end
    if event.cursor_direction then
      storage.cursors[player.index].dir = event.cursor_direction
    end

    if get_cursor_info(player) then
      try_mutate_cursor(player, bit_val, event)
    else
      try_mutate_hovered(player, bit_val, event.cursor_position)
    end
  end)
end

---@param event CustomInputEvent
local function handle_flip_input(event)
  if event.in_gui then return end
  local player = game.get_player(event.player_index)
  if not (player and player.valid) then return end
  if player.is_cursor_blueprint() then return end

  local cinfo = get_cursor_info(player)
  if cinfo then
    if (not cinfo.is_auto) and cinfo.kind == "gtu" and cinfo.mask and shared.is_chiral_gtu_mask(cinfo.mask) then
      storage.cursors[player.index] = storage.cursors[player.index] or {}
      storage.cursors[player.index].mirrored = not (storage.cursors[player.index].mirrored == true)
    end
    return
  end

  local target = player.selected
  if not (target and target.valid) then return end
  if target.force and player.force and player.force.is_enemy(target.force) then return end

  local is_horizontal = (event.input_name == "cfh-flip-h")
  local new_e, flipped = core.flip_entity_in_place(target, is_horizontal)
  if flipped and new_e and new_e.valid then
    if shared.ISOLATE_PIPE_TIERS then
      core.adapt_facing_flow_controls(new_e, player)
    end
    player.selected = new_e
    guides.schedule_refresh_on_surface(new_e.surface, new_e.position)
    core.schedule_hover_lines_refresh_on_surface(new_e.surface)
    ensure_guide_tick()
  end
end

script.on_event("cfh-flip-h", handle_flip_input)
script.on_event("cfh-flip-v", handle_flip_input)

-- =========================================================================
-- Build, pre-build, pipette, settings paste, cursor & mining events
-- =========================================================================

script.on_event(defines.events.on_pre_build, ---@param event EventData.on_pre_build
function(event)
  local player = game.get_player(event.player_index)
  if not (player and player.valid) then return end
  if player.is_cursor_blueprint() then return end

  local held_name = get_cursor_held_name(player)
  local held_cfh = held_name and shared.parse_item_name(held_name) or nil
  local held_fc = (not held_cfh) and held_name and shared.FLOW_CONTROL_ITEMS[held_name] or nil
  local held_ptg = false
  if (not held_cfh) and (not held_fc) and held_name and prototypes and prototypes.item then
    local ip = prototypes.item[held_name]
    local pr = ip and ip.place_result or nil
    if pr and shared.ptg_real_name(pr.name) ~= nil then
      held_ptg = true
    end
  end
  if not held_cfh and not held_fc and not held_ptg then
    return
  end

  storage.cursor_item_key = storage.cursor_item_key or {}
  storage.cursor_item_key[player.index] = get_cursor_identity_key(player)

  if held_ptg then
    return
  end

  local px = event.position.x or event.position[1]
  local py = event.position.y or event.position[2]

  storage.cursors[player.index] = storage.cursors[player.index] or {}
  storage.cursors[player.index].last_pos = event.position
  storage.cursors[player.index].dir = event.direction

  local surface = player.surface
  if not (surface and surface.valid) then return end
  storage.replaced_fc = storage.replaced_fc or {}
  storage.replaced_fc[player.index] = nil

  if held_cfh then
    local existing, existing_info = core.find_connector_at(surface, event.position)
    if existing and existing.valid and existing_info and not existing_info.is_preview then
      local is_gh = core.is_ghost(existing)
      local wmask = core.get_connector_world_mask(existing)
      storage.replaced[player.index] = {
        tier = existing_info.tier,
        kind = existing_info.kind,
        dir = existing.direction,
        pos = { x = existing.position.x, y = existing.position.y },
        wmask = wmask,
        old_local_mask = existing_info.is_auto and ((existing_info.kind == "gtu") and shared.DEFAULT_GTU_LOCAL_MASK or shared.DEFAULT_UTU_LOCAL_MASK) or existing_info.mask,
        old_cost = is_gh and 0 or (existing_info.is_auto and 1 or shared.item_cost(existing_info.kind, wmask)),
        health_ratio = core.get_health_ratio(existing),
        quality = core.entity_quality(existing),
        was_ghost = is_gh,
        tick = game.tick,
      }
    else
      storage.replaced[player.index] = nil
    end
  else
    storage.replaced[player.index] = nil
    local tx = math.floor(px) + 0.5
    local ty = math.floor(py) + 0.5
    local area = { { tx - 0.2, ty - 0.2 }, { tx + 0.2, ty + 0.2 } }
    for _, ge in ipairs(surface.find_entities_filtered({ area = area, type = "entity-ghost" })) do
      if ge.valid and shared.is_flow_control_entity(ge.ghost_name) then
        local fcs_gh = shared.FLOW_CONTROL_SPEC[ge.ghost_name]
        storage.replaced_fc[player.index] = {
          is_ghost = true,
          ghost_name = ge.ghost_name,
          dir = ge.direction,
          pos = { x = ge.position.x, y = ge.position.y },
          valve_threshold_override = (fcs_gh and fcs_gh.kind == "valve" and ge.ghost_prototype and ge.ghost_prototype.valve_mode ~= "one-way") and ge.valve_threshold_override or nil,
          tick = game.tick,
        }
        break
      end
    end
    if not storage.replaced_fc[player.index] then
      for _, e in ipairs(surface.find_entities_filtered({ area = area, type = { "pump", "valve" } })) do
        if e.valid and shared.is_flow_control_entity(e.name) then
          local fcs = shared.FLOW_CONTROL_SPEC[e.name]
          storage.replaced_fc[player.index] = {
            is_ghost = false,
            real_name = e.name,
            kind = fcs.kind,
            is_cv = (fcs.is_cv == true),
            in_cat = fcs.in_cat,
            out_cat = fcs.out_cat,
            dir = e.direction,
            pos = { x = e.position.x, y = e.position.y },
            pump_state = (fcs.kind == "pump") and core.snapshot_pump_state(e) or nil,
            valve_threshold_override = (fcs.kind == "valve" and e.type == "valve" and e.prototype.valve_mode ~= "one-way") and e.valve_threshold_override or nil,
            tick = game.tick,
          }
          break
        end
      end
    end
  end
end)

script.on_event(defines.events.on_built_entity, ---@param event EventData.on_built_entity
function(event)
  local entity = event.entity
  if not (entity and entity.valid) then return end
  local player = game.get_player(event.player_index)
  local recordable = player and player.valid and (not player.is_cursor_blueprint())

  local replaced_fc = player and storage.replaced_fc and storage.replaced_fc[player.index] or nil
  if player and storage.replaced_fc then
    storage.replaced_fc[player.index] = nil
  end
  if replaced_fc then
    local rx = replaced_fc.pos and replaced_fc.pos.x
    local ry = replaced_fc.pos and replaced_fc.pos.y
    if (game.tick - (replaced_fc.tick or 0)) > 2
      or (not rx) or math.abs(rx - entity.position.x) > 0.6 or math.abs(ry - entity.position.y) > 0.6 then
      replaced_fc = nil
    end
  end

  local ename = core.effective_name(entity)
  if shared.ptg_real_name(ename) then
    if player then
      storage.replaced[player.index] = nil
    end
    local final_ent = core.replace_ug_pipe_auto(entity, player)
    if not (final_ent and final_ent.valid) then
      if player and player.valid and player.surface and player.surface.valid then
        guides.schedule_refresh_on_surface(player.surface, nil)
        core.schedule_hover_lines_refresh_on_surface(player.surface)
        ensure_guide_tick()
      end
      return
    end
    entity = final_ent
    ename = core.effective_name(entity)
  end

  local fc = shared.FLOW_CONTROL_AUTO_TO_REAL[ename]
  if fc then
    if player then
      storage.replaced[player.index] = nil
    end
    local final_ent = core.replace_flow_control_auto(entity, player, replaced_fc)
    if final_ent and final_ent.valid then
      if recordable then
        core.record_recent_placed(player, final_ent)
        update_cursor_fluid_from_entity(player, final_ent, fc.tier)
      end
      guides.schedule_refresh_on_surface(final_ent.surface, final_ent.position)
      core.schedule_hover_lines_refresh_on_surface(final_ent.surface)
      ensure_guide_tick()
    elseif player and player.valid and player.surface and player.surface.valid then
      guides.schedule_refresh_on_surface(player.surface, nil)
      core.schedule_hover_lines_refresh_on_surface(player.surface)
      ensure_guide_tick()
    end
    return
  end

  local info = shared.parse_entity_name(ename)

  if not info then
    local pipe_rel
    entity, ename, pipe_rel = finalize_non_cfh_built(entity, ename, player)
    if pipe_rel then
      local ug_fluid_propagated = false
      if recordable then
        local ug_locked_fluid = nil
        local recent_set = core.get_player_recent_set(player)
        local pref_fluid = (player and storage.cursor_fluid and storage.cursor_fluid[player.index]) or nil
        local _, locked_f, fprop = core.autoconnect_underground_pipe(entity, player, recent_set, pref_fluid)
        ug_locked_fluid = locked_f
        ug_fluid_propagated = (fprop == true)
        local _, max_ug = core.get_underground_port_mask(entity)
        if max_ug and max_ug > 0 then
          core.record_recent_placed(player, entity)
          update_cursor_fluid_from_entity(player, entity, nil, ug_locked_fluid)
        end
      end
      local is_ptg = (entity.type == "pipe-to-ground" or (entity.type == "entity-ghost" and entity.ghost_type == "pipe-to-ground"))
      local ch_pos = (is_ptg and not ug_fluid_propagated) and entity.position or nil
      guides.schedule_refresh_on_surface(entity.surface, ch_pos)
      core.schedule_hover_lines_refresh_on_surface(entity.surface)
      ensure_guide_tick()
    end
    return
  end

  -- Blueprints or explicit non-auto placements already carry their final mask; do not autoconnect over them
  if not info.is_auto and not info.is_preview then
    if entity.type ~= "entity-ghost" then
      core.cleanup_mismatched_pump_gauges_at(entity.surface, entity.position, nil)
    end
    local final_ent = (entity.mirroring or info.is_bp or shared.needs_gtu_icon_normalization(info, entity.direction)) and core.normalize_connector(entity) or entity
    if final_ent and final_ent.valid then
      core.sync_overlays(final_ent)
      if shared.ISOLATE_PIPE_TIERS then
        core.adapt_facing_flow_controls(final_ent, player)
      end
      if recordable then
        core.record_recent_placed(player, final_ent)
        update_cursor_fluid_from_entity(player, final_ent, info.tier)
      end
      guides.schedule_refresh_on_surface(final_ent.surface, final_ent.position)
      core.schedule_hover_lines_refresh_on_surface(final_ent.surface)
      ensure_guide_tick()
    end
    return
  end

  local cinfo = player and get_cursor_info(player) or nil
  local replaced = player and storage.replaced[player.index] or nil
  if replaced and (
    (game.tick - (replaced.tick or 0)) > 2
    or (not replaced.pos)
    or math.abs(replaced.pos.x - entity.position.x) > 0.25
    or math.abs(replaced.pos.y - entity.position.y) > 0.25
  ) then
    replaced = nil
  end
  if player then
    storage.replaced[player.index] = nil
  end

  local build_cursor = cinfo
  if info.is_preview and (not build_cursor or build_cursor.is_auto) then
    build_cursor = { tier = info.tier, kind = info.kind, is_auto = false, mask = info.mask, user_item = shared.user_item_name(info.tier, info.kind) }
  elseif (not build_cursor) and info.is_auto then
    build_cursor = { tier = info.tier, kind = info.kind, is_auto = true, user_item = shared.user_item_name(info.tier, info.kind) }
  end

  local recent_set = player and core.get_player_recent_set(player) or nil
  local preferred_fluid = (player and player.valid and storage.cursor_fluid and storage.cursor_fluid[player.index]) or nil
  local final_e, locked_fluid, fluid_propagated = core.apply_on_built(entity, player, build_cursor, replaced, recent_set, preferred_fluid)
  if recordable and final_e and final_e.valid and player then
    core.record_recent_placed(player, final_e)
    if core.is_ghost(final_e) then
      storage.cursor_fluid = storage.cursor_fluid or {}
      storage.cursor_tier = storage.cursor_tier or {}
      storage.cursor_fluid[player.index] = locked_fluid
      storage.cursor_tier[player.index] = info.tier
    else
      core.cleanup_mismatched_pump_gauges_at(final_e.surface, final_e.position, nil)
      update_cursor_fluid_from_entity(player, final_e, info.tier, locked_fluid)
    end
  end
  local surf = (final_e and final_e.valid and final_e.surface) or (entity.valid and entity.surface)

  if player and player.valid then
    local restore_qual = (storage.cursors[player.index] and storage.cursors[player.index].quality)
      or ((final_e and final_e.valid) and core.entity_quality(final_e))
      or ((entity and entity.valid) and core.entity_quality(entity))
      or "normal"
    if storage.cursors[player.index] then
      storage.cursors[player.index].mirrored = false
    end
    local now_cinfo = get_cursor_info(player)
    if now_cinfo and not now_cinfo.is_auto then
      core.restore_cursor_to_user_item(player, now_cinfo, restore_qual)
    elseif (not now_cinfo) and build_cursor and (not build_cursor.is_auto) then
      core.restore_cursor_to_user_item(player, build_cursor, restore_qual)
    end
  end
  if surf and surf.valid then
    local ch_pos = ((not fluid_propagated) and final_e and final_e.valid) and final_e.position or nil
    guides.schedule_refresh_on_surface(surf, ch_pos)
    core.schedule_hover_lines_refresh_on_surface(surf)
    ensure_guide_tick()
  end
end)

---@param event EventData.on_robot_built_entity | script_raised_built | script_raised_revive | EventData.on_space_platform_built_entity
local function handle_non_player_built(event)
  local entity = event.entity
  if not (entity and entity.valid) then return end
  local ename = core.effective_name(entity)
  if shared.ptg_real_name(ename) then
    local final_ent = core.replace_ug_pipe_auto(entity, nil)
    if not (final_ent and final_ent.valid) then
      return
    end
    entity = final_ent
    ename = core.effective_name(entity)
  end
  if shared.FLOW_CONTROL_AUTO_TO_REAL[ename] then
    local final_ent = core.replace_flow_control_auto(entity, nil)
    if final_ent and final_ent.valid then
      guides.schedule_refresh_on_surface(final_ent.surface, final_ent.position)
      core.schedule_hover_lines_refresh_on_surface(final_ent.surface)
      ensure_guide_tick()
    end
    return
  end
  local info = shared.parse_entity_name(ename)
  if info and info.is_auto then
    local res, _, fluid_propagated = core.apply_on_built(entity, nil, { tier = info.tier, kind = info.kind, is_auto = true, user_item = shared.user_item_name(info.tier, info.kind) }, nil, nil)
    if res and res.valid then
      local ch_pos = (not fluid_propagated) and res.position or nil
      guides.schedule_refresh_on_surface(res.surface, ch_pos)
      guides.schedule_refresh_on_surface(res.surface, ch_pos)
      core.schedule_hover_lines_refresh_on_surface(res.surface)
      ensure_guide_tick()
    end
    return
  end
  if info and not info.is_auto and not info.is_preview then
    if entity.type ~= "entity-ghost" then
      core.cleanup_mismatched_pump_gauges_at(entity.surface, entity.position, nil)
    end
    ---@type LuaEntity?
    local final_ent = entity
    if entity.mirroring or info.is_bp or shared.needs_gtu_icon_normalization(info, entity.direction) then
      final_ent = core.normalize_connector(entity)
    elseif info.kind == "utu" and entity.type ~= "entity-ghost" then
      local wmask = core.get_connector_world_mask(entity)
      local canon = shared.canonical_for_world_mask("utu", wmask)
      if entity.direction ~= canon.dir or (info.mask or 0) ~= canon.local_mask then
        final_ent = core.replace_connector(entity, info.tier, "utu", wmask, nil)
      end
    end
    if final_ent and final_ent.valid then
      core.sync_overlays(final_ent)
      if shared.ISOLATE_PIPE_TIERS then
        core.adapt_facing_flow_controls(final_ent, nil)
      end
      guides.schedule_refresh_on_surface(final_ent.surface, final_ent.position)
      core.schedule_hover_lines_refresh_on_surface(final_ent.surface)
      ensure_guide_tick()
    end
    return
  end
  local pipe_rel
  entity, ename, pipe_rel = finalize_non_cfh_built(entity, ename, nil)
  if pipe_rel then
    local is_ptg = (entity.type == "pipe-to-ground" or (entity.type == "entity-ghost" and entity.ghost_type == "pipe-to-ground"))
    guides.schedule_refresh_on_surface(entity.surface, is_ptg and entity.position or nil)
    core.schedule_hover_lines_refresh_on_surface(entity.surface)
    ensure_guide_tick()
  end
end

script.on_event(defines.events.on_robot_built_entity, handle_non_player_built)
script.on_event(defines.events.script_raised_built, handle_non_player_built)
script.on_event(defines.events.script_raised_revive, handle_non_player_built)
script.on_event(defines.events.on_entity_cloned, ---@param event EventData.on_entity_cloned
function(event)
  local dst = event.destination
  if dst and dst.valid then
    core.sync_overlays(dst)
  end
end)
if defines.events.on_space_platform_built_entity then
  script.on_event(defines.events.on_space_platform_built_entity, handle_non_player_built)
end

script.on_event(defines.events.on_player_pipette, ---@param event EventData.on_player_pipette
function(event)
  local player = game.get_player(event.player_index)
  if not (player and player.valid) then return end
  storage.cursor_item_key = storage.cursor_item_key or {}
  storage.cursor_item_key[player.index] = get_cursor_identity_key(player)
  local held = guides.get_held_connector(player)
  if held then
    update_cursor_fluid_from_entity(player, player.selected, held.tier)
    core.reset_recent_to_entity(player, player.selected)
  else
    local sel = player.selected
    if sel and sel.valid then
      local etype = (sel.type == "entity-ghost") and sel.ghost_type or sel.type
      if etype == "pipe-to-ground" and shared.parse_entity_name(core.effective_name(sel)) == nil then
        update_cursor_fluid_from_entity(player, sel)
        core.reset_recent_to_entity(player, sel)
      end
    end
  end
  guides.refresh_for_player(player)
end)

script.on_event(defines.events.on_selected_entity_changed, ---@param event EventData.on_selected_entity_changed
function(event)
  local player = event.player_index and game.get_player(event.player_index)
  if player and player.valid then
    core.sync_hover_lines(player)
  end
end)

script.on_event(defines.events.on_entity_settings_pasted, ---@param event EventData.on_entity_settings_pasted
function(event)
  local player = game.get_player(event.player_index)
  core.handle_settings_paste(event.source, event.destination, player)
  if event.destination and event.destination.valid then
    guides.schedule_refresh_on_surface(event.destination.surface, event.destination.position)
    core.schedule_hover_lines_refresh_on_surface(event.destination.surface)
    ensure_guide_tick()
  elseif player and player.valid then
    guides.schedule_refresh_for_player(player.index, nil)
    ensure_guide_tick()
    core.sync_hover_lines(player)
  end
end)

script.on_event(defines.events.on_player_cursor_stack_changed, ---@param event EventData.on_player_cursor_stack_changed
function(event)
  local player = game.get_player(event.player_index)
  if not (player and player.valid) then return end

  storage.cursor_item_key = storage.cursor_item_key or {}
  local cur_key = get_cursor_identity_key(player)
  local prev_key = storage.cursor_item_key[player.index]
  if cur_key == prev_key and cur_key ~= "bp" then
    return
  end
  storage.cursor_item_key[player.index] = cur_key

  if storage.cursors[player.index] then
    storage.cursors[player.index].mirrored = false
  end

  -- Ensure a hidden `*-cursor` item never sits in main inventory (only sweep when a proxy was created)
  if storage.had_cursor_proxy and storage.had_cursor_proxy[player.index] then
    local inv = player.get_main_inventory()
    if inv and inv.valid then
      for i = 1, #inv do
        local st = inv[i]
        if st and st.valid_for_read then
          local pi = shared.parse_item_name(st.name)
          if pi and not pi.is_auto then
            st.clear()
          end
        end
      end
    end
    local now_cinfo = get_cursor_info(player)
    if not (now_cinfo and not now_cinfo.is_auto) then
      storage.had_cursor_proxy[player.index] = nil
    end
  end

  -- Upgrade any blueprint in cursor to use `-bp` proxies for chiral GTUs so H/V flip works natively
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read then
    if cs.is_blueprint and cs.is_blueprint_setup() then
      core.convert_blueprint_chiral_gtus(cs)
    elseif cs.is_blueprint_book then
      local b_inv = cs.get_inventory(defines.inventory.item_main)
      if b_inv and b_inv.valid and cs.active_index and cs.active_index >= 1 and cs.active_index <= #b_inv then
        local active = b_inv[cs.active_index]
        if active and active.valid and active.valid_for_read and active.is_blueprint then
          core.convert_blueprint_chiral_gtus(active)
        end
      end
    end
  end
  local rec = player.cursor_record
  if rec and rec.valid and rec.valid_for_write then
    core.convert_blueprint_chiral_gtus(rec)
  end

  local held = guides.get_held_connector(player)
  core.update_cursor_fluid_on_cursor_change(player, held, prev_key)
  guides.refresh_for_player(player)
end)

script.on_event(defines.events.on_player_setup_blueprint, ---@param event EventData.on_player_setup_blueprint
function(event)
  local player = game.get_player(event.player_index)
  local bp = event.record or event.stack
  if (not (bp and bp.valid)) and player and player.valid then
    local bts = player.blueprint_to_setup
    if bts and bts.valid and bts.valid_for_read and bts.is_blueprint then
      bp = bts
    elseif player.cursor_stack and player.cursor_stack.valid and player.cursor_stack.valid_for_read and player.cursor_stack.is_blueprint then
      bp = player.cursor_stack
    end
  end
  core.convert_blueprint_chiral_gtus(bp)
end)

script.on_event(defines.events.on_player_configured_blueprint, ---@param event EventData.on_player_configured_blueprint
function(event)
  local player = game.get_player(event.player_index)
  if not (player and player.valid) then return end
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read and cs.is_blueprint then
    core.convert_blueprint_chiral_gtus(cs)
  end
  local rec = player.cursor_record
  if rec and rec.valid and rec.valid_for_write then
    core.convert_blueprint_chiral_gtus(rec)
  end
end)

script.on_event(defines.events.on_player_rotated_entity, ---@param event EventData.on_player_rotated_entity
function(event)
  local entity = event.entity
  local player = event.player_index and game.get_player(event.player_index)
  if entity and entity.valid then
    local ename = core.effective_name(entity)
    if shared.needs_gtu_icon_normalization(shared.parse_entity_name(ename), entity.direction) then
      local norm = core.normalize_connector(entity)
      if norm and norm.valid then
        entity = norm
        ename = core.effective_name(entity)
        if player and player.valid then
          player.selected = norm
        end
      end
    end
    if shared.ISOLATE_PIPE_TIERS and shared.is_flow_control_entity(ename) then
      local reconciled, changed = core.reconcile_flow_control_categories(entity, player)
      if changed and reconciled and reconciled.valid then
        entity = reconciled
        if player and player.valid then
          player.selected = reconciled
        end
      end
    elseif shared.ISOLATE_PIPE_TIERS and is_pipe_related_entity(entity) then
      core.adapt_facing_flow_controls(entity, player)
    end
    if shared.CV_TO_PUMP[core.effective_name(entity)] then
      core.sync_cv_pump_gauges(entity)
    end
    core.sync_overlays(entity)
  end
  if is_pipe_related_entity(entity) then
    guides.schedule_refresh_on_surface(entity.surface, entity.position)
    core.schedule_hover_lines_refresh_on_surface(entity.surface)
    ensure_guide_tick()
    if player and player.valid and player.selected == entity then
      core.sync_hover_lines(player)
    end
  end
end)

script.on_event(defines.events.on_player_flipped_entity, ---@param event EventData.on_player_flipped_entity
function(event)
  local entity = event.entity
  if not (entity and entity.valid) then return end
  local player = event.player_index and game.get_player(event.player_index)
  local ename = core.effective_name(entity)
  local info = shared.parse_entity_name(ename)
  if info and not info.is_auto and not info.is_preview then
    local norm = core.normalize_connector(entity)
    if norm and norm.valid then
      core.sync_overlays(norm)
      if shared.ISOLATE_PIPE_TIERS then
        core.adapt_facing_flow_controls(norm, player)
      end
      if player and player.valid then
        player.selected = norm
      end
      guides.schedule_refresh_on_surface(norm.surface, norm.position)
      core.schedule_hover_lines_refresh_on_surface(norm.surface)
      ensure_guide_tick()
      return
    end
  end
  if shared.ISOLATE_PIPE_TIERS and shared.is_flow_control_entity(ename) then
    local reconciled, changed = core.reconcile_flow_control_categories(entity, player)
    if changed and reconciled and reconciled.valid then
      entity = reconciled
      if player and player.valid then
        player.selected = reconciled
      end
    end
  elseif shared.ISOLATE_PIPE_TIERS and is_pipe_related_entity(entity) then
    core.adapt_facing_flow_controls(entity, player)
  end
  if shared.CV_TO_PUMP[core.effective_name(entity)] then
    core.sync_cv_pump_gauges(entity)
  end
  core.sync_overlays(entity)
  if is_pipe_related_entity(entity) then
    guides.schedule_refresh_on_surface(entity.surface, entity.position)
    core.schedule_hover_lines_refresh_on_surface(entity.surface)
    ensure_guide_tick()
    if player and player.valid and player.selected == entity then
      core.sync_hover_lines(player)
    end
  end
end)

---@param event EventData.on_player_mined_entity | EventData.on_robot_mined_entity | EventData.on_entity_died | script_raised_destroy
local function handle_entity_removed(event)
  local entity = event.entity
  if not (entity and entity.valid) then return end
  local uid = entity.unit_number
  if uid and (
    (storage.overlays and storage.overlays[uid])
    or (storage.cv_pump_was_one_way and storage.cv_pump_was_one_way[uid] ~= nil)
    or (storage.cv_pump_cycle_steps and storage.cv_pump_cycle_steps[uid] ~= nil)
  ) then
    core.cleanup_entity_state(uid)
  end
  if not is_pipe_related_entity(entity) then
    return
  end
  if entity.surface and entity.surface.valid then
    core.remove_recent_placed(entity.surface.index, entity.position)
  end
  local ch_pos = nil
  local info = shared.parse_entity_name(core.effective_name(entity))
  if info and not info.is_auto and not info.is_preview then
    ch_pos = entity.position
  end
  guides.schedule_refresh_on_surface(entity.surface, ch_pos)
  core.schedule_hover_lines_refresh_on_surface(entity.surface)
  ensure_guide_tick()
end

script.on_event(defines.events.on_player_mined_entity, handle_entity_removed)
script.on_event(defines.events.on_robot_mined_entity, handle_entity_removed)
script.on_event(defines.events.on_entity_died, handle_entity_removed)
script.on_event(defines.events.script_raised_destroy, handle_entity_removed)

---@param event EventData.on_marked_for_upgrade | EventData.on_cancelled_upgrade
local function handle_upgrade_state_changed(event)
  local entity = event.entity
  if not (entity and entity.valid) then return end
  local info = shared.parse_entity_name(core.effective_name(entity))
  if info and not info.is_auto and not info.is_preview then
    core.sync_overlays(entity)
    if entity.surface and entity.surface.valid then
      guides.schedule_refresh_on_surface(entity.surface, entity.position)
      ensure_guide_tick()
    end
  end
end

script.on_event(defines.events.on_marked_for_upgrade, handle_upgrade_state_changed)
script.on_event(defines.events.on_cancelled_upgrade, handle_upgrade_state_changed)

script.on_event(defines.events.on_player_flushed_fluid, ---@param event EventData.on_player_flushed_fluid
function(event)
  if event.entity and event.entity.valid and event.entity.surface and event.entity.surface.valid then
    guides.schedule_refresh_on_surface(event.entity.surface, nil)
    ensure_guide_tick()
  else
    local player = event.player_index and game.get_player(event.player_index)
    if player and player.valid then
      guides.schedule_refresh_for_player(player.index, nil)
      ensure_guide_tick()
    end
  end
end)

script.on_event(defines.events.on_player_changed_surface, ---@param event EventData.on_player_changed_surface
function(event)
  local player = event.player_index and game.get_player(event.player_index)
  if player and player.valid then
    core.clear_hover_lines(player.index)
    guides.refresh_for_player(player)
  end
end)

script.on_event(defines.events.on_player_controller_changed, ---@param event EventData.on_player_controller_changed
function(event)
  local player = event.player_index and game.get_player(event.player_index)
  if player and player.valid then
    core.clear_hover_lines(player.index)
    guides.refresh_for_player(player)
  end
end)

script.on_event(defines.events.on_runtime_mod_setting_changed, ---@param event EventData.on_runtime_mod_setting_changed
function(event)
  if event.setting == "cfh-autoconnect-underground-pipes" and event.player_index then
    local player = game.get_player(event.player_index)
    if player and player.valid then
      guides.refresh_for_player(player)
    end
  end
end)

script.on_event(defines.events.on_player_left_game, ---@param event EventData.on_player_left_game
function(event)
  guides.clear(event.player_index)
  core.clear_hover_lines(event.player_index)
  if storage.replaced_fc then storage.replaced_fc[event.player_index] = nil end
  if storage.cursor_fluid then storage.cursor_fluid[event.player_index] = nil end
  if storage.cursor_tier then storage.cursor_tier[event.player_index] = nil end
  if storage.cursor_item_key then storage.cursor_item_key[event.player_index] = nil end
  if storage.had_cursor_proxy then storage.had_cursor_proxy[event.player_index] = nil end
  if storage.pending_guide_refresh then storage.pending_guide_refresh[event.player_index] = nil end
end)

script.on_event(defines.events.on_player_removed, ---@param event EventData.on_player_removed
function(event)
  guides.clear(event.player_index)
  core.clear_hover_lines(event.player_index)
  if storage.replaced then storage.replaced[event.player_index] = nil end
  if storage.replaced_fc then storage.replaced_fc[event.player_index] = nil end
  if storage.cursors then storage.cursors[event.player_index] = nil end
  if storage.recent_placed then storage.recent_placed[event.player_index] = nil end
  if storage.cursor_fluid then storage.cursor_fluid[event.player_index] = nil end
  if storage.cursor_tier then storage.cursor_tier[event.player_index] = nil end
  if storage.cursor_item_key then storage.cursor_item_key[event.player_index] = nil end
  if storage.had_cursor_proxy then storage.had_cursor_proxy[event.player_index] = nil end
  if storage.pending_guide_refresh then storage.pending_guide_refresh[event.player_index] = nil end
end)

script.on_nth_tick(30, function(event)
  if not storage.guides then return end
  for pid, g in pairs(storage.guides) do
    local anchor = g.anchor
    if anchor then
      local p = game.get_player(pid)
      if not (p and p.valid) then
        guides.clear(pid)
      elseif p.connected then
        local dx = p.position.x - anchor.x
        local dy = p.position.y - anchor.y
        local full_poll = (((event.tick + pid * 30) % 300) == 0)
        if p.surface.index ~= anchor.surface_index or (dx * dx + dy * dy) > 64 or full_poll then
          guides.refresh_for_player(p)
        end
      end
    end
  end
end)

if prototypes.custom_input["configurable-valves-switch"] then
  script.on_event("configurable-valves-switch", ---@param event CustomInputEvent
  function(event)
    local player = game.get_player(event.player_index)
    if not (player and player.valid) then return end
    local target = player.selected
    if not (target and target.valid) then return end
    local ename = core.effective_name(target)
    if shared.PUMP_NAMES[ename] then
      local new_e, changed = core.toggle_pump_cv_mode(target, player)
      if changed and new_e and new_e.valid then
        guides.schedule_refresh_on_surface(new_e.surface, new_e.position)
        core.sync_hover_lines(player, new_e)
        core.schedule_hover_lines_refresh_on_surface(new_e.surface)
        ensure_guide_tick()
      end
    end
  end)
end

-- =========================================================================
-- Commands & Remote Interface (Gated behind cfh-enable-dev-tools startup setting)
-- =========================================================================

if DEV_TOOLS_ENABLED and test_runner then
  commands.add_command("cfh-test", "Run Compact Fluid Handling tests (/cfh-test [filter|list])", ---@param cmd CustomCommandData
  function(cmd)
    local player = cmd.player_index and game.get_player(cmd.player_index)
    if player and player.valid and not player.admin then
      player.print("Admin privileges required to run /cfh-test.")
      return
    end
    local param = cmd.parameter and cmd.parameter:match("^%s*(.-)%s*$") or ""
    if param == "list" then
      local text = test_runner.format_list()
      if player and player.valid then
        player.print(text)
      else
        print(text)
        log(text)
      end
      return
    end
    local filter = (param ~= "") and param or nil
    local ok, results = test_runner.run(filter)
    local passed = 0
    for _, r in ipairs(results) do
      if r.ok then passed = passed + 1 end
    end
    local msg = string.format("[CFH-TEST] all_ok=%s passed=%d/%d", tostring(ok), passed, #results)
    if player and player.valid then
      player.print(msg)
    else
      log(msg)
    end
  end)

  remote.add_interface("compact-fluid-handling", {
    run_tests = function(filter)
      return test_runner.run(filter)
    end,
    list_tests = function()
      return test_runner.list()
    end,
  })
end

if DEV_TOOLS_ENABLED then
  commands.add_command("cfh-kit", "Give test kit of Compact Fluid Handling items", ---@param cmd CustomCommandData
  function(cmd)
    local player = cmd.player_index and game.get_player(cmd.player_index)
    if not (player and player.valid) then return end
    if not player.admin then
      player.print("Admin privileges required to run /cfh-kit.")
      return
    end
    for _, t in ipairs(shared.TIERS) do
      player.insert({ name = shared.user_item_name(t.id, "gtu"), count = 50 })
      player.insert({ name = shared.user_item_name(t.id, "utu"), count = 50 })
    end
    for _, vcfg in ipairs(shared.VALVES) do
      player.insert({ name = vcfg.name, count = 20 })
    end
    for _, p in ipairs(shared.PUMPS) do
      player.insert({ name = p.name, count = 20 })
    end
    for _, extra in ipairs(shared.PACK_CONFIG.defaults.kit_extra_items or {}) do
      if prototypes.item[extra.name] then
        player.insert({ name = extra.name, count = extra.count })
      end
    end
  end)
end
