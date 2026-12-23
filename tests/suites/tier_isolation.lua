-- Pipe tier isolation (`cfh-isolate-pipe-tiers`) verification.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "pipe_tier_isolation_mode",
  description = "Verifies underground/aboveground tier isolation, storage-tank cross-tier compatibility, and guide filtering",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local t2 = ctx.t2
    local t2_id = ctx.t2_id
    local reg_pipe = ctx.reg_pipe
    local FLUID_A = ctx.FLUID_A

    local inv = player.get_main_inventory()
    local gtu_t1 = shared.user_item_name(t1_id, "gtu")
    local gtu_t2 = shared.user_item_name(t2_id, "gtu")
    inv.insert({ name = gtu_t1, count = 20 })
    inv.insert({ name = gtu_t2, count = 20 })

    if shared.ISOLATE_PIPE_TIERS then
      -- (a) Different-tier connectors do not connect underground (manual or autopair) and tunnel past each other
      local m1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 2.5 }, direction = D.north, force = "player" })
      local m2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 8), position = { 3.5, 2.5 }, direction = D.north, force = "player" })
      m1.add_fluid(1, { name = FLUID_A, amount = 50 })
      local ug_manual_iso = (ctx.count_connected_underground(m1) == 0) and (m1.get_fluid_segment_id(1) ~= m2.get_fluid_segment_id(1))

      local g_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
      local g_t2_mid = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 8), position = { 2.5, 0.5 }, direction = D.north, force = "player" })
      local g_t1_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 5.5, 0.5 }, direction = D.north, force = "player" })
      g_t1 = core.mutate_entity(g_t1, 2, player)
      g_t1_far = core.find_connector_at(surface, { 5.5, 0.5 })
      local tunnel_ok = g_t1 and g_t1.valid and g_t2_mid and g_t2_mid.valid and g_t1_far and g_t1_far.valid
        and (core.get_connector_world_mask(g_t1) == 2)
        and (core.get_connector_world_mask(g_t2_mid) == 8)
        and (core.get_connector_world_mask(g_t1_far) == 8)
        and (g_t1.get_fluid_segment_id(1) == g_t1_far.get_fluid_segment_id(1))
        and (g_t1.get_fluid_segment_id(1) ~= g_t2_mid.get_fluid_segment_id(1))

      local blk_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 12.5, 4.5 }, direction = D.north, force = "player" })
      local built_t2 = ctx.sim_build(gtu_t2, { 15.5, 4.5 }, D.north)
      local auto_iso = blk_t1.valid and built_t2 and built_t2.valid
        and (ctx.count_connected_underground(built_t2) == 0)
        and (blk_t1.get_fluid_segment_id(1) ~= built_t2.get_fluid_segment_id(1))

      local ug_iso_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 0), position = { 12.5, 10.5 }, direction = D.north, force = "player" })
      local ug_iso_t1_pipe = surface.create_entity({ name = ctx.t1.source_pipe, position = { 15.5, 10.5 }, direction = D.east, force = "player" })
      local ug_pipe_ch = core.autoconnect_underground_pipe(ug_iso_t1_pipe, player, nil, nil)
      local ug_iso_t2_after = core.find_connector_at(surface, { 12.5, 10.5 })
      auto_iso = auto_iso and (not ug_pipe_ch) and ug_iso_t2 and ug_iso_t2_after and ug_iso_t2_after.valid
        and (core.get_connector_world_mask(ug_iso_t2_after) == 0)

      -- (b) Different-tier pipes/GTUs do not connect aboveground
      local rp1 = surface.create_entity({ name = reg_pipe, position = { 25.5, -0.5 }, force = "player" })
      local ag_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 0), position = { 25.5, 0.5 }, direction = D.north, force = "player" })
      rp1.add_fluid(1, { name = FLUID_A, amount = 50 })
      local ag_iso = (rp1.get_fluid_segment_id(1) ~= ag_t2.get_fluid_segment_id(1))
      if t2.owns_source_pipes and t2.regular_pipe_item and prototypes.entity[t2.regular_pipe_item] then
        local np1 = surface.create_entity({ name = reg_pipe, position = { 30.5, -0.5 }, force = "player" })
        local np2 = surface.create_entity({ name = t2.regular_pipe_item, position = { 30.5, 0.5 }, force = "player" })
        np1.add_fluid(1, { name = FLUID_A, amount = 50 })
        ag_iso = ag_iso and (np1.get_fluid_segment_id(1) ~= np2.get_fluid_segment_id(1))
      end

      -- (c) Storage tanks still connect to both tiers
      local tank = surface.create_entity({ name = "storage-tank", position = { 40.5, 0.5 }, direction = D.north, force = "player" })
      local tconns = tank and tank.valid and tank.get_fluid_box_pipe_connections(1) or {}
      local function conn_to_gtu_dir(c)
        local dx = math.floor(c.position.x) - math.floor(c.target_position.x)
        local dy = math.floor(c.position.y) - math.floor(c.target_position.y)
        if math.abs(dx) >= math.abs(dy) then
          return (dx > 0) and D.east or D.west
        end
        return (dy > 0) and D.south or D.north
      end
      local tank_ok = false
      if #tconns >= 2 then
        local c1, c2 = tconns[1], tconns[2]
        local p1 = { x = math.floor(c1.target_position.x) + 0.5, y = math.floor(c1.target_position.y) + 0.5 }
        local p2 = { x = math.floor(c2.target_position.x) + 0.5, y = math.floor(c2.target_position.y) + 0.5 }
        local gt_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = p1, direction = conn_to_gtu_dir(c1), force = "player" })
        local gt_b = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 0), position = p2, direction = conn_to_gtu_dir(c2), force = "player" })
        tank.add_fluid(1, { name = FLUID_A, amount = 100 })
        tank_ok = gt_a.valid and gt_b.valid
          and (gt_a.get_fluid_segment_id(1) == tank.get_fluid_segment_id(1))
          and (gt_b.get_fluid_segment_id(1) == tank.get_fluid_segment_id(1))
      end

      -- (d) Guide specs exclude other-tier connectors when isolated
      local g_only_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 55.5, 0.5 }, direction = D.north, force = "player" })
      local g_only_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 4), position = { 58.5, 0.5 }, direction = D.north, force = "player" })
      local specs = guides.build_dummy_specs(surface, { x = 57.5, y = 0.5 }, {
        tier = t2_id,
        kind = "gtu",
        reach = shared.tier_distance(t2_id, "gtu"),
        category = shared.tier_connection_category(t2_id),
      }, 16, nil)
      local saw_t1, saw_t2 = false, false
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.y - 0.5) < 0.2 then
          if math.abs(sp.position.x - 55.5) < 0.2 then saw_t1 = true end
          if math.abs(sp.position.x - 58.5) < 0.2 then saw_t2 = true end
        end
      end
      local guides_iso = g_only_t1.valid and g_only_t2.valid and (not saw_t1) and saw_t2

      player.cursor_stack.set_stack({ name = ctx.t1.source_pipe, count = 1 })
      local held_ptg_t1 = guides.get_held_connector(player)
      player.cursor_stack.clear()
      local ptg_specs = held_ptg_t1 and guides.build_dummy_specs(surface, { x = 57.5, y = 0.5 }, held_ptg_t1, 16, nil) or {}
      local saw_ptg_t1, saw_ptg_t2, ptg_ray_ok = false, false, true
      for _, sp in ipairs(ptg_specs) do
        if sp.name ~= shared.guide_ray_name(t1_id, sp.length) then
          ptg_ray_ok = false
        end
        if math.abs(sp.position.y - 0.5) < 0.2 then
          if math.abs(sp.position.x - 55.5) < 0.2 then saw_ptg_t1 = true end
          if math.abs(sp.position.x - 58.5) < 0.2 then saw_ptg_t2 = true end
        end
      end
      guides_iso = guides_iso and held_ptg_t1 ~= nil and saw_ptg_t1 and (not saw_ptg_t2) and ptg_ray_ok

      -- (e) Underground pumps and valves bridge across isolated pipe tiers, adapt to new connectors, and guide to all tiers
      local p_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 70.5, 3.5 }, direction = D.north, force = "player" })
      local p_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 4), position = { 70.5, -2.5 }, direction = D.north, force = "player" })
      local ug_pump_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 70.5, 0.5 }, direction = D.north, force = "player" })
      local ug_pump = core.replace_flow_control_auto(ug_pump_auto, player)
      local pump_bridge_ok = p_t1.valid and p_t2.valid and ug_pump and ug_pump.valid
        and (ctx.count_connected_underground(ug_pump) == 2)
        and (p_t1.get_fluid_segment_id(1) ~= p_t2.get_fluid_segment_id(1))

      local pre_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 73.5, 10.5 }, direction = D.north, force = "player", raise_built = true })
      local post_t2 = ctx.sim_build(gtu_t2, { 73.5, 7.5 }, D.north)
      local adapted_pump = surface.find_entities_filtered({ position = { 73.5, 10.5 }, type = "pump" })[1]
      local pump_adapt_ok = pre_pump and post_t2 and post_t2.valid and adapted_pump and adapted_pump.valid
        and (ctx.count_connected_underground(adapted_pump) == 1)
        and (ctx.count_connected_underground(post_t2) == 1)

      local valve_bridge_ok = true
      if shared.HAS_UG_VALVE then
        local v_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 75.5, 3.5 }, direction = D.north, force = "player" })
        local v_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 4), position = { 75.5, -2.5 }, direction = D.north, force = "player" })
        local ug_valve_auto = surface.create_entity({ name = shared.VALVE_NAME .. "-auto", position = { 75.5, 0.5 }, direction = D.north, force = "player" })
        local ug_valve = core.replace_flow_control_auto(ug_valve_auto, player)
        local v_neighbors = (ug_valve and ug_valve.valid and ug_valve.fluidbox_neighbours and ug_valve.fluidbox_neighbours[1]) or {}
        valve_bridge_ok = (v_t1.valid and v_t2.valid and ug_valve and ug_valve.valid and (#v_neighbors == 2)) == true
      end

      local gt_fc_1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 78.5, 0.5 }, direction = D.north, force = "player" })
      local gt_fc_2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 4), position = { 82.5, 0.5 }, direction = D.north, force = "player" })
      player.cursor_stack.set_stack({ name = "cfh-ug-small-pump-1", count = 1 })
      local held_fc = guides.get_held_connector(player)
      player.cursor_stack.clear()
      local fc_specs = held_fc and guides.build_dummy_specs(surface, { x = 80.5, y = 0.5 }, held_fc, 16, nil) or {}
      local saw_fc_t1, saw_fc_t2, ray_name_ok = false, false, true
      for _, sp in ipairs(fc_specs) do
        if sp.name ~= shared.guide_ray_name(nil, sp.length) then
          ray_name_ok = false
        end
        if math.abs(sp.position.y - 0.5) < 0.2 then
          if math.abs(sp.position.x - 78.5) < 0.2 then saw_fc_t1 = true end
          if math.abs(sp.position.x - 82.5) < 0.2 then saw_fc_t2 = true end
        end
      end
      local fc_guides_ok = gt_fc_1.valid and gt_fc_2.valid and saw_fc_t1 and saw_fc_t2 and ray_name_ok

      local ok = ug_manual_iso and tunnel_ok and auto_iso and ag_iso and tank_ok and guides_iso and pump_bridge_ok and pump_adapt_ok and valve_bridge_ok and fc_guides_ok
      return ok, string.format(
        "iso=true manual=%s tunnel=%s auto=%s ag=%s tank=%s guides=%s pump_bridge=%s pump_adapt=%s valve_bridge=%s fc_guides=%s",
        tostring(ug_manual_iso), tostring(tunnel_ok), tostring(auto_iso),
        tostring(ag_iso), tostring(tank_ok), tostring(guides_iso),
        tostring(pump_bridge_ok), tostring(pump_adapt_ok), tostring(valve_bridge_ok), tostring(fc_guides_ok)
      )
    else
      local c1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
      local c2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 8), position = { 3.5, 0.5 }, direction = D.north, force = "player" })
      c1.add_fluid(1, { name = FLUID_A, amount = 50 })
      local ok = c1.valid and c2.valid and (c1.get_fluid_segment_id(1) == c2.get_fluid_segment_id(1))
      return ok, string.format("iso=false cross_tier=%s", tostring(ok))
    end
  end,
})

