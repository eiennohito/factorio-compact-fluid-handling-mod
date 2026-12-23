-- Shared headless test harness and surface/actor isolation helpers.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local M = {}

local D = defines.direction

local PLAYER_STORAGE_TABLES = {
  "recent_placed",
  "cursor_fluid",
  "cursor_tier",
  "replaced",
  "replaced_fc",
  "cursors",
  "cursor_item_key",
  "had_cursor_proxy",
  "pending_guide_refresh",
}

local function pick_two_fluids()
  local fa = prototypes.fluid["water"] and "water" or nil
  local fb = prototypes.fluid["petroleum-gas"] and "petroleum-gas" or (prototypes.fluid["steam"] and "steam" or nil)
  for fname, _ in pairs(prototypes.fluid) do
    if not fa then
      fa = fname
    elseif (not fb) and fname ~= fa then
      fb = fname
    end
  end
  return fa, fb
end

---@param p LuaPlayer | table | nil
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

---@param surface LuaSurface
---@param opts? table
---@return CFH.MockActor
local function create_actor_internal(surface, opts)
  opts = opts or {}
  local inv = opts.inventory
  local owns_inv = false
  if not inv then
    inv = game.create_inventory(opts.inventory_size or 40)
    owns_inv = true
  end
  local cursor_inv = nil
  local cursor_stack = nil
  if opts.create_cursor then
    cursor_inv = game.create_inventory(1)
    cursor_stack = cursor_inv[1]
  end

  local actor
  actor = {
    valid = true,
    index = opts.index or -1,
    admin = (opts.admin ~= false),
    cheat_mode = false,
    controller_type = opts.controller_type or defines.controllers.god,
    surface = surface,
    position = { x = 0, y = 0 },
    force = game.forces.player,
    cursor_stack = cursor_stack,
    cursor_ghost = nil,
    selected = nil,
    mod_settings = opts.mod_settings or {},
    can_reach_entity = opts.can_reach_entity,
    _last_flying_text = nil,
    is_cursor_blueprint = function() return false end,
    get_main_inventory = function() return inv end,
    insert = function(stack) return inv.insert(stack) end,
    remove_item = function(stack) return inv.remove(stack) end,
    clear_cursor = function()
      if not cursor_inv then return true end
      local st = cursor_inv[1]
      if st and st.valid and st.valid_for_read then
        local ins = inv.insert(st)
        if ins >= st.count then
          st.clear()
        elseif ins > 0 then
          st.count = st.count - ins
        end
      end
      return not (cursor_inv[1].valid_for_read)
    end,
    create_local_flying_text = function(ft_opts)
      actor._last_flying_text = ft_opts
    end,
    teleport = function() end,
    _destroy = function()
      if cursor_inv and cursor_inv.valid then cursor_inv.destroy() end
      if owns_inv and inv and inv.valid then inv.destroy() end
    end,
  }
  return actor
end

