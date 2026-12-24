-- Placement guide rays, dummy reuse/caching, A/K-L-M/X shadowing, Voronoi clipping, and Guide Truth Contract.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "guide_prototypes_overlays_and_dummy_lifecycle",
  description = "Guide category prototypes, hide_connection_info, icon scale, overlay sync/cleanup, and dummy spawn/clear lifecycle",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1 = ctx.t1
    local t1_id = ctx.t1_id

    local function proto_has_guide_cat(proto_name)
      local p = prototypes.entity[proto_name]
      if not p or not p.fluidbox_prototypes then return false end
      for _, fbp in ipairs(p.fluidbox_prototypes) do
        if fbp.pipe_connections then
          for _, pc in ipairs(fbp.pipe_connections) do
            if pc.connection_type == "underground" and pc.connection_category then
              for _, cat in ipairs(pc.connection_category) do
                if cat:match("^cfh%-guide") then return true end
              end
            end
          end
        end
      end
      return false
    end

    local function proto_hide_info_ok(proto_name, expect_normal_visible)
      local p = prototypes.entity[proto_name]
      if not p or not p.fluidbox_prototypes then return false end
      for _, fbp in ipairs(p.fluidbox_prototypes) do
        if fbp.pipe_connections then
          for _, pc in ipairs(fbp.pipe_connections) do
            if pc.connection_type == "underground" and not pc.hide_connection_info then
              return false
            end
            if expect_normal_visible and pc.connection_type == "normal" and pc.hide_connection_info then
              return false
            end
          end
        end
      end
      return true
    end

    local function proto_icon_spec_ok(proto_name)
      local p = prototypes.entity[proto_name]
      if not p or not p.icon_draw_specification then return false end
      local spec = p.icon_draw_specification
      local sy = spec.shift and (spec.shift.y or spec.shift[2]) or 0
      local info = shared.parse_entity_name(proto_name)
      local exp_sy = 10.5 / 64
      if info and info.kind == "gtu" then
        exp_sy = info.is_down_shift and (13.5 / 64) or (6.5 / 64)
      end
      return spec.scale ~= nil and math.abs(spec.scale - 0.28) < 0.01
        and math.abs(sy - exp_sy) < 0.005
    end

    local ray_1_name = shared.guide_ray_name(t1_id, 1)
    local ray_max_name = shared.guide_ray_name(t1_id, shared.tier_distance(t1_id, "utu"))
    local proto_cat_ok = proto_has_guide_cat(shared.auto_name(t1_id, "gtu"))
      and proto_has_guide_cat(shared.auto_name(t1_id, "utu"))
      and proto_has_guide_cat(shared.preview_name(t1_id, "gtu", 3))
      and proto_has_guide_cat(ray_1_name)
      and proto_has_guide_cat(ray_max_name)
      and proto_hide_info_ok(ray_1_name, false)
      and proto_hide_info_ok(ray_max_name, false)
      and proto_hide_info_ok(shared.entity_name(t1_id, "gtu", 3), true)
      and proto_hide_info_ok(shared.entity_name(t1_id, "utu", 3), false)
      and proto_icon_spec_ok(shared.auto_name(t1_id, "gtu"))
      and proto_icon_spec_ok(shared.entity_name(t1_id, "gtu", 3))
      and proto_icon_spec_ok(shared.entity_name(t1_id, "gtu", 3, D.south))
      and proto_icon_spec_ok(shared.entity_name(t1_id, "utu", 3))
      and proto_icon_spec_ok("cfh-ug-small-pump-1")
    for _, vcfg in ipairs(shared.VALVES) do
      proto_cat_ok = proto_cat_ok and proto_icon_spec_ok(vcfg.name)
    end

    local ov_ent = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 1.5, 0.5 }, direction = D.south, force = "player" })
    core.sync_overlays(ov_ent)
    local ov_uid = ov_ent and ov_ent.valid and ov_ent.unit_number or nil
    local ov_list = ov_uid and storage.overlays and storage.overlays[ov_uid] or nil
    local ov_ok = (ov_list ~= nil and #ov_list == 1 and ov_list[1] and ov_list[1].valid)
    if ov_ent and ov_ent.valid then
      core.clear_overlays(ov_uid)
      ov_ent.destroy()
    end
    ov_ok = ov_ok and ((not ov_uid) or (not storage.overlays) or (storage.overlays[ov_uid] == nil))
    proto_cat_ok = proto_cat_ok and ov_ok

    local vg = surface.create_entity({ name = t1.source_pipe, position = { 0.5, -4.5 }, direction = D.north, force = "player" })
    local vb = surface.create_entity({ name = "pipe-to-ground", position = { -2.5, -4.5 }, direction = D.north, force = "player" })
    local vc = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 3.5, 0.5 }, direction = D.north, force = "player" })

    player.position = { x = 0.5, y = 0.5 }
    player.cursor_ghost = shared.user_item_name(t1_id, "gtu")
    guides.refresh_for_player(player)

    local spawned_cnt = #(storage.guides[player.index] and storage.guides[player.index].dummies or {})
    guides.clear(player.index)
    player.cursor_ghost = nil
    player.position = { x = 0, y = 0 }

    local remaining = surface.find_entities_filtered({ area = { { -4, -6 }, { 5, 2 } } })
    local left_guides = 0
    for _, re in ipairs(remaining) do
      if shared.is_transient_entity(re.name) or re.name:match("^cfh%-guide%-") then
        left_guides = left_guides + 1
      end
    end
    local min_spawn = (shared.tier_connection_category(t1_id) ~= "default") and 2 or 3
    local ok = proto_cat_ok and vg.valid and vb.valid and vc.valid and spawned_cnt >= min_spawn and left_guides == 0
    return ok, string.format("cat=%s spawned=%d left=%d", tostring(proto_cat_ok), spawned_cnt, left_guides)
  end,
})

