-- Prototype metadata, tier reach boundaries, capacity, menu ordering, and subgroup/filter isolation.

local shared = require("shared")

local D = defines.direction
local cases = {}

table.insert(cases, {
  name = "ghost_placeable_by_scaled_counts",
  description = "Ghost prototypes report scaled items_to_place_this counts for 3-port and 4-port variants",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id

    local g1 = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 15), position = { 0.5, 0.5 }, force = "player" })
    local g2 = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "utu", 11), position = { 2.5, 0.5 }, force = "player" })
    local p1 = g1.ghost_prototype.items_to_place_this[1]
    local p2 = g2.ghost_prototype.items_to_place_this[1]

    local ok = p1 and p1.name == shared.user_item_name(t1_id, "gtu") and p1.count == 3
      and p2 and p2.name == shared.user_item_name(t1_id, "utu") and p2.count == 2
    return ok, string.format("gtu_m15_cnt=%s utu_m11_cnt=%s", tostring(p1 and p1.count), tostring(p2 and p2.count))
  end,
})

table.insert(cases, {
  name = "unified_tier_reach_and_stack_sizes",
  description = "Unified reach formulas, exact D vs D+1 underground boundaries, Nullius prototypes, and stack sizes",
  run = function(ctx)
    local surface = ctx.surface
    local t1 = ctx.t1
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A

    local gtu_d = shared.tier_distance(t1_id, "gtu")
    local utu_d = shared.tier_distance(t1_id, "utu")
    local reach_ok = (gtu_d == utu_d)
      and ((not shared.HAS_UG_VALVE) or (shared.VALVE_DISTANCE == gtu_d))
      and (shared.PUMP_NAMES["cfh-ug-small-pump-1"].distance == gtu_d)
    if shared.IS_NULLIUS then
      reach_ok = reach_ok
        and (shared.tier_distance("n1", "gtu") == 18) and (shared.tier_distance("n1", "utu") == 18)
        and (shared.tier_distance("n2", "gtu") == 24) and (shared.tier_distance("n2", "utu") == 24)
        and (shared.tier_distance("n3", "gtu") == 30) and (shared.tier_distance("n3", "utu") == 30)
        and (shared.PUMP_NAMES["cfh-ug-small-pump-2"].distance == 30)
    else
      reach_ok = reach_ok
        and (shared.tier_distance("t1", "gtu") == 13) and (shared.tier_distance("t1", "utu") == 13)
        and (shared.tier_distance("t2", "gtu") == 25) and (shared.tier_distance("t2", "utu") == 25)
    end

    local u1 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local u2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 0.5 + utu_d, 0.5 }, direction = D.north, force = "player" })
    local u3_too_far = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 0.5 + utu_d + 1, 2.5 }, direction = D.north, force = "player" })
    local u0_base = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 2), position = { 0.5, 2.5 }, direction = D.north, force = "player" })
    u1.add_fluid(1, { name = FLUID_A, amount = 50 })

    local g1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 4.5 }, direction = D.north, force = "player" })
    local g2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 0.5 + gtu_d, 4.5 }, direction = D.north, force = "player" })
    local g3_too_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 0.5 + gtu_d + 1, 6.5 }, direction = D.north, force = "player" })
    local g0_base = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 6.5 }, direction = D.north, force = "player" })
    g1.add_fluid(1, { name = FLUID_A, amount = 50 })

    local boundary_ok = (u1.get_fluid_segment_id(1) == u2.get_fluid_segment_id(1))
      and (u0_base.get_fluid_segment_id(1) ~= u3_too_far.get_fluid_segment_id(1))
      and (g1.get_fluid_segment_id(1) == g2.get_fluid_segment_id(1))
      and (g0_base.get_fluid_segment_id(1) ~= g3_too_far.get_fluid_segment_id(1))

    local nullius_ok = true
    if shared.IS_NULLIUS then
      local r1 = game.forces.player.recipes[shared.user_item_name("n1", "gtu")]
      local r1_p = prototypes.recipe[shared.user_item_name("n1", "gtu")]
      local i1_p = prototypes.item[shared.user_item_name("n1", "gtu")]
      local t_n1 = game.forces.player.technologies["nullius-compact-fluid-handling-1"]
      local t_p2 = game.forces.player.technologies["nullius-pumping-2"]
      local p2 = prototypes.entity["cfh-ug-small-pump-2"]
      local pipe_src = prototypes.entity["nullius-underground-pipe-2"]
      local cfh_n1 = prototypes.entity["cfh-n1-gtu-m1"]
      nullius_ok = (r1 ~= nil) and (r1_p ~= nil and not r1_p.hidden)
        and (i1_p ~= nil and not i1_p.hidden)
        and (t_n1 ~= nil) and (t_p2 ~= nil) and (p2 ~= nil)
        and (pipe_src.fluidbox_prototypes[1].get_volume() == cfh_n1.fluidbox_prototypes[1].get_volume())
        and (pipe_src.get_max_health() == cfh_n1.get_max_health())
      if script.active_mods["reskins-nullius"] then
        nullius_ok = nullius_ok and (i1_p ~= nil) and (prototypes.item["cfh-n2-gtu"] ~= nil) and (prototypes.item["cfh-n3-gtu"] ~= nil)
      end
    end

    local ref_pipe_item = prototypes.item[t1.regular_pipe_item]
    local gtu_item_p = prototypes.item[shared.user_item_name(t1_id, "gtu")]
    local utu_item_p = prototypes.item[shared.user_item_name(t1_id, "utu")]
    local stack_ok = ref_pipe_item and gtu_item_p and utu_item_p
      and (gtu_item_p.stack_size == ref_pipe_item.stack_size)
      and (utu_item_p.stack_size == ref_pipe_item.stack_size)

    local ok = reach_ok and boundary_ok and nullius_ok and stack_ok
    return ok, string.format(
      "reach=(%d,%d) boundary=%s nullius=%s stack=(%d==%d)",
      gtu_d, utu_d, tostring(boundary_ok), tostring(nullius_ok),
      gtu_item_p and gtu_item_p.stack_size or -1, ref_pipe_item and ref_pipe_item.stack_size or -1
    )
  end,
})

