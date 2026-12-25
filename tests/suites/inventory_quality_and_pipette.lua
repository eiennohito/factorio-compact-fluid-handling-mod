-- Inventory item-cost scaling, cursor conservation, pipette resolution, and quality-aware accounting.

local shared = require("shared")
local core = require("scripts.core")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "scaled_item_cost_refund_block_and_upgrade_rollback",
  description = "GTU/UTU max(1,k-1) cost scaling, toggle deduct/refund, insufficient-item block, and unaffordable upgrade rollback",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local t2_id = ctx.t2_id

    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_t2   = shared.user_item_name(t2_id, "gtu")

    inv.insert({ name = gtu_item, count = 4 })

    local ge = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    inv.remove({ name = gtu_item, count = 1 })
    ge = core.mutate_entity(ge, 2, player)
    local c_after_2 = inv.get_item_count(gtu_item)
    ge = core.mutate_entity(ge, 4, player)
    ge = core.mutate_entity(ge, 8, player)
    local c_after_4 = inv.get_item_count(gtu_item)

    ge = core.mutate_entity(ge, 8, player)
    local c_refund = inv.get_item_count(gtu_item)

    inv.remove({ name = gtu_item, count = c_refund })
    player._last_flying_text = nil
    local ge_blocked, ch_blocked = core.mutate_entity(ge, 8, player)
    local ft = player._last_flying_text
    local tx = ft and ft.text
    local msg_ok = (tx ~= nil) and (tx[1] == "cfh.not-enough-items") and (type(tx[2]) == "table") and (tx[2][1] == "item-name.cfh-gtu")
    local blocked_ok = (not ch_blocked) and core.get_connector_world_mask(ge_blocked) == 7 and msg_ok

    inv.clear()
    inv.insert({ name = utu_item, count = 2 })
    local ue = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 5.5, 0.5 }, direction = D.north, force = "player" })
    ue = core.mutate_entity(ue, 2, player)
    local u_left_2ports = inv.get_item_count(utu_item)
    ue = core.mutate_entity(ue, 4, player)
    local u_left_3ports = inv.get_item_count(utu_item)
    ue = core.mutate_entity(ue, 8, player)
    local u_left_4ports = inv.get_item_count(utu_item)

    inv.clear()
    inv.insert({ name = gtu_t2, count = 2 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 15), position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    local up_res = ctx.sim_build(gtu_t2, { 10.5, 0.5 }, D.north)
    local rollback_ok = up_res and up_res.valid
      and shared.parse_entity_name(up_res.name).tier == t1_id
      and inv.get_item_count(gtu_t2) == 2
      and inv.get_item_count(gtu_item) == 0

    local ok = (c_after_2 == 3) and (c_after_4 == 1) and (c_refund == 2) and blocked_ok
      and (u_left_2ports == 2) and (u_left_3ports == 1) and (u_left_4ports == 0)
      and rollback_ok
    return ok, string.format(
      "gtu=(%d,%d,%d) blk=%s utu=(%d,%d,%d) rb=%s",
      c_after_2, c_after_4, c_refund, tostring(blocked_ok), u_left_2ports, u_left_3ports, u_left_4ports, tostring(rollback_ok)
    )
  end,
})

table.insert(cases, {
  name = "pipette_target_and_cursor_item_conservation",
  description = "Native pipette resolves to base user_item and cursor return/restoration conserves 100% of single/multi stacks",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local inv = player.get_main_inventory()
    local cs = player.cursor_stack
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_cursor = shared.cursor_item_name(t1_id, "gtu", 3)

    local ge = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local ue = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 11), position = { 10.5, 0.5 }, direction = D.north, force = "player" })

    local gp = ge.prototype.items_to_place_this and ge.prototype.items_to_place_this[1]
    local up = ue.prototype.items_to_place_this and ue.prototype.items_to_place_this[1]
    local base_pipette_ok = (core.handle_pipette == nil)
      and gp and (gp.name == gtu_item)
      and up and (up.name == utu_item)

    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    inv.insert({ name = gtu_item, count = 50 })
    local st1 = inv.find_item_stack(gtu_item)
    cs.swap_stack(st1)
    local ret_single_ok = core.safe_return_cursor_to_inventory(player)
    local cnt_single = core.count_player_item(player, gtu_item)
    local single_ok = ret_single_ok and (cnt_single == 50) and (not cs.valid_for_read)

    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    inv.insert({ name = utu_item, count = 150 })
    local st2 = inv.find_item_stack(utu_item)
    cs.swap_stack(st2)
    local ret_multi_ok = core.safe_return_cursor_to_inventory(player)
    local cnt_multi = core.count_player_item(player, utu_item)
    local multi_ok = ret_multi_ok and (cnt_multi == 150) and (not cs.valid_for_read)

    inv.clear()
    cs.clear()
    player.cursor_ghost = gtu_cursor
    core.restore_cursor_to_user_item(player, { tier = t1_id, kind = "gtu", is_auto = false, mask = 3, user_item = gtu_item })
    local cg = player.cursor_ghost
    local cg_name = nil
    if cg then
      if type(cg) == "string" then
        cg_name = cg
      elseif type(cg.name) == "string" then
        cg_name = cg.name
      elseif cg.name then
        cg_name = cg.name.name
      end
    end
    local ghost_ok = (core.count_player_item(player, gtu_item) == 0) and (not cs.valid_for_read) and (cg_name == gtu_item)

    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    inv.insert({ name = gtu_item, count = 42 })
    cs.set_stack({ name = gtu_cursor, count = 1 })
    core.restore_cursor_to_user_item(player, { tier = t1_id, kind = "gtu", is_auto = false, mask = 3, user_item = gtu_item })
    local cnt_restore = core.count_player_item(player, gtu_item)
    local restore_ok = (cnt_restore == 42) and cs.valid_for_read and (cs.name == gtu_item) and (cs.count == 42)

    local ok = base_pipette_ok and single_ok and multi_ok and ghost_ok and restore_ok
    return ok, string.format(
      "base=%s single=%d multi=%d ghost=%s restore=%d",
      tostring(base_pipette_ok), cnt_single, cnt_multi, tostring(ghost_ok), cnt_restore
    )
  end,
})

