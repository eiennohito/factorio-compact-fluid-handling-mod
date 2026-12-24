-- Prototype metadata, tier reach boundaries, capacity, menu ordering, and subgroup/filter isolation.

local compat = require("compat.init")
local shared = require("shared")

local D = defines.direction
---@type CFH.TestCase[]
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
    if shared.PACK_ID == "nullius" then
      reach_ok = reach_ok
        and (shared.tier_distance("n1", "gtu") == 18) and (shared.tier_distance("n1", "utu") == 18)
        and (shared.tier_distance("n2", "gtu") == 24) and (shared.tier_distance("n2", "utu") == 24)
        and (shared.tier_distance("n3", "gtu") == 30) and (shared.tier_distance("n3", "utu") == 30)
        and (shared.PUMP_NAMES["cfh-ug-small-pump-2"].distance == 30)
    elseif shared.PACK_ID == "vanilla" then
      reach_ok = reach_ok
        and (shared.tier_distance("t1", "gtu") == 13) and (shared.tier_distance("t1", "utu") == 13)
        and (shared.tier_distance("t2", "gtu") == 25) and (shared.tier_distance("t2", "utu") == 25)
    elseif shared.PACK_ID == "krastorio2" then
      reach_ok = reach_ok
        and (shared.tier_distance("k1", "gtu") == 22) and (shared.tier_distance("k1", "utu") == 22)
        and (shared.tier_distance("k2", "gtu") == 34) and (shared.tier_distance("k2", "utu") == 34)
        and (shared.PUMP_NAMES["cfh-ug-small-pump-2"] ~= nil)
    elseif shared.PACK_ID == "bobs_angels" then
      reach_ok = reach_ok
        and (shared.tier_distance("b2", "gtu") > shared.tier_distance("b1", "gtu"))
        and (shared.tier_distance("b3", "gtu") > shared.tier_distance("b2", "gtu"))
        and (shared.PUMP_NAMES["cfh-ug-small-pump-4"] ~= nil)
    elseif shared.PACK_ID == "pyanodons" then
      reach_ok = reach_ok
        and (shared.tier_distance("p1", "gtu") == 13)
        and (shared.tier_distance("p2", "gtu") == 36)
        and ((not shared.TIER_MAP["p3"]) or (shared.tier_distance("p3", "gtu") == 52))
    elseif shared.PACK_ID == "space_exploration" then
      reach_ok = reach_ok
        and (shared.tier_distance("sp", "gtu") == 10)
        and (shared.tier_distance("s2", "gtu") > shared.tier_distance("s1", "gtu"))
    elseif shared.PACK_ID == "ultracube" then
      reach_ok = reach_ok
        and (shared.tier_distance("u1", "gtu") == 13)
        and (shared.tier_distance("u2", "gtu") == 25)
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

    local pack_ok = true
    if shared.PACK_ID == "nullius" then
      local r1 = game.forces.player.recipes[shared.user_item_name("n1", "gtu")]
      local r1_p = prototypes.recipe[shared.user_item_name("n1", "gtu")]
      local i1_p = prototypes.item[shared.user_item_name("n1", "gtu")]
      local t_n1 = game.forces.player.technologies["nullius-compact-fluid-handling-1"]
      local t_p2 = game.forces.player.technologies["nullius-pumping-2"]
      local p2 = prototypes.entity["cfh-ug-small-pump-2"]
      local pipe_src = prototypes.entity["nullius-underground-pipe-2"]
      local cfh_n1 = prototypes.entity["cfh-n1-gtu-m1"]
      pack_ok = (r1 ~= nil) and (r1_p ~= nil and not r1_p.hidden)
        and (i1_p ~= nil and not i1_p.hidden)
        and (t_n1 ~= nil) and (t_p2 ~= nil) and (p2 ~= nil)
        and (pipe_src.fluidbox_prototypes[1].get_volume() == cfh_n1.fluidbox_prototypes[1].get_volume())
        and (pipe_src.get_max_health() == cfh_n1.get_max_health())
      if script.active_mods["reskins-nullius"] then
        pack_ok = pack_ok and (i1_p ~= nil) and (prototypes.item["cfh-n2-gtu"] ~= nil) and (prototypes.item["cfh-n3-gtu"] ~= nil)
      end
    end

    local ref_pipe_item = prototypes.item[t1.regular_pipe_item]
    local gtu_item_p = prototypes.item[shared.user_item_name(t1_id, "gtu")]
    local utu_item_p = prototypes.item[shared.user_item_name(t1_id, "utu")]
    local stack_ok = ref_pipe_item and gtu_item_p and utu_item_p
      and (gtu_item_p.stack_size == ref_pipe_item.stack_size)
      and (utu_item_p.stack_size == ref_pipe_item.stack_size)

    local sa_ok = true
    if script.active_mods["space-age"] then
      local g_m1 = prototypes.entity[shared.entity_name(t1_id, "gtu", 1)]
      local g_m15 = prototypes.entity[shared.entity_name(t1_id, "gtu", 15)]
      local v_p = shared.HAS_UG_VALVE and prototypes.entity[shared.VALVE_NAME] or nil
      local p_p = prototypes.entity[shared.PUMPS[1].name]
      sa_ok = (g_m1 and g_m1.heating_energy > 0)
        and (g_m15 and g_m15.heating_energy > g_m1.heating_energy)
        and ((not v_p) or (v_p.heating_energy > 0))
        and (p_p and p_p.heating_energy > 0)
    end

    local ok = reach_ok and boundary_ok and pack_ok and stack_ok and sa_ok
    return ok, string.format(
      "reach=(%d,%d) boundary=%s pack=%s(%s) stack=(%d==%d) sa=%s",
      gtu_d, utu_d, tostring(boundary_ok), tostring(shared.PACK_ID), tostring(pack_ok),
      gtu_item_p and gtu_item_p.stack_size or -1, ref_pipe_item and ref_pipe_item.stack_size or -1,
      tostring(sa_ok)
    )
  end,
})

