-- Underground valve and small pump behavior, CV mode cycling, gauges, paste, and hover lines.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "ug_valve_and_pump_connections_and_flow_rate",
  description = "Underground valves piggyback on source valve mods (or are omitted when none active) and underground small pump I-ports",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id

    local no_setting_ok = (settings.startup["cfh-ug-valve-flow-rate"] == nil)
    local last_rate = 0
    local valve_ok = no_setting_ok
    if shared.HAS_UG_VALVE then
      local mv = prototypes.mod_data and prototypes.mod_data["mod-valves"]
      local mv_valves = mv and mv.data and mv.data.valves or nil
      for idx, vcfg in ipairs(shared.VALVES) do
        local x = 0.5 + (idx - 1) * 2
        local v_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { x, -3.5 }, direction = D.north, force = "player" })
        local v_ent = surface.create_entity({ name = vcfg.name, position = { x, 0.5 }, direction = D.north, force = "player" })
        local v_in  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { x, 3.5 }, direction = D.north, force = "player" })
        local v_neighbors = (v_ent and v_ent.valid and v_ent.fluidbox_neighbours and v_ent.fluidbox_neighbours[1]) or {}
        local v_proto = prototypes.entity[vcfg.name]
        local actual_rate = v_proto and v_proto.get_valve_flow_rate() or -1
        last_rate = actual_rate
        local src_proto = vcfg.source_valve and prototypes.entity[vcfg.source_valve] or nil
        local exp_rate = (src_proto and src_proto.get_valve_flow_rate()) or vcfg.default_flow_rate or 20
        local rate_ok = (math.abs(actual_rate - exp_rate) < 0.001)
        local mode_ok = (v_proto ~= nil) and (v_proto.valve_mode == vcfg.mode)
        local thresh_ok = true
        if vcfg.mode ~= "one-way" then
          local exp_thresh = (src_proto and src_proto.valve_threshold) or vcfg.threshold
          thresh_ok = (exp_thresh == nil) or (v_proto and v_proto.valve_threshold ~= nil and math.abs(v_proto.valve_threshold - exp_thresh) < 0.001)
        end
        local vlib_ok = (not vcfg.register_valves_lib) or (mv_valves ~= nil and mv_valves[vcfg.name] ~= nil)
        if not (v_in and v_in.valid and v_ent and v_ent.valid and v_out and v_out.valid
          and v_ent.type == "valve" and #v_neighbors == 2 and rate_ok and mode_ok and thresh_ok and vlib_ok) then
          valve_ok = false
        end
      end
    else
      for _, vname in ipairs({ "cfh-ug-one-way-valve", "cfh-ug-overflow-valve", "cfh-ug-top-up-valve" }) do
        if prototypes.entity[vname] ~= nil
          or prototypes.entity[vname .. "-auto"] ~= nil
          or prototypes.item[vname] ~= nil
          or prototypes.recipe[vname] ~= nil then
          valve_ok = false
        end
      end
    end

    local p_ent = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    local p_cat = shared.tier_connection_category(t1_id)
    local p_ug_mask, _ = core.get_underground_port_mask(p_ent, p_cat)
    local pump_ok = p_ent and p_ent.valid and (p_ent.type == "pump") and (p_ug_mask == 5)
    local cv_ok = true
    if script.active_mods["configurable-valves"] then
      local p_proto = prototypes.entity["cfh-ug-small-pump-1"]
      local p_cv_proto = prototypes.entity["cfh-ug-small-pump-1-cv"]
      local g_in = prototypes.entity["cfh-ug-pump-gauge-1-input"]
      local g_out = prototypes.entity["cfh-ug-pump-gauge-1-output"]
      cv_ok = (p_proto ~= nil) and (p_cv_proto ~= nil) and (g_in ~= nil) and (g_out ~= nil)
    end

    local ok = valve_ok and pump_ok and cv_ok
    return ok, string.format("valve=%s(n=%d,%.1f/s) pump=%s cv=%s", tostring(valve_ok), #shared.VALVES, last_rate * 60, tostring(pump_ok), tostring(cv_ok))
  end,
})

