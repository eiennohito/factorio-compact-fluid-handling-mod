-- Core connector fluid linking, replacement, hover port toggling, upgrades, paste, and state cleanup.

local shared = require("shared")
local core = require("scripts.core")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "gtu_connects_to_source_underground_pipe",
  description = "GTU connects underground to vanilla/Nullius source pipe-to-ground and shares fluid segment",
  run = function(ctx)
    local surface = ctx.surface
    local t1 = ctx.t1
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A

    local g1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    -- Standard pipe-to-ground at D.north has surface North and underground South (toward g1)
    local p1 = surface.create_entity({ name = t1.source_pipe, position = { 0.5, -5.5 }, direction = D.north, force = "player" })
    g1.add_fluid(1, { name = FLUID_A, amount = 50 })
    local s_g = g1.get_fluid_segment_id(1)
    local s_p = p1.get_fluid_segment_id(1)
    local f_p = p1.get_fluid(1)
    local ok = (s_g == s_p) and f_p and f_p.name == FLUID_A
    return ok, string.format("tier=%s s_g=%s s_p=%s", t1_id, tostring(s_g), tostring(s_p))
  end,
})

table.insert(cases, {
  name = "four_way_hub_underground_connections",
  description = "4-way UTU hub connects N/E/S/W GTU peers in a single fluid segment",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A

    local hub = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 15), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local n_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, -3.5 }, direction = D.north, force = "player" })
    local e_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    local s_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 4.5 }, direction = D.north, force = "player" })
    local w_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { -3.5, 0.5 }, direction = D.north, force = "player" })
    hub.add_fluid(1, { name = FLUID_A, amount = 80 })
    local cnt, _ = ctx.count_connected_underground(hub)
    local sh = hub.get_fluid_segment_id(1)
    local ok = (cnt == 4)
      and n_p.get_fluid_segment_id(1) == sh
      and e_p.get_fluid_segment_id(1) == sh
      and s_p.get_fluid_segment_id(1) == sh
      and w_p.get_fluid_segment_id(1) == sh
    return ok, string.format("hub_conns=%d", cnt)
  end,
})

table.insert(cases, {
  name = "replace_connector_clean_detachment",
  description = "replace_connector bridges cleanly and detaches stale underground ports without mixing",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A

    local c = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    c.add_fluid(1, { name = FLUID_A, amount = 50 })
    b.add_fluid(1, { name = FLUID_A, amount = 50 })
    local nc = core.replace_connector(c, t1_id, "gtu", 1, D.north)
    local ok = nc and nc.valid and b.valid and (nc.get_fluid_segment_id(1) ~= b.get_fluid_segment_id(1))
    return ok, string.format("detached=%s", tostring(ok))
  end,
})

table.insert(cases, {
  name = "fluid_conflict_check_and_separate_segments",
  description = "check_fluid_conflict detects mismatched fluids on non-linked opposing connectors",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id

    local c = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local o = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 3.5, 0.5 }, direction = D.north, force = "player" })
    c.add_fluid(1, { name = ctx.FLUID_A, amount = 40 })
    o.add_fluid(1, { name = ctx.FLUID_B, amount = 40 })
    local conflict = core.check_fluid_conflict(ctx.FLUID_A, ctx.FLUID_B)
    local s_c = c.get_fluid_segment_id(1)
    local s_o = o.get_fluid_segment_id(1)
    return (conflict and s_c ~= s_o), string.format("conflict=%s s_c=%s s_o=%s", tostring(conflict), tostring(s_c), tostring(s_o))
  end,
})

table.insert(cases, {
  name = "hover_toggle_roundtrip_without_reselect",
  description = "Toggling a hovered connector port ON then OFF returns world mask cleanly without re-selection",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    local e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local e1, ch1 = core.mutate_entity(e, 4, player)
    local m1 = core.get_connector_world_mask(e1)
    local e2, ch2 = core.mutate_entity(e1, 4, player)
    local m2 = core.get_connector_world_mask(e2)
    return (ch1 and ch2 and m1 == 5 and m2 == 1), string.format("m1=%d m2=%d", m1, m2)
  end,
})

