-- Remote-view and out-of-reach robotic upgrade jobs and planned upgrade fluid compatibility.

local shared = require("shared")
local core = require("scripts.core")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "remote_view_and_out_of_reach_robot_upgrades",
  description = "Remote/out-of-reach zero-delta swaps, order_upgrade chaining/cancellation, downgrade fluid preservation, canonicalization, paste, and ghost peers",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id

    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local r_inv = game.create_inventory(20)
    r_inv.insert({ name = gtu_item, count = 10 })
    r_inv.insert({ name = utu_item, count = 10 })

    local remote_p = ctx.make_mock_actor({
      index = 91,
      controller_type = defines.controllers.remote,
      inventory = r_inv,
    })
    local far_char_p = ctx.make_mock_actor({
      index = 92,
      controller_type = defines.controllers.character,
      inventory = r_inv,
      can_reach_entity = function() return false end,
    })

    -- 1. Zero-delta UTU & GTU remote toggles
    local utu_zero = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local uz_res, uz_chg = core.mutate_entity(utu_zero, 2, remote_p)
    local gtu_zero = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 2.5, 0.5 }, direction = D.north, force = "player" })
    local gz_res, gz_chg = core.mutate_entity(gtu_zero, 2, remote_p)
    local zero_ok = uz_chg and uz_res and uz_res.valid
      and (not uz_res.to_be_upgraded())
      and (core.get_connector_world_mask(uz_res) == 3)
      and gz_chg and gz_res and gz_res.valid
      and (not gz_res.to_be_upgraded())
      and (core.get_connector_world_mask(gz_res) == 3)
      and (r_inv.get_item_count(utu_item) == 10)
      and (r_inv.get_item_count(gtu_item) == 10)

    -- 2. +1 GTU remote toggle, chained, and toggled back -> cancels
    local g_single = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    local gs1, gok1 = core.mutate_entity(g_single, 8, remote_p)
    local tgt1 = (gs1 and gs1.valid and gs1.to_be_upgraded()) and gs1.get_upgrade_target() or nil
    local ov1 = (gs1 and gs1.valid and gs1.unit_number and storage.overlays) and storage.overlays[gs1.unit_number] or nil
    local queue_ok = gok1 and (gs1 == g_single) and gs1 ~= nil and gs1.to_be_upgraded()
      and tgt1 ~= nil and (tgt1.name == shared.entity_name(t1_id, "gtu", 11))
      and (ov1 ~= nil and #ov1 >= 2)
      and (r_inv.get_item_count(gtu_item) == 10)

    local gs2, gok2 = core.mutate_entity(g_single, 4, remote_p)
    local tgt2 = (gs2 and gs2.valid and gs2.to_be_upgraded()) and gs2.get_upgrade_target() or nil
    local chain_ok = gok2 and (gs2 == g_single) and gs2 ~= nil and gs2.to_be_upgraded()
      and tgt2 ~= nil and (tgt2.name == shared.entity_name(t1_id, "gtu", 15))

    local _, gok3 = core.mutate_entity(g_single, 4, remote_p)
    local tgt3 = g_single.to_be_upgraded() and g_single.get_upgrade_target() or nil
    local _, gok4 = core.mutate_entity(g_single, 8, remote_p)
    local cancel_ok = gok3 and gok4
      and (tgt3 ~= nil and tgt3.name == shared.entity_name(t1_id, "gtu", 11))
      and (not g_single.to_be_upgraded())
      and (core.get_connector_world_mask(g_single) == 3)
      and (r_inv.get_item_count(gtu_item) == 10)

    -- 3. Out-of-reach character paired peer remote toggle & cancel
    local g_pa = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 9), position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    local g_pb = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 14.5, 0.5 }, direction = D.north, force = "player" })
    local _, pair_on_ok = core.mutate_entity(g_pa, 2, far_char_p)
    local pt_a = g_pa.to_be_upgraded() and g_pa.get_upgrade_target() or nil
    local pt_b = g_pb.to_be_upgraded() and g_pb.get_upgrade_target() or nil
    local pair_q_ok = pair_on_ok
      and (pt_a ~= nil and pt_a.name == shared.entity_name(t1_id, "gtu", 11))
      and (pt_b ~= nil and pt_b.name == shared.entity_name(t1_id, "gtu", 13))
      and (r_inv.get_item_count(gtu_item) == 10)

    local _, pair_off_ok = core.mutate_entity(g_pa, 2, far_char_p)
    local pair_cancel_ok = pair_off_ok
      and (not g_pa.to_be_upgraded())
      and (not g_pb.to_be_upgraded())

    -- 4. Downgrade queues order_upgrade & simulated bot apply_upgrade()
    local g_down = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 20.5, 0.5 }, direction = D.north, force = "player" })
    core.sync_overlays(g_down)
    local down_old_uid = g_down.unit_number
    local g_south = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 20.5, 3.5 }, direction = D.north, force = "player" })
    g_down.add_fluid(1, { name = ctx.FLUID_A, amount = 50 })
    local pre_ug = core.get_connected_underground_mask(g_down)

    local _, down_q_ok = core.mutate_entity(g_down, 4, remote_p)
    local down_tgt = g_down.to_be_upgraded() and g_down.get_upgrade_target() or nil
    local up_ent = g_down.apply_upgrade()
    local f_after = (up_ent and up_ent.valid) and up_ent.get_fluid(1) or nil
    local g_south_after = core.find_connector_at(surface, { 20.5, 3.5 })
    local gs_after = (g_south_after and g_south_after.valid) and g_south_after.get_fluid(1) or nil
    local total_after = ((f_after and f_after.name == ctx.FLUID_A) and f_after.amount or 0)
      + ((gs_after and gs_after.name == ctx.FLUID_A) and gs_after.amount or 0)
    local down_ok = (pre_ug == 4) and down_q_ok
      and (down_tgt ~= nil and down_tgt.name == shared.entity_name(t1_id, "gtu", 3))
      and (up_ent and up_ent.valid and up_ent.name == shared.entity_name(t1_id, "gtu", 3))
      and (not up_ent.to_be_upgraded())
      and (core.get_connected_underground_mask(up_ent) == 0)
      and (f_after ~= nil and f_after.name == ctx.FLUID_A and f_after.amount >= 24)
      and (math.abs(total_after - 50) < 0.5)
      and ((not down_old_uid) or up_ent.unit_number == down_old_uid or storage.overlays[down_old_uid] == nil)
      and (r_inv.get_item_count(gtu_item) == 10)
    if g_south_after and g_south_after.valid then
      core.clear_overlays(g_south_after.unit_number)
    end

    -- 5. Non-canonical robot UTU upgrade gets canonicalized
    local u_nc = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 30.5, 0.5 }, direction = D.east, force = "player" })
    u_nc.order_upgrade({ force = "player", target = shared.entity_name(t1_id, "utu", 14) })
    u_nc.apply_upgrade()
    local u_after, u_after_info = core.find_connector_at(surface, { 30.5, 0.5 })
    local nc_ok = u_after and u_after.valid and u_after_info
      and (core.get_connector_world_mask(u_after) == 13)
      and (u_after.direction == D.west)
      and (u_after_info.mask == 11)

    -- 6. Remote Shift+LMB settings paste & ghost next to real peer upgrade queue
    local gp_src = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 38.5, 0.5 }, direction = D.north, force = "player" })
    local gp_dst = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 40.5, 0.5 }, direction = D.north, force = "player" })
    core.handle_settings_paste(gp_src, gp_dst, remote_p)
    local pt_dst = gp_dst.to_be_upgraded() and gp_dst.get_upgrade_target() or nil
    local paste_ok = gp_dst.to_be_upgraded()
      and (pt_dst ~= nil and pt_dst.name == shared.entity_name(t1_id, "gtu", 7))
      and (r_inv.get_item_count(gtu_item) == 10)

    local g_real_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 46.5, 0.5 }, direction = D.north, force = "player" })
    local gh_auto = surface.create_entity({ name = "entity-ghost", inner_name = shared.auto_name(t1_id, "gtu"), position = { 48.5, 0.5 }, direction = D.north, force = "player" })
    local gh_res = core.apply_on_built(gh_auto, remote_p, { tier = t1_id, kind = "gtu", is_auto = true, user_item = gtu_item }, nil, nil)
    local gp_tgt = g_real_p.to_be_upgraded() and g_real_p.get_upgrade_target() or nil
    local ghost_peer_ok = gh_res and gh_res.valid and (gh_res.type == "entity-ghost")
      and (core.get_connector_world_mask(gh_res) == 8)
      and g_real_p.to_be_upgraded()
      and (gp_tgt ~= nil and gp_tgt.name == shared.entity_name(t1_id, "gtu", 7))
      and (r_inv.get_item_count(gtu_item) == 10)

    if r_inv and r_inv.valid then
      r_inv.destroy()
    end

    local ok = zero_ok and queue_ok and chain_ok and cancel_ok and pair_q_ok and pair_cancel_ok and down_ok and nc_ok and paste_ok and ghost_peer_ok
    return ok, string.format(
      "zero=%s q=%s chain=%s cancel=%s pair_q=%s pair_c=%s down=%s nc=%s paste=%s gh_peer=%s",
      tostring(zero_ok), tostring(queue_ok), tostring(chain_ok), tostring(cancel_ok),
      tostring(pair_q_ok), tostring(pair_cancel_ok), tostring(down_ok), tostring(nc_ok),
      tostring(paste_ok), tostring(ghost_peer_ok)
    )
  end,
})

