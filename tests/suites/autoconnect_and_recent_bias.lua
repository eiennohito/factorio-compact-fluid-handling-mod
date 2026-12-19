-- Auto-connect placement behavior, recent-placement priority bias, and conservative m0 defaults.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "chained_line_connectors_cost_one_each",
  description = "4 chained GTUs and 4 chained UTUs in a line share a segment and cost 1 item each",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe
    local FLUID_A = ctx.FLUID_A

    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local inv = player.get_main_inventory()
    inv.insert({ name = gtu_item, count = 10 })
    inv.insert({ name = utu_item, count = 10 })

    surface.create_entity({ name = reg_pipe, position = { 0.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 3.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 6.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 9.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })

    ctx.sim_build(gtu_item, { 0.5, 0.5 }, D.north)
    local after_1 = inv.get_item_count(gtu_item)
    ctx.sim_build(gtu_item, { 3.5, 0.5 }, D.north)
    local after_2 = inv.get_item_count(gtu_item)
    ctx.sim_build(gtu_item, { 6.5, 0.5 }, D.north)
    local after_3 = inv.get_item_count(gtu_item)
    ctx.sim_build(gtu_item, { 9.5, 0.5 }, D.north)
    local after_4 = inv.get_item_count(gtu_item)

    local c1 = core.find_connector_at(surface, { 0.5, 0.5 })
    local c2 = core.find_connector_at(surface, { 3.5, 0.5 })
    local c3 = core.find_connector_at(surface, { 6.5, 0.5 })
    local c4 = core.find_connector_at(surface, { 9.5, 0.5 })

    local m1 = core.get_connector_world_mask(c1)
    local m2 = core.get_connector_world_mask(c2)
    local m3 = core.get_connector_world_mask(c3)
    local m4 = core.get_connector_world_mask(c4)

    local s1 = c1 and c1.valid and c1.get_fluid_segment_id(1)
    local s2 = c2 and c2.valid and c2.get_fluid_segment_id(1)
    local s3 = c3 and c3.valid and c3.get_fluid_segment_id(1)
    local s4 = c4 and c4.valid and c4.get_fluid_segment_id(1)

    ctx.sim_build(utu_item, { -40.5, 25.5 }, D.north)
    local ua1 = inv.get_item_count(utu_item)
    ctx.sim_build(utu_item, { -37.5, 25.5 }, D.north)
    local ua2 = inv.get_item_count(utu_item)
    ctx.sim_build(utu_item, { -34.5, 25.5 }, D.north)
    local ua3 = inv.get_item_count(utu_item)
    ctx.sim_build(utu_item, { -31.5, 25.5 }, D.north)
    local ua4 = inv.get_item_count(utu_item)

    local u1 = core.find_connector_at(surface, { -40.5, 25.5 })
    local u4 = core.find_connector_at(surface, { -31.5, 25.5 })
    local us1 = u1 and u1.valid and u1.get_fluid_segment_id(1)
    local us4 = u4 and u4.valid and u4.get_fluid_segment_id(1)

    local gtu_cost_ok = (after_1 == 9) and (after_2 == 8) and (after_3 == 7) and (after_4 == 6)
    local utu_cost_ok = (ua1 == 9) and (ua2 == 8) and (ua3 == 7) and (ua4 == 6) and (us1 ~= nil and us1 ~= false) and (us1 == us4)
    local ok = (s1 ~= nil and s1 ~= false) and (s1 == s2) and (s2 == s3) and (s3 == s4)
      and gtu_cost_ok and utu_cost_ok and (m1 == 2) and (m2 == 10) and (m3 == 10) and (m4 == 8)

    return ok, string.format(
      "bus_segs=%s,%s,%s,%s masks=(%d,%d,%d,%d) gtu_inv=(%d,%d,%d,%d) utu_inv=(%d,%d,%d,%d)",
      tostring(s1), tostring(s2), tostring(s3), tostring(s4), m1, m2, m3, m4, after_1, after_2, after_3, after_4, ua1, ua2, ua3, ua4
    )
  end,
})

