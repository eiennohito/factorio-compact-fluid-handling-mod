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

table.insert(cases, {
  name = "underground_pipe_autoconnect_and_setting",
  description = "Placing a pipe-to-ground auto-opens facing compatible CFH connectors, honors setting/cost/fluid/ghosts/remote/range",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1 = ctx.t1
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe
    local ug_pipe = t1.source_pipe
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local inv = player.get_main_inventory()

    -- 1. Setting default is true
    local dflt = settings.player_default and settings.player_default["cfh-autoconnect-underground-pipes"]
    local default_ok = (dflt ~= nil and dflt.value == true)

    -- 2. Real pipe-to-ground facing closed m0 GTU and UTU opens ports at 0 item cost
    inv.clear()
    local c_gtu0 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local p_gtu = surface.create_entity({ name = ug_pipe, position = { 0.5, 4.5 }, direction = D.south, force = "player" })
    local ch_gtu = core.autoconnect_underground_pipe(p_gtu, player, nil, nil)
    local c_gtu_after = core.find_connector_at(surface, { 0.5, 0.5 })
    local m0_gtu_ok = ch_gtu and c_gtu0 and c_gtu_after and c_gtu_after.valid
      and (core.get_connector_world_mask(c_gtu_after) == 4)
      and (ctx.fluid_seg(p_gtu) ~= nil) and (ctx.fluid_seg(p_gtu) == ctx.fluid_seg(c_gtu_after))
      and (inv.get_item_count(gtu_item) == 0)

    local c_utu0 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    local p_utu = surface.create_entity({ name = ug_pipe, position = { 4.5, 4.5 }, direction = D.south, force = "player" })
    local ch_utu = core.autoconnect_underground_pipe(p_utu, player, nil, nil)
    local c_utu_after = core.find_connector_at(surface, { 4.5, 0.5 })
    local m0_utu_ok = ch_utu and c_utu0 and c_utu_after and c_utu_after.valid
      and (core.get_connector_world_mask(c_utu_after) == 4)
      and (ctx.fluid_seg(p_utu) ~= nil) and (ctx.fluid_seg(p_utu) == ctx.fluid_seg(c_utu_after))
      and (inv.get_item_count(utu_item) == 0)

    -- 3. Perpendicular m5 -> m7 costs 1 item; untouched when unaffordable
    inv.clear()
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    local p_no_cost = surface.create_entity({ name = ug_pipe, position = { 14.5, 0.5 }, direction = D.east, force = "player" })
    local ch_no_cost = core.autoconnect_underground_pipe(p_no_cost, player, nil, nil)
    local m5_still = core.find_connector_at(surface, { 10.5, 0.5 })
    local unafford_ok = (not ch_no_cost) and m5_still and m5_still.valid and (core.get_connector_world_mask(m5_still) == 5)

    inv.insert({ name = gtu_item, count = 2 })
    local ch_cost = core.autoconnect_underground_pipe(p_no_cost, player, nil, nil)
    local m7_after = core.find_connector_at(surface, { 10.5, 0.5 })
    local afford_ok = ch_cost and m7_after and m7_after.valid
      and (core.get_connector_world_mask(m7_after) == 7)
      and (ctx.fluid_seg(p_no_cost) ~= nil) and (ctx.fluid_seg(p_no_cost) == ctx.fluid_seg(m7_after))
      and (inv.get_item_count(gtu_item) == 1)

    -- 4. Same-direction m8 -> m10 extends at 0 extra cost and joins all 3 segments
    inv.clear()
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 20.5, 0.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 24.5, 0.5 }, direction = D.north, force = "player" })
    local p_ext = surface.create_entity({ name = ug_pipe, position = { 28.5, 0.5 }, direction = D.east, force = "player" })
    local ch_ext = core.autoconnect_underground_pipe(p_ext, player, nil, nil)
    local c_ext_l = core.find_connector_at(surface, { 20.5, 0.5 })
    local c_ext_m = core.find_connector_at(surface, { 24.5, 0.5 })
    local extend_ok = ch_ext and c_ext_l and c_ext_m
      and (core.get_connector_world_mask(c_ext_m) == 10)
      and (ctx.fluid_seg(p_ext) ~= nil)
      and (ctx.fluid_seg(p_ext) == ctx.fluid_seg(c_ext_m))
      and (ctx.fluid_seg(c_ext_m) == ctx.fluid_seg(c_ext_l))
      and (inv.get_item_count(gtu_item) == 0)

    -- 5. Fluid conflict: FLUID_A skips perpendicular FLUID_B m5 to hit FLUID_A m0; refuses lone FLUID_B m0
    inv.clear()
    inv.insert({ name = gtu_item, count = 5 })
    surface.create_entity({ name = reg_pipe, position = { 0.5, 19.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 20.5 }, direction = D.north, force = "player" })
    local perp_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 4.5, 20.5 }, direction = D.north, force = "player" })
    perp_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 8.5, 20.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local p_fa = surface.create_entity({ name = ug_pipe, position = { 7.5, 20.5 }, direction = D.east, force = "player" })
    local ch_skip = core.autoconnect_underground_pipe(p_fa, player, nil, nil)
    local fa_dst = core.find_connector_at(surface, { 0.5, 20.5 })
    local perp_b_after = core.find_connector_at(surface, { 4.5, 20.5 })
    local skip_conflict_ok = ch_skip and fa_dst and perp_b_after
      and (core.get_connector_world_mask(fa_dst) == 2)
      and (core.get_connector_world_mask(perp_b_after) == 5)
      and (ctx.fluid_seg(p_fa) == ctx.fluid_seg(fa_dst))
      and (ctx.fluid_seg(p_fa) ~= ctx.fluid_seg(perp_b_after))

    surface.create_entity({ name = reg_pipe, position = { 20.5, 19.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 20.5, 20.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = reg_pipe, position = { 25.5, 20.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local p_lone_a = surface.create_entity({ name = ug_pipe, position = { 24.5, 20.5 }, direction = D.east, force = "player" })
    local ch_lone = core.autoconnect_underground_pipe(p_lone_a, player, nil, nil)
    local lone_b_after = core.find_connector_at(surface, { 20.5, 20.5 })
    local lone_conflict_ok = (not ch_lone) and lone_b_after and (core.get_connector_world_mask(lone_b_after) == 0)

    -- 6. No hijacking: existing open opposing pipe-to-ground behind perpendicular m5 wins and m5 stays m5
    surface.create_entity({ name = ug_pipe, position = { 30.5, 20.5 }, direction = D.west, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 33.5, 20.5 }, direction = D.north, force = "player" })
    local p_no_hijack = surface.create_entity({ name = ug_pipe, position = { 36.5, 20.5 }, direction = D.east, force = "player" })
    local ch_hijack = core.autoconnect_underground_pipe(p_no_hijack, player, nil, nil)
    local mid_no_hijack = core.find_connector_at(surface, { 33.5, 20.5 })
    local no_hijack_ok = (not ch_hijack) and mid_no_hijack and (core.get_connector_world_mask(mid_no_hijack) == 5)

    -- 7. Ghosts: ghost pipe -> ghost m0, ghost pipe -> real m5 (order_upgrade), real pipe -> ghost m0
    inv.clear()
    surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 35.5 }, direction = D.north, force = "player" })
    local gp1 = surface.create_entity({ name = "entity-ghost", inner_name = ug_pipe, position = { 4.5, 35.5 }, direction = D.east, force = "player" })
    local ch_g1 = core.autoconnect_underground_pipe(gp1, player, nil, nil)
    local gh_c1 = core.find_connector_at(surface, { 0.5, 35.5 })
    local gh_to_gh_ok = ch_g1 and gh_c1 and core.is_ghost(gh_c1) and (core.get_connector_world_mask(gh_c1) == 2)

    local real_m5_gh = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 10.5, 35.5 }, direction = D.north, force = "player" })
    local gp2 = surface.create_entity({ name = "entity-ghost", inner_name = ug_pipe, position = { 14.5, 35.5 }, direction = D.east, force = "player" })
    local ch_g2 = core.autoconnect_underground_pipe(gp2, player, nil, nil)
    local up_tgt_g2 = real_m5_gh.to_be_upgraded() and real_m5_gh.get_upgrade_target() or nil
    local gh_to_real_ok = ch_g2 and real_m5_gh.to_be_upgraded()
      and (up_tgt_g2 ~= nil and up_tgt_g2.name == shared.entity_name(t1_id, "gtu", 7))
      and (inv.get_item_count(gtu_item) == 0)

    surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 0), position = { 20.5, 35.5 }, direction = D.north, force = "player" })
    local rp_gh = surface.create_entity({ name = ug_pipe, position = { 24.5, 35.5 }, direction = D.east, force = "player" })
    local ch_g3 = core.autoconnect_underground_pipe(rp_gh, player, nil, nil)
    local gh_c3 = core.find_connector_at(surface, { 20.5, 35.5 })
    local real_to_gh_ok = ch_g3 and gh_c3 and core.is_ghost(gh_c3) and (core.get_connector_world_mask(gh_c3) == 2)

    -- 8. Remote actor queues order_upgrade on real m5 without touching inventory
    local r_inv = game.create_inventory(10)
    r_inv.insert({ name = gtu_item, count = 5 })
    local remote_p = ctx.make_mock_actor({
      index = 93,
      controller_type = defines.controllers.remote,
      inventory = r_inv,
    })
    local real_m5_rem = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 30.5, 35.5 }, direction = D.north, force = "player" })
    local rp_rem = surface.create_entity({ name = ug_pipe, position = { 34.5, 35.5 }, direction = D.east, force = "player" })
    local ch_rem = core.autoconnect_underground_pipe(rp_rem, remote_p, nil, nil)
    local up_tgt_rem = real_m5_rem.to_be_upgraded() and real_m5_rem.get_upgrade_target() or nil
    local remote_ok = ch_rem and real_m5_rem.to_be_upgraded()
      and (up_tgt_rem ~= nil and up_tgt_rem.name == shared.entity_name(t1_id, "gtu", 7))
      and (r_inv.get_item_count(gtu_item) == 5)
    r_inv.destroy()

    -- 9. Out of range does not open m0
    local gtu_reach = shared.tier_distance(t1_id, "gtu")
    local far_c = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 50.5 }, direction = D.north, force = "player" })
    local p_far = surface.create_entity({ name = ug_pipe, position = { 0.5 + gtu_reach + 2, 50.5 }, direction = D.east, force = "player" })
    local ch_far = core.autoconnect_underground_pipe(p_far, player, nil, nil)
    local range_ok = (not ch_far) and far_c.valid and (core.get_connector_world_mask(far_c) == 0)

    -- 10. Setting disabled prevents opening m0
    player.mod_settings["cfh-autoconnect-underground-pipes"] = { value = false }
    local off_c = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 30.5, 50.5 }, direction = D.north, force = "player" })
    local p_off = surface.create_entity({ name = ug_pipe, position = { 34.5, 50.5 }, direction = D.east, force = "player" })
    local ch_off = core.autoconnect_underground_pipe(p_off, player, nil, nil)
    player.mod_settings["cfh-autoconnect-underground-pipes"] = nil
    local disabled_ok = (not ch_off) and off_c.valid and (core.get_connector_world_mask(off_c) == 0)

    local ok = default_ok and m0_gtu_ok and m0_utu_ok and unafford_ok and afford_ok
      and extend_ok and skip_conflict_ok and lone_conflict_ok and no_hijack_ok
      and gh_to_gh_ok and gh_to_real_ok and real_to_gh_ok and remote_ok
      and range_ok and disabled_ok
    return ok, string.format(
      "dflt=%s g0=%s u0=%s unaf=%s af=%s ext=%s skip=%s lone=%s nohij=%s g2g=%s g2r=%s r2g=%s rem=%s rng=%s off=%s",
      tostring(default_ok), tostring(m0_gtu_ok), tostring(m0_utu_ok), tostring(unafford_ok),
      tostring(afford_ok), tostring(extend_ok), tostring(skip_conflict_ok), tostring(lone_conflict_ok),
      tostring(no_hijack_ok), tostring(gh_to_gh_ok), tostring(gh_to_real_ok), tostring(real_to_gh_ok),
      tostring(remote_ok), tostring(range_ok), tostring(disabled_ok)
    )
  end,
})