table.insert(cases, {
  name = "ug_pump_default_plain_i_guides_and_cv_cycle",
  description = "Pump defaults to plain pump with I-only guides and cycles cleanly through all 4 Configurable Valves states",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local p_in  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 3.5 }, direction = D.north, force = "player" })
    local p_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, -2.5 }, direction = D.north, force = "player" })
    local pump  = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local pump_cb = pump and pump.valid and pump.get_control_behavior()
    local default_plain_ok = pump and pump.valid
      and (pump.name == "cfh-ug-small-pump-1")
      and (not (pump_cb and pump_cb.circuit_enable_disable))
      and (p_in.get_fluid_segment_id(1) ~= p_out.get_fluid_segment_id(1))
    local p_conns, _ = ctx.count_connected_underground(pump)
    default_plain_ok = default_plain_ok and (p_conns == 2)

    local lone_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 6.5, 0.5 }, direction = D.north, force = "player" })
    local held_t1 = { tier = t1_id, kind = "gtu", reach = shared.tier_distance(t1_id, "gtu"), category = shared.tier_connection_category(t1_id) }
    local function count_i_rays(specs)
      local cnt, umask = 0, 0
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.x - 6.5) < 0.2 and math.abs(sp.position.y - 0.5) < 0.2 then
          cnt = cnt + 1
          umask = bit32.bor(umask, sp.world_mask or 0)
        end
      end
      return cnt == 2 and umask == 5
    end
    local pump_guide_ok = count_i_rays(guides.build_dummy_specs(surface, { x = 6.5, y = 0.5 }, held_t1, 10, nil))

    local cv_cycle_ok = true
    if script.active_mods["configurable-valves"] then
      lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
      local cb1 = lone_pump and lone_pump.valid and lone_pump.get_control_behavior()
      local cond1 = cb1 and cb1.circuit_condition
      local st_ov = lone_pump and lone_pump.valid and (lone_pump.name == "cfh-ug-small-pump-1-cv")
        and cond1 and cond1.first_signal and cond1.first_signal.name == "signal-I" and (not cond1.second_signal) and cond1.comparator == ">"

      pump_guide_ok = pump_guide_ok and count_i_rays(guides.build_dummy_specs(surface, { x = 6.5, y = 0.5 }, held_t1, 10, nil))

      local st_top, st_one, st_back = false, false, false
      if cb1 then
        ---@cast cb1 LuaPumpControlBehavior
        cb1.circuit_condition = { comparator = "<", first_signal = { type = "virtual", name = "signal-O" }, constant = 20 }
        lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
        st_top = (lone_pump and lone_pump.valid and (lone_pump.name == "cfh-ug-small-pump-1-cv")) == true

        cb1.circuit_condition = { comparator = ">", first_signal = { type = "virtual", name = "signal-I" }, second_signal = { type = "virtual", name = "signal-O" } }
        lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
        st_one = (lone_pump and lone_pump.valid and storage.cv_pump_was_one_way and (storage.cv_pump_was_one_way[lone_pump.unit_number] == true)) == true

        cb1.circuit_condition = { comparator = ">", first_signal = { type = "virtual", name = "signal-I" }, constant = 80 }
        lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
        local g1 = surface.find_entity("cfh-ug-pump-gauge-1-input", { 6.5, 0.5 })
        local g2 = surface.find_entity("cfh-ug-pump-gauge-1-output", { 6.5, 0.5 })
        local tc1 = surface.find_entity("valves-tiny-combinator-input", { 6.5, 0.5 })
        local tc2 = surface.find_entity("valves-tiny-combinator-output", { 6.5, 0.5 })
        st_back = (lone_pump and lone_pump.valid and (lone_pump.name == "cfh-ug-small-pump-1")
          and (g1 == nil) and (g2 == nil) and (tc1 == nil) and (tc2 == nil)) == true
      end
      cv_cycle_ok = (st_ov and st_top and st_one and st_back) == true
    end

    local ok = default_plain_ok and pump_guide_ok and cv_cycle_ok
    return ok, string.format("plain=%s guide=%s cv_cycle=%s", tostring(default_plain_ok), tostring(pump_guide_ok), tostring(cv_cycle_ok))
  end,
})