table.insert(cases, {
  name = "inline_third_connector_joins_same_fluid_span",
  description = "Placing an inline GTU with matching surface fluid splits and joins an existing underground span",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })

    local g1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local g3 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 6.5, 0.5 }, direction = D.north, force = "player" })
    g1.add_fluid(1, { name = FLUID_A, amount = 50 })
    local sp2 = surface.create_entity({ name = ctx.reg_pipe, position = { 3.5, -0.5 }, force = "player" })
    sp2.add_fluid(1, { name = FLUID_A, amount = 50 })
    local g2 = ctx.sim_build(shared.user_item_name(t1_id, "gtu"), { 3.5, 0.5 }, D.north, nil, nil, FLUID_A)
    local s1 = g1.get_fluid_segment_id(1)
    local s2 = g2 and g2.valid and g2.get_fluid_segment_id(1)
    local s3 = g3.get_fluid_segment_id(1)
    return (s1 == s2) and (s2 == s3), string.format("inline_3=%s,%s,%s", tostring(s1), tostring(s2), tostring(s3))
  end,
})

table.insert(cases, {
  name = "hand_build_on_pipe_end_surface_and_underground",
  description = "Building a GTU on a pipe end connects both aboveground pipe and opposing underground connector",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    local sp = surface.create_entity({ name = ctx.reg_pipe, position = { 0.5, -0.5 }, force = "player" })
    sp.add_fluid(1, { name = FLUID_A, amount = 50 })
    local opp = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    local built = ctx.sim_build(shared.user_item_name(t1_id, "gtu"), { 0.5, 0.5 }, D.north)
    local ok = built and built.valid and (built.get_fluid_segment_id(1) == opp.get_fluid_segment_id(1)) and (sp.get_fluid_segment_id(1) == built.get_fluid_segment_id(1))
    return ok, "surface+ug autoconnect"
  end,
})

table.insert(cases, {
  name = "isolated_m0_defaults_and_second_connector_opens",
  description = "Isolated GTU/UTU default to closed m0, show 4-way guides, and open 0->2 when second UTU is placed",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local inv = player.get_main_inventory()
    inv.insert({ name = utu_item, count = 10 })
    inv.insert({ name = gtu_item, count = 10 })

    local held_utu = { tier = t1_id, kind = "utu", reach = shared.tier_distance(t1_id, "utu"), category = shared.tier_connection_category(t1_id) }

    local iso_g = ctx.sim_build(gtu_item, { 0.5, 0.5 }, D.east)
    local iso_u1 = ctx.sim_build(utu_item, { 5.5, 10.5 }, D.north)
    local _, u1_guide_cnt = ctx.specs_for(guides.build_dummy_specs(surface, { x = 5.5, y = 10.5 }, held_utu, 12, nil, nil, nil), { x = 5.5, y = 10.5 })
    local u1_init_ok = iso_u1 and iso_u1.valid and (core.get_connector_world_mask(iso_u1) == 0)
    local iso_u2 = ctx.sim_build(utu_item, { 9.5, 10.5 }, D.north)
    local u1_after = core.find_connector_at(surface, { 5.5, 10.5 })

    local ok = iso_g and iso_g.valid and (core.get_connector_world_mask(iso_g) == 0)
      and u1_init_ok and (u1_guide_cnt == 4)
      and u1_after and u1_after.valid and (core.get_connector_world_mask(u1_after) == 2)
      and iso_u2 and iso_u2.valid and (core.get_connector_world_mask(iso_u2) == 8)
      and (ctx.fluid_seg(u1_after) ~= nil) and (ctx.fluid_seg(u1_after) == ctx.fluid_seg(iso_u2))

    return ok, string.format(
      "g=%s u1i=%s cnt=%s u1a=%s u2=%s s=%s:%s",
      tostring(iso_g and iso_g.valid and core.get_connector_world_mask(iso_g)),
      tostring(u1_init_ok), tostring(u1_guide_cnt),
      tostring(u1_after and core.get_connector_world_mask(u1_after)),
      tostring(iso_u2 and core.get_connector_world_mask(iso_u2)),
      tostring(ctx.fluid_seg(u1_after)), tostring(ctx.fluid_seg(iso_u2))
    )
  end,
})