table.insert(cases, {
  name = "clipped_guides_klm_shadowing_and_safe_midspan_split",
  description = "Exact-length clipped guides, A/K-L-M/X shadowing, cursor fluid filtering, and safe mid-span splitting",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local utu_item = shared.user_item_name(t1_id, "utu")
    player.get_main_inventory().insert({ name = utu_item, count = 40 })
    storage.recent_placed = storage.recent_placed or {}
    local held_utu = { tier = t1_id, kind = "utu", reach = shared.tier_distance(t1_id, "utu"), category = shared.tier_connection_category(t1_id) }

    -- 1) Exact-length clipped guides
    local c_left = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local c_blk  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 5.5, 0.5 }, direction = D.north, force = "player" })
    local clip_specs = guides.build_dummy_specs(surface, { x = 3.5, y = 0.5 }, held_utu, 16, nil, nil, nil)
    local d_left = ctx.specs_for(clip_specs, c_left.position)
    local d_blk  = ctx.specs_for(clip_specs, c_blk.position)
    local clip_ok = (d_left[D.east] == 3) and (d_blk[D.east] == nil)

    -- 2) A / K-L-M / X scenario
    local conn_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 20.5, -2.5 }, direction = D.north, force = "player" })
    local conn_k = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 17.5, 0.5 }, direction = D.north, force = "player" })
    local conn_l = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = { 20.5, 0.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 23.5, 0.5 }, direction = D.north, force = "player" })
    conn_k.add_fluid(1, { name = FLUID_A, amount = 50 })

    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, conn_a)
    local rset = core.get_player_recent_set(player)
    local klm_specs = guides.build_dummy_specs(surface, { x = 20.5, y = 1.5 }, held_utu, 16, nil, rset, nil)
    local d_a = ctx.specs_for(klm_specs, conn_a.position)
    local d_l = ctx.specs_for(klm_specs, conn_l.position)
    local klm_guide_ok = (d_a[D.south] ~= nil and d_a[D.south] >= 6)
      and (d_l[D.south] == nil)
      and (d_l[D.north] == nil)

    local conn_x = ctx.sim_build(utu_item, { 20.5, 3.5 }, D.north, nil, rset)
    local a_after = core.find_connector_at(surface, { 20.5, -2.5 })
    local l_after = core.find_connector_at(surface, { 20.5, 0.5 })
    local klm_place_ok = conn_x and conn_x.valid and a_after and a_after.valid and l_after and l_after.valid
      and (core.get_connector_world_mask(conn_x) == 1)
      and (core.get_connector_world_mask(l_after) == 10)
      and (conn_x.get_fluid_segment_id(1) == a_after.get_fluid_segment_id(1))
      and (conn_x.get_fluid_segment_id(1) ~= l_after.get_fluid_segment_id(1))

    -- 3 & 4) Cursor-session fluid filtering on guides + safe mid-span splitting
    local s1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 40.5, 0.5 }, direction = D.north, force = "player" })
    local s2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 48.5, 0.5 }, direction = D.north, force = "player" })
    local s_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 44.5, -3.5 }, direction = D.north, force = "player" })
    s1.add_fluid(1, { name = FLUID_A, amount = 50 })
    s_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    storage.recent_placed[player.index] = nil

    local dry_specs = guides.build_dummy_specs(surface, { x = 44.5, y = 0.5 }, held_utu, 12, nil, nil, nil)
    local d_s1_dry = ctx.specs_for(dry_specs, s1.position)
    local d_s2_dry = ctx.specs_for(dry_specs, s2.position)
    local d_sb_dry = ctx.specs_for(dry_specs, s_b.position)
    local no_dry_midspan_guide = (d_s1_dry[D.east] == nil) and (d_s2_dry[D.west] == nil) and (d_sb_dry[D.south] == shared.tier_distance(t1_id, "gtu"))

    local fa_specs = guides.build_dummy_specs(surface, { x = 44.5, y = 0.5 }, held_utu, 12, nil, nil, FLUID_A)
    local d_s1_fa = ctx.specs_for(fa_specs, s1.position)
    local d_s2_fa = ctx.specs_for(fa_specs, s2.position)
    local d_sb_fa = ctx.specs_for(fa_specs, s_b.position)
    local fa_filter_ok = (d_s1_fa[D.east] == 7) and (d_s2_fa[D.west] == 7) and (d_sb_fa[D.south] == shared.tier_distance(t1_id, "gtu"))
    if s1 and s1.valid then s1.destroy() end
    if s2 and s2.valid then s2.destroy() end
    if s_b and s_b.valid then s_b.destroy() end

    local m1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 40.5, 10.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 48.5, 10.5 }, direction = D.north, force = "player" })
    m1.add_fluid(1, { name = FLUID_A, amount = 50 })
    local dry_mid = ctx.sim_build(utu_item, { 44.5, 10.5 }, D.north)
    local m1_after_dry = core.find_connector_at(surface, { 40.5, 10.5 })
    local m2_after_dry = core.find_connector_at(surface, { 48.5, 10.5 })
    local no_dry_split_ok = dry_mid and dry_mid.valid and m1_after_dry and m2_after_dry
      and (ctx.fluid_seg(m1_after_dry) == ctx.fluid_seg(m2_after_dry))
      and (ctx.fluid_seg(dry_mid) ~= ctx.fluid_seg(m1_after_dry))
    if dry_mid and dry_mid.valid then dry_mid.destroy() end

    local m_north_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 44.5, 6.5 }, direction = D.north, force = "player" })
    m_north_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, m_north_b)
    local b_mid = ctx.sim_build(utu_item, { 44.5, 10.5 }, D.north, nil, core.get_player_recent_set(player))
    local no_b_split_ok = b_mid and b_mid.valid and m1_after_dry and m1_after_dry.valid
      and (core.get_connector_world_mask(b_mid) == 1)
      and (b_mid.get_fluid_segment_id(1) ~= m1_after_dry.get_fluid_segment_id(1))
    if b_mid and b_mid.valid then b_mid.destroy() end
    if m_north_b and m_north_b.valid then m_north_b.destroy() end

    local m_south_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 44.5, 14.5 }, direction = D.north, force = "player" })
    m_south_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, m_south_a)
    local a_mid = ctx.sim_build(utu_item, { 44.5, 10.5 }, D.north, nil, core.get_player_recent_set(player), FLUID_A)
    local m1_after_a = core.find_connector_at(surface, { 40.5, 10.5 })
    local m2_after_a = core.find_connector_at(surface, { 48.5, 10.5 })
    local a_split_ok = a_mid and a_mid.valid and m1_after_a and m2_after_a
      and (core.get_connector_world_mask(a_mid) == 14)
      and (a_mid.get_fluid_segment_id(1) == m1_after_a.get_fluid_segment_id(1))
      and (a_mid.get_fluid_segment_id(1) == m2_after_a.get_fluid_segment_id(1))

    local ok = clip_ok and klm_guide_ok and klm_place_ok and no_dry_midspan_guide and fa_filter_ok and no_dry_split_ok and no_b_split_ok and a_split_ok
    return ok, string.format(
      "clip=%s klm_g=%s klm_p=%s no_dry_g=%s fa_flt=%s no_dry_s=%s no_b_s=%s a_split=%s",
      tostring(clip_ok), tostring(klm_guide_ok), tostring(klm_place_ok), tostring(no_dry_midspan_guide),
      tostring(fa_filter_ok), tostring(no_dry_split_ok), tostring(no_b_split_ok), tostring(a_split_ok)
    )
  end,
})

