-- Chevron overlays and coalesced pump/valve hover connection lines.
-- Depends only on shared, scripts.ports, and scripts.fluid_scan.

local shared = require("shared")
local ports = require("scripts.ports")
local fluid_scan = require("scripts.fluid_scan")

local M = {}

local D = defines.direction
local as_real_player = ports.as_real_player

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
  local pkey = (surface and surface.valid) and ports.tile_key(surface.index, entity.position) or nil
  if pkey and storage.overlays_by_pos then
    local prev_uid = storage.overlays_by_pos[pkey]
    if prev_uid and prev_uid ~= uid then
      M.clear_overlays(prev_uid)
    end
  end
  M.clear_overlays(uid)

  if ports.is_ghost(entity) then return end
  local ename = entity.name
  if not (surface and surface.valid) then return end

  local draw_specs = {}
  local info = shared.parse_entity_name(ename)
  if info and not info.is_auto and not info.is_preview and not info.is_bp then
    local actual_wmask = ports.get_connector_world_mask(entity)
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
      local planned_wmask, _, has_plan = ports.get_planned_world_mask(entity)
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

  local ename = ports.effective_name(entity)
  if not shared.CV_TO_PUMP[ename] then
    return 0
  end

  local spec = shared.PUMP_NAMES[ename]
  if not spec then return 0 end

  local self_cat = (not spec.cross_tier) and shared.tier_connection_category(spec.tier) or nil
  local links = {}

  if ports.is_ghost(entity) then
    for _, dir in ipairs({ entity.direction, shared.opposite_dir(entity.direction) }) do
      local hit = fluid_scan.scan_opposing_pipe(surface, entity.position, dir, spec.distance, true, self_cat, true)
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
                local has_p, p_r = ports.entity_has_underground_port(peer_ent, opp_dir, self_cat)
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


return M