table.insert(cases, {
  name = "recent_placement_bias_and_nearest_fallback",
  description = "Auto-connect biases toward most-recently-placed reachable targets, respects blockers, locks fluids across axes, and falls back after removal",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.insert({ name = gtu_item, count = 40 })
    inv.insert({ name = utu_item, count = 40 })
    storage.recent_placed = storage.recent_placed or {}

    -- 1) Nearest fallback when no recent targets recorded
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 3.5, 0.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    local c1 = ctx.sim_build(gtu_item, { 6.5, 0.5 }, D.north)
    local b1_now = core.find_connector_at(surface, { 3.5, 0.5 })
    local a1_now = core.find_connector_at(surface, { 0.5, 0.5 })
    local base_nearest_ok = c1 and c1.valid and b1_now and b1_now.valid and a1_now and a1_now.valid
      and (c1.get_fluid_segment_id(1) == b1_now.get_fluid_segment_id(1))
      and (c1.get_fluid_segment_id(1) ~= a1_now.get_fluid_segment_id(1))

    -- 2) Same-axis recent bias over closer perpendicular connector
    local a2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 4.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 3.5, 4.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, a2)
    local c2 = ctx.sim_build(gtu_item, { 6.5, 4.5 }, D.north, nil, core.get_player_recent_set(player))
    local a2_now = core.find_connector_at(surface, { 0.5, 4.5 })
    local b2_now = core.find_connector_at(surface, { 3.5, 4.5 })
    local bias_same_axis_ok = c2 and c2.valid and a2_now and a2_now.valid and b2_now and b2_now.valid
      and (c2.get_fluid_segment_id(1) == a2_now.get_fluid_segment_id(1))
      and (c2.get_fluid_segment_id(1) ~= b2_now.get_fluid_segment_id(1))
      and (core.get_connector_world_mask(b2_now) == 4)

    -- 3) Most-recently-placed wins on same axis
    local r1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 8.5 }, direction = D.north, force = "player" })
    local r2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 3.5, 8.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, r2)
    core.record_recent_placed(player, r1)
    local c3 = ctx.sim_build(gtu_item, { 6.5, 8.5 }, D.north, nil, core.get_player_recent_set(player))
    local r1_now = core.find_connector_at(surface, { 0.5, 8.5 })
    local r2_now = core.find_connector_at(surface, { 3.5, 8.5 })
    local newest_wins_ok = c3 and c3.valid and r1_now and r1_now.valid and r2_now and r2_now.valid
      and (c3.get_fluid_segment_id(1) == r1_now.get_fluid_segment_id(1))
      and (c3.get_fluid_segment_id(1) ~= r2_now.get_fluid_segment_id(1))

    -- 4) Physical blocker still stops ray
    local p_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 12.5 }, direction = D.north, force = "player" })
    local p_mid = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 3.5, 12.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, p_far)
    local c4 = ctx.sim_build(gtu_item, { 6.5, 12.5 }, D.north, nil, core.get_player_recent_set(player))
    local p_far_now = core.find_connector_at(surface, { 0.5, 12.5 })
    local blocker_ok = c4 and c4.valid and p_mid.valid and p_far_now and p_far_now.valid
      and (c4.get_fluid_segment_id(1) == p_mid.get_fluid_segment_id(1))
      and (c4.get_fluid_segment_id(1) ~= p_far_now.get_fluid_segment_id(1))

    -- 5) Cross-axis fluid locking favors recent West peer (FLUID_B) and re-scans East past perpendicular FLUID_A pipe
    surface.create_entity({ name = reg_pipe, position = { 10.5, 19.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 10.5, 20.5 }, direction = D.north, force = "player" })

    surface.create_entity({ name = reg_pipe, position = { 5.5, 21.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    local gw = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 5.5, 22.5 }, direction = D.north, force = "player" })

    surface.create_entity({ name = reg_pipe, position = { 12.5, 21.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 12.5, 22.5 }, direction = D.north, force = "player" })

    surface.create_entity({ name = reg_pipe, position = { 14.5, 21.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 14.5, 22.5 }, direction = D.north, force = "player" })

    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, gw)
    local c5 = ctx.sim_build(utu_item, { 10.5, 22.5 }, D.north, nil, core.get_player_recent_set(player), FLUID_B)
    local gw_now = core.find_connector_at(surface, { 5.5, 22.5 })
    local ge_now = core.find_connector_at(surface, { 14.5, 22.5 })
    local gn_now = core.find_connector_at(surface, { 10.5, 20.5 })
    local cross_axis_ok = c5 and c5.valid and gw_now and gw_now.valid and ge_now and ge_now.valid and gn_now and gn_now.valid
      and (core.get_connector_world_mask(c5) == 10)
      and (c5.get_fluid_segment_id(1) == gw_now.get_fluid_segment_id(1))
      and (c5.get_fluid_segment_id(1) == ge_now.get_fluid_segment_id(1))
      and (c5.get_fluid_segment_id(1) ~= gn_now.get_fluid_segment_id(1))

    -- 6) remove_recent_placed restores nearest-target fallback
    local d_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 20.5, 0.5 }, direction = D.north, force = "player" })
    local d_near = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 23.5, 0.5 }, direction = D.north, force = "player" })
    local self_cat = shared.tier_connection_category(t1_id)
    local reach = shared.tier_distance(t1_id, "gtu")
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, d_far)
    local hit_rec = core.scan_autoconnect_target(surface, { 26.5, 0.5 }, D.west, reach, nil, self_cat, core.get_player_recent_set(player))
    core.remove_recent_placed(surface.index, d_far.position)
    local hit_fallback = core.scan_autoconnect_target(surface, { 26.5, 0.5 }, D.west, reach, nil, self_cat, core.get_player_recent_set(player))
    local remove_ok = hit_rec and (hit_rec.entity == d_far) and hit_fallback and (hit_fallback.entity == d_near)

    local ok = base_nearest_ok and bias_same_axis_ok and newest_wins_ok and blocker_ok and cross_axis_ok and remove_ok
    return ok, string.format(
      "nearest=%s bias=%s newest=%s blk=%s cross=%s remove=%s",
      tostring(base_nearest_ok), tostring(bias_same_axis_ok), tostring(newest_wins_ok),
      tostring(blocker_ok), tostring(cross_axis_ok), tostring(remove_ok)
    )
  end,
})

table.insert(cases, {
  name = "reset_recent_to_entity_replaces_history",
  description = "reset_recent_to_entity clears prior history and keeps only the specified entity tile",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local real_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local rec1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    core.record_recent_placed(player, rec1)
    core.reset_recent_to_entity(player, real_a)
    local rset_reset = core.get_player_recent_set(player) or {}
    local k_rec1 = core.tile_key(surface.index, rec1.position)
    local k_reala = core.tile_key(surface.index, real_a.position)
    local ok = (rset_reset[k_rec1] == nil) and (rset_reset[k_reala] ~= nil)
    return ok, string.format("rec1=%s reala=%s", tostring(rset_reset[k_rec1]), tostring(rset_reset[k_reala]))
  end,
})

return {
  name = "autoconnect_and_recent_bias",
  description = "Auto-connect chaining, inline splits, m0 defaults, and recent-placement priority bias",
  cases = cases,
}