table.insert(cases, {
  name = "autoconnect_item_conservation_across_peers",
  description = "Auto-connect charges base item plus only peer expansion deltas (2->3 costs +1, 1->2 costs 0)",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.insert({ name = utu_item, count = 10 })

    local pn = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 3), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local pe = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 4.5, 3.5 }, direction = D.north, force = "player" })
    local c_self = ctx.sim_build(utu_item, { 0.5, 3.5 }, D.north)
    local pn_after = core.find_connector_at(surface, { 0.5, 0.5 })
    local ok = c_self and c_self.valid
      and pn and pe
      and (core.get_connector_world_mask(c_self) == 3)
      and pn_after and (core.get_connector_world_mask(pn_after) == 7)
      and (inv.get_item_count(utu_item) == 8)
    return ok, string.format("left=%d", inv.get_item_count(utu_item))
  end,
})

table.insert(cases, {
  name = "quality_aware_accounting_and_pump_swap",
  description = "Quality-aware item deduction/refund for uncommon connectors and quality preservation across CV pump swap",
  run = function(ctx)
    if not (prototypes.quality and prototypes.quality["uncommon"]) then
      return true, "skipped (no uncommon quality)"
    end

    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")

    inv.insert({ name = utu_item, count = 5, quality = "normal" })
    local unc_u = surface.create_entity({
      name = shared.entity_name(t1_id, "utu", 3),
      position = { 0.5, 0.5 },
      direction = D.north,
      force = "player",
      quality = "uncommon",
    })
    local _, norm_rejected = core.mutate_entity(unc_u, 4, player)
    inv.insert({ name = utu_item, count = 1, quality = "uncommon" })
    local unc_new, unc_ok = core.mutate_entity(unc_u, 4, player)
    local unc_spent = unc_ok and unc_new and unc_new.valid
      and (core.entity_quality(unc_new) == "uncommon")
      and (inv.get_item_count({ name = utu_item, quality = "uncommon" }) == 0)
      and (inv.get_item_count({ name = utu_item, quality = "normal" }) == 5)
    local unc_back, back_ok = core.mutate_entity(unc_new, 4, player)
    local unc_refunded = back_ok and unc_back and unc_back.valid
      and (core.entity_quality(unc_back) == "uncommon")
      and (inv.get_item_count({ name = utu_item, quality = "uncommon" }) == 1)
      and (inv.get_item_count({ name = utu_item, quality = "normal" }) == 5)

    local pump_q_ok = true
    if script.active_mods["configurable-valves"] then
      local qp = surface.create_entity({
        name = "cfh-ug-small-pump-1",
        position = { 5.5, 0.5 },
        direction = D.north,
        force = "player",
        quality = "uncommon",
      })
      local qp_swapped, qp_ch = core.toggle_pump_cv_mode(qp, player)
      pump_q_ok = (qp_ch and qp_swapped and qp_swapped.valid
        and (qp_swapped.name == "cfh-ug-small-pump-1-cv")
        and (core.entity_quality(qp_swapped) == "uncommon")) == true
    end

    local ok = (norm_rejected == false) and unc_spent and unc_refunded and pump_q_ok
    return ok, string.format("rej=%s spent=%s refund=%s pump=%s",
      tostring(norm_rejected == false), tostring(unc_spent), tostring(unc_refunded), tostring(pump_q_ok))
  end,
})

