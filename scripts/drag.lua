-- Elastic drag-to-place handler for Compact Fluid Handling UTU connectors.
-- Turns continuous LMB drags along any cardinal direction into clean max-reach
-- I-shaped chains (and L corners on 90-degree turns) regardless of cursor rotation,
-- while automatically yielding to parallel bus placement when dragging across perpendicular ports.

local shared = require("shared")
local core = require("scripts.core")

local M = {}

local D = defines.direction
local DRAG_TIMEOUT_TICKS = 120

local function sign_for_dir(dir)
  if dir == D.east or dir == D.south then return 1 end
  return -1
end

local function dir_along_delta(dx, dy)
  if math.abs(dy) < 0.25 and math.abs(dx) >= 0.75 then
    return (dx > 0) and D.east or D.west, "x", math.floor(math.abs(dx) + 0.5)
  elseif math.abs(dx) < 0.25 and math.abs(dy) >= 0.75 then
    return (dy > 0) and D.south or D.north, "y", math.floor(math.abs(dy) + 0.5)
  end
  return nil, nil, 0
end

local function get_cursor_ghost_name(player)
  local cg = player.cursor_ghost
  if not cg then return nil end
  local raw = (type(cg) == "string") and cg or cg.name
  return (type(raw) == "string") and raw or (raw and raw.name) or nil
end

local function refund_item_to_player(player, item_name, count)
  if not (player and player.valid and item_name and count and count > 0) then return end
  if core.player_has_free_build(player) then return end

  local rem = count
  local cs = player.cursor_stack
  if cs and cs.valid then
    local proto = prototypes.item[item_name]
    local max_st = proto and proto.stack_size or 50
    if cs.valid_for_read and cs.name == item_name then
      local space = max_st - cs.count
      if space > 0 then
        local add = math.min(rem, space)
        cs.count = cs.count + add
        rem = rem - add
      end
    elseif (not cs.valid_for_read) then
      local cg_name = get_cursor_ghost_name(player)
      if (not player.cursor_ghost) or (cg_name == item_name) then
        local add = math.min(rem, max_st)
        storage.cursor_item_key = storage.cursor_item_key or {}
        if cg_name == item_name then
          storage.cursor_item_key[player.index] = false
          player.cursor_ghost = nil
        end
        storage.cursor_item_key[player.index] = "s:" .. item_name
        if cs.set_stack({ name = item_name, count = add }) then
          rem = rem - add
        else
          storage.cursor_item_key[player.index] = false
        end
      end
    end
  end
  if rem > 0 then
    core.adjust_player_item(player, item_name, rem)
  end
end

local function prune_undo_at(player, surface_index, pos)
  if type(player) ~= "userdata" or not player.valid then return end
  local ur = player.undo_redo_stack
  if not (ur and ur.valid) then return end

  local px = pos.x or pos[1]
  local py = pos.y or pos[2]
  pcall(function()
    local cnt = ur.get_undo_item_count()
    local limit = math.min(cnt, 6)
    for idx = 1, limit do
      local actions = ur.get_undo_item(idx)
      if type(actions) == "table" then
        for a_idx = #actions, 1, -1 do
          local act = actions[a_idx]
          if act and act.type == "built-entity"
            and ((not act.surface_index) or act.surface_index == surface_index)
            and act.target and act.target.position
            and type(act.target.name) == "string" and act.target.name:match("^cfh%-") then
            local tx = act.target.position.x or act.target.position[1]
            local ty = act.target.position.y or act.target.position[2]
            if tx and ty and math.abs(tx - px) < 0.25 and math.abs(ty - py) < 0.25 then
              if #actions <= 1 then
                ur.remove_undo_item(idx)
              else
                ur.remove_undo_action(idx, a_idx)
              end
              return
            end
          end
        end
      end
    end
  end)
end

local function destroy_trail_entity(te, player, surface, user_item, is_gh)
  if not (te and te.valid) then return end
  local te_pos = { x = te.position.x, y = te.position.y }
  local refund_cost = is_gh and 0 or math.max(1, shared.item_cost("utu", core.get_connector_world_mask(te)))
  if not is_gh and te.unit_number then
    core.clear_overlays(te.unit_number)
  end
  core.remove_recent_placed(surface.index, te_pos)
  prune_undo_at(player, surface.index, te_pos)
  te.destroy()
  if not is_gh and refund_cost > 0 then
    refund_item_to_player(player, user_item, refund_cost)
  end
end