table.insert(cases, {
  name = "cv_pump_four_dir_gauges_cycle_and_cleanup",
  description = "CV pump gauges align in all 4 directions, preserve non-CFH CV combinators, and clean up on fast-replace",
  run = function(ctx)
    if not script.active_mods["configurable-valves"] then
      return true, "skipped (no configurable-valves)"
    end

    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local pump_cv_ok = true
    for _, pcfg in ipairs(shared.PUMPS) do
      local gi = prototypes.entity[pcfg.gauge_base .. "-input"]
      local go = prototypes.entity[pcfg.gauge_base .. "-output"]
      if not (gi and gi.two_direction_only == false and go and go.two_direction_only == false) then
        pump_cv_ok = false
      end
    end

    local dir_defs = {
      { dir = D.north, x = 5.5,  in_off = { 0,  3 }, out_off = { 0, -3 }, in_m = 1, out_m = 4 },
      { dir = D.east,  x = 19.5, in_off = { -3, 0 }, out_off = { 3,  0 }, in_m = 2, out_m = 8 },
      { dir = D.south, x = 33.5, in_off = { 0, -3 }, out_off = { 0,  3 }, in_m = 4, out_m = 1 },
      { dir = D.west,  x = 47.5, in_off = { 3,  0 }, out_off = { -3, 0 }, in_m = 8, out_m = 2 },
    }
    for _, dd in ipairs(dir_defs) do
      local p_in  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", dd.in_m),  position = { dd.x + dd.in_off[1],  0.5 + dd.in_off[2] },  direction = D.north, force = "player" })
      local p_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", dd.out_m), position = { dd.x + dd.out_off[1], 0.5 + dd.out_off[2] }, direction = D.north, force = "player" })
      local p_cv  = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { dd.x, 0.5 }, direction = dd.dir, force = "player", raise_built = true })
      local gi = surface.find_entity("cfh-ug-pump-gauge-1-input", { dd.x, 0.5 })
      local go = surface.find_entity("cfh-ug-pump-gauge-1-output", { dd.x, 0.5 })
      if not (p_cv and p_cv.valid and gi and gi.valid and go and go.valid
        and gi.direction == dd.dir and go.direction == dd.dir
        and gi.get_fluid_segment_id(1) == p_in.get_fluid_segment_id(1)
        and go.get_fluid_segment_id(1) == p_out.get_fluid_segment_id(1)
        and gi.get_fluid_segment_id(1) ~= go.get_fluid_segment_id(1)) then
        pump_cv_ok = false
      end
    end

    local lp = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 65.5, 0.5 }, direction = D.west, force = "player", raise_built = true })
    lp = core.toggle_pump_cv_mode(lp, player)
    local lgi = surface.find_entity("cfh-ug-pump-gauge-1-input", { 65.5, 0.5 })
    local lgo = surface.find_entity("cfh-ug-pump-gauge-1-output", { 65.5, 0.5 })
    if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1-cv" and lgi and lgi.direction == D.west and lgo and lgo.direction == D.west) then
      pump_cv_ok = false
    else
      local cb = lp.get_control_behavior()
      if cb then
        ---@cast cb LuaPumpControlBehavior
        cb.circuit_condition = { comparator = ">", first_signal = { type = "virtual", name = "signal-I" }, second_signal = { type = "virtual", name = "signal-O" } }
      end
      lp = core.toggle_pump_cv_mode(lp, player)
      if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1-cv") then pump_cv_ok = false end
      lp = core.toggle_pump_cv_mode(lp, player)
      if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1-cv") then pump_cv_ok = false end
      lp = core.toggle_pump_cv_mode(lp, player)
      local g_left1 = surface.find_entity("cfh-ug-pump-gauge-1-input", { 65.5, 0.5 })
      local tc_left1 = surface.find_entity("valves-tiny-combinator-input", { 65.5, 0.5 })
      if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1" and g_left1 == nil and tc_left1 == nil) then
        pump_cv_ok = false
      end
    end

    local reg_cv_targets = {
      { name = "configurable-valve", pos = { 75.5, 0.0 } },
    }
    if shared.PACK_ID == "nullius" then
      table.insert(reg_cv_targets, { name = "nullius-togglable-small-pump-1", pos = { 79.5, 0.5 } })
      table.insert(reg_cv_targets, { name = "nullius-togglable-pump-1", pos = { 83.5, 0.0 } })
    end
    for _, rt in ipairs(reg_cv_targets) do
      if prototypes.entity[rt.name] then
        local rv = surface.create_entity({ name = rt.name, position = rt.pos, direction = D.north, force = "player", raise_built = true })
        if not (rv and rv.valid) then
          pump_cv_ok = false
        else
          for _, tc_name in ipairs({ "valves-tiny-combinator-input", "valves-tiny-combinator-output" }) do
            local tc = surface.find_entity(tc_name, rv.position)
            local conn = tc and tc.valid and tc.get_wire_connector(defines.wire_connector_id.combinator_output_green, false)
            local wired = false
            if conn and conn.valid then
              for _, wc in ipairs(conn.connections or {}) do
                if wc.target and wc.target.valid and wc.target.owner == rv then
                  wired = true
                  break
                end
              end
            end
            if not wired then
              pump_cv_ok = false
            end
          end
        end
      end
    end

    local repl_pos = { 89.5, 0.5 }
    local cv_to_replace = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = repl_pos, direction = D.north, force = "player", raise_built = true })
    local gtu_repl = cv_to_replace and surface.create_entity({
      name = shared.entity_name(t1_id, "gtu", 0),
      position = repl_pos,
      direction = D.north,
      force = "player",
      fast_replace = true,
      raise_built = true,
    })
    if not (gtu_repl and gtu_repl.valid
      and surface.find_entity("cfh-ug-pump-gauge-1-input", repl_pos) == nil
      and surface.find_entity("cfh-ug-pump-gauge-1-output", repl_pos) == nil
      and surface.find_entity("valves-tiny-combinator-input", repl_pos) == nil
      and surface.find_entity("valves-tiny-combinator-output", repl_pos) == nil) then
      pump_cv_ok = false
    end

    return pump_cv_ok, string.format("pump_cv=%s", tostring(pump_cv_ok))
  end,
})