table.insert(cases, {
  name = "guide_truth_and_soft_fluid_priority",
  description = "Rule of Guides #1: soft fluid priority, shadowing, source override, and isolated perpendicular behavior",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    inv.insert({ name = utu_item, count = 40 })
    inv.insert({ name = gtu_item, count = 20 })
    storage.recent_placed = storage.recent_placed or {}
    storage.recent_placed[player.index] = nil
    local held_utu = { tier = t1_id, kind = "utu", reach = shared.tier_distance(t1_id, "utu"), category = shared.tier_connection_category(t1_id) }

    -- 1. Isolated different-fluid fallback
    local iso_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 5.5, -2.5 }, direction = D.north, force = "player" })
    iso_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local iso_specs = guides.build_dummy_specs(surface, { x = 5.5, y = 0.5 }, held_utu, 12, nil, nil, FLUID_A)
    local d_iso = ctx.specs_for(iso_specs, iso_b.position)
    local iso_built = ctx.sim_build(utu_item, { 5.5, 0.5 }, D.north, nil, nil, FLUID_A)
    local iso_b_after = core.find_connector_at(surface, { 5.5, -2.5 })
    local isolated_ok = (d_iso[D.south] == shared.tier_distance(t1_id, "gtu"))
      and iso_built and iso_built.valid and iso_b_after and iso_b_after.valid
      and (core.get_connector_world_mask(iso_built) == 1)
      and (iso_built.get_fluid_segment_id(1) == iso_b_after.get_fluid_segment_id(1))

    -- 2. Same-axis priority & shadowing without recent_set
    local pa_pos = { x = 25.5, y = -2.5 }
    local pb_pos = { x = 25.5, y = 0.5 }
    local p_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = pa_pos, direction = D.north, force = "player" })
    p_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    local p_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = pb_pos, direction = D.north, force = "player" })
    p_b.add_fluid(1, { name = FLUID_B, amount = 50 })

    -- 2a) preferred_fluid = FLUID_A
    local s2a = guides.build_dummy_specs(surface, { x = 25.5, y = 1.5 }, held_utu, 12, nil, nil, FLUID_A)
    local d2a_a = ctx.specs_for(s2a, pa_pos)
    local d2a_b = ctx.specs_for(s2a, pb_pos)
    local x2a = ctx.sim_build(utu_item, { 25.5, 3.5 }, D.north, nil, nil, FLUID_A)
    local pa_2a = core.find_connector_at(surface, pa_pos)
    local pb_2a = core.find_connector_at(surface, pb_pos)
    local axis_pa_ok = (d2a_a[D.south] ~= nil and d2a_a[D.south] >= 6)
      and (d2a_b[D.south] == nil) and (d2a_b[D.north] == nil)
      and x2a and x2a.valid and pa_2a and pb_2a
      and (core.get_connector_world_mask(x2a) == 1)
      and (core.get_connector_world_mask(pb_2a) == 10)
      and (x2a.get_fluid_segment_id(1) == pa_2a.get_fluid_segment_id(1))
    if x2a and x2a.valid then x2a.destroy() end
    local pa_cur = core.find_connector_at(surface, pa_pos)
    if pa_cur and pa_cur.valid then pa_cur.destroy() end
    p_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = pa_pos, direction = D.north, force = "player" })
    p_a.add_fluid(1, { name = FLUID_A, amount = 50 })

    -- 2b) preferred_fluid = FLUID_B
    local s2b = guides.build_dummy_specs(surface, { x = 25.5, y = 1.5 }, held_utu, 12, nil, nil, FLUID_B)
    local d2b_a = ctx.specs_for(s2b, pa_pos)
    local d2b_b = ctx.specs_for(s2b, pb_pos)
    local x2b = ctx.sim_build(utu_item, { 25.5, 3.5 }, D.north, nil, nil, FLUID_B)
    local pb_2b = core.find_connector_at(surface, pb_pos)
    local axis_pb_ok = (d2b_a[D.south] == nil)
      and (d2b_b[D.south] == held_utu.reach)
      and x2b and x2b.valid and pb_2b
      and (core.get_connector_world_mask(x2b) == 1)
      and (x2b.get_fluid_segment_id(1) == pb_2b.get_fluid_segment_id(1))
    if x2b and x2b.valid then x2b.destroy() end
    local pb_cur = core.find_connector_at(surface, pb_pos)
    if pb_cur and pb_cur.valid then pb_cur.destroy() end
    p_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = pb_pos, direction = D.north, force = "player" })
    p_b.add_fluid(1, { name = FLUID_B, amount = 50 })

    -- 2c) preferred_fluid = nil (dry)
    local s2c = guides.build_dummy_specs(surface, { x = 25.5, y = 1.5 }, held_utu, 12, nil, nil, nil)
    local d2c_a = ctx.specs_for(s2c, pa_pos)
    local d2c_b = ctx.specs_for(s2c, pb_pos)
    local x2c = ctx.sim_build(utu_item, { 25.5, 3.5 }, D.north, nil, nil, nil)
    local pb_2c = core.find_connector_at(surface, pb_pos)
    local axis_dry_ok = (d2c_a[D.south] == 1) and (d2c_b[D.north] == 1)
      and (d2c_b[D.south] == held_utu.reach)
      and x2c and x2c.valid and pb_2c
      and (core.get_connector_world_mask(x2c) == 1)
      and (x2c.get_fluid_segment_id(1) == pb_2c.get_fluid_segment_id(1))

    -- 3. Cross-axis priority vs fallback
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 50.5, -1.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 54.5, 0.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local x3a = ctx.sim_build(utu_item, { 50.5, 0.5 }, D.north, nil, nil, FLUID_A)
    local ca_after = core.find_connector_at(surface, { 54.5, 0.5 })
    local cross_a_ok = x3a and x3a.valid and ca_after and ca_after.valid
      and (core.get_connector_world_mask(x3a) == 2)
      and (x3a.get_fluid_segment_id(1) == ca_after.get_fluid_segment_id(1))
    if x3a and x3a.valid then x3a.destroy() end

    local x3dry = ctx.sim_build(utu_item, { 50.5, 0.5 }, D.north, nil, nil, nil)
    local cb_after = core.find_connector_at(surface, { 50.5, -1.5 })
    local cross_dry_ok = x3dry and x3dry.valid and cb_after and cb_after.valid
      and (core.get_connector_world_mask(x3dry) == 0)
      and (ctx.fluid_seg(x3dry) ~= ctx.fluid_seg(cb_after))

    -- 4. Mid-span split parity across FLUID_B, nil, and FLUID_A
    local ms1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 70.5, 0.5 }, direction = D.north, force = "player" })
    local ms2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 78.5, 0.5 }, direction = D.north, force = "player" })
    ms1.add_fluid(1, { name = FLUID_A, amount = 50 })

    local sg_b = guides.build_dummy_specs(surface, { x = 74.5, y = 0.5 }, held_utu, 12, nil, nil, FLUID_B)
    local ms_b = ctx.sim_build(utu_item, { 74.5, 0.5 }, D.north, nil, nil, FLUID_B)
    local ms1_b = core.find_connector_at(surface, { 70.5, 0.5 })
    local split_b_ok = (ctx.specs_for(sg_b, ms1.position)[D.east] == nil)
      and (ctx.specs_for(sg_b, ms2.position)[D.west] == nil)
      and ms_b and ms_b.valid and ms1_b and (ctx.fluid_seg(ms_b) ~= ctx.fluid_seg(ms1_b))
    if ms_b and ms_b.valid then ms_b.destroy() end

    local sg_dry = guides.build_dummy_specs(surface, { x = 74.5, y = 0.5 }, held_utu, 12, nil, nil, nil)
    local ms_dry = ctx.sim_build(utu_item, { 74.5, 0.5 }, D.north, nil, nil, nil)
    local ms1_dry = core.find_connector_at(surface, { 70.5, 0.5 })
    local split_dry_ok = (ctx.specs_for(sg_dry, ms1.position)[D.east] == nil)
      and (ctx.specs_for(sg_dry, ms2.position)[D.west] == nil)
      and ms_dry and ms_dry.valid and ms1_dry and (ctx.fluid_seg(ms_dry) ~= ctx.fluid_seg(ms1_dry))
    if ms_dry and ms_dry.valid then ms_dry.destroy() end

    local sg_a = guides.build_dummy_specs(surface, { x = 74.5, y = 0.5 }, held_utu, 12, nil, nil, FLUID_A)
    local ms_a = ctx.sim_build(utu_item, { 74.5, 0.5 }, D.north, nil, nil, FLUID_A)
    local ms1_a = core.find_connector_at(surface, { 70.5, 0.5 })
    local ms2_a = core.find_connector_at(surface, { 78.5, 0.5 })
    local split_a_ok = (ctx.specs_for(sg_a, ms1.position)[D.east] == 7)
      and (ctx.specs_for(sg_a, ms2.position)[D.west] == 7)
      and ms_a and ms_a.valid and ms1_a and ms2_a
      and (core.get_connector_world_mask(ms_a) == 10)
      and (ms_a.get_fluid_segment_id(1) == ms1_a.get_fluid_segment_id(1))
      and (ms_a.get_fluid_segment_id(1) == ms2_a.get_fluid_segment_id(1))

    -- 5. GTU adjacent surface source_fluid overrides stale preferred_fluid
    surface.create_entity({ name = reg_pipe, position = { 100.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 100.5, 4.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 96.5, 0.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    local g_src = ctx.sim_build(gtu_item, { 100.5, 0.5 }, D.north, nil, nil, FLUID_A)
    local pw_after = core.find_connector_at(surface, { 96.5, 0.5 })
    local source_override_ok = g_src and g_src.valid and pw_after and pw_after.valid
      and (core.get_connector_world_mask(g_src) == 8)
      and (g_src.get_fluid_segment_id(1) == pw_after.get_fluid_segment_id(1))

    -- 6. Pipetted preferred_fluid beats stale higher recent_rank
    local rec_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = { -40.5, 25.5 }, direction = D.north, force = "player" })
    rec_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local old_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { -40.5, 22.5 }, direction = D.north, force = "player" })
    old_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, rec_b)
    local rset_b = core.get_player_recent_set(player)
    local s6 = guides.build_dummy_specs(surface, { x = -40.5, y = 26.5 }, held_utu, 12, nil, rset_b, FLUID_A)
    local d6_a = ctx.specs_for(s6, old_a.position)
    local d6_b = ctx.specs_for(s6, rec_b.position)
    local x6 = ctx.sim_build(utu_item, { -40.5, 28.5 }, D.north, nil, rset_b, FLUID_A)
    local old_a_after = core.find_connector_at(surface, { -40.5, 22.5 })
    local rec_b_after = core.find_connector_at(surface, { -40.5, 25.5 })
    local pref_over_rec_ok = (d6_a[D.south] ~= nil and d6_a[D.south] >= 6)
      and (d6_b[D.south] == nil)
      and x6 and x6.valid and old_a_after and rec_b_after
      and (core.get_connector_world_mask(x6) == 1)
      and (core.get_connector_world_mask(rec_b_after) == 10)
      and (x6.get_fluid_segment_id(1) == old_a_after.get_fluid_segment_id(1))

    -- 7. Isolated perpendicular I-connector (FLUID_B) with unrelated preferred_fluid (FLUID_A)
    local p_perp = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 0.5, 25.5 }, direction = D.north, force = "player" })
    p_perp.add_fluid(1, { name = FLUID_B, amount = 50 })
    local sg_perp = guides.build_dummy_specs(surface, { x = 8.5, y = 25.5 }, held_utu, 16, nil, nil, FLUID_A)
    local d_perp = ctx.specs_for(sg_perp, p_perp.position)
    local x_perp = ctx.sim_build(utu_item, { 8.5, 25.5 }, D.north, nil, nil, FLUID_A)
    local p_perp_after = core.find_connector_at(surface, { 0.5, 25.5 })
    local iso_perp_ok = (d_perp[D.east] ~= nil and d_perp[D.east] >= 8)
      and x_perp and x_perp.valid and p_perp_after and p_perp_after.valid
      and (core.get_connector_world_mask(x_perp) == 8)
      and (core.get_connector_world_mask(p_perp_after) == 7)
      and (x_perp.get_fluid_segment_id(1) == p_perp_after.get_fluid_segment_id(1))
    if x_perp and x_perp.valid then x_perp.destroy() end
    if p_perp_after and p_perp_after.valid then p_perp_after.destroy() end

    -- 8. Perpendicular I-connector L (FLUID_B) shadowed across origin X by higher-priority A (FLUID_A) beyond X
    local l_sh = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 0.5, 25.5 }, direction = D.north, force = "player" })
    l_sh.add_fluid(1, { name = FLUID_B, amount = 50 })
    local a_sh = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 9.5, 25.5 }, direction = D.north, force = "player" })
    a_sh.add_fluid(1, { name = FLUID_A, amount = 50 })
    local sg_sh = guides.build_dummy_specs(surface, { x = 4.5, y = 25.5 }, held_utu, 16, nil, nil, FLUID_A)
    local d_l_sh = ctx.specs_for(sg_sh, l_sh.position)
    local d_a_sh = ctx.specs_for(sg_sh, a_sh.position)
    local scan_w_sh = core.scan_autoconnect_target(surface, { x = 4.5, y = 25.5 }, D.west, held_utu.reach, nil, shared.tier_connection_category(t1_id), nil, FLUID_A)
    local x_sh = ctx.sim_build(utu_item, { 4.5, 25.5 }, D.north, nil, nil, FLUID_A)
    local l_sh_after = core.find_connector_at(surface, { 0.5, 25.5 })
    local a_sh_after = core.find_connector_at(surface, { 9.5, 25.5 })
    local iso_perp_sh_ok = (d_l_sh[D.east] == nil)
      and (d_a_sh[D.west] ~= nil and d_a_sh[D.west] >= 5)
      and (scan_w_sh == nil)
      and x_sh and x_sh.valid and l_sh_after and a_sh_after
      and (core.get_connector_world_mask(x_sh) == 2)
      and (core.get_connector_world_mask(l_sh_after) == 5)
      and (x_sh.get_fluid_segment_id(1) == a_sh_after.get_fluid_segment_id(1))

    local ok = isolated_ok and axis_pa_ok and axis_pb_ok and axis_dry_ok and cross_a_ok and cross_dry_ok
      and split_b_ok and split_dry_ok and split_a_ok and source_override_ok and pref_over_rec_ok and iso_perp_ok and iso_perp_sh_ok
    return ok, string.format(
      "iso=%s ax_a=%s ax_b=%s ax_dry=%s cr_a=%s cr_dry=%s sp_b=%s sp_dry=%s sp_a=%s src=%s pref_rec=%s iso_p=%s iso_psh=%s",
      tostring(isolated_ok), tostring(axis_pa_ok), tostring(axis_pb_ok), tostring(axis_dry_ok),
      tostring(cross_a_ok), tostring(cross_dry_ok), tostring(split_b_ok), tostring(split_dry_ok),
      tostring(split_a_ok), tostring(source_override_ok), tostring(pref_over_rec_ok),
      tostring(iso_perp_ok), tostring(iso_perp_sh_ok)
    )
  end,
})