local function has_axis_blocker_between(surface, pos_a, pos_b, dir, expected_cat, exclude_ent)
  local ax = pos_a.x or pos_a[1]
  local ay = pos_a.y or pos_a[2]
  local bx = pos_b.x or pos_b[1]
  local by = pos_b.y or pos_b[2]
  local vec = shared.DIR_VECTOR[dir]
  local opp_dir = shared.opposite_dir(dir)
  local dir_bit = shared.dir_to_bit(dir)
  local opp_bit = shared.dir_to_bit(opp_dir)
  local total_steps = math.floor((bx - ax) * vec.x + (by - ay) * vec.y + 0.5)
  if total_steps <= 1 then return false end

  local x1, y1 = ax + vec.x, ay + vec.y
  local x2, y2 = ax + vec.x * (total_steps - 1), ay + vec.y * (total_steps - 1)
  local area = {
    { math.min(x1, x2) - 0.35, math.min(y1, y2) - 0.35 },
    { math.max(x1, x2) + 0.35, math.max(y1, y2) + 0.35 },
  }
  for _, e in ipairs(core.find_ug_entities_in_area(surface, area, expected_cat)) do
    if e.valid and e ~= exclude_ent and not shared.is_transient_entity(core.effective_name(e)) then
      local ex = e.position.x
      local ey = e.position.y
      local step = math.floor((ex - ax) * vec.x + (ey - ay) * vec.y + 0.5)
      if step >= 1 and step <= (total_steps - 1)
        and math.abs(ex - (ax + vec.x * step)) <= 0.35
        and math.abs(ey - (ay + vec.y * step)) <= 0.35 then
        local info = shared.parse_entity_name(core.effective_name(e))
        if info and not info.is_preview then
          if (not expected_cat) or (shared.tier_connection_category(info.tier) == expected_cat) then
            local wmask = core.get_planned_world_mask(e)
            if shared.has_bit(wmask, dir_bit) or shared.has_bit(wmask, opp_bit) then
              return true
            end
          end
        else
          if core.entity_has_underground_port(e, dir, expected_cat)
            or core.entity_has_underground_port(e, opp_dir, expected_cat) then
            return true
          end
        end
      end
    end
  end
  return false
end

local function open_anchor_dir(anchor_ent, tier_id, open_bit, player, is_gh)
  if not (anchor_ent and anchor_ent.valid) then return nil, false end
  local cur_wmask = core.get_connector_world_mask(anchor_ent)
  if shared.has_bit(cur_wmask, open_bit) then
    return anchor_ent, true
  end

  local new_wmask = shared.set_bit(cur_wmask, open_bit)
  if new_wmask == cur_wmask then
    return anchor_ent, true
  end

  if not is_gh then
    local user_item = shared.user_item_name(tier_id, "utu")
    local old_cost = shared.item_cost("utu", cur_wmask)
    local new_cost = shared.item_cost("utu", new_wmask)
    local delta = new_cost - old_cost
    if delta ~= 0 then
      local deltas = { [user_item] = -delta }
      if not core.can_afford_deltas(player, deltas) then
        return anchor_ent, false
      end
      core.apply_cost_deltas(player, deltas)
    end
  end

  local replaced = core.replace_connector(anchor_ent, tier_id, "utu", new_wmask, nil)
  return replaced, (replaced ~= nil and replaced.valid)
end

local function compute_trail_wmask(surface, pos, drag_dir, opp_bit, reach, self_cat, anchor_fluid)
  local wmask = opp_bit
  local drag_bit = shared.dir_to_bit(drag_dir)
  local fwd = core.scan_opposing_pipe(surface, pos, drag_dir, reach, true, self_cat)
  if fwd and fwd.in_range and fwd.has_port and not core.check_fluid_conflict(anchor_fluid, fwd.fluid_id) then
    wmask = shared.set_bit(wmask, drag_bit)
  end
  return wmask
end

local function create_waypoint(surface, pos, tier_id, wmask, force, qual, player, is_gh)
  local canon = shared.canonical_for_world_mask("utu", wmask)
  local ename = shared.entity_name(tier_id, "utu", canon.local_mask)
  if is_gh then
    local gh_player = (type(player) == "userdata" and player.valid) and player or nil
    return surface.create_entity({
      name = "entity-ghost",
      inner_name = ename,
      position = pos,
      direction = canon.dir,
      force = force,
      quality = qual,
      player = gh_player,
      raise_built = false,
      create_build_effect_smoke = false,
    })
  end
  local ent = surface.create_entity({
    name = ename,
    position = pos,
    direction = canon.dir,
    force = force,
    quality = qual,
    create_build_effect_smoke = false,
    raise_built = false,
  })
  if ent and ent.valid then
    if type(player) == "userdata" and player.valid then
      ent.last_user = player
    end
    core.sync_overlays(ent)
  end
  return ent