table.insert(cases, {
  name = "flow_control_proxies_guides_and_auto_replace",
  description = "Pump/valve *-auto storage-tank proxies, held guides, mid-span split replacement, and anti-mix rejection",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1 = ctx.t1
    local t1_id = ctx.t1_id
    local t2_id = ctx.t2_id
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local inv = player.get_main_inventory()
    local cs = player.cursor_stack

    local fc_names = {}
    for _, pcfg in ipairs(shared.PUMPS) do
      table.insert(fc_names, pcfg.name)
    end
    if shared.HAS_UG_VALVE then
      table.insert(fc_names, shared.VALVE_NAME)
    end

    local proto_ok = true
    for _, fname in ipairs(fc_names) do
      local fc = shared.FLOW_CONTROL_ITEMS[fname]
      local ip = prototypes.item[fname]
      local ap = prototypes.entity[fname .. "-auto"]
      local rp = prototypes.entity[fname]
      local place_ok = ip and ip.place_result and (ip.place_result.name == fname .. "-auto")
      local pipette_ok = rp and rp.items_to_place_this and rp.items_to_place_this[1] and (rp.items_to_place_this[1].name == fname)
      local tank_ok = ap and (ap.type == "storage-tank") and (ap.two_direction_only == false)
        and (ap.show_fluid_visualization_when_in_cursor == true)
        and (ap.factoriopedia_alternative == rp)
      local fb = ap and ap.fluidbox_prototypes and ap.fluidbox_prototypes[1]
      local conns = fb and fb.pipe_connections or {}
      local ug_cnt, ug_dirs = 0, {}
      for _, c in ipairs(conns) do
        if c.connection_type == "underground" then
          ug_cnt = ug_cnt + 1
          ug_dirs[c.direction] = c.max_underground_distance
        end
      end
      local expected_d = fc and fc.distance or -1
      local ports_ok = (ug_cnt == 2) and (ug_dirs[D.north] == expected_d) and (ug_dirs[D.south] == expected_d)
      if not (place_ok and pipette_ok and tank_ok and ports_ok) then
        proto_ok = false
      end
    end

    local held_api_ok = true
    for _, fname in ipairs(fc_names) do
      local fc = shared.FLOW_CONTROL_ITEMS[fname]
      cs.set_stack({ name = fname, count = 1 })
      local h1 = guides.get_held_connector(player)
      cs.clear()
      player.cursor_ghost = fname
      local h2 = guides.get_held_connector(player)
      player.cursor_ghost = nil
      local exp_cat = (not fc.cross_tier) and shared.tier_connection_category(fc.tier) or nil
      if not (h1 and h1.is_flow_control and h1.tier == fc.tier and h1.reach == fc.distance and h1.category == exp_cat
        and h2 and h2.is_flow_control and h2.tier == fc.tier and h2.reach == fc.distance and h2.category == exp_cat) then
        held_api_ok = false
      end
    end

    local pump1_fc = shared.FLOW_CONTROL_ITEMS["cfh-ug-small-pump-1"]
    local p_reach = pump1_fc.distance
    local t1_gtu_reach = shared.tier_distance(t1_id, "gtu")
    local eff_gtu_pump = math.min(t1_gtu_reach, p_reach)

    local open_gtu = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 5.5, 0.5 }, direction = D.north, force = "player" })
    local perp_gtu = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 5.5, 2.5 }, direction = D.north, force = "player" })
    local van_ptg  = surface.create_entity({ name = t1.source_pipe, position = { 5.5, 6.5 }, direction = D.south, force = "player" })

    local span_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 15.5, 0.5 }, direction = D.north, force = "player" })
    local span_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 15.5, 6.5 }, direction = D.north, force = "player" })
    span_a.add_fluid(1, { name = FLUID_A, amount = 50 })

    local placed_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 25.5, 3.5 }, direction = D.north, force = "player", raise_built = true })
    local placed_cv = nil
    if script.active_mods["configurable-valves"] then
      placed_cv = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { 31.5, 3.5 }, direction = D.east, force = "player", raise_built = true })
    end

    cs.set_stack({ name = "cfh-ug-small-pump-1", count = 1 })
    local held_p1 = guides.get_held_connector(player)
    local p1_specs = held_p1 and guides.build_dummy_specs(surface, { x = 18.5, y = 3.5 }, held_p1, 24, nil, nil, nil) or {}
    cs.clear()

    local d_open = ctx.specs_for(p1_specs, open_gtu.position)
    local d_perp = ctx.specs_for(p1_specs, perp_gtu.position)
    local d_van  = ctx.specs_for(p1_specs, van_ptg.position)
    local d_span_a = ctx.specs_for(p1_specs, span_a.position)
    local d_span_b = ctx.specs_for(p1_specs, span_b.position)
    local d_pump   = ctx.specs_for(p1_specs, placed_pump.position)
    local guides_p1_ok = (d_open[D.south] == 5) and (d_open[D.north] == nil) and (d_open[D.east] == nil) and (d_open[D.west] == nil)
      and (d_perp[D.east] == eff_gtu_pump) and (d_perp[D.south] == nil) and (d_perp[D.north] == nil)
      and (d_van[D.north] == 5) and (d_van[D.south] == nil)
      and (d_span_a[D.south] == 5) and (d_span_b[D.north] == 5)
      and (d_pump[D.north] == p_reach) and (d_pump[D.south] == p_reach) and (d_pump[D.east] == nil)
    if placed_cv then
      local d_cv = ctx.specs_for(p1_specs, placed_cv.position)
      guides_p1_ok = guides_p1_ok and (d_cv[D.east] == p_reach) and (d_cv[D.west] == p_reach) and (d_cv[D.north] == nil)
    end

    local guides_valve_ok = true
    if shared.HAS_UG_VALVE then
      cs.set_stack({ name = shared.VALVE_NAME, count = 1 })
      local held_v = guides.get_held_connector(player)
      local v_specs = held_v and guides.build_dummy_specs(surface, { x = 5.5, y = 3.5 }, held_v, 16, nil, nil, nil) or {}
      cs.clear()
      local dv_open = ctx.specs_for(v_specs, open_gtu.position)
      guides_valve_ok = (dv_open[D.south] == 5) and (dv_open[D.west] == nil)
    end

    local tier_iso_ok = true
    if shared.PACK_ID == "nullius" and prototypes.item["cfh-ug-small-pump-2"] then
      local t3_id = shared.TIERS[3] and shared.TIERS[3].id or nil
      local p2_fc = shared.FLOW_CONTROL_ITEMS["cfh-ug-small-pump-2"]
      local r_p2 = prototypes.recipe["cfh-ug-small-pump-2"]
      local has_ug4_ing = false
      if r_p2 and r_p2.ingredients then
        for _, ing in ipairs(r_p2.ingredients) do
          if ing.name == "nullius-underground-pipe-4" and ing.amount == 2 then
            has_ug4_ing = true
            break
          end
        end
      end
      local tech_n3 = prototypes.technology["nullius-compact-fluid-handling-3"]
      local has_plumb6 = tech_n3 and tech_n3.prerequisites and tech_n3.prerequisites["nullius-plumbing-6"] ~= nil
      tier_iso_ok = (p2_fc ~= nil) and (p2_fc.tier == "n3") and (p2_fc.distance == shared.tier_distance("n3", "utu")) and has_ug4_ing and has_plumb6

      if shared.ISOLATE_PIPE_TIERS and t3_id then
        local gn1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 45.5, 0.5 }, direction = D.north, force = "player" })
        local gn2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 4), position = { 48.5, 0.5 }, direction = D.north, force = "player" })
        local gn3 = surface.create_entity({ name = shared.entity_name(t3_id, "gtu", 4), position = { 51.5, 0.5 }, direction = D.north, force = "player" })
        cs.set_stack({ name = "cfh-ug-small-pump-2", count = 1 })
        local held_p2 = guides.get_held_connector(player)
        local p2_specs = held_p2 and guides.build_dummy_specs(surface, { x = 48.5, y = 0.5 }, held_p2, 16, nil, nil, nil) or {}
        cs.clear()
        local dn1 = ctx.specs_for(p2_specs, gn1.position)
        local dn2 = ctx.specs_for(p2_specs, gn2.position)
        local dn3 = ctx.specs_for(p2_specs, gn3.position)
        tier_iso_ok = tier_iso_ok
          and (dn1[D.south] == math.min(shared.tier_distance(t1_id, "gtu"), p2_fc.distance))
          and (dn2[D.south] == math.min(shared.tier_distance(t2_id, "gtu"), p2_fc.distance))
          and (dn3[D.south] == math.min(shared.tier_distance(t3_id, "gtu"), p2_fc.distance))
      end
    end

    local mid_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 15.5, 3.5 }, direction = D.north, force = "player" })
    local mid_real = core.replace_flow_control_auto(mid_auto, player)
    local mid_split_ok = mid_real and mid_real.valid and (mid_real.name == "cfh-ug-small-pump-1")
      and (mid_real.direction == D.north)
      and (ctx.count_connected_underground(mid_real) == 2)
      and (span_a.get_fluid_segment_id(1) ~= span_b.get_fluid_segment_id(1))

    local gh_p_auto = surface.create_entity({ name = "entity-ghost", inner_name = "cfh-ug-small-pump-1-auto", position = { 55.5, 3.5 }, direction = D.west, force = "player" })
    local gh_p_real = core.replace_flow_control_auto(gh_p_auto, player)
    local fc_replace_ok = gh_p_real and gh_p_real.valid and (gh_p_real.type == "entity-ghost") and (gh_p_real.ghost_name == "cfh-ug-small-pump-1") and (gh_p_real.direction == D.west)
    if shared.HAS_UG_VALVE then
      local gh_v_auto = surface.create_entity({ name = "entity-ghost", inner_name = shared.VALVE_NAME .. "-auto", position = { 58.5, 3.5 }, direction = D.south, force = "player" })
      local gh_v_real = core.replace_flow_control_auto(gh_v_auto, player)
      local real_v_auto = surface.create_entity({ name = shared.VALVE_NAME .. "-auto", position = { 61.5, 3.5 }, direction = D.east, force = "player" })
      local real_v = core.replace_flow_control_auto(real_v_auto, player)
      fc_replace_ok = fc_replace_ok
        and gh_v_real and gh_v_real.valid and (gh_v_real.type == "entity-ghost") and (gh_v_real.ghost_name == shared.VALVE_NAME) and (gh_v_real.direction == D.south)
        and real_v and real_v.valid and (real_v.name == shared.VALVE_NAME) and (real_v.direction == D.east)
    end

    local mix_half = p_reach - 2
    local mix_in = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 70.5, 3.5 + mix_half }, direction = D.north, force = "player" })
    local mix_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 70.5, 3.5 - mix_half }, direction = D.north, force = "player" })
    mix_in.add_fluid(1, { name = FLUID_B, amount = 50 })
    mix_out.add_fluid(1, { name = FLUID_A, amount = 50 })
    inv.clear()
    local mix_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 70.5, 3.5 }, direction = D.north, force = "player" })
    local mix_res = core.replace_flow_control_auto(mix_auto, player)
    local mix_reject_ok = (mix_res == nil)
      and (mix_in.get_fluid_segment_id(1) ~= mix_out.get_fluid_segment_id(1))
      and (surface.find_entity("cfh-ug-small-pump-1", { 70.5, 3.5 }) == nil)
      and (surface.find_entity("cfh-ug-small-pump-1-auto", { 70.5, 3.5 }) == nil)
      and (inv.get_item_count("cfh-ug-small-pump-1") == 1)

    local ok = proto_ok and held_api_ok and guides_p1_ok and guides_valve_ok and tier_iso_ok and mid_split_ok and fc_replace_ok and mix_reject_ok
    return ok, string.format(
      "proto=%s held=%s p1=%s valve=%s iso=%s split=%s repl=%s mix=%s",
      tostring(proto_ok), tostring(held_api_ok), tostring(guides_p1_ok), tostring(guides_valve_ok),
      tostring(tier_iso_ok), tostring(mid_split_ok), tostring(fc_replace_ok), tostring(mix_reject_ok)
    )
  end,
})