table.insert(cases, {
  name = "voronoi_1d_clipping_and_2d_crossing_priority",
  description = "1D opposing conflicting-fluid Voronoi/priority guide clipping and 2D crossing priority without phantom markers",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.insert({ name = utu_item, count = 40 })

    local gtu_reach = shared.tier_distance(t1_id, "gtu")
    local self_cat = shared.tier_connection_category(t1_id)
    local held_gtu = { tier = t1_id, kind = "gtu", reach = gtu_reach, category = self_cat, parsed = { tier = t1_id, kind = "gtu", is_auto = true } }

    -- 2a) dist = gtu_reach + 1
    local va1_pos = { x = 5.5, y = 0.5 }
    local vb1_pos = { x = 5.5 + gtu_reach + 1, y = 0.5 }
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = va1_pos, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = vb1_pos, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    local sv1_a = guides.build_dummy_specs(surface, { x = 10.5, y = 0.5 }, held_gtu, gtu_reach + 10, nil, nil, FLUID_A)
    local sv1_b = guides.build_dummy_specs(surface, { x = 10.5, y = 0.5 }, held_gtu, gtu_reach + 10, nil, nil, FLUID_B)
    local voronoi_yield_ok = (ctx.specs_for(sv1_a, va1_pos)[D.east] == gtu_reach)
      and (ctx.specs_for(sv1_a, vb1_pos)[D.west] == nil)
      and (ctx.specs_for(sv1_b, vb1_pos)[D.west] == gtu_reach)
      and (ctx.specs_for(sv1_b, va1_pos)[D.east] == nil)

    -- 2b) dist = even span > gtu_reach and <= 2 * gtu_reach
    local d_even = gtu_reach + 2 + (gtu_reach % 2)
    local half_a = math.floor((d_even - 1) / 2)
    local half_b = math.floor(d_even / 2)
    local va2_pos = { x = 35.5, y = 0.5 }
    local vb2_pos = { x = 35.5 + d_even, y = 0.5 }
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = va2_pos, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = vb2_pos, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    local sv2_dry = guides.build_dummy_specs(surface, { x = 35.5 + half_a, y = 0.5 }, held_gtu, d_even + 6, nil, nil, nil)
    local sv2_fa  = guides.build_dummy_specs(surface, { x = 35.5 + half_a, y = 0.5 }, held_gtu, d_even + 6, nil, nil, FLUID_A)
    local voronoi_part_ok = (ctx.specs_for(sv2_dry, va2_pos)[D.east] == half_a)
      and (ctx.specs_for(sv2_dry, vb2_pos)[D.west] == half_b)
      and (ctx.specs_for(sv2_fa, va2_pos)[D.east] == gtu_reach)
      and (ctx.specs_for(sv2_fa, vb2_pos)[D.west] == (d_even - gtu_reach - 1))

    local b_left = ctx.sim_build(utu_item, { 35.5 + half_a, 0.5 }, D.north, nil, nil, nil)
    local va2_after = core.find_connector_at(surface, va2_pos)
    voronoi_part_ok = voronoi_part_ok and b_left and b_left.valid and va2_after and (b_left.get_fluid_segment_id(1) == va2_after.get_fluid_segment_id(1))
    if b_left and b_left.valid then b_left.destroy() end
    local b_right = ctx.sim_build(utu_item, { 35.5 + half_a + 1, 0.5 }, D.north, nil, nil, nil)
    local vb2_after = core.find_connector_at(surface, vb2_pos)
    voronoi_part_ok = voronoi_part_ok and b_right and b_right.valid and vb2_after and (b_right.get_fluid_segment_id(1) == vb2_after.get_fluid_segment_id(1))

    -- 3. 2D conflicting crossing autoconnect
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 5.5, 20.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 9.5, 17.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })

    local x_dry = ctx.sim_build(utu_item, { 9.5, 20.5 }, D.north, nil, nil, nil)
    local cv_after = core.find_connector_at(surface, { 9.5, 17.5 })
    local dry_matches_marker = x_dry and x_dry.valid and cv_after
      and (core.get_connector_world_mask(x_dry) == 0)
      and (ctx.fluid_seg(x_dry) ~= ctx.fluid_seg(cv_after))
    if x_dry and x_dry.valid then x_dry.destroy() end
    local x_fa = ctx.sim_build(utu_item, { 9.5, 20.5 }, D.north, nil, nil, FLUID_A)
    local ch_after = core.find_connector_at(surface, { 5.5, 20.5 })
    local fa_matches_marker = x_fa and x_fa.valid and ch_after and (x_fa.get_fluid_segment_id(1) == ch_after.get_fluid_segment_id(1))
    local crossing_ok = (guides.compute_crossing_markers == nil)
      and (guides.spawn_crossing_markers == nil)
      and dry_matches_marker and fa_matches_marker

    local ok = voronoi_yield_ok and voronoi_part_ok and crossing_ok
    return ok, string.format("vor_y=%s vor_p=%s cross=%s", tostring(voronoi_yield_ok), tostring(voronoi_part_ok), tostring(crossing_ok))
  end,
})