table.insert(cases, {
  name = "vanilla_t2_fluid_capacity",
  description = "Vanilla Tier 2 connectors have 150 fluid volume capacity",
  run = function(ctx)
    local t2_id = ctx.t2_id
    if shared.PACK_ID ~= "vanilla" then
      return true, "skipped (non-vanilla pack: " .. tostring(shared.PACK_ID) .. ")"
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

    local order_diag = ""
    local function strictly_ordered(proto_tbl, names)
      for i = 1, #names - 1 do
        local a = proto_tbl[names[i]]
        local b = proto_tbl[names[i + 1]]
        if not (a and b and a.subgroup.name == b.subgroup.name and a.order < b.order) then
          order_diag = string.format(" %s(%s,%s)>=%s(%s,%s)",
            names[i], a and a.subgroup.name or "nil", a and a.order or "nil",
            names[i + 1], b and b.subgroup.name or "nil", b and b.order or "nil")
          return false
        end
      end
      return true
    end

    local order_ok
    if shared.PACK_ID == "nullius" then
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
    elseif shared.PACK_ID == "vanilla" then
      local item_seq = { "pipe", "pipe-to-ground", "cfh-t1-utu", "cfh-t1-gtu", "cfh-t2-utu", "cfh-t2-gtu", "pump" }
      local ent_seq = { "pipe", "pipe-to-ground", "cfh-t1-utu-auto", "cfh-t1-gtu-auto", "cfh-t2-utu-auto", "cfh-t2-gtu-auto", "pump" }
      for _, vcfg in ipairs(shared.VALVES) do
        table.insert(item_seq, vcfg.name)
        table.insert(ent_seq, vcfg.name)
      end
      table.insert(item_seq, "cfh-ug-small-pump-1")
      table.insert(ent_seq, "cfh-ug-small-pump-1")
      order_ok = strictly_ordered(prototypes.item, item_seq)
        and strictly_ordered(prototypes.entity, ent_seq)
    elseif shared.PACK_ID == "krastorio2" then
      local item_seq = { "pipe", "pipe-to-ground", "cfh-k1-utu", "cfh-k1-gtu", "cfh-k2-utu", "cfh-k2-gtu", "pump" }
      for _, vcfg in ipairs(shared.VALVES) do
        table.insert(item_seq, vcfg.name)
      end
      table.insert(item_seq, "cfh-ug-small-pump-1")
      table.insert(item_seq, "cfh-ug-small-pump-2")
      order_ok = strictly_ordered(prototypes.item, item_seq)
    elseif shared.PACK_ID == "bobs_angels" then
      order_ok = strictly_ordered(prototypes.item, {
          "pipe-to-ground", "cfh-b1-utu", "cfh-b1-gtu", "cfh-b2-utu", "cfh-b2-gtu", "cfh-b3-utu", "cfh-b3-gtu",
        })
    elseif shared.PACK_ID == "pyanodons" then
      order_ok = strictly_ordered(prototypes.item, {
          "pipe", "pipe-to-ground", "cfh-p1-utu", "cfh-p1-gtu",
        })
        and strictly_ordered(prototypes.item, {
          "niobium-pipe-to-ground", "cfh-p2-utu", "cfh-p2-gtu",
        })
    elseif shared.PACK_ID == "space_exploration" then
      order_ok = strictly_ordered(prototypes.item, {
          "pipe", "pipe-to-ground", "cfh-s1-utu", "cfh-s1-gtu",
        })
        and strictly_ordered(prototypes.item, {
          "se-space-pipe", "se-space-pipe-to-ground", "cfh-sp-utu", "cfh-sp-gtu",
        })
    elseif shared.PACK_ID == "ultracube" then
      local item_seq = { "pipe", "pipe-to-ground", "cfh-u1-utu", "cfh-u1-gtu", "cfh-u2-utu", "cfh-u2-gtu", "pump" }
      for _, vcfg in ipairs(shared.VALVES) do
        table.insert(item_seq, vcfg.name)
      end
      table.insert(item_seq, "cfh-ug-small-pump-1")
      order_ok = strictly_ordered(prototypes.item, item_seq)
    else
      order_ok = true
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
          local hidden_subs = shared.PACK_CONFIG.defaults.hidden_item_subgroups
          local ci_ok = ci and (ci.group.name == "other") and (hidden_subs[ci.subgroup.name] == true)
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
    local shared_gd = prototypes.entity[shared.guide_ray_name(nil, 1)]
    if not (shared_gd and shared_gd.subgroup.name == "other") then sub_ok = false end

    for _, spec in pairs(shared.FLOW_CONTROL_ITEMS) do
      local ae = prototypes.entity[spec.auto]
      if not (ae and ae.subgroup.name == "other") then sub_ok = false end
      assert_not_upgradable(spec.auto)
    end
    local ptg_real_name = ctx.t1.source_pipe
    local ptg_auto_name = shared.ptg_auto_name(ptg_real_name)
    local ptg_auto_proto = prototypes.entity[ptg_auto_name]
    if not (ptg_auto_proto and ptg_auto_proto.subgroup.name == "other"
      and ptg_auto_proto.factoriopedia_alternative == prototypes.entity[ptg_real_name]) then
      sub_ok = false
    end
    assert_not_upgradable(ptg_auto_name)
    for _, pcfg in ipairs(shared.PUMPS) do
      for _, v in ipairs(shared.flow_control_variants(pcfg)) do
        local vp = prototypes.entity[v.name]
        if not (vp and (not vp.hidden) and (not vp.has_flag("not-upgradable"))) then
          up_ok = false
        end
        if pcfg.next_upgrade then
          local exp_next = shared.flow_control_variant_name(pcfg.next_upgrade, v.in_cat, v.out_cat, false)
          if not (vp and vp.next_upgrade and vp.next_upgrade.name == exp_next) then
            up_ok = false
          end
        end
        if not v.is_canonical then
          if not (vp and vp.subgroup.name == "other"
            and vp.factoriopedia_alternative == prototypes.entity[pcfg.name]) then
            sub_ok = false
          end
        end
        local cvp = prototypes.entity[v.cv_name]
        if cvp then
          if cvp.subgroup.name ~= "other" then sub_ok = false end
          if cvp.hidden or cvp.has_flag("not-upgradable") then up_ok = false end
          if pcfg.next_upgrade then
            local exp_cv_next = shared.flow_control_variant_name(pcfg.next_upgrade, v.in_cat, v.out_cat, true)
            if not (cvp.next_upgrade and cvp.next_upgrade.name == exp_cv_next) then
              up_ok = false
            end
          end
        end
        if v.gauge_base then
          for _, sfx in ipairs({ "-input", "-output" }) do
            local gname = v.gauge_base .. sfx
            local gp = prototypes.entity[gname]
            if gp then
              if gp.subgroup.name ~= "other" then sub_ok = false end
              if gp.next_upgrade ~= nil or (gp.fast_replaceable_group ~= nil and gp.fast_replaceable_group ~= gname) then
                up_ok = false
              end
              assert_not_upgradable(gname)
            end
          end
        end
      end
    end
    for _, vcfg in ipairs(shared.VALVES) do
      for _, v in ipairs(shared.flow_control_variants(vcfg)) do
        if not v.is_canonical then
          local vp = prototypes.entity[v.name]
          if not (vp and vp.subgroup.name == "other"
            and vp.factoriopedia_alternative == prototypes.entity[vcfg.name]) then
            sub_ok = false
          end
          assert_not_upgradable(v.name)
        end
      end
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
      "order=%s%s sub=%s up=%s name=%s decon_conn=%s decon_cv=%s",
      tostring(order_ok), order_diag, tostring(sub_ok), tostring(up_ok), tostring(name_ok),
      tostring(decon_conn_ok), tostring(decon_cv_ok)
    )
  end,
})