table.insert(cases, {
  name = "cv_pump_settings_paste_real_and_ghost",
  description = "Settings paste from CV pump transfers -cv mode and circuit_condition to plain real and ghost pumps",
  run = function(ctx)
    if not script.active_mods["configurable-valves"] then
      return true, "skipped (no configurable-valves)"
    end
    local surface = ctx.surface
    local player = ctx.player

    local cv_src = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local src_cb = cv_src.get_or_create_control_behavior()
    src_cb.circuit_enable_disable = true
    src_cb.circuit_condition = {
      comparator = ">",
      first_signal = { type = "virtual", name = "signal-I" },
      second_signal = { type = "virtual", name = "signal-O" },
    }
    local plain_real = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 2.5, 0.5 }, direction = D.north, force = "player" })
    local plain_gh = surface.create_entity({ name = "entity-ghost", inner_name = "cfh-ug-small-pump-1", position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    local ok_r = core.handle_pump_settings_paste(cv_src, plain_real, player)
    local ok_g = core.handle_pump_settings_paste(cv_src, plain_gh, player)
    local res_r = surface.find_entity("cfh-ug-small-pump-1-cv", { 2.5, 0.5 })
    local res_g = surface.find_entity("entity-ghost", { 4.5, 0.5 })
    local cb_r = res_r and res_r.valid and res_r.get_control_behavior()
    local cb_g = res_g and res_g.valid and res_g.get_control_behavior()
    local ok = ok_r and ok_g
      and res_r and res_r.valid and cb_r and cb_r.circuit_condition and cb_r.circuit_condition.comparator == ">"
      and res_g and res_g.valid and (res_g.ghost_name == "cfh-ug-small-pump-1-cv")
      and cb_g and cb_g.circuit_condition and cb_g.circuit_condition.comparator == ">"
    return ok, string.format("real=%s ghost=%s", tostring(ok_r), tostring(ok_g))
  end,
})