table.insert(cases, {
  name = "locked_fluid_rescans_matching_midspan_without_cursor_context",
  description = "Pass 2 rescans remaining directions against locked_fluid so matching mid-spans and skipped perp peers connect without cursor context",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe
    local ug_pipe = ctx.t1.source_pipe
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local inv = player.get_main_inventory()
    inv.insert({ name = gtu_item, count = 20 })
    inv.insert({ name = utu_item, count = 20 })
    storage.recent_placed = storage.recent_placed or {}

    -- 1. Exact nillus_3a topology: N-S connected FLUID_A span (CFH GTU North <-> source_pipe South),
    --    West FLUID_A open GTU in recent_placed (dist 10), East FLUID_B East-only GTU (dist 1).
    local n1_pipe = surface.create_entity({ name = reg_pipe, position = { 10.5, -2.5 }, force = "player" })
    n1_pipe.add_fluid(1, { name = FLUID_A, amount = 50 })
    local n1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 10.5, -1.5 }, direction = D.north, force = "player" })
    local s1 = surface.create_entity({ name = ug_pipe, position = { 10.5, 2.5 }, direction = D.south, force = "player" })
    local w1_pipe = surface.create_entity({ name = reg_pipe, position = { 0.5, -0.5 }, force = "player" })
    w1_pipe.add_fluid(1, { name = FLUID_A, amount = 50 })
    local w1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local e1_pipe = surface.create_entity({ name = reg_pipe, position = { 12.5, 0.5 }, force = "player" })
    e1_pipe.add_fluid(1, { name = FLUID_B, amount = 50 })
    local e1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", shared.world_to_local(2, D.east)), position = { 11.5, 0.5 }, direction = D.east, force = "player" })

    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, w1)
    local rset1 = core.get_player_recent_set(player)
    local proj1 = core.compute_projected_mask(surface, { 10.5, 0.5 }, t1_id, "utu", D.north, rset1, nil)
    local u1 = ctx.sim_build(utu_item, { 10.5, 0.5 }, D.north, nil, rset1, nil)
    local n1_after = core.find_connector_at(surface, { 10.5, -1.5 })
    local w1_after = core.find_connector_at(surface, { 0.5, 0.5 })
    local e1_after = core.find_connector_at(surface, { 11.5, 0.5 })
    local u1_seg = ctx.fluid_seg(u1)
    local case1_ok = (proj1 == 13)
      and u1 and u1.valid and (core.get_connector_world_mask(u1) == 13)
      and n1 and n1_after and s1 and w1_after and e1_after
      and (u1_seg ~= nil)
      and (u1_seg == ctx.fluid_seg(w1_after))
      and (u1_seg == ctx.fluid_seg(n1_after))
      and (u1_seg == ctx.fluid_seg(s1))
      and (core.get_connector_world_mask(e1_after) == 2)
      and (u1_seg ~= ctx.fluid_seg(e1_after))

    -- 2. Pure T-junction without recent_set or preferred_fluid
    local n2_pipe = surface.create_entity({ name = reg_pipe, position = { 40.5, -2.5 }, force = "player" })
    n2_pipe.add_fluid(1, { name = FLUID_A, amount = 50 })
    local n2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 40.5, -1.5 }, direction = D.north, force = "player" })
    local s2 = surface.create_entity({ name = ug_pipe, position = { 40.5, 2.5 }, direction = D.south, force = "player" })
    local w2_pipe = surface.create_entity({ name = reg_pipe, position = { 30.5, -0.5 }, force = "player" })
    w2_pipe.add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 30.5, 0.5 }, direction = D.north, force = "player" })

    storage.recent_placed[player.index] = nil
    local u2 = ctx.sim_build(utu_item, { 40.5, 0.5 }, D.north, nil, nil, nil)
    local n2_after = core.find_connector_at(surface, { 40.5, -1.5 })
    local w2_after = core.find_connector_at(surface, { 30.5, 0.5 })
    local u2_seg = ctx.fluid_seg(u2)
    local case2_ok = u2 and u2.valid and (core.get_connector_world_mask(u2) == 13)
      and n2 and n2_after and s2 and w2_after
      and (u2_seg ~= nil)
      and (u2_seg == ctx.fluid_seg(w2_after))
      and (u2_seg == ctx.fluid_seg(n2_after))
      and (u2_seg == ctx.fluid_seg(s2))

    -- 3. Negative / safety check: nillus_3a without recent_set and without preferred_fluid
    local n3_pipe = surface.create_entity({ name = reg_pipe, position = { 70.5, -2.5 }, force = "player" })
    n3_pipe.add_fluid(1, { name = FLUID_A, amount = 50 })
    local n3 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 70.5, -1.5 }, direction = D.north, force = "player" })
    local s3 = surface.create_entity({ name = ug_pipe, position = { 70.5, 2.5 }, direction = D.south, force = "player" })
    local w3_pipe = surface.create_entity({ name = reg_pipe, position = { 60.5, -0.5 }, force = "player" })
    w3_pipe.add_fluid(1, { name = FLUID_A, amount = 50 })
    local w3 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 60.5, 0.5 }, direction = D.north, force = "player" })
    local e3_pipe = surface.create_entity({ name = reg_pipe, position = { 72.5, 0.5 }, force = "player" })
    e3_pipe.add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", shared.world_to_local(2, D.east)), position = { 71.5, 0.5 }, direction = D.east, force = "player" })

    storage.recent_placed[player.index] = nil
    local u3 = ctx.sim_build(utu_item, { 70.5, 0.5 }, D.north, nil, nil, nil)
    local n3_after = core.find_connector_at(surface, { 70.5, -1.5 })
    local w3_after = core.find_connector_at(surface, { 60.5, 0.5 })
    local e3_after = core.find_connector_at(surface, { 71.5, 0.5 })
    local u3_seg = ctx.fluid_seg(u3)
    local case3_ok = u3 and u3.valid and (core.get_connector_world_mask(u3) == 2)
      and n3 and n3_after and s3 and w3 and w3_after and e3_after
      and (u3_seg ~= nil)
      and (u3_seg == ctx.fluid_seg(e3_after))
      and (u3_seg ~= ctx.fluid_seg(n3_after))
      and (u3_seg ~= ctx.fluid_seg(s3))
      and (u3_seg ~= ctx.fluid_seg(w3_after))
      and (ctx.fluid_seg(n3_after) == ctx.fluid_seg(s3))

    -- 4. Cross-axis perpendicular skip without preferred_fluid
    surface.create_entity({ name = reg_pipe, position = { 5.5, 19.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local w4 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 5.5, 20.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = reg_pipe, position = { 12.5, 19.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 12.5, 20.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = reg_pipe, position = { 14.5, 19.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 14.5, 20.5 }, direction = D.north, force = "player" })

    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, w4)
    local rset4 = core.get_player_recent_set(player)
    local u4 = ctx.sim_build(utu_item, { 10.5, 20.5 }, D.north, nil, rset4, nil)
    local w4_after = core.find_connector_at(surface, { 5.5, 20.5 })
    local mid4_after = core.find_connector_at(surface, { 12.5, 20.5 })
    local e4_after = core.find_connector_at(surface, { 14.5, 20.5 })
    local u4_seg = ctx.fluid_seg(u4)
    local case4_ok = u4 and u4.valid and (core.get_connector_world_mask(u4) == 10)
      and w4_after and mid4_after and e4_after
      and (core.get_connector_world_mask(mid4_after) == 5)
      and (u4_seg ~= nil)
      and (u4_seg == ctx.fluid_seg(w4_after))
      and (u4_seg == ctx.fluid_seg(e4_after))
      and (u4_seg ~= ctx.fluid_seg(mid4_after))

    local ok = case1_ok and case2_ok and case3_ok and case4_ok
    return ok, string.format(
      "c1=%s(p=%d,m=%s) c2=%s(m=%s) c3=%s(m=%s) c4=%s(m=%s,mid=%s)",
      tostring(case1_ok), proj1, tostring(u1 and u1.valid and core.get_connector_world_mask(u1)),
      tostring(case2_ok), tostring(u2 and u2.valid and core.get_connector_world_mask(u2)),
      tostring(case3_ok), tostring(u3 and u3.valid and core.get_connector_world_mask(u3)),
      tostring(case4_ok), tostring(u4 and u4.valid and core.get_connector_world_mask(u4)),
      tostring(mid4_after and mid4_after.valid and core.get_connector_world_mask(mid4_after))
    )
  end,
})