table.insert(cases, {
  name = "pack_registry_and_compat_invariants",
  description = "Verifies compat registry metadata, active pack selection, and normalized config/prototype invariants",
  run = function(_ctx)
    local reg = compat.get_registry()
    local seen_ids = {}
    local reg_ok = (type(reg) == "table") and (#reg >= 7)
    for _, pack in ipairs(reg) do
      if type(pack) ~= "table"
        or type(pack.id) ~= "string" or pack.id == ""
        or seen_ids[pack.id]
        or type(pack.priority) ~= "number"
        or type(pack.matches) ~= "function"
        or type(pack.features) ~= "table"
        or type(pack.build) ~= "function" then
        reg_ok = false
        break
      end
      seen_ids[pack.id] = true
    end

    local expected_pack = compat.select_pack(compat.detect_env()).id
    local active_ok = (shared.IS_NULLIUS == nil)
      and (shared.PACK ~= nil)
      and (shared.PACK_ID == expected_pack)
      and (type(shared.PACK_CONFIG) == "table")
      and (#shared.TIERS >= 1)

    local tiers_ok = true
    for _, tier in ipairs(shared.TIERS) do
      if shared.TIER_MAP[tier.id] ~= tier then tiers_ok = false end
      if tier.next_tier ~= nil and not shared.TIER_MAP[tier.next_tier] then tiers_ok = false end
      local g_proto = prototypes.entity[shared.entity_name(tier.id, "gtu", 0)]
      local u_proto = prototypes.entity[shared.entity_name(tier.id, "utu", 0)]
      if not (g_proto and u_proto) then tiers_ok = false end
    end

    local fc_ok = true
    for _, pcfg in ipairs(shared.PUMPS) do
      local pspec = shared.PUMP_NAMES[pcfg.name]
      local cv_name = shared.PUMP_TO_CV[pcfg.name]
      local fc_spec = shared.FLOW_CONTROL_ITEMS[pcfg.name]
      if not (pspec and pspec.id == pcfg.id and pspec.tier == pcfg.tier_id
        and cv_name and shared.CV_TO_PUMP[cv_name] == pcfg.name
        and shared.CV_PUMP_GAUGE_BASE[cv_name] == pcfg.gauge_base
        and fc_spec and shared.FLOW_CONTROL_AUTO_TO_REAL[fc_spec.auto] == fc_spec
        and prototypes.entity[pcfg.name] and prototypes.item[pcfg.name]) then
        fc_ok = false
      end
    end
    for _, vcfg in ipairs(shared.VALVES) do
      local vspec = shared.FLOW_CONTROL_ITEMS[vcfg.name]
      if not (vspec and shared.FLOW_CONTROL_AUTO_TO_REAL[vspec.auto] == vspec
        and prototypes.entity[vcfg.name] and prototypes.item[vcfg.name]) then
        fc_ok = false
      end
    end

    local ok = reg_ok and active_ok and tiers_ok and fc_ok
    return ok, string.format(
      "reg=%s active=%s(%s) tiers=%s fc=%s",
      tostring(reg_ok), tostring(active_ok), tostring(shared.PACK_ID), tostring(tiers_ok), tostring(fc_ok)
    )
  end,
})

return {
  name = "prototypes_and_menu_ordering",
  description = "Prototype properties, reach boundaries, capacity, menu ordering, and filter isolation",
  cases = cases,
}