table.insert(cases, {
  name = "hover_connection_lines_for_pumps_and_valves",
  description = "Plain pump/valve skip hover lines (native) while -cv real and ghost pumps render and clear hover lines",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local sprite_ok = (not (helpers and helpers.is_valid_sprite_path))
      or helpers.is_valid_sprite_path("utility/underground_pipe_connection")

    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, -4.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 4.5 }, direction = D.north, force = "player" })
    local hp_real = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local hl_real_cnt = core.sync_hover_lines(player, hp_real)

    local hl_cv_ok = true
    local hl_cv_cnt = 0
    local hl_cv_gh_cnt = 0
    if script.active_mods["configurable-valves"] then
      surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 5.5, -4.5 }, direction = D.north, force = "player" })
      surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 5.5, 4.5 }, direction = D.north, force = "player" })
      local hp_cv = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { 5.5, 0.5 }, direction = D.north, force = "player", raise_built = true })
      core.sync_cv_pump_gauges(hp_cv)
      hl_cv_cnt = core.sync_hover_lines(player, hp_cv)
      local hl_cv_cleared = (core.sync_hover_lines(player, nil) == 0)
        and (not (storage.hover_lines and storage.hover_lines[player.index]))

      surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 8.5, -3.5 }, direction = D.north, force = "player" })
      local hp_cv_gh = surface.create_entity({ name = "entity-ghost", inner_name = "cfh-ug-small-pump-1-cv", position = { 8.5, 0.5 }, direction = D.north, force = "player" })
      hl_cv_gh_cnt = core.sync_hover_lines(player, hp_cv_gh)
      core.clear_hover_lines(player.index)
      hl_cv_ok = (hl_cv_cnt == 7) and hl_cv_cleared and (hl_cv_gh_cnt == 3)
        and (not (storage.hover_lines and storage.hover_lines[player.index]))
    end

    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 10.5, -3.5 }, direction = D.north, force = "player" })
    local hp_gh = surface.create_entity({ name = "entity-ghost", inner_name = "cfh-ug-small-pump-1", position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    local hl_gh_cnt = core.sync_hover_lines(player, hp_gh)

    local hl_valve_ok = true
    if shared.HAS_UG_VALVE then
      surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 15.5, -3.5 }, direction = D.north, force = "player" })
      local hv_real = surface.create_entity({ name = shared.VALVE_NAME, position = { 15.5, 0.5 }, direction = D.north, force = "player" })
      local hl_v_cnt = core.sync_hover_lines(player, hv_real)
      hl_valve_ok = (hl_v_cnt == 0)
    end

    local ok = sprite_ok and (hl_real_cnt == 0) and (hl_gh_cnt == 0) and hl_valve_ok and hl_cv_ok
    return ok, string.format("hover=%s(%d,%d,%d)", tostring(ok), hl_real_cnt, hl_cv_cnt, hl_cv_gh_cnt)
  end,
})