table.insert(cases, {
  name = "cross_tier_flow_control_adaptation",
  description = "Verifies cross-tier underground pump adaptation via auto-build, manual toggle, settings paste, tunneling, and non-blocking rays",
  run = function(ctx)
    if not shared.ISOLATE_PIPE_TIERS then
      return true, "skipped (cfh-isolate-pipe-tiers=false)"
    end

    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local t2_id = ctx.t2_id
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local inv = player.get_main_inventory()
    local utu_t2 = shared.user_item_name(t2_id, "utu")
    local gtu_t2 = shared.user_item_name(t2_id, "gtu")
    inv.insert({ name = utu_t2, count = 40 })
    inv.insert({ name = gtu_t2, count = 40 })
    inv.insert({ name = "cfh-ug-small-pump-1", count = 20 })

    -- 1. Exact nillus_3a geometry: pump connected to T1 south, then T2 UTU auto-built north
    local p1_s = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 0.5, 2.5 }, direction = D.north, force = "player" })
    local p1_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local p1_n = ctx.sim_build(utu_t2, { 0.5, -1.5 }, D.north)
    local p1_adapted = surface.find_entities_filtered({ position = { 0.5, 0.5 }, type = "pump" })[1]
    local nillus_geom_ok = p1_s.valid and p1_pump and p1_n and p1_n.valid and p1_adapted and p1_adapted.valid
      and (core.get_connector_world_mask(p1_n) == 4)
      and (ctx.count_connected_underground(p1_adapted) == 2)
      and (ctx.count_connected_underground(p1_s) == 1)
      and (ctx.count_connected_underground(p1_n) == 1)
      and (p1_s.get_fluid_segment_id(1) ~= p1_n.get_fluid_segment_id(1))

    -- 2. Manual port toggle (mutate_entity) toward existing T1 pump
    local p2_s = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 10.5, 2.5 }, direction = D.north, force = "player" })
    local p2_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    local p2_n_m0 = surface.create_entity({ name = shared.entity_name(t2_id, "utu", 0), position = { 10.5, -1.5 }, direction = D.north, force = "player" })
    local p2_n_mut, m_ok = core.mutate_entity(p2_n_m0, 4, player)
    local p2_adapted = surface.find_entities_filtered({ position = { 10.5, 0.5 }, type = "pump" })[1]
    local mutate_ok = p2_s.valid and p2_pump and m_ok and p2_n_mut and p2_n_mut.valid and p2_adapted and p2_adapted.valid
      and (core.get_connector_world_mask(p2_n_mut) == 4)
      and (ctx.count_connected_underground(p2_adapted) == 2)

    -- 3. Settings paste onto T2 connector facing existing T1 pump
    local p3_s = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 20.5, 2.5 }, direction = D.north, force = "player" })
    local p3_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 20.5, 0.5 }, direction = D.north, force = "player" })
    local p3_dst = surface.create_entity({ name = shared.entity_name(t2_id, "utu", 0), position = { 20.5, -1.5 }, direction = D.north, force = "player" })
    local p3_src = surface.create_entity({ name = shared.entity_name(t2_id, "utu", 4), position = { 20.5, 10.5 }, direction = D.north, force = "player" })
    core.handle_settings_paste(p3_src, p3_dst, player)
    local p3_dst_after = core.find_connector_at(surface, { 20.5, -1.5 })
    local p3_adapted = surface.find_entities_filtered({ position = { 20.5, 0.5 }, type = "pump" })[1]
    local paste_ok = p3_s.valid and p3_pump and p3_src.valid and p3_dst_after and p3_dst_after.valid and p3_adapted and p3_adapted.valid
      and (core.get_connector_world_mask(p3_dst_after) == 4)
      and (ctx.count_connected_underground(p3_adapted) == 2)

    -- 4. Cross-tier tunneling past intervening same-dir different-tier pipe (replace_flow_control_auto)
    local p4_mid_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 30.5, -1.5 }, direction = D.north, force = "player" })
    local p4_opp_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "utu", 4), position = { 30.5, -3.5 }, direction = D.north, force = "player" })
    local p4_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 30.5, 0.5 }, direction = D.north, force = "player" })
    local p4_real = core.replace_flow_control_auto(p4_auto, player)
    local tunnel_past_ok = p4_mid_t1.valid and p4_opp_t2.valid and p4_real and p4_real.valid
      and (ctx.count_connected_underground(p4_real) == 1)
      and (ctx.count_connected_underground(p4_opp_t2) == 1)
      and (ctx.count_connected_underground(p4_mid_t1) == 0)

    -- 5. Unadapted pump does not falsely block different-tier ray on fluid conflict
    local nonblock_ok = true
    if FLUID_A and FLUID_B and FLUID_A ~= FLUID_B then
      local p5_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 40.5, 0.5 }, direction = D.north, force = "player" })
      p5_pump.insert_fluid({ name = FLUID_A, amount = 50 })
      local p5_opp_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "utu", 4), position = { 40.5, -2.5 }, direction = D.north, force = "player" })
      local p5_src_b = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 0), position = { 40.5, 3.5 }, direction = D.north, force = "player" })
      p5_src_b.add_fluid(1, { name = FLUID_B, amount = 50 })
      local p5_built_t2 = ctx.sim_build(gtu_t2, { 40.5, 2.5 }, D.south)
      local p5_src_after = core.find_connector_at(surface, { 40.5, 3.5 })
      nonblock_ok = (p5_pump.valid and p5_opp_t2.valid and p5_src_after and p5_src_after.valid and p5_built_t2 and p5_built_t2.valid
        and shared.has_bit(core.get_connected_underground_mask(p5_built_t2), 1)
        and (ctx.count_connected_underground(p5_opp_t2) == 1)
        and (ctx.count_connected_underground(p5_pump) == 0)
        and (p5_built_t2.get_fluid_segment_id(1) == p5_opp_t2.get_fluid_segment_id(1))) == true
    end

    local ok = nillus_geom_ok and mutate_ok and paste_ok and tunnel_past_ok and nonblock_ok
    return ok, string.format(
      "nillus_geom=%s mutate=%s paste=%s tunnel_past=%s nonblock=%s",
      tostring(nillus_geom_ok), tostring(mutate_ok), tostring(paste_ok),
      tostring(tunnel_past_ok), tostring(nonblock_ok)
    )
  end,
})

return {
  name = "tier_isolation",
  description = "Startup setting cfh-isolate-pipe-tiers behavior across connectors, pipes, tanks, and guides",
  cases = cases,
}