table.insert(cases, {
  name = "pending_robot_upgrade_fluid_compatibility",
  description = "Pending order_upgrade fluid identity prevents conflicting auto-connect onto an idle connector",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    inv.insert({ name = gtu_item, count = 10 })

    local up_src = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, -2.5 }, direction = D.north, force = "player" })
    up_src.add_fluid(1, { name = ctx.FLUID_A, amount = 50 })
    local up_peer = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    up_peer.order_upgrade({ force = "player", target = shared.entity_name(t1_id, "gtu", 1) })
    local b_src = surface.create_entity({ name = ctx.reg_pipe, position = { 4.5, 0.5 }, force = "player" })
    b_src.add_fluid(1, { name = ctx.FLUID_B, amount = 50 })

    local g_conflict = ctx.sim_build(gtu_item, { 3.5, 0.5 }, D.east)
    local up_peer_after = core.find_connector_at(surface, { 0.5, 0.5 })
    local ok = g_conflict and g_conflict.valid
      and (core.get_connector_world_mask(g_conflict) == 0)
      and up_peer_after and (core.get_connector_world_mask(up_peer_after) == 0)
      and (inv.get_item_count(gtu_item) == 9)
    return ok, string.format("mask=%s inv=%d",
      tostring(g_conflict and core.get_connector_world_mask(g_conflict)), inv.get_item_count(gtu_item))
  end,
})

return {
  name = "remote_view_and_robot_upgrades",
  description = "Remote-view/out-of-reach robotic upgrade queuing, cancellation, canonicalization, and fluid safety",
  cases = cases,
}