---@return CFH.TestContext
function M.create_context()
  for sname, s in pairs(game.surfaces) do
    if (sname == "cfh-verify" or sname:match("^cfh%-verify%-")) and s and s.valid then
      game.delete_surface(s)
    end
  end

  local surface_name = "cfh-verify"
  local suffix = 0
  while game.surfaces[surface_name] do
    suffix = suffix + 1
    surface_name = "cfh-verify-" .. tostring(suffix)
  end

  local surface = game.create_surface(surface_name, {
    width = 512,
    height = 512,
    default_enable_all_autoplace_controls = false,
  })
  surface.generate_with_lab_tiles = true
  surface.always_day = true
  surface.request_to_generate_chunks({ 0, 0 }, 6)
  surface.force_generate_chunk_requests()

  local player = create_actor_internal(surface, {
    index = -1,
    admin = true,
    controller_type = defines.controllers.god,
    inventory_size = 40,
    create_cursor = true,
  })

  local t1 = shared.TIERS[1]
  local t2 = shared.TIERS[2]
  local t1_id = t1.id
  local t2_id = t2.id
  local reg_pipe = t1.regular_pipe_item or "pipe"
  local FLUID_A, FLUID_B = pick_two_fluids()

  local extra_actors = {}
  local ctx = {}

  ctx.surface = surface
  ctx.player = player
  ctx.is_mock = true
  ctx.t1 = t1
  ctx.t2 = t2
  ctx.t1_id = t1_id
  ctx.t2_id = t2_id
  ctx.reg_pipe = reg_pipe
  ctx.FLUID_A = FLUID_A
  ctx.FLUID_B = FLUID_B

  function ctx.fluid_seg(ent)
    if not (ent and ent.valid) then return nil end
    if not ent.has_fluid_segment(1) then return nil end
    return ent.get_fluid_segment_id(1)
  end

  function ctx.count_connected_underground(entity)
    if not (entity and entity.valid) then return 0, {} end
    local cnt = 0
    local targets = {}
    local conns = entity.get_fluid_box_pipe_connections(1)
    if not conns then return 0, targets end
    for _, c in ipairs(conns) do
      if c.connection_type == "underground" and (c.target_owner or c.target) then
        local owner = c.target_owner or c.target
        if owner and owner.valid then
          cnt = cnt + 1
          table.insert(targets, owner.name)
        end
      end
    end
    return cnt, targets
  end

  function ctx.specs_for(specs, pos)
    local by_dir = {}
    local cnt = 0
    for _, sp in ipairs(specs) do
      if math.abs(sp.position.x - pos.x) < 0.2 and math.abs(sp.position.y - pos.y) < 0.2 then
        by_dir[sp.direction] = sp.length
        cnt = cnt + 1
      end
    end
    return by_dir, cnt
  end

  function ctx.make_mock_actor(opts)
    local actor = create_actor_internal(surface, opts)
    table.insert(extra_actors, actor)
    return actor
  end

  function ctx.sim_build(item_name, pos, dir, mask_cursor, recent_set, preferred_fluid)
    local norm_pos = { x = pos.x or pos[1], y = pos.y or pos[2] }
    local is_auto = (mask_cursor == nil)
    local e_name = is_auto and shared.auto_name(t1_id, item_name:match("%-gtu") and "gtu" or "utu")
      or shared.preview_name(t1_id, item_name:match("%-gtu") and "gtu" or "utu", mask_cursor)
    local pinfo = shared.parse_item_name(item_name)
    if pinfo then
      e_name = is_auto and shared.auto_name(pinfo.tier, pinfo.kind) or shared.preview_name(pinfo.tier, pinfo.kind, mask_cursor)
    end

    local snap_replaced = nil
    local ex, ex_info = core.find_connector_at(surface, norm_pos)
    if ex and ex.valid and ex_info and not ex_info.is_preview then
      local is_gh = core.is_ghost(ex)
      local wmask = core.get_connector_world_mask(ex)
      snap_replaced = {
        tier = ex_info.tier,
        kind = ex_info.kind,
        dir = ex.direction,
        wmask = wmask,
        old_local_mask = ex_info.is_auto and ((ex_info.kind == "gtu") and shared.DEFAULT_GTU_LOCAL_MASK or shared.DEFAULT_UTU_LOCAL_MASK) or ex_info.mask,
        old_cost = is_gh and 0 or (ex_info.is_auto and 1 or shared.item_cost(ex_info.kind, wmask)),
        health_ratio = core.get_health_ratio(ex),
        quality = core.entity_quality(ex),
        was_ghost = is_gh,
        tick = game.tick,
      }
      -- Simulate C++ fast_replace inventory exchange for real entities (ghosts refund 0)
      if (not is_gh) and not core.player_has_free_build(player) then
        local old_item = shared.user_item_name(ex_info.tier, ex_info.kind)
        core.adjust_player_item(player, old_item, snap_replaced.old_cost, snap_replaced.quality)
      end
    end

    if is_auto and pinfo and not core.player_has_free_build(player) then
      core.adjust_player_item(player, pinfo.user_item, -1)
    end

    local raw = surface.create_entity({
      name = e_name,
      position = norm_pos,
      direction = dir or D.north,
      force = "player",
      player = as_real_player(player),
      fast_replace = (snap_replaced ~= nil),
      spill = false,
      create_build_effect_smoke = false,
    })

    local cinfo = pinfo and {
      tier = pinfo.tier,
      kind = pinfo.kind,
      is_auto = is_auto,
      mask = mask_cursor,
      user_item = pinfo.user_item,
    } or nil

    return core.apply_on_built(raw, player, cinfo, snap_replaced, recent_set or {}, preferred_fluid)
  end

  local function clear_actor_storage(pid)
    if not pid then return end
    guides.clear(pid)
    core.clear_hover_lines(pid)
    for _, tbl_name in ipairs(PLAYER_STORAGE_TABLES) do
      if storage[tbl_name] then
        storage[tbl_name][pid] = nil
      end
    end
  end

  function ctx.reset_case()
    clear_actor_storage(player.index)
    for _, actor in ipairs(extra_actors) do
      clear_actor_storage(actor.index)
      actor._destroy()
    end
    extra_actors = {}

    core.clear_all_hover_lines()

    if surface and surface.valid then
      for _, ent in ipairs(surface.find_entities()) do
        if ent and ent.valid then
          if ent.unit_number then
            core.cleanup_entity_state(ent.unit_number)
          end
          ent.destroy()
        end
      end
    end

    storage.overlays = {}
    storage.overlays_by_pos = {}
    storage.overlay_pos_for_uid = {}
    storage.cv_pump_was_one_way = {}
    storage.cv_pump_cycle_steps = {}

    local inv = player.get_main_inventory()
    if inv and inv.valid then
      inv.clear()
    end
    if player.cursor_stack and player.cursor_stack.valid then
      player.cursor_stack.clear()
    end
    player.cursor_ghost = nil
    player.selected = nil
    player.mod_settings = {}
    player.cheat_mode = false
    player.position = { x = 0, y = 0 }
    player._last_flying_text = nil
  end

  function ctx.teardown()
    ctx.reset_case()
    player._destroy()
    if surface and surface.valid then
      game.delete_surface(surface)
    end
  end

  return ctx
end

return M