table.insert(cases, {
  name = "health_ratio_preserved_across_toggle_and_upgrade",
  description = "Connector health ratio is preserved across port toggle and tier upgrade replacement",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local t2_id = ctx.t2_id
    local t2 = ctx.t2

    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    inv.insert({ name = shared.user_item_name(t2_id, "gtu"), count = 10 })

    local e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    e.health = e.max_health * 0.5
    local e_tog = core.mutate_entity(e, 2, player)
    local r1 = core.get_health_ratio(e_tog)
    local e_up = (e_tog and e_tog.valid) and core.replace_connector(e_tog, t2_id, "gtu", core.get_connector_world_mask(e_tog), e_tog.direction) or nil
    core.set_health_ratio(e_up, r1)
    local r2 = core.get_health_ratio(e_up)
    local max_hp = (e_up and e_up.valid) and e_up.max_health or -1
    local ok = math.abs(r1 - 0.5) < 0.05 and math.abs(r2 - 0.5) < 0.05 and (max_hp == t2.max_health)
    return ok, string.format("r1=%.2f r2=%.2f max_hp=%s", r1, r2, tostring(max_hp))
  end,
})

table.insert(cases, {
  name = "paired_hover_toggle_on_opposing_connectors",
  description = "Hover toggle opens and closes matching opposite port on opposing CFH peer while leaving vanilla untouched",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1 = ctx.t1
    local t1_id = ctx.t1_id

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    local a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    local v = surface.create_entity({ name = t1.source_pipe, position = { -3.5, 0.5 }, direction = D.west, force = "player" })

    local a1 = core.mutate_entity(a, 2, player)
    local b_now = core.find_connector_at(surface, { 4.5, 0.5 })
    local ma1 = core.get_connector_world_mask(a1)
    local mb1 = core.get_connector_world_mask(b_now)

    local a2 = core.mutate_entity(a1, 2, player)
    local b_after = core.find_connector_at(surface, { 4.5, 0.5 })
    local ma2 = core.get_connector_world_mask(a2)
    local mb2 = core.get_connector_world_mask(b_after)

    local ok = (ma1 == 3) and (mb1 == 9) and (ma2 == 1) and (mb2 == 1) and v.valid
    return ok, string.format("on=(%d,%d) off=(%d,%d)", ma1, mb1, ma2, mb2)
  end,
})

table.insert(cases, {
  name = "tier_upgrade_fast_replace_and_no_autorotate",
  description = "Fast-replace tier upgrade preserves orientation & world mask without entity stacking; cursor proxies use storage-tank",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local t2_id = ctx.t2_id

    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t2_id, "gtu"), count = 10 })
    inv.insert({ name = shared.user_item_name(t1_id, "utu"), count = 10 })

    local auto_gtu_proto = prototypes.entity[shared.auto_name(t1_id, "gtu")]
    local auto_utu_proto = prototypes.entity[shared.auto_name(t1_id, "utu")]
    local prev_gtu_sym_proto = prototypes.entity[shared.preview_name(t1_id, "gtu", 4)]
    local prev_utu_proto = prototypes.entity[shared.preview_name(t1_id, "utu", 3)]
    local no_autorot_ok = auto_gtu_proto and auto_gtu_proto.type == "storage-tank"
      and auto_utu_proto and auto_utu_proto.type == "storage-tank"
      and prev_gtu_sym_proto and prev_gtu_sym_proto.type == "storage-tank"
      and prev_utu_proto and prev_utu_proto.type == "storage-tank"

    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 0.5, 0.5 }, direction = D.east, force = "player" })
    local can_fr = surface.can_fast_replace({ name = shared.auto_name(t2_id, "gtu"), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local replaced = ctx.sim_build(shared.user_item_name(t2_id, "gtu"), { 0.5, 0.5 }, D.north)
    local u_built = ctx.sim_build(shared.user_item_name(t1_id, "utu"), { 5.5, 0.5 }, D.north)

    local cnt_gtu = #surface.find_entities_filtered({ position = { 0.5, 0.5 } })
    local cnt_utu = #surface.find_entities_filtered({ position = { 5.5, 0.5 } })
    local ok = no_autorot_ok and can_fr
      and replaced and replaced.valid and replaced.direction == D.east and core.get_connector_world_mask(replaced) == 10
      and shared.parse_entity_name(replaced.name).tier == t2_id
      and u_built and u_built.valid and cnt_gtu == 1 and cnt_utu == 1
    return ok, string.format("tank=%s fr=%s dir=%s wmask=%d cnt=(%d,%d)",
      tostring(no_autorot_ok), tostring(can_fr), tostring(replaced and replaced.direction),
      replaced and core.get_connector_world_mask(replaced) or -1, cnt_gtu, cnt_utu)
  end,
})