table.insert(cases, {
  name = "autoconnect_respects_force_and_updates_ghost_peers",
  description = "Real autoconnect never mutates enemy force connectors and opens facing ghost peers",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local utu_item = shared.user_item_name(t1_id, "utu")
    player.get_main_inventory().insert({ name = utu_item, count = 10 })

    -- 1. Enemy force connector at east must NOT be modified
    surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { 4.5, 0.5 }, direction = D.north, force = "enemy" })
    local e_force = ctx.sim_build(utu_item, { 0.5, 0.5 }, D.north)
    local enemy_peer = core.find_connector_at(surface, { 4.5, 0.5 })
    local force_ok = e_force ~= nil and e_force.valid and enemy_peer ~= nil and enemy_peer.valid
      and core.get_connector_world_mask(enemy_peer) == 0
      and core.get_connector_world_mask(e_force) == 0

    -- 2. Ghost connector at east MUST be opened when real connector builds
    surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "utu", 0), position = { 4.5, 20.5 }, direction = D.north, force = "player" })
    local e_real = ctx.sim_build(utu_item, { 0.5, 20.5 }, D.north)
    local ghost_peer = core.find_connector_at(surface, { 4.5, 20.5 })
    local ghost_ok = e_real ~= nil and e_real.valid and ghost_peer ~= nil and ghost_peer.valid
      and core.is_ghost(ghost_peer)
      and core.get_connector_world_mask(e_real) == 2
      and core.get_connector_world_mask(ghost_peer) == 8

    return (force_ok and ghost_ok), string.format(
      "force=%s(e=%s,p=%s) ghost=%s(r=%s,g=%s)",
      tostring(force_ok),
      tostring(e_force and core.get_connector_world_mask(e_force)),
      tostring(enemy_peer and core.get_connector_world_mask(enemy_peer)),
      tostring(ghost_ok),
      tostring(e_real and core.get_connector_world_mask(e_real)),
      tostring(ghost_peer and core.get_connector_world_mask(ghost_peer))
    )
  end,
})

return {
  name = "autoconnect_and_recent_bias",
  description = "Auto-connect chaining, inline splits, m0 defaults, and recent-placement priority bias",
  cases = cases,
}