table.insert(cases, {
  name = "vanilla_t2_fluid_capacity",
  description = "Vanilla Tier 2 connectors have 150 fluid volume capacity",
  run = function(ctx)
    local t2_id = ctx.t2_id
    if shared.IS_NULLIUS then
      return true, "skipped in Nullius"
    end
    local p_gtu2 = prototypes.entity[shared.entity_name(t2_id, "gtu", 0)]
    local p_utu2 = prototypes.entity[shared.entity_name(t2_id, "utu", 0)]
    local v_gtu2 = p_gtu2 and p_gtu2.fluidbox_prototypes[1] and p_gtu2.fluidbox_prototypes[1].get_volume() or 0
    local v_utu2 = p_utu2 and p_utu2.fluidbox_prototypes[1] and p_utu2.fluidbox_prototypes[1].get_volume() or 0
    local ok = (v_gtu2 == 150) and (v_utu2 == 150)
    return ok, string.format("gtu2=%s utu2=%s", tostring(v_gtu2), tostring(v_utu2))
  end,
})

table.insert(cases, {
  name = "menu_ordering_subgroups_upgrade_and_decon_filters",
  description = "Build/select menu order, 'other' subgroup hiding, upgrade planner exclusion, and deconstruction filter matching",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id

    local function strictly_ordered(proto_tbl, names)
      for i = 1, #names - 1 do
        local a = proto_tbl[names[i]]
        local b = proto_tbl[names[i + 1]]
        if not (a and b and a.subgroup.name == b.subgroup.name and a.order < b.order) then
          return false
        end
      end
      return true
    end

    local order_ok
    if shared.IS_NULLIUS then
      order_ok = strictly_ordered(prototypes.item, {
          "nullius-pipe-2", "nullius-underground-pipe-2", "cfh-n1-utu", "cfh-n1-gtu",
          "nullius-pipe-3", "nullius-underground-pipe-3", "cfh-n2-utu", "cfh-n2-gtu",
          "nullius-pipe-4", "nullius-underground-pipe-4", "cfh-n3-utu", "cfh-n3-gtu",
        })
        and strictly_ordered(prototypes.entity, {
          "nullius-pipe-2", "nullius-underground-pipe-2", "cfh-n1-utu-auto", "cfh-n1-gtu-auto",
          "nullius-pipe-3", "nullius-underground-pipe-3", "cfh-n2-utu-auto", "cfh-n2-gtu-auto",
          "nullius-pipe-4", "nullius-underground-pipe-4", "cfh-n3-utu-auto", "cfh-n3-gtu-auto",
        })
        and strictly_ordered(prototypes.item, {
          "nullius-small-pump-2", "cfh-ug-small-pump-1", "cfh-ug-small-pump-2", "nullius-barrel-pump-1",
        })
        and strictly_ordered(prototypes.entity, {
          "nullius-small-pump-2", "cfh-ug-small-pump-1", "cfh-ug-small-pump-2", "nullius-barrel-pump-1",
        })
    else
      order_ok = strictly_ordered(prototypes.item, {
          "pipe", "pipe-to-ground", "cfh-t1-utu", "cfh-t1-gtu", "cfh-t2-utu", "cfh-t2-gtu",
          "pump", shared.VALVE_NAME, "cfh-ug-small-pump-1",
        })
        and strictly_ordered(prototypes.entity, {
          "pipe", "pipe-to-ground", "cfh-t1-utu-auto", "cfh-t1-gtu-auto", "cfh-t2-utu-auto", "cfh-t2-gtu-auto",
          "pump", shared.VALVE_NAME, "cfh-ug-small-pump-1",
        })
    end

    local sub_ok = true
    local up_ok = true
    local inv = game.create_inventory(2)
    inv[1].set_stack("upgrade-planner")
    inv[2].set_stack("deconstruction-planner")
    local up = inv[1]
    local dp = inv[2]

    local function assert_not_upgradable(ename)
      local f = pcall(function() up.set_mapper(1, "from", { type = "entity", name = ename }) end)
      local t = pcall(function() up.set_mapper(1, "to", { type = "entity", name = ename }) end)
      if f or t then
        up_ok = false
      end
    end

    for _, tier in ipairs(shared.TIERS) do
      for _, kind in ipairs({ "gtu", "utu" }) do
        local aname = shared.auto_name(tier.id, kind)
        assert_not_upgradable(aname)
        local ap = prototypes.entity[aname]
        if not (ap and ap.subgroup.name ~= "other") then sub_ok = false end
        for m = 0, 15 do
          local re = prototypes.entity[shared.entity_name(tier.id, kind, m)]
          local pe = prototypes.entity[shared.preview_name(tier.id, kind, m)]
          local ci = prototypes.item[shared.cursor_item_name(tier.id, kind, m)]
          local ci_ok = ci and (ci.group.name == "other")
            and (ci.subgroup.name == "other" or (shared.IS_NULLIUS and ci.subgroup.name == "hidden"))
          if not (re and re.subgroup.name == "other" and pe and pe.subgroup.name == "other" and ci_ok) then
            sub_ok = false
          end
          assert_not_upgradable(shared.preview_name(tier.id, kind, m))
          if kind == "gtu" and shared.is_chiral_gtu_mask(m) then
            local bname = shared.bp_entity_name(tier.id, m)
            local bpe = prototypes.entity[bname]
            if not (bpe and bpe.subgroup.name == "other") then sub_ok = false end
            assert_not_upgradable(bname)
          end
        end
      end
      local gd = prototypes.entity[shared.guide_ray_name(tier.id, 1)]
      if not (gd and gd.subgroup.name == "other") then sub_ok = false end
    end

    for fc_item, spec in pairs(shared.FLOW_CONTROL_ITEMS) do
      local ae = prototypes.entity[spec.auto]
      if not (ae and ae.subgroup.name == "other") then sub_ok = false end
      assert_not_upgradable(spec.auto)
      local cv_name = shared.PUMP_TO_CV[fc_item]
      if cv_name and prototypes.entity[cv_name] then
        if prototypes.entity[cv_name].subgroup.name ~= "other" then sub_ok = false end
        assert_not_upgradable(cv_name)
      end
    end
    for _, gn in ipairs({ "cfh-ug-pump-gauge-1-input", "cfh-ug-pump-gauge-1-output" }) do
      local gp = prototypes.entity[gn]
      if gp and gp.subgroup.name ~= "other" then sub_ok = false end
    end

    local gm7_loc = prototypes.entity[shared.entity_name(t1_id, "gtu", 7)].localised_name
    local um11_loc = prototypes.entity[shared.entity_name(t1_id, "utu", 11)].localised_name
    local name_ok = type(gm7_loc) == "table" and gm7_loc[1] == "entity-name.cfh-variant"
      and type(um11_loc) == "table" and um11_loc[1] == "entity-name.cfh-variant"

    local dg = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 5.5, 0.5 }, direction = D.north, force = "player" })
    local du = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 11), position = { 7.5, 0.5 }, direction = D.north, force = "player" })
    dp.entity_filter_mode = defines.deconstruction_item.entity_filter_mode.whitelist
    dp.set_entity_filter(1, shared.auto_name(t1_id, "gtu"))
    surface.deconstruct_area({ area = { { 4, -1 }, { 9, 2 } }, force = "player", item = dp })
    local decon_conn_ok = dg.valid and dg.to_be_deconstructed() and du.valid and (not du.to_be_deconstructed())

    local decon_cv_ok = true
    if script.active_mods["configurable-valves"] then
      local dcv = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { 10.5, 0.5 }, direction = D.north, force = "player", raise_built = true })
      dp.set_entity_filter(1, "cfh-ug-small-pump-1")
      surface.deconstruct_area({ area = { { 9, -1 }, { 12, 2 } }, force = "player", item = dp })
      decon_cv_ok = dcv and dcv.valid and dcv.to_be_deconstructed()
    end
    inv.destroy()

    local ok = order_ok and sub_ok and up_ok and name_ok and decon_conn_ok and decon_cv_ok
    return ok, string.format(
      "order=%s sub=%s up=%s name=%s decon_conn=%s decon_cv=%s",
      tostring(order_ok), tostring(sub_ok), tostring(up_ok), tostring(name_ok),
      tostring(decon_conn_ok), tostring(decon_cv_ok)
    )
  end,
})

return {
  name = "prototypes_and_menu_ordering",
  description = "Prototype properties, reach boundaries, capacity, menu ordering, and filter isolation",
  cases = cases,
}