end

local function can_place_utu_at(surface, pos, tier_id, wmask, force, is_gh)
  local canon = shared.canonical_for_world_mask("utu", wmask)
  local ename = shared.entity_name(tier_id, "utu", canon.local_mask)
  if is_gh then
    return surface.can_place_entity({
      name = "entity-ghost",
      inner_name = ename,
      position = pos,
      direction = canon.dir,
      force = force,
      build_check_type = defines.build_check_type.manual_ghost,
    })
  end
  return surface.can_place_entity({
    name = ename,
    position = pos,
    direction = canon.dir,
    force = force,
    build_check_type = defines.build_check_type.manual,
  })
end

function M.clear(player_index)
  if not (storage.drag and player_index) then return end
  storage.drag[player_index] = nil
end

function M.preserve_on_noop_replace(player_index, new_entity, info, is_gh)
  local drag = storage.drag and player_index and storage.drag[player_index] or nil
  if not drag then return false end
  if not (new_entity and new_entity.valid and info and info.kind == "utu") then
    return false
  end
  local surface = new_entity.surface
  local now = game and game.tick or 0
  if not (surface and surface.valid
    and drag.surface_index == surface.index
    and drag.tier == info.tier
    and drag.is_ghost == is_gh
    and (now - (drag.last_tick or 0)) <= DRAG_TIMEOUT_TICKS) then
    return false
  end

  local nx = new_entity.position.x
  local ny = new_entity.position.y
  if math.abs(nx - drag.anchor_pos.x) < 0.25 and math.abs(ny - drag.anchor_pos.y) < 0.25 then
    drag.anchor_entity = new_entity
  elseif drag.trail_pos and math.abs(nx - drag.trail_pos.x) < 0.25 and math.abs(ny - drag.trail_pos.y) < 0.25 then
    drag.trail_entity = new_entity
  end
  drag.last_tick = now
  return true
end

function M.start_session(player, entity, info, cursor_dir, locked_fluid)
  if not (player and player.valid and player.index and entity and entity.valid and info and info.kind == "utu") then
    return
  end
  local surface = entity.surface
  if not (surface and surface.valid) then return end
  storage.drag = storage.drag or {}
  storage.drag[player.index] = {
    surface_index = surface.index,
    tier = info.tier,
    reach = shared.tier_distance(info.tier, "utu"),
    is_ghost = core.is_ghost(entity),
    anchor_pos = { x = entity.position.x, y = entity.position.y },
    anchor_entity = entity,
    anchor_fluid = locked_fluid or core.get_entity_fluid_id(entity),
    trail_pos = nil,
    trail_entity = nil,
    axis = nil,
    drag_dir = nil,
    cursor_dir = cursor_dir,
    stretched = false,
    last_tick = game and game.tick or 0,
  }
end

