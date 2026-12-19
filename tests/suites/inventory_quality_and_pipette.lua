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

return {
  name = "inventory_quality_and_pipette",
  description = "Scaled item costs, cursor restoration, pipette resolution, and quality-aware accounting",
  cases = cases,
}