table.insert(cases, {
  name = "ug_pump_upgrade_planner_cv_and_manual_replace",
  description = "Standard upgrade planner marks canonical, cross-tier, and -cv pumps, supports downgrade back, and manual fast-replace preserves pump state",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local has_cv = (script.active_mods["configurable-valves"] ~= nil)
    local p1_cfg = shared.PUMPS[1]
    local p2_cfg = p1_cfg and p1_cfg.next_upgrade and shared.PUMP_MAP[p1_cfg.next_upgrade] or nil

    local up_ok = true
    local down_ok = true
    if p1_cfg and p2_cfg then
      local inv = game.create_inventory(1)
      inv[1].set_stack("upgrade-planner")
      local up = inv[1]

      local targets = {}
      local p1_variants = shared.flow_control_variants(p1_cfg)
      local canon_v = nil
      local non_canon_v = nil
      for _, v in ipairs(p1_variants) do
        if v.is_canonical and not canon_v then
          canon_v = v
        elseif (not v.is_canonical) and not non_canon_v then
          non_canon_v = v
        end
      end

      if canon_v then
        table.insert(targets, {
          from = canon_v.name,
          to = shared.flow_control_variant_name(p2_cfg.name, canon_v.in_cat, canon_v.out_cat, false),
          is_cv = false,
        })
        if has_cv and prototypes.entity[canon_v.cv_name] then
          table.insert(targets, {
            from = canon_v.cv_name,
            to = shared.flow_control_variant_name(p2_cfg.name, canon_v.in_cat, canon_v.out_cat, true),
            is_cv = true,
          })
        end
      end
      if non_canon_v then
        table.insert(targets, {
          from = non_canon_v.name,
          to = shared.flow_control_variant_name(p2_cfg.name, non_canon_v.in_cat, non_canon_v.out_cat, false),
          is_cv = false,
        })
        if has_cv and prototypes.entity[non_canon_v.cv_name] then
          table.insert(targets, {
            from = non_canon_v.cv_name,
            to = shared.flow_control_variant_name(p2_cfg.name, non_canon_v.in_cat, non_canon_v.out_cat, true),
            is_cv = true,
          })
        end
      end

      for i, t in ipairs(targets) do
        local pos = { x = 2.5 + (i - 1) * 4, y = 0.5 }
        local e = surface.create_entity({ name = t.from, position = pos, direction = D.north, force = "player", raise_built = true })
        surface.upgrade_area({ area = { { pos.x - 0.5, pos.y - 0.5 }, { pos.x + 0.5, pos.y + 0.5 } }, force = "player", item = up })
        local marked = e and e.valid and e.to_be_upgraded()
        local tgt = marked and e.get_upgrade_target()
        if not (marked and tgt and tgt.name == t.to) then
          up_ok = false
        else
          local upgraded = e.apply_upgrade()
          if not (upgraded and upgraded.valid and upgraded.name == t.to) then
            down_ok = false
          else
            local ok_d = upgraded.order_upgrade({ force = "player", target = t.from })
            local d_tgt = ok_d and upgraded.to_be_upgraded() and upgraded.get_upgrade_target()
            if not (ok_d and d_tgt and d_tgt.name == t.from) then
              down_ok = false
            end
          end
        end
      end
      inv.destroy()
    end

    local repl_ok = true
    if has_cv and p1_cfg then
      local repl_pos = { x = 40.5, y = 40.5 }
      local comb_pos = { x = 42.5, y = 40.5 }
      local target_p_cfg = p2_cfg or p1_cfg
      local variants = shared.flow_control_variants(p1_cfg)
      local chosen = variants[#variants] or variants[1]
      local src_cv = surface.create_entity({ name = chosen.cv_name, position = repl_pos, direction = D.north, force = "player", raise_built = true })
      local comb = surface.create_entity({ name = "constant-combinator", position = comb_pos, direction = D.north, force = "player" })
      local cb = src_cv and src_cv.valid and src_cv.get_or_create_control_behavior()
      local test_cond = {
        comparator = ">",
        first_signal = { type = "virtual", name = "signal-I" },
        second_signal = { type = "virtual", name = "signal-O" },
      }
      if cb then
        cb.circuit_enable_disable = true
        cb.circuit_condition = test_cond
      end
      if src_cv and src_cv.valid and ctx.FLUID_A then
        src_cv.set_fluid_filter(1, ctx.FLUID_A)
      end
      local red_a = src_cv and src_cv.get_wire_connector(defines.wire_connector_id.circuit_red, true)
      local red_b = comb and comb.get_wire_connector(defines.wire_connector_id.circuit_red, true)
      if red_a and red_b then
        red_a.connect_to(red_b, false, defines.wire_origin.player)
      end
      core.sync_cv_pump_one_way_state(src_cv)

      local fcs = shared.FLOW_CONTROL_SPEC[src_cv.name]
      local snap_replaced = {
        is_ghost = false,
        real_name = src_cv.name,
        kind = fcs.kind,
        is_cv = true,
        in_cat = fcs.in_cat,
        out_cat = fcs.out_cat,
        dir = src_cv.direction,
        pos = { x = repl_pos.x, y = repl_pos.y },
        pump_state = core.snapshot_pump_state(src_cv),
        tick = game.tick,
      }
      src_cv.destroy()
      local p_auto = surface.create_entity({ name = target_p_cfg.name .. "-auto", position = repl_pos, direction = D.north, force = "player" })
      local p_new = core.replace_flow_control_auto(p_auto, player, snap_replaced)

      local exp_name = shared.flow_control_variant_name(target_p_cfg.name, fcs.in_cat, fcs.out_cat, true)
      local new_cb = p_new and p_new.valid and p_new.get_control_behavior()
      ---@cast new_cb LuaPumpControlBehavior?
      local new_cond = new_cb and new_cb.circuit_condition
      local new_flt = p_new and p_new.valid and p_new.get_fluid_filter(1)
      local new_red = p_new and p_new.valid and p_new.get_wire_connector(defines.wire_connector_id.circuit_red, false)
      local tc_in = surface.find_entities_filtered({ name = "valves-tiny-combinator-input", position = repl_pos })
      local tc_out = surface.find_entities_filtered({ name = "valves-tiny-combinator-output", position = repl_pos })
      local red_wired = false
      if new_red and new_red.valid then
        for _, wc in ipairs(new_red.connections or {}) do
          if wc.target and wc.target.valid and wc.target.owner == comb then
            red_wired = true
            break
          end
        end
      end

      repl_ok = (p_new and p_new.valid
        and (p_new.name == exp_name)
        and (new_cb and new_cb.circuit_enable_disable == true)
        and (new_cond and new_cond.comparator == ">" and new_cond.first_signal and new_cond.first_signal.name == "signal-I" and new_cond.second_signal and new_cond.second_signal.name == "signal-O")
        and ((not ctx.FLUID_A) or (new_flt and new_flt.name == ctx.FLUID_A))
        and red_wired
        and (#tc_in == 1) and (#tc_out == 1)) == true
    end

    local ok = up_ok and down_ok and repl_ok
    return ok, string.format("up=%s down=%s repl=%s", tostring(up_ok), tostring(down_ok), tostring(repl_ok))
  end,
})

table.insert(cases, {
  name = "on_configuration_changed_sync_all_overlays_without_cv",
  description = "on_configuration_changed cleanup and sync_all_overlays succeed with or without configurable-valves and regenerate GTU overlays",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id

    local gtu_n = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 2.5, 2.5 }, direction = D.north, force = "player" })
    local gtu_s = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1, D.south), position = { 4.5, 2.5 }, direction = D.south, force = "player" })
    local utu = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 6.5, 2.5 }, direction = D.north, force = "player" })
    local pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 8.5, 2.5 }, direction = D.north, force = "player" })
    local valve = nil
    if shared.HAS_UG_VALVE and shared.VALVES[1] then
      valve = surface.create_entity({ name = shared.VALVES[1].name, position = { 10.5, 2.5 }, direction = D.north, force = "player" })
    end
    local cv_pump = nil
    local has_cv = script.active_mods["configurable-valves"] ~= nil
    if has_cv then
      cv_pump = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { 12.5, 2.5 }, direction = D.north, force = "player", raise_built = true })
    end

    guides.clear_legacy_crossing_renders()
    core.cleanup_orphaned_auto_entities()
    if shared.ISOLATE_PIPE_TIERS then
      core.reconcile_all_flow_controls()
    end
    core.cleanup_legacy_pump_gauges()
    core.sync_all_cv_pump_gauges()
    core.sync_all_overlays()
    core.clear_all_hover_lines()

    local function has_single_valid_overlay(ent)
      local uid = ent and ent.valid and ent.unit_number or nil
      local ov = uid and storage.overlays and storage.overlays[uid] or nil
      return (ov ~= nil and #ov == 1 and ov[1] ~= nil and ov[1].valid) == true
    end

    local cv_state_ok = has_cv or (prototypes.entity["cfh-ug-small-pump-1-cv"] == nil)
    local gtu_n_ok = has_single_valid_overlay(gtu_n)
    local gtu_s_ok = has_single_valid_overlay(gtu_s)
    local ents_ok = (gtu_n and gtu_n.valid and gtu_s and gtu_s.valid and utu and utu.valid and pump and pump.valid
      and ((not shared.HAS_UG_VALVE) or (valve and valve.valid))
      and ((not has_cv) or (cv_pump and cv_pump.valid))) == true

    if gtu_n and gtu_n.valid then core.clear_overlays(gtu_n.unit_number) end
    if gtu_s and gtu_s.valid then core.clear_overlays(gtu_s.unit_number) end

    local ok = cv_state_ok and gtu_n_ok and gtu_s_ok and ents_ok
    return ok, string.format("cv_state=%s gtu_n=%s gtu_s=%s ents=%s has_cv=%s",
      tostring(cv_state_ok), tostring(gtu_n_ok), tostring(gtu_s_ok), tostring(ents_ok), tostring(has_cv))
  end,
})