table.insert(cases, {
  name = "settings_paste_and_orphan_auto_cleanup",
  description = "Settings paste copies world mask and cleanup_orphaned_auto_entities removes stacked *-auto proxies",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    local src = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local dst = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    core.handle_settings_paste(src, dst, player)
    local dst_after = core.find_connector_at(surface, { 4.5, 0.5 })

    local dup_a = surface.create_entity({ name = shared.auto_name(t1_id, "utu"), position = { 12.5, 0.5 }, direction = D.north, force = "player" })
    local dup_m = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 3), position = { 12.5, 0.5 }, direction = D.north, force = "player" })
    core.cleanup_orphaned_auto_entities()
    local rem = surface.find_entities_filtered({ position = { 12.5, 0.5 } })
    local cleanup_ok = dup_m.valid and (not dup_a.valid) and (#rem == 1) and (rem[1].name == shared.entity_name(t1_id, "utu", 3))

    local ok = dst_after and dst_after.valid and core.get_connector_world_mask(dst_after) == 7 and cleanup_ok
    return ok, string.format("dst_mask=%d cleanup=%s",
      dst_after and core.get_connector_world_mask(dst_after) or -1, tostring(cleanup_ok))
  end,
})

table.insert(cases, {
  name = "entity_state_cleanup_and_isolated_actor",
  description = "cleanup_entity_state removes CV pump unit_number state and harness uses isolated mock actor",
  run = function(ctx)
    storage.cv_pump_was_one_way = storage.cv_pump_was_one_way or {}
    storage.cv_pump_cycle_steps = storage.cv_pump_cycle_steps or {}
    storage.cv_pump_was_one_way[999999] = true
    storage.cv_pump_cycle_steps[999999] = 2
    core.cleanup_entity_state(999999)
    local ok = ctx.is_mock and (ctx.player.index == -1)
      and (storage.cv_pump_was_one_way[999999] == nil)
      and (storage.cv_pump_cycle_steps[999999] == nil)
    return ok, string.format("is_mock=%s idx=%s", tostring(ctx.is_mock), tostring(ctx.player.index))
  end,
})

local function pick_hot_fluid()
  if prototypes.fluid["steam"] and prototypes.fluid["steam"].max_temperature >= 500 then
    return "steam", 500
  end
  for fname, fp in pairs(prototypes.fluid) do
    if fp.max_temperature > fp.default_temperature + 10 then
      return fname, math.min(fp.max_temperature, fp.default_temperature + 200)
    end
  end
  return nil, nil
end