table.insert(cases, {
  name = "manual_cursor_guides_only_show_open_ports",
  description = "Manual cursor preview emits guide rays only along its open port directions",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id
    local gtu_reach = shared.tier_distance(t1_id, "gtu")
    local self_cat = shared.tier_connection_category(t1_id)

    local m_gtu = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 5.5, 0.5 }, direction = D.north, force = "player" })
    local held_manual = { tier = t1_id, kind = "gtu", reach = gtu_reach, category = self_cat, parsed = { tier = t1_id, kind = "gtu", is_auto = false, mask = 1 } }
    local sp_man = guides.build_dummy_specs(surface, { x = 5.5, y = 0.5 }, held_manual, 12, nil, nil, nil)
    local dm = ctx.specs_for(sp_man, m_gtu.position)
    local ok = (dm[D.north] == gtu_reach) and (dm[D.east] == nil) and (dm[D.south] == nil) and (dm[D.west] == nil)
    return ok, string.format("n=%s e=%s s=%s w=%s", tostring(dm[D.north]), tostring(dm[D.east]), tostring(dm[D.south]), tostring(dm[D.west]))
  end,
})

table.insert(cases, {
  name = "dense_grid_incremental_dummy_reuse_and_parity",
  description = "Dense 10x10 grid incremental dummy reuse, exact parity with build_dummy_specs, and UG entity name cache",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local utu_item = shared.user_item_name(t1_id, "utu")
    player.get_main_inventory().insert({ name = utu_item, count = 40 })

    local base_x = 0.5
    local base_y = 0.5
    local bottom_row_key = ":" .. tostring(math.floor((base_y + 18) * 2)) .. ":"

    for row = 0, 9 do
      local py = base_y + row * 2
      for col = 0, 9 do
        local px = base_x + col * 2
        local m = ((row + col) % 2 == 0) and 5 or 10
        local ent = surface.create_entity({ name = shared.entity_name(t1_id, "utu", m), position = { px, py }, direction = D.north, force = "player" })
        if ent and ent.valid then
          if row % 4 == 0 and col == 0 then
            ent.add_fluid(1, { name = FLUID_A, amount = 50 })
          elseif row % 4 == 2 and col == 0 then
            ent.add_fluid(1, { name = FLUID_B, amount = 50 })
          end
        end
      end
    end

    player.position = { x = base_x + 9, y = base_y + 9 }
    player.cursor_ghost = utu_item
    guides.refresh_for_player(player)

    local g_store = storage.guides and storage.guides[player.index] or nil
    local old_map = g_store and g_store.dummy_map or {}
    local tracked_uids = {}
    local tracked_count = 0
    for k, entry in pairs(old_map) do
      if not k:find(bottom_row_key, 1, true) and entry.entity and entry.entity.valid and entry.entity.unit_number then
        tracked_uids[k] = entry.entity.unit_number
        tracked_count = tracked_count + 1
      end
    end

    local ug_names = core.get_ug_entity_names(shared.tier_connection_category(t1_id))
    local cache_ok = (#ug_names > 0)
    for _, un in ipairs(ug_names) do
      if un == reg_pipe then
        cache_ok = false
        break
      end
    end

    local prof = helpers and helpers.create_profiler and helpers.create_profiler() or nil
    local edge_pos = { x = base_x + 22, y = base_y + 18 }
    local built_edge = ctx.sim_build(utu_item, edge_pos, D.north)
    guides.refresh_for_player(player, nil, edge_pos)
    if prof then
      prof.stop()
    end

    local new_map = (storage.guides and storage.guides[player.index] and storage.guides[player.index].dummy_map) or {}
    local reused_count = 0
    for k, old_uid in pairs(tracked_uids) do
      local ne = new_map[k]
      if ne and ne.entity and ne.entity.valid and ne.entity.unit_number == old_uid then
        reused_count = reused_count + 1
      end
    end
    local reuse_ok = (tracked_count > 50) and (reused_count == tracked_count)

    local held_now = guides.get_held_connector(player)
    local expected_specs = held_now and guides.build_dummy_specs(surface, player.position, held_now, nil, nil, core.get_player_recent_set(player), storage.cursor_fluid[player.index]) or {}
    local expected_map = {}
    local exp_cnt = 0
    for _, sp in ipairs(expected_specs) do
      local sk = tostring(math.floor(sp.position.x * 2)) .. ":" .. tostring(math.floor(sp.position.y * 2)) .. ":" .. tostring(sp.direction)
      if (not expected_map[sk]) or (sp.length and expected_map[sk].length < sp.length) then
        if not expected_map[sk] then exp_cnt = exp_cnt + 1 end
        expected_map[sk] = { name = sp.name, length = sp.length }
      end
    end

    local actual_cnt = 0
    local parity_ok = true
    for k, entry in pairs(new_map) do
      actual_cnt = actual_cnt + 1
      if not (entry.entity and entry.entity.valid and expected_map[k] and expected_map[k].name == entry.name) then
        parity_ok = false
        break
      end
    end
    if actual_cnt ~= exp_cnt then
      parity_ok = false
    end

    local ok = (built_edge ~= nil and built_edge.valid) and reuse_ok and parity_ok and cache_ok
    local prof_str = prof and serpent.line(prof, { comment = false }) or "n/a"
    return ok, string.format(
      "reused=%d/%d parity=%s cache=%s dummies=%d prof=%s",
      reused_count, tracked_count, tostring(parity_ok), tostring(cache_ok), actual_cnt, prof_str
    )
  end,
})

table.insert(cases, {
  name = "cpp_engine_klm_guide_pairing",
  description = "Live C++ auto-proxy pairs with guide ray of recent A across perpendicular L without connecting to L",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local utu_item = shared.user_item_name(t1_id, "utu")
    local utu_reach = shared.tier_distance(t1_id, "utu")
    local self_cat = shared.tier_connection_category(t1_id)
    local held_utu = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat }

    local ga = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local gk = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { -2.5, 3.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = { 0.5, 3.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 3.5, 3.5 }, direction = D.north, force = "player" })
    gk.add_fluid(1, { name = ctx.FLUID_A, amount = 50 })

    storage.recent_placed = storage.recent_placed or {}
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, ga)
    local rset_a = core.get_player_recent_set(player)
    local s36a = guides.build_dummy_specs(surface, { x = 0.5, y = 6.5 }, held_utu, 16, nil, rset_a, nil)
    local spawned_36a = guides.spawn_dummies(surface, s36a, "player")
    local x_auto = surface.create_entity({ name = shared.auto_name(t1_id, "utu"), position = { 0.5, 6.5 }, direction = D.north, force = "player" })
    local cpp_paired_a = false
    if x_auto and x_auto.valid then
      local conns = x_auto.get_fluid_box_pipe_connections(1)
      if conns then
        for _, c in ipairs(conns) do
          local owner = c.target_owner or c.target
          if c.connection_type == "underground" and owner and owner.valid
            and owner.name:match("^cfh%-guide%-")
            and math.abs(owner.position.x - 0.5) < 0.2
            and math.abs(owner.position.y - 0.5) < 0.2 then
            cpp_paired_a = true
            break
          end
        end
      end
      x_auto.destroy()
    end
    for _, d in ipairs(spawned_36a) do
      if d and d.valid then d.destroy() end
    end

    player.get_main_inventory().insert({ name = utu_item, count = 20 })
    local x_bet = ctx.sim_build(utu_item, { 0.5, 2.5 }, D.north, nil, rset_a)
    local ga_after = core.find_connector_at(surface, { 0.5, 0.5 })
    local gl_after = core.find_connector_at(surface, { 0.5, 3.5 })
    local ok = cpp_paired_a and x_bet and x_bet.valid and ga_after and gl_after
      and (core.get_connector_world_mask(x_bet) == 1)
      and (core.get_connector_world_mask(gl_after) == 10)
      and (x_bet.get_fluid_segment_id(1) == ga_after.get_fluid_segment_id(1))
    return ok, string.format("cpp_paired_a=%s", tostring(cpp_paired_a))
  end,
})