table.insert(cases, {
  name = "hover_pipeline_seeds_cursor_fluid_on_activation",
  description = "Activating a connector while hovering a filled pipeline softly biases cursor_fluid without mutating recent_placed or clobbering active fluid",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local reach = shared.tier_distance(t1_id, "utu")
    local cat = shared.tier_connection_category(t1_id)
    local held_utu_auto = {
      tier = t1_id,
      kind = "utu",
      reach = reach,
      category = cat,
      parsed = { tier = t1_id, kind = "utu", is_auto = true, user_item = shared.user_item_name(t1_id, "utu") },
    }
    local held_utu_manual = {
      tier = t1_id,
      kind = "utu",
      reach = reach,
      category = cat,
      parsed = { tier = t1_id, kind = "utu", is_auto = false, mask = 1, user_item = shared.user_item_name(t1_id, "utu") },
    }

    -- 1. get_live_pipeline_fluid behavior
    local filled_pipe = surface.create_entity({ name = reg_pipe, position = { 0.5, 0.5 }, force = "player" })
    filled_pipe.add_fluid(1, { name = FLUID_A, amount = 50 })
    local filled_cfh = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 2.5, 0.5 }, direction = D.north, force = "player" })
    filled_cfh.add_fluid(1, { name = FLUID_A, amount = 50 })
    local empty_pipe = surface.create_entity({ name = reg_pipe, position = { 4.5, 0.5 }, force = "player" })
    local ghost_pipe = surface.create_entity({ name = "entity-ghost", inner_name = reg_pipe, position = { 6.5, 0.5 }, force = "player" })
    local pump_name = prototypes.entity["pump"] and "pump" or nil
    if not pump_name then
      for ename, ep in pairs(prototypes.entity) do
        if ep.type == "pump" and ep.tile_width == 1 and ep.tile_height == 2 then
          pump_name = ename
          break
        end
      end
    end
    local dry_pump = pump_name and surface.create_entity({ name = pump_name, position = { 8.5, 1.0 }, direction = D.north, force = "player" }) or nil
    if dry_pump then
      dry_pump.set_fluid_filter(1, FLUID_B)
    end
    local mach_name = (prototypes.entity["assembling-machine-2"] and "assembling-machine-2")
      or (prototypes.entity["chemical-plant"] and "chemical-plant")
      or nil
    local non_pipe = mach_name and surface.create_entity({ name = mach_name, position = { 12.5, 0.5 }, force = "player" }) or nil

    local live_ok = (core.fluid_base_name(core.get_live_pipeline_fluid(filled_pipe)) == FLUID_A)
      and (core.fluid_base_name(core.get_live_pipeline_fluid(filled_cfh)) == FLUID_A)
      and (core.get_live_pipeline_fluid(empty_pipe) == nil)
      and (core.get_live_pipeline_fluid(ghost_pipe) == nil)
      and ((dry_pump == nil) or (core.get_live_pipeline_fluid(dry_pump) == nil))
      and ((non_pipe == nil) or (core.get_live_pipeline_fluid(non_pipe) == nil))

    -- 2. Activating UTU while hovering filled FLUID_A pipe seeds cursor_fluid, leaves recent_placed empty, resolves 2D conflict to FLUID_A
    storage.cursor_fluid = storage.cursor_fluid or {}
    storage.cursor_tier = storage.cursor_tier or {}
    storage.recent_placed = storage.recent_placed or {}
    storage.cursor_fluid[player.index] = nil
    storage.cursor_tier[player.index] = nil
    storage.recent_placed[player.index] = nil

    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 20.5, 17.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 24.5, 20.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })

    player.selected = filled_pipe
    core.update_cursor_fluid_on_cursor_change(player, held_utu_auto, false)
    local seeded = storage.cursor_fluid[player.index]
    local rset_after = core.get_player_recent_set(player)
    local proj = core.compute_projected_mask(surface, { 20.5, 20.5 }, t1_id, "utu", D.north, rset_after, seeded)
    local seed_ok = (core.fluid_base_name(seeded) == FLUID_A) and (rset_after == nil) and (proj == 2)

    -- 3. Same-tier switch preserves existing cursor_fluid (FLUID_B) while hovering FLUID_A
    storage.cursor_fluid[player.index] = FLUID_B
    storage.cursor_tier[player.index] = t1_id
    player.selected = filled_pipe
    core.update_cursor_fluid_on_cursor_change(player, held_utu_auto, "s:" .. shared.user_item_name(t1_id, "gtu") .. "@normal")
    local preserve_ok = (storage.cursor_fluid[player.index] == FLUID_B)

    -- 4. Restoring from *-cursor proxy does not seed FLUID_A when cursor_fluid is nil
    storage.cursor_fluid[player.index] = nil
    storage.cursor_tier[player.index] = t1_id
    player.selected = filled_pipe
    core.update_cursor_fluid_on_cursor_change(player, held_utu_auto, "s:" .. shared.cursor_item_name(t1_id, "utu", 1) .. "@normal")
    local proxy_ok = (storage.cursor_fluid[player.index] == nil)

    -- 5. Activating manual cursor proxy does not seed FLUID_A
    storage.cursor_fluid[player.index] = nil
    storage.cursor_tier[player.index] = nil
    player.selected = filled_pipe
    core.update_cursor_fluid_on_cursor_change(player, held_utu_manual, false)
    local manual_ok = (storage.cursor_fluid[player.index] == nil)

    -- 6. Clearing cursor clears cursor_fluid back to nil
    storage.cursor_fluid[player.index] = FLUID_A
    storage.cursor_tier[player.index] = t1_id
    player.selected = filled_pipe
    core.update_cursor_fluid_on_cursor_change(player, nil, "s:" .. shared.user_item_name(t1_id, "utu") .. "@normal")
    local clear_ok = (storage.cursor_fluid[player.index] == nil)

    local ok = live_ok and seed_ok and preserve_ok and proxy_ok and manual_ok and clear_ok
    return ok, string.format(
      "live=%s seed=%s(p=%d) preserve=%s proxy=%s manual=%s clear=%s",
      tostring(live_ok), tostring(seed_ok), proj, tostring(preserve_ok),
      tostring(proxy_ok), tostring(manual_ok), tostring(clear_ok)
    )
  end,
})