function M.handle_drag_build(entity, player, info, build_dir)
  if not (player and player.valid and player.index and entity and entity.valid and info and info.kind == "utu") then
    return false
  end
  local drag = storage.drag and storage.drag[player.index] or nil
  if not drag then
    return false
  end

  local surface = entity.surface
  local is_gh = core.is_ghost(entity)
  local now = game and game.tick or 0
  if not (surface and surface.valid
    and drag.surface_index == surface.index
    and drag.tier == info.tier
    and drag.is_ghost == is_gh
    and (now - (drag.last_tick or 0)) <= DRAG_TIMEOUT_TICKS) then
    M.clear(player.index)
    return false
  end

  local reach = drag.reach
  local self_cat = shared.tier_connection_category(info.tier)
  local user_item = shared.user_item_name(info.tier, "utu")
  local px = entity.position.x
  local py = entity.position.y
  local cur_pos = { x = px, y = py }
  local ax = drag.anchor_pos.x
  local ay = drag.anchor_pos.y

  if drag.parallel_bus then
    local on_bus_axis = (drag.axis == "x" and math.abs(py - ay) < 0.25)
      or (drag.axis == "y" and math.abs(px - ax) < 0.25)
    if on_bus_axis then
      drag.last_tick = now
      return false, nil, nil, true
    end
    M.clear(player.index)
    return false
  end

  if not (drag.anchor_entity and drag.anchor_entity.valid) then
    M.clear(player.index)
    return false
  end

  if not drag.axis then
    local move_dir, move_axis = dir_along_delta(px - ax, py - ay)
    if not move_dir then
      M.clear(player.index)
      return false
    end
    local anchor_wmask = core.get_connector_world_mask(drag.anchor_entity)
    local axis_mask = (move_axis == "x") and 10 or 5
    local perp_mask = (move_axis == "x") and 5 or 10
    if bit32.band(anchor_wmask, perp_mask) ~= 0 and bit32.band(anchor_wmask, axis_mask) == 0 then
      local perp_dirs = (move_axis == "x") and { D.north, D.south } or { D.east, D.west }
      local rset = core.get_player_recent_set(player)
      local pfluid = (type(player) == "userdata" and player.valid and storage.cursor_fluid and storage.cursor_fluid[player.index]) or nil
      for _, pdir in ipairs(perp_dirs) do
        local pt = core.scan_autoconnect_target(surface, cur_pos, pdir, reach, nil, self_cat, rset, pfluid)
        if pt then
          -- Parallel bus drag: anchor connected perpendicularly and current tile also connects perpendicularly
          drag.axis = move_axis
          drag.parallel_bus = true
          drag.last_tick = now
          return false, nil, nil, true
        end
      end
    end
    drag.axis = move_axis
    drag.drag_dir = move_dir
  else
    local on_anchor_axis = (drag.axis == "x" and math.abs(py - ay) < 0.25)
      or (drag.axis == "y" and math.abs(px - ax) < 0.25)
    if not on_anchor_axis then
      -- Check 90-degree corner turn off current trail (or just-promoted anchor at max reach)
      local pivot_pos = (drag.trail_entity and drag.trail_entity.valid and drag.trail_pos)
        or (drag.stretched and drag.anchor_pos or nil)
      local pivot_ent = (drag.trail_entity and drag.trail_entity.valid and drag.trail_entity)
        or (drag.stretched and drag.anchor_entity or nil)
      if drag.stretched and pivot_pos and pivot_ent and pivot_ent.valid then
        local c_dir, c_axis, c_dist = dir_along_delta(px - pivot_pos.x, py - pivot_pos.y)
        if c_dir and c_axis ~= drag.axis and c_dist >= 1 and c_dist <= reach then
          drag.anchor_pos = { x = pivot_pos.x, y = pivot_pos.y }
          drag.anchor_entity = pivot_ent
          drag.trail_pos = nil
          drag.trail_entity = nil
          drag.axis = c_axis
          drag.drag_dir = c_dir
          ax = drag.anchor_pos.x
          ay = drag.anchor_pos.y
        else
          M.clear(player.index)
          return false
        end
      else
        M.clear(player.index)
        return false
      end
    end
  end

  local drag_dir = drag.drag_dir
  local drag_bit = shared.dir_to_bit(drag_dir)
  local opp_dir = shared.opposite_dir(drag_dir)
  local opp_bit = shared.dir_to_bit(opp_dir)
  local sign = sign_for_dir(drag_dir)
  local dist = (drag.axis == "x") and math.floor((px - ax) * sign + 0.5) or math.floor((py - ay) * sign + 0.5)

  if dist <= 0 then
    M.clear(player.index)
    return false
  end

  local old_trail = (drag.trail_entity and drag.trail_entity.valid) and drag.trail_entity or nil

  -- Case 1: Within max reach (1..reach) from current anchor
  if dist <= reach then
    if has_axis_blocker_between(surface, drag.anchor_pos, cur_pos, drag_dir, self_cat, old_trail) then
      M.clear(player.index)
      return false
    end

    local new_anchor, open_ok = open_anchor_dir(drag.anchor_entity, info.tier, drag_bit, player, is_gh)
    if not open_ok then
      M.clear(player.index)
      return false
    end
    drag.anchor_entity = new_anchor
    drag.anchor_fluid = drag.anchor_fluid or core.get_entity_fluid_id(new_anchor)

    if old_trail then
      destroy_trail_entity(old_trail, player, surface, user_item, is_gh)
    end

    local trail_wmask = compute_trail_wmask(surface, cur_pos, drag_dir, opp_bit, reach, self_cat, drag.anchor_fluid)
    local new_trail = core.replace_connector(entity, info.tier, "utu", trail_wmask, nil)
    if not (new_trail and new_trail.valid) then
      M.clear(player.index)
      return false
    end

    drag.stretched = true
    drag.last_tick = now
    if dist == reach then
      drag.anchor_pos = cur_pos
      drag.anchor_entity = new_trail
      drag.trail_pos = nil
      drag.trail_entity = nil
    else
      drag.trail_pos = cur_pos
      drag.trail_entity = new_trail
    end
    return true, new_trail, drag.anchor_fluid
  end

  -- Case 2: Exceeded max reach (obstacle hop or fast mouse flick) -> lock farthest waypoint M
  local vec = shared.DIR_VECTOR[drag_dir]
  local force = entity.force
  local qual = entity.quality
  local t_dist = 0
  if old_trail and drag.trail_pos then
    t_dist = (drag.axis == "x")
      and math.floor((drag.trail_pos.x - ax) * sign + 0.5)
      or math.floor((drag.trail_pos.y - ay) * sign + 0.5)
  end

  local wp_entity = nil
  local wp_pos = nil
  local cand_pos = nil
  for s = reach, math.max(1, t_dist + 1), -1 do
    local p = { x = ax + vec.x * s, y = ay + vec.y * s }
    if (not has_axis_blocker_between(surface, drag.anchor_pos, p, drag_dir, self_cat, old_trail))
      and can_place_utu_at(surface, p, info.tier, opp_bit, force, is_gh) then
      cand_pos = p
      break
    end
  end

  if cand_pos then
    -- Creating M needs 1 item only if there is no existing `old_trail` to move onto M
    local free_build = is_gh or core.player_has_free_build(player)
    if (not old_trail) and (not free_build) and core.count_player_item(player, user_item) < 1 then
      M.clear(player.index)
      return false
    end

    local new_anchor, open_ok = open_anchor_dir(drag.anchor_entity, info.tier, drag_bit, player, is_gh)
    if not open_ok then
      M.clear(player.index)
      return false
    end
    drag.anchor_entity = new_anchor
    drag.anchor_fluid = drag.anchor_fluid or core.get_entity_fluid_id(new_anchor)

    if old_trail then
      destroy_trail_entity(old_trail, player, surface, user_item, is_gh)
    end
    if (not is_gh) and (not free_build) then
      core.apply_cost_deltas(player, { [user_item] = -1 })
    end

    local can_chain = (dist - math.floor(((cand_pos.x - ax) * vec.x + (cand_pos.y - ay) * vec.y) + 0.5)) <= reach
      and (not has_axis_blocker_between(surface, cand_pos, cur_pos, drag_dir, self_cat, nil))
    local wp_wmask = can_chain and shared.set_bit(opp_bit, drag_bit) or opp_bit
    wp_entity = create_waypoint(surface, cand_pos, info.tier, wp_wmask, force, qual, player, is_gh)
    if not (wp_entity and wp_entity.valid) then
      if (not is_gh) and (not free_build) then
        refund_item_to_player(player, user_item, 1)
      end
      M.clear(player.index)
      return false
    end
    wp_pos = cand_pos
  elseif old_trail then
    wp_entity = old_trail
    wp_pos = drag.trail_pos
  else
    M.clear(player.index)
    return false
  end

  local d_mp = (drag.axis == "x")
    and math.floor((px - wp_pos.x) * sign + 0.5)
    or math.floor((py - wp_pos.y) * sign + 0.5)

  if d_mp >= 1 and d_mp <= reach and (not has_axis_blocker_between(surface, wp_pos, cur_pos, drag_dir, self_cat, nil)) then
    local updated_wp, wp_ok = open_anchor_dir(wp_entity, info.tier, drag_bit, player, is_gh)
    if not wp_ok then
      M.clear(player.index)
      return false
    end
    local trail_wmask = compute_trail_wmask(surface, cur_pos, drag_dir, opp_bit, reach, self_cat, drag.anchor_fluid)
    local new_trail = core.replace_connector(entity, info.tier, "utu", trail_wmask, nil)
    if not (new_trail and new_trail.valid) then
      M.clear(player.index)
      return false
    end

    drag.stretched = true
    drag.last_tick = now
    if d_mp == reach then
      drag.anchor_pos = cur_pos
      drag.anchor_entity = new_trail
      drag.trail_pos = nil
      drag.trail_entity = nil
    else
      drag.anchor_pos = { x = wp_pos.x, y = wp_pos.y }
      drag.anchor_entity = updated_wp
      drag.trail_pos = cur_pos
      drag.trail_entity = new_trail
    end
    return true, new_trail, drag.anchor_fluid
  end

  -- Gap between waypoint M and cursor is > reach or blocked; leave M closed as end-cap and start fresh at P
  M.clear(player.index)
  return false
end

return M