table.insert(cases, {
  name = "flow_control_replacement_preserves_fluid_temperature",
  description = "Pump CV toggle and flow-control auto replacement preserve fluid temperature",
  run = function(ctx)
    local hot_fluid, hot_temp = nil, nil
    if prototypes.fluid["steam"] and prototypes.fluid["steam"].max_temperature >= 500 then
      hot_fluid, hot_temp = "steam", 500
    else
      for fname, fp in pairs(prototypes.fluid) do
        if fp.max_temperature > fp.default_temperature + 10 then
          hot_fluid = fname
          hot_temp = math.min(fp.max_temperature, fp.default_temperature + 200)
          break
        end
      end
    end
    if not hot_fluid then
      return true, "skipped (no heated fluid)"
    end

    local surface = ctx.surface
    local player = ctx.player

    local auto_ok = true
    local p_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    p_auto.add_fluid(1, { name = hot_fluid, amount = 50, temperature = hot_temp })
    local p_real = core.replace_flow_control_auto(p_auto, player)
    local af = p_real and p_real.valid and p_real.get_fluid(1)
    auto_ok = (af ~= nil and af.name == hot_fluid and af.temperature ~= nil and math.abs(af.temperature - hot_temp) < 0.5) == true

    local cv_ok = true
    if script.active_mods["configurable-valves"] then
      local p = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 4.5, 0.5 }, direction = D.north, force = "player" })
      p.add_fluid(1, { name = hot_fluid, amount = 50, temperature = hot_temp })
      local q = core.toggle_pump_cv_mode(p, player)
      local qf = q and q.valid and q.get_fluid(1)
      cv_ok = (qf ~= nil and qf.name == hot_fluid and qf.temperature ~= nil and math.abs(qf.temperature - hot_temp) < 0.5) == true
    end

    return (auto_ok and cv_ok), string.format("auto=%s cv=%s fluid=%s@%.0f", tostring(auto_ok), tostring(cv_ok), hot_fluid, hot_temp)
  end,
})

return {
  name = "flow_control_pumps_and_valves",
  description = "Underground valve & small pump behavior, CV cycling/gauges/paste, proxies, and hover lines",
  cases = cases,
}