table.insert(cases, {
  name = "downgrade_refund_and_unaffordable_fluid_lock",
  description = "Superseding a queued downgrade refunds net item delta (except in free build) and rejected branches do not lock cursor fluid",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local utu_item = shared.user_item_name(t1_id, "utu")
    local inv = player.get_main_inventory()
    inv.insert({ name = utu_item, count = 10 })

    -- 1. Pending downgrade m15 (cost 3) -> m1 (cost 1), opened east by new connector -> m3 (cost 1)
    -- Net refund = +2, self cost = 1 -> 10 - 1 + 2 = 11
    local peer = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 15), position = { -4.5, 0.5 }, direction = D.north, force = "player" })
    local _, q_ok = core.queue_connector_upgrade(peer, t1_id, "utu", 1, nil)
    local e = ctx.sim_build(utu_item, { 0.5, 0.5 }, D.north)
    local p_after = core.find_connector_at(surface, { -4.5, 0.5 })
    local refund_ok = q_ok and e ~= nil and e.valid and p_after ~= nil and p_after.valid
      and core.get_connector_world_mask(e) == 8
      and core.get_connector_world_mask(p_after) == 3
      and inv.get_item_count(utu_item) == 11

    -- 2. Free build (cheat_mode) must NOT mint items on negative peer_extra
    inv.clear()
    inv.insert({ name = utu_item, count = 5 })
    local peer2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 15), position = { -4.5, 20.5 }, direction = D.north, force = "player" })
    core.queue_connector_upgrade(peer2, t1_id, "utu", 1, nil)
    local cheat_actor = ctx.make_mock_actor({ inventory = inv })
    cheat_actor.cheat_mode = true
    local auto2 = surface.create_entity({ name = shared.auto_name(t1_id, "utu"), position = { 0.5, 20.5 }, direction = D.north, force = "player" })
    core.apply_on_built(auto2, cheat_actor, { tier = t1_id, kind = "utu", is_auto = true, user_item = utu_item })
    local p2_after = core.find_connector_at(surface, { -4.5, 20.5 })
    local no_mint_ok = p2_after ~= nil and p2_after.valid
      and core.get_connector_world_mask(p2_after) == 3
      and inv.get_item_count(utu_item) == 5

    -- 3. Unaffordable fluid branch must NOT return a locked_fluid
    inv.clear()
    inv.insert({ name = utu_item, count = 1 })
    local p_wet = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 4.5, 40.5 }, direction = D.north, force = "player" })
    p_wet.add_fluid(1, { name = ctx.FLUID_A, amount = 50 })
    local e_dry, locked_f, prop = ctx.sim_build(utu_item, { 0.5, 40.5 }, D.north)
    local dry_ok = e_dry ~= nil and e_dry.valid
      and core.get_connector_world_mask(e_dry) == 0
      and locked_f == nil
      and not prop

    return (refund_ok and no_mint_ok and dry_ok), string.format(
      "refund=%s no_mint=%s dry=%s(lock=%s)",
      tostring(refund_ok), tostring(no_mint_ok), tostring(dry_ok), tostring(locked_f)
    )
  end,
})

return {
  name = "inventory_quality_and_pipette",
  description = "Scaled item costs, cursor restoration, pipette resolution, and quality-aware accounting",
  cases = cases,
}