table.insert(cases, {
  name = "connector_replace_preserves_fluid_temp_wires_and_cb",
  description = "Connector replacement preserves fluid amount, temperature, segment conservation, circuit wires, and control behavior",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local t2_id = ctx.t2_id
    local utu_item = shared.user_item_name(t1_id, "utu")
    local utu_item_t2 = shared.user_item_name(t2_id, "utu")
    player.get_main_inventory().insert({ name = utu_item, count = 20 })
    player.get_main_inventory().insert({ name = utu_item_t2, count = 20 })

    local hot_fluid, hot_temp = pick_hot_fluid()
    local test_fluid = hot_fluid or ctx.FLUID_A
    local test_temp = hot_temp

    local function has_wire(ent, cid)
      local c = ent and ent.valid and ent.get_wire_connector(cid, false)
      return (c ~= nil and c.valid and c.connection_count > 0) == true
    end

    local function check_temp(ent)
      if not test_temp then return true end
      local f = ent and ent.valid and ent.get_fluid(1)
      return (f ~= nil and f.name == test_fluid and f.temperature ~= nil and math.abs(f.temperature - test_temp) < 0.5) == true
    end

    -- 1. Single UTU: port add (m1 -> m3), port remove (m3 -> m1), direction change (m2 -> m3), tier upgrade (t1 -> t2)
    local red = defines.wire_connector_id.circuit_red
    local green = defines.wire_connector_id.circuit_green
    local pole = surface.create_entity({ name = "small-electric-pole", position = { 1.5, 0.5 }, force = "player" })
    local e = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    e.add_fluid(1, { name = test_fluid, amount = 50, temperature = test_temp })
    local cb = e.get_or_create_control_behavior()
    ---@cast cb LuaSingleFluidBoxControlBehavior
    cb.read_temperature = true
    cb.temperature_signal = { type = "virtual", name = "signal-T" }
    e.get_wire_connector(red, true).connect_to(pole.get_wire_connector(red, true), false, defines.wire_origin.player)
    e.get_wire_connector(green, true).connect_to(pole.get_wire_connector(green, true), false, defines.wire_origin.player)

    local function verify_state(ent, exp_amt)
      local f = ent and ent.valid and ent.get_fluid(1)
      local ncb = ent and ent.valid and ent.get_control_behavior()
      local amt_ok = f ~= nil and f.name == test_fluid and math.abs(f.amount - exp_amt) < 0.5
      local tmp_ok = check_temp(ent)
      local w_ok = has_wire(ent, red) and has_wire(ent, green)
      local cb_ok = ncb ~= nil and ncb.type == defines.control_behavior.type.single_fluid_box
        and ncb.read_temperature == true
        and ncb.temperature_signal ~= nil and ncb.temperature_signal.name == "signal-T"
      return amt_ok and tmp_ok and w_ok and cb_ok
    end

    e = core.mutate_entity(e, 2, player) -- m1 -> m3 (port add)
    local add_ok = verify_state(e, 50)
    e = core.mutate_entity(e, 2, player) -- m3 -> m1 (port remove, bridged)
    local rem_ok = verify_state(e, 50)
    e = core.replace_connector(e, t1_id, "utu", 2, nil) -- m1 -> m2 (canonical dir change, bridged)
    local dir_ok = verify_state(e, 50)
    e = core.replace_connector(e, t2_id, "utu", 2, nil) -- t1 -> t2 (tier upgrade, bridged)
    local upg_ok = verify_state(e, 50)

    local function seg_id_of(ent)
      return (ent and ent.valid and ent.has_fluid_segment(1)) and ent.get_fluid_segment_id(1) or nil
    end

    local function seg_amt_of(ent)
      if not (ent and ent.valid) then return nil end
      if ent.has_fluid_segment(1) then
        local sf = ent.get_fluid_segment_fluid(1)
        return sf and sf.amount or 0
      end
      local f = ent.get_fluid(1)
      return f and f.amount or 0
    end

    -- 2. Full 2-connector pair: port add (staying linked) & port remove (detaching)
    local a = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 2), position = { 20.5, 10.5 }, direction = D.north, force = "player" })
    local b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 24.5, 10.5 }, direction = D.north, force = "player" })
    local a_cap = a.get_fluid_capacity(1)
    a.add_fluid_segment_fluid(1, { name = test_fluid, amount = 100000, temperature = test_temp })
    local full_before = seg_amt_of(a) or 0
    local na = core.mutate_entity(a, 1, player) -- m2 + N -> m3 (canonical dir changes, still linked to b)
    local full_seg_add = seg_amt_of(na)
    local full_add_ok = na ~= nil and na.valid and full_seg_add ~= nil
      and (seg_id_of(na) ~= nil and seg_id_of(na) == seg_id_of(b))
      and math.abs(full_seg_add - full_before) < 0.5
    local na2 = na and core.mutate_entity(na, 2, player) or nil -- remove E -> detaches from b (paired toggle replaces b!)
    local b_after = core.find_connector_at(surface, { 24.5, 10.5 })
    local full_after_rem = ((na2 and na2.valid and na2.get_fluid(1)) and na2.get_fluid(1).amount or 0)
      + ((b_after and b_after.valid and b_after.get_fluid(1)) and b_after.get_fluid(1).amount or 0)
    local full_rem_ok = na2 ~= nil and na2.valid and b_after ~= nil and b_after.valid
      and (seg_id_of(na2) == nil or seg_id_of(na2) ~= seg_id_of(b_after))
      and math.abs(full_after_rem - full_before) < 0.5

    -- 3. Half-full 2-connector pair: must NOT duplicate fluid on add or remove
    local c = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 2), position = { 40.5, 30.5 }, direction = D.north, force = "player" })
    local d = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 44.5, 30.5 }, direction = D.north, force = "player" })
    local half_amt = math.min(50, a_cap * 0.5)
    c.add_fluid_segment_fluid(1, { name = test_fluid, amount = half_amt, temperature = test_temp })
    local half_before = seg_amt_of(c) or 0
    local nc = core.mutate_entity(c, 1, player)
    local half_seg_add = seg_amt_of(nc)
    local half_add_ok = nc ~= nil and nc.valid and half_seg_add ~= nil
      and (seg_id_of(nc) ~= nil and seg_id_of(nc) == seg_id_of(d))
      and math.abs(half_seg_add - half_before) < 0.5
    local nc2 = nc and core.mutate_entity(nc, 2, player) or nil
    local d_after = core.find_connector_at(surface, { 44.5, 30.5 })
    local half_after_rem = ((nc2 and nc2.valid and nc2.get_fluid(1)) and nc2.get_fluid(1).amount or 0)
      + ((d_after and d_after.valid and d_after.get_fluid(1)) and d_after.get_fluid(1).amount or 0)
    local half_rem_ok = nc2 ~= nil and nc2.valid and d_after ~= nil and d_after.valid
      and (seg_id_of(nc2) == nil or seg_id_of(nc2) ~= seg_id_of(d_after))
      and math.abs(half_after_rem - half_before) < 0.5

    -- 4. Underground pipe auto proxy replacement preserves temperature, wires, and CB
    local ptg_ok = true
    local ptg_auto_name = shared.ptg_auto_name("pipe-to-ground")
    if prototypes.entity[ptg_auto_name] then
      local pp = surface.create_entity({ name = ptg_auto_name, position = { 60.5, 50.5 }, direction = D.north, force = "player" })
      local pole2 = surface.create_entity({ name = "small-electric-pole", position = { 61.5, 50.5 }, force = "player" })
      pp.add_fluid(1, { name = test_fluid, amount = 50, temperature = test_temp })
      local pcb = pp.get_or_create_control_behavior()
      ---@cast pcb LuaSingleFluidBoxControlBehavior
      pcb.read_temperature = true
      pp.get_wire_connector(red, true).connect_to(pole2.get_wire_connector(red, true), false, defines.wire_origin.player)
      local pq = core.replace_ug_pipe_auto(pp, player)
      local pncb = pq and pq.valid and pq.get_control_behavior()
      ---@cast pncb LuaSingleFluidBoxControlBehavior?
      ptg_ok = pq ~= nil and pq.valid and check_temp(pq) and has_wire(pq, red)
        and pncb ~= nil and pncb.read_temperature == true
    end

    local ok = add_ok and rem_ok and dir_ok and upg_ok and full_add_ok and full_rem_ok and half_add_ok and half_rem_ok and ptg_ok
    return ok, string.format(
      "add=%s rem=%s dir=%s upg=%s full=(%s,%s) half=(%s,%s) ptg=%s",
      tostring(add_ok), tostring(rem_ok), tostring(dir_ok), tostring(upg_ok),
      tostring(full_add_ok), tostring(full_rem_ok), tostring(half_add_ok), tostring(half_rem_ok), tostring(ptg_ok)
    )
  end,
})

return {
  name = "connector_fluid_and_mutation",
  description = "Basic fluid linking, connector replacement, hover toggles, tier upgrades, paste, and cleanup",
  cases = cases,
}