table.insert(cases, {
  name = "conservative_gtu_and_shadowed_tail_parity",
  description = "Dry GTU on matching surface pipe does not split mid-span; shadowed tail guides match auto-connect rejection",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A

    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_reach = shared.tier_distance(t1_id, "utu")
    local gtu_reach = shared.tier_distance(t1_id, "gtu")
    local self_cat = shared.tier_connection_category(t1_id)
    local held_utu = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat }

    local inv = player.get_main_inventory()
    inv.insert({ name = utu_item, count = 20 })
    inv.insert({ name = gtu_item, count = 20 })

    local sp_w = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 8.5, 0.5 }, direction = D.north, force = "player" })
    sp_w.add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = ctx.reg_pipe, position = { 4.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local gtu_mid = ctx.sim_build(gtu_item, { 4.5, 0.5 }, D.north, nil, nil, nil)
    local sp_w_after = core.find_connector_at(surface, { 0.5, 0.5 })

    local sh_a_x = 0.5
    local sh_b_x = 0.5 + gtu_reach - 3
    local sh_z_x = 0.5 + gtu_reach + 3
    local sh_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { sh_a_x, 10.5 }, direction = D.north, force = "player" })
    local sh_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { sh_b_x, 10.5 }, direction = D.north, force = "player" })
    storage.recent_placed = storage.recent_placed or {}
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, sh_a)
    local sh_rset = core.get_player_recent_set(player)
    local sh_specs = guides.build_dummy_specs(surface, { x = sh_a_x + gtu_reach, y = 10.5 }, held_utu, gtu_reach + 10, nil, sh_rset, nil)
    local d_shb = ctx.specs_for(sh_specs, sh_b.position)
    local sh_z = ctx.sim_build(utu_item, { sh_z_x, 10.5 }, D.north, nil, sh_rset, nil)
    local sh_b_after = core.find_connector_at(surface, { sh_b_x, 10.5 })

    local ok = gtu_mid and gtu_mid.valid and (core.get_connector_world_mask(gtu_mid) == 0)
      and sp_w_after and (ctx.fluid_seg(gtu_mid) ~= ctx.fluid_seg(sp_w_after))
      and (d_shb[D.east] == nil)
      and sh_z and sh_z.valid and (core.get_connector_world_mask(sh_z) == 0)
      and (ctx.fluid_seg(sh_z) ~= ctx.fluid_seg(sh_b_after))
      and sh_b_after and (core.get_connector_world_mask(sh_b_after) == 5)
    return ok, string.format("gtu_mid=%s sh_z=%s",
      tostring(gtu_mid and core.get_connector_world_mask(gtu_mid)),
      tostring(sh_z and core.get_connector_world_mask(sh_z)))
  end,
})

table.insert(cases, {
  name = "symmetric_manual_midspan_and_fc_conflict_clip",
  description = "Symmetric recent mid-span guides, manual mid-span guides, and pump/valve conflicting-fluid ray clipping",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local utu_reach = shared.tier_distance(t1_id, "utu")
    local self_cat = shared.tier_connection_category(t1_id)
    local held_utu = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat }

    local sym_e1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local sym_e2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 8.5, 0.5 }, direction = D.north, force = "player" })
    sym_e1.add_fluid(1, { name = FLUID_A, amount = 50 })
    core.record_recent_placed(player, sym_e1)
    local sym_specs = guides.build_dummy_specs(surface, { x = 4.5, y = 0.5 }, held_utu, 12, nil, core.get_player_recent_set(player), nil)
    local d_se1 = ctx.specs_for(sym_specs, sym_e1.position)
    local d_se2 = ctx.specs_for(sym_specs, sym_e2.position)

    local held_man = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat, parsed = { tier = t1_id, kind = "utu", is_auto = false, mask = 10 } }
    local man_specs = guides.build_dummy_specs(surface, { x = 4.5, y = 0.5 }, held_man, 12, nil, nil, nil)
    local dm_se1 = ctx.specs_for(man_specs, sym_e1.position)
    local dm_se2 = ctx.specs_for(man_specs, sym_e2.position)

    local fc_p = shared.FLOW_CONTROL_ITEMS["cfh-ug-small-pump-1"]
    local fc_dist = fc_p.distance
    local pc_span = fc_dist + 2
    local pc_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 20.5, -3.5 }, direction = D.north, force = "player" })
    local pc_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 20.5, -3.5 + pc_span }, direction = D.north, force = "player" })
    pc_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    pc_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local held_fc = { tier = fc_p.tier, kind = fc_p.kind, reach = fc_dist, category = (not fc_p.cross_tier) and shared.tier_connection_category(fc_p.tier) or nil, is_flow_control = true }
    local fc_specs = guides.build_dummy_specs(surface, { x = 20.5, y = -3.5 + math.floor(pc_span / 2) }, held_fc, pc_span + 6, nil, nil, nil)
    local dfc_a = ctx.specs_for(fc_specs, pc_a.position)
    local dfc_b = ctx.specs_for(fc_specs, pc_b.position)
    local fc_no_overlap = ((dfc_a[D.south] or 0) + (dfc_b[D.north] or 0)) < pc_span

    local ok = (d_se1[D.east] == 7) and (d_se2[D.west] == 7)
      and (dm_se1[D.east] == 7) and (dm_se2[D.west] == 7)
      and fc_no_overlap
    return ok, string.format("sym=(%s,%s) man=(%s,%s) fc=%s",
      tostring(d_se1[D.east]), tostring(d_se2[D.west]),
      tostring(dm_se1[D.east]), tostring(dm_se2[D.west]), tostring(fc_no_overlap))
  end,
})

table.insert(cases, {
  name = "queued_upgrade_planned_mask_guides",
  description = "Guides reflect pending order_upgrade planned masks for both manual and auto-clipped rays",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id
    local utu_reach = shared.tier_distance(t1_id, "utu")
    local gtu_reach = shared.tier_distance(t1_id, "gtu")
    local self_cat = shared.tier_connection_category(t1_id)
    local held_utu = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat }

    local q_e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    q_e.order_upgrade({ force = "player", target = shared.entity_name(t1_id, "gtu", 2) })
    local q_west_blk = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 6.5, 0.5 }, direction = D.north, force = "player" })

    local held_man_gtu = { tier = t1_id, kind = "gtu", reach = gtu_reach, category = self_cat, parsed = { tier = t1_id, kind = "gtu", is_auto = false, mask = 2 } }
    local q_specs_man = guides.build_dummy_specs(surface, { x = 10.5, y = 0.5 }, held_man_gtu, 12, nil, nil, nil)
    local q_specs_auto = guides.build_dummy_specs(surface, { x = 10.5, y = 0.5 }, held_utu, 12, nil, nil, nil)
    local d_qe = ctx.specs_for(q_specs_man, q_e.position)
    local d_qwblk = ctx.specs_for(q_specs_auto, q_west_blk.position)

    local ok = (d_qe[D.east] == gtu_reach) and (d_qe[D.west] == nil) and (d_qe[D.north] == nil)
      and (d_qwblk[D.east] == 3)
    return ok, string.format("qe_e=%s qwblk_e=%s", tostring(d_qe[D.east]), tostring(d_qwblk[D.east]))
  end,
})

table.insert(cases, {
  name = "vanilla_ug_pipe_guides_and_proxy_lifecycle",
  description = "Holding vanilla/modded pipe-to-ground shows guides via cfh-ptg-auto-* proxy with no-hijack, non-Voronoi, fluid-skip, setting toggle, live C++ pairing, and replacement state preservation",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1 = ctx.t1
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    local ptg_name = t1.source_pipe
    local auto_name = shared.ptg_auto_name(ptg_name)
    local item_proto = prototypes.item[ptg_name]
    local real_proto = prototypes.entity[ptg_name]
    local auto_proto = prototypes.entity[auto_name]

    -- 1. Prototype metadata checks
    local auto_has_guide_cat = false
    if auto_proto and auto_proto.fluidbox_prototypes then
      for _, fbp in ipairs(auto_proto.fluidbox_prototypes) do
        if fbp.pipe_connections then
          for _, pc in ipairs(fbp.pipe_connections) do
            if pc.connection_type == "underground" and pc.connection_category then
              for _, cat in ipairs(pc.connection_category) do
                if cat:match("^cfh%-guide") then
                  auto_has_guide_cat = true
                end
              end
            end
          end
        end
      end
    end
    local items_ok = real_proto and real_proto.items_to_place_this and (#real_proto.items_to_place_this > 0)
    local proto_ok = item_proto and item_proto.place_result and (item_proto.place_result.name == auto_name)
      and items_ok
      and real_proto.subgroup ~= nil and real_proto.order ~= nil
      and auto_proto ~= nil and auto_proto.hidden == true
      and auto_proto.subgroup.name == "other"
      and auto_proto.has_flag("not-upgradable")
      and auto_has_guide_cat

    -- 2. get_held_connector works for both real stack and cursor_ghost; emits guides for m0, m5, m8, ghost m0, opposing ptg
    local inv = player.get_main_inventory()
    inv.clear()
    player.cursor_stack.set_stack({ name = ptg_name, count = 1 })
    local held_stack = guides.get_held_connector(player)
    player.cursor_stack.clear()
    player.cursor_ghost = ptg_name
    local held_ghost = guides.get_held_connector(player)
    player.cursor_ghost = nil
    local held_ok = held_stack ~= nil and held_stack.is_ug_pipe == true and held_stack.ug_pipe_name == ptg_name
      and held_ghost ~= nil and held_ghost.is_ug_pipe == true and held_ghost.ug_pipe_name == ptg_name

    local ptg_reach = held_stack and held_stack.reach or 10
    local g_m0 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local u_m0 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { 0.5, 20.5 }, direction = D.north, force = "player" })
    local g_m5 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 0.5, 40.5 }, direction = D.north, force = "player" })
    local u_m5 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 0.5, 60.5 }, direction = D.north, force = "player" })
    local g_m8 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 0.5, 80.5 }, direction = D.north, force = "player" })
    local gh_m0 = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 100.5 }, direction = D.north, force = "player" })
    local opp_ptg = surface.create_entity({ name = ptg_name, position = { 0.5, 120.5 }, direction = D.west, force = "player" })

    local s_emit = held_stack and guides.build_dummy_specs(surface, { x = 0.5, y = 60.5 }, held_stack, 80, nil, nil, nil) or {}
    local emit_ok = (ctx.specs_for(s_emit, g_m0.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_emit, u_m0.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_emit, g_m5.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_emit, u_m5.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_emit, g_m8.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_emit, gh_m0.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_emit, opp_ptg.position)[D.east] == ptg_reach)

    -- 3. No hijacking parity: open ptg behind perpendicular utu-m5 passes straight through; m5 shadowed on far side, open on near side
    local nh_ptg = surface.create_entity({ name = ptg_name, position = { 40.5, 0.5 }, direction = D.west, force = "player" })
    local nh_m5 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 43.5, 0.5 }, direction = D.north, force = "player" })
    local s_nh = held_stack and guides.build_dummy_specs(surface, { x = 43.5, y = 0.5 }, held_stack, 20, nil, nil, nil) or {}
    local d_nh_ptg = ctx.specs_for(s_nh, nh_ptg.position)
    local d_nh_m5 = ctx.specs_for(s_nh, nh_m5.position)
    local no_hijack_ok = (d_nh_ptg[D.east] == ptg_reach)
      and (d_nh_m5[D.east] == nil)
      and (d_nh_m5[D.west] == 2)

    -- 4. Single-port non-Voronoi parity: opposing Fluid A m0 and Fluid B m0 both emit full unclipped rays toward middle
    local nv_span = ptg_reach + 2
    local nv_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 40.5, 20.5 }, direction = D.north, force = "player" })
    local nv_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 40.5 + nv_span, 20.5 }, direction = D.north, force = "player" })
    nv_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    nv_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local s_nv = held_stack and guides.build_dummy_specs(surface, { x = 40.5 + math.floor(nv_span / 2), y = 20.5 }, held_stack, nv_span + 6, nil, nil, nil) or {}
    local non_voronoi_ok = (ctx.specs_for(s_nv, nv_a.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_nv, nv_b.position)[D.west] == ptg_reach)

    -- 5. Preferred fluid skipping: Fluid A gtu-m0 skips Fluid B perpendicular utu-m5 and shadows it when active_fluid == FLUID_A
    local pf_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 40.5, 40.5 }, direction = D.north, force = "player" })
    local pf_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 43.5, 40.5 }, direction = D.north, force = "player" })
    pf_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    pf_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local s_pf = held_stack and guides.build_dummy_specs(surface, { x = 43.5, y = 40.5 }, held_stack, 20, nil, nil, FLUID_A) or {}
    local d_pfa = ctx.specs_for(s_pf, pf_a.position)
    local d_pfb = ctx.specs_for(s_pf, pf_b.position)
    local pref_skip_ok = (d_pfa[D.east] == ptg_reach)
      and (d_pfb[D.east] == nil)
      and (d_pfb[D.west] == 2)

    -- 6. Setting toggle: disabling autoconnect suppresses closed/perpendicular CFH guides, keeps open-port CFH & vanilla ptg
    local open_cfh = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 40.5, 60.5 }, direction = D.north, force = "player" })
    player.mod_settings["cfh-autoconnect-underground-pipes"] = { value = false }
    player.cursor_ghost = ptg_name
    local held_off = guides.get_held_connector(player)
    player.cursor_ghost = nil
    player.mod_settings["cfh-autoconnect-underground-pipes"] = nil
    local s_off = held_off and guides.build_dummy_specs(surface, { x = 20.5, y = 60.5 }, held_off, 80, nil, nil, nil) or {}
    local toggle_off_ok = held_off ~= nil and held_off.ug_pipe_autoconnect == false
      and (ctx.specs_for(s_off, g_m0.position)[D.east] == nil)
      and (ctx.specs_for(s_off, g_m5.position)[D.east] == nil)
      and (ctx.specs_for(s_off, g_m8.position)[D.east] == nil)
      and (ctx.specs_for(s_off, open_cfh.position)[D.east] == ptg_reach)
      and (ctx.specs_for(s_off, opp_ptg.position)[D.east] == ptg_reach)

    -- 7. Live C++ pairing: cfh-ptg-auto-<source_pipe> pairs with spawned cfh-guide-* dummy on closed gtu-m0
    local pair_c = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 80.5, 0.5 }, direction = D.north, force = "player" })
    local pair_specs = held_stack and guides.build_dummy_specs(surface, { x = 83.5, y = 0.5 }, held_stack, 16, nil, nil, nil) or {}
    local spawned = guides.spawn_dummies(surface, pair_specs, "player")
    local proxy_live = surface.create_entity({ name = auto_name, position = { 83.5, 0.5 }, direction = D.east, force = "player" })
    local cpp_pair_ok = false
    if proxy_live and proxy_live.valid then
      local conns = proxy_live.get_fluid_box_pipe_connections(1)
      if conns then
        for _, c in ipairs(conns) do
          local owner = c.target_owner or c.target
          if c.connection_type == "underground" and owner and owner.valid
            and owner.name:match("^cfh%-guide%-")
            and math.abs(owner.position.x - pair_c.position.x) < 0.2
            and math.abs(owner.position.y - pair_c.position.y) < 0.2 then
            cpp_pair_ok = true
            break
          end
        end
      end
      proxy_live.destroy()
    end
    for _, d in ipairs(spawned) do
      if d and d.valid then d.destroy() end
    end

    -- 8. Replacement lifecycle (real + ghost) preserving fluid, health, quality, circuit wires/control behavior + autoconnect
    local repl_target = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 80.5, 20.5 }, direction = D.north, force = "player" })
    local repl_target_pos = { x = repl_target.position.x, y = repl_target.position.y }
    local proxy_real = surface.create_entity({ name = auto_name, position = { 83.5, 20.5 }, direction = D.east, force = "player" })
    local pole = surface.create_entity({ name = "small-electric-pole", position = { 83.5, 21.5 }, force = "player" })
    proxy_real.insert_fluid({ name = FLUID_A, amount = 42 })
    proxy_real.health = proxy_real.max_health * 0.5
    local cb_set_ok = false
    local wire_set_ok = false
    local src_cb = proxy_real.get_or_create_control_behavior()
    if src_cb then
      ---@cast src_cb LuaSingleFluidBoxControlBehavior
      src_cb.read_temperature = true
      src_cb.temperature_signal = { type = "virtual", name = "signal-T" }
      cb_set_ok = true
    end
    if pole and pole.valid then
      local c1 = proxy_real.get_wire_connector(defines.wire_connector_id.circuit_red, true)
      local c2 = pole.get_wire_connector(defines.wire_connector_id.circuit_red, true)
      if c1 and c2 then
        wire_set_ok = c1.connect_to(c2, false, defines.wire_origin.player)
      end
    end

    local replaced_real, r_ok = core.replace_ug_pipe_auto(proxy_real, player)
    local fluid_after = replaced_real and replaced_real.valid and replaced_real.get_fluid_count(FLUID_A) or 0
    local ac_ok = false
    if replaced_real and replaced_real.valid then
      ac_ok = core.autoconnect_underground_pipe(replaced_real, player, nil, nil)
    end
    local repl_target_after = core.find_connector_at(surface, repl_target_pos)
    local health_ok = replaced_real and replaced_real.valid and math.abs(replaced_real.health / replaced_real.max_health - 0.5) < 0.05
    local cb_after_ok = not cb_set_ok
    if cb_set_ok and replaced_real and replaced_real.valid then
      local ncb = replaced_real.get_control_behavior()
      if ncb and ncb.valid then
        ---@cast ncb LuaSingleFluidBoxControlBehavior
        cb_after_ok = (ncb.read_temperature == true)
          and (ncb.temperature_signal ~= nil and ncb.temperature_signal.name == "signal-T")
      end
    end
    local wire_after_ok = not wire_set_ok
    if wire_set_ok and replaced_real and replaced_real.valid then
      local rc = replaced_real.get_wire_connector(defines.wire_connector_id.circuit_red, false)
      wire_after_ok = rc ~= nil and rc.connection_count >= 1
    end

    local proxy_gh = surface.create_entity({ name = "entity-ghost", inner_name = auto_name, position = { 83.5, 25.5 }, direction = D.east, force = "player" })
    local replaced_gh, gh_ok = core.replace_ug_pipe_auto(proxy_gh, player)

    local replace_ok = r_ok and replaced_real and replaced_real.valid and (replaced_real.name == ptg_name)
      and (math.abs(fluid_after - 42) < 1)
      and health_ok
      and cb_after_ok
      and wire_after_ok
      and ac_ok and repl_target_after and (core.get_connector_world_mask(repl_target_after) == 2)
      and gh_ok and replaced_gh and replaced_gh.valid and core.is_ghost(replaced_gh) and (replaced_gh.ghost_name == ptg_name)

    local ok = proto_ok and held_ok and emit_ok and no_hijack_ok and non_voronoi_ok and pref_skip_ok and toggle_off_ok and cpp_pair_ok and replace_ok
    return ok, string.format(
      "proto=%s held=%s emit=%s nohij=%s nonvor=%s pref=%s off=%s cpp=%s repl=%s(fl=%s hp=%s cb=%s w=%s ac=%s gh=%s)",
      tostring(proto_ok), tostring(held_ok), tostring(emit_ok), tostring(no_hijack_ok),
      tostring(non_voronoi_ok), tostring(pref_skip_ok), tostring(toggle_off_ok),
      tostring(cpp_pair_ok), tostring(replace_ok),
      tostring(fluid_after), tostring(health_ok), tostring(cb_after_ok),
      tostring(wire_after_ok), tostring(ac_ok), tostring(gh_ok)
    )
  end,
})

table.insert(cases, {
  name = "space_age_terrain_collision_and_guide_heating",
  description = "Underground collision masks block autoconnect and clip guide rays across lava and empty space, and guide prototypes omit heating_energy",
  run = function(ctx)
    local guide_ok = true
    local sample_guide = shared.guide_ray_name(ctx.t1_id, 1)
    local gp = prototypes.entity[sample_guide]
    if gp and gp.heating_energy ~= nil and gp.heating_energy > 0 then
      guide_ok = false
    end

    if not script.active_mods["space-age"] then
      return guide_ok, string.format("guide_heat_ok=%s (no space-age)", tostring(guide_ok))
    end

    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local utu_item = shared.user_item_name(t1_id, "utu")
    local self_cat = shared.tier_connection_category(t1_id)
    local reach = shared.tier_distance(t1_id, "utu")
    local layers = core.get_tier_ug_collision_layers(t1_id, "utu")
    local layers_ok = (layers ~= nil and #layers > 0)

    local inv = player.get_main_inventory()
    inv.insert({ name = utu_item, count = 10 })

    local function check_blocking_tile(tile_name, y_off)
      if not prototypes.tile[tile_name] then
        return true
      end
      local orig_tile = surface.get_tile(2, y_off).name
      surface.set_tiles({ { name = tile_name, position = { 2, y_off } } }, false)
      local peer = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 4.5, y_off + 0.5 }, direction = D.north, force = "player" })
      local inv_before = inv.get_item_count(utu_item)
      local e = ctx.sim_build(utu_item, { 0.5, y_off + 0.5 }, D.north)
      local peer_after = core.find_connector_at(surface, { 4.5, y_off + 0.5 })
      local held_utu = {
        tier = t1_id,
        kind = "utu",
        reach = reach,
        category = self_cat,
        ug_collision_layers = layers,
      }
      local specs = guides.build_dummy_specs(surface, { x = 0.5, y = y_off + 0.5 }, held_utu, 12)
      local d_peer = ctx.specs_for(specs, { x = 4.5, y = y_off + 0.5 })
      local conn_cnt = ctx.count_connected_underground(e)
      surface.set_tiles({ { name = orig_tile, position = { 2, y_off } } }, false)
      local blocked_ok = e ~= nil and e.valid
        and peer ~= nil and peer_after ~= nil and peer_after.valid
        and core.get_connector_world_mask(e) == 0
        and core.get_connector_world_mask(peer_after) == 5
        and conn_cnt == 0
        and (inv.get_item_count(utu_item) == inv_before - 1)
        and (d_peer[D.west] == nil or d_peer[D.west] <= 1)
      return blocked_ok
    end

    local lava_ok = check_blocking_tile("lava", 60)
    local space_ok = check_blocking_tile("empty-space", 80)

    local ok = guide_ok and layers_ok and lava_ok and space_ok
    return ok, string.format(
      "guide_heat=%s layers=%s lava=%s space=%s",
      tostring(guide_ok), tostring(layers_ok), tostring(lava_ok), tostring(space_ok)
    )
  end,
})

return {
  name = "placement_guides_and_truth",
  description = "Guide ray prototypes, dummy lifecycle/reuse, A/K-L-M/X shadowing, Voronoi clipping, and Guide Truth Contract",
  cases = cases,
}
