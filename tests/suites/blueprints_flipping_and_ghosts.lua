-- Blueprints, upgrade planner, H/V flipping, rotated WASD cursor math, and ghost toggling/revival.

local shared = require("shared")
local core = require("scripts.core")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "upgrade_planner_preserves_masks_across_tiers",
  description = "Upgrade planner preserves port masks when upgrading T1->T2 / N1->N2 GTU and UTU variants",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id
    local t2_id = ctx.t2_id

    local e1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local e2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 11), position = { 2.5, 0.5 }, direction = D.north, force = "player" })
    local inv = game.create_inventory(2)
    inv[1].set_stack("upgrade-planner")
    surface.upgrade_area({ area = { { -1, -1 }, { 4, 2 } }, force = "player", item = inv[1] })
    local u1 = e1.get_upgrade_target()
    local u2 = e2.get_upgrade_target()
    inv.destroy()

    local ok = e1.to_be_upgraded() and e2.to_be_upgraded()
      and u1 and u1.name == shared.entity_name(t2_id, "gtu", 7)
      and u2 and u2.name == shared.entity_name(t2_id, "utu", 11)
    return ok, string.format("u1=%s u2=%s", tostring(u1 and u1.name), tostring(u2 and u2.name))
  end,
})

table.insert(cases, {
  name = "blueprint_capture_and_build_preserves_layout",
  description = "Blueprint capture and build preserves connector direction and port masks as ghosts",
  run = function(ctx)
    local surface = ctx.surface
    local t1 = ctx.t1
    local t1_id = ctx.t1_id

    local e1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 6, D.east), position = { 0.5, 0.5 }, direction = D.east, force = "player" })
    local e2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 3), position = { 2.5, 0.5 }, direction = D.south, force = "player" })
    local inv = game.create_inventory(2)
    inv[1].set_stack("blueprint")
    inv[1].create_blueprint({ surface = surface, force = "player", area = { { -1, -1 }, { 4, 2 } } })
    local bp_peer = surface.create_entity({ name = t1.source_pipe, position = { 10.5, 4.5 }, direction = D.south, force = "player" })
    local built = inv[1].build_blueprint({
      surface = surface,
      force = "player",
      position = { 10.5, 0.5 },
      build_mode = defines.build_mode.superforced,
      skip_fog_of_war = true,
      raise_built = true,
    })
    inv.destroy()
    local ok = bp_peer.valid and e1.valid and e2.valid and (#built == 2)
      and built[1].valid and built[1].type == "entity-ghost"
      and built[2].valid and built[2].type == "entity-ghost"
      and (built[1].ghost_name == shared.entity_name(t1_id, "gtu", 6, D.east) or built[2].ghost_name == shared.entity_name(t1_id, "gtu", 6, D.east))
    return ok, string.format("bp_built=%d", #built)
  end,
})

table.insert(cases, {
  name = "ghost_entity_toggle_without_inventory_cost",
  description = "Toggling a port on a ghost connector updates its world mask without mutating player inventory",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 5 })
    local gh = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local gh2, ch = core.mutate_entity(gh, 2, player)
    local items_left = core.count_player_item(player, shared.user_item_name(t1_id, "gtu"))
    local ok = ch and gh2 and gh2.valid and core.get_connector_world_mask(gh2) == 3 and (items_left == 5)
    return ok, string.format("ghost_mask=%d items_left=%d", gh2 and core.get_connector_world_mask(gh2) or -1, items_left)
  end,
})

table.insert(cases, {
  name = "standalone_and_blueprint_flippability",
  description = "Standalone H/V flipping, chiral GTU -bp blueprint conversion, and normalization of mirrored proxies",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local proto_ok = true
    for m = 0, 15 do
      local u_proto = prototypes.entity[shared.entity_name(t1_id, "utu", m)]
      if not (u_proto and u_proto.type == "pipe-to-ground" and u_proto.allows_flipping) then
        proto_ok = false
      end
      local g_proto = prototypes.entity[shared.entity_name(t1_id, "gtu", m)]
      local p_proto = prototypes.entity[shared.preview_name(t1_id, "gtu", m)]
      if shared.is_chiral_gtu_mask(m) then
        local bp_proto = prototypes.entity[shared.bp_entity_name(t1_id, m)]
        if not (g_proto and g_proto.type == "pipe-to-ground"
          and bp_proto and bp_proto.type == "furnace" and bp_proto.use_mirroring and bp_proto.allows_flipping
          and p_proto and p_proto.type == "furnace" and p_proto.use_mirroring and p_proto.allows_flipping) then
          proto_ok = false
        end
      else
        if not (g_proto and g_proto.type == "pipe-to-ground" and g_proto.allows_flipping) then
          proto_ok = false
        end
      end
    end

    local utu_s = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 3), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local utu_h = utu_s.flip({ horizontal = true })
    local dir_utu_h = utu_s.direction
    local utu_v = utu_s.flip({ horizontal = false })
    local dir_utu_v = utu_s.direction
    local _, utu_skip = core.flip_entity_in_place(utu_s, true)
    local utu_flip_ok = utu_h and utu_v and (dir_utu_h == D.west) and (dir_utu_v == D.south) and (not utu_skip)

    local g_n = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 5.5, 0.5 }, direction = D.north, force = "player" })
    local flipped_gn, ok_gn = core.flip_entity_in_place(g_n, true)
    local gn_ok = ok_gn and flipped_gn and flipped_gn.valid
      and (flipped_gn.type == "pipe-to-ground")
      and (flipped_gn.name == shared.entity_name(t1_id, "gtu", 9))
      and (flipped_gn.direction == D.north)
      and (not flipped_gn.mirroring)
      and (core.get_connector_world_mask(flipped_gn) == 9)

    local g_eh = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 10.5, 0.5 }, direction = D.east, force = "player" })
    local f_eh, ok_eh = core.flip_entity_in_place(g_eh, true)
    local eh_ok = ok_eh and f_eh and f_eh.valid
      and (f_eh.type == "pipe-to-ground")
      and (f_eh.name == shared.entity_name(t1_id, "gtu", 9, D.west))
      and (f_eh.direction == D.west)
      and (core.get_connector_world_mask(f_eh) == 12)

    local g_ev = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 15.5, 0.5 }, direction = D.east, force = "player" })
    local f_ev, ok_ev = core.flip_entity_in_place(g_ev, false)
    local ev_ok = ok_ev and f_ev and f_ev.valid
      and (f_ev.type == "pipe-to-ground")
      and (f_ev.name == shared.entity_name(t1_id, "gtu", 9, D.east))
      and (f_ev.direction == D.east)
      and (core.get_connector_world_mask(f_ev) == 3)

    local g_gh = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 7), position = { 20.5, 0.5 }, direction = D.north, force = "player" })
    local f_gh, ok_gh = core.flip_entity_in_place(g_gh, true)
    local gh_ok = ok_gh and f_gh and f_gh.valid
      and (f_gh.type == "entity-ghost")
      and (f_gh.ghost_type == "pipe-to-ground")
      and (f_gh.ghost_name == shared.entity_name(t1_id, "gtu", 13))
      and (f_gh.direction == D.north)
      and (core.get_connector_world_mask(f_gh) == 13)

    local bp_inv = game.create_inventory(1)
    bp_inv[1].set_stack({ name = "blueprint" })
    bp_inv[1].set_blueprint_entities({
      { entity_number = 1, name = shared.entity_name(t1_id, "gtu", 3),  position = { 0, 0 }, direction = D.north },
      { entity_number = 2, name = shared.entity_name(t1_id, "gtu", 7),  position = { 1, 0 }, direction = D.south },
      { entity_number = 3, name = shared.entity_name(t1_id, "gtu", 4),  position = { 2, 0 }, direction = D.north },
      { entity_number = 4, name = shared.entity_name(t1_id, "utu", 3),  position = { 3, 0 }, direction = D.east  },
      { entity_number = 5, name = shared.entity_name(t1_id, "utu", 11), position = { 4, 0 }, direction = D.north },
    })
    local bp_conv = core.convert_blueprint_chiral_gtus(bp_inv[1])
    local bp_ents = bp_inv[1].get_blueprint_entities()
    local bp_ok = bp_conv and bp_ents ~= nil and (#bp_ents == 5)
      and (bp_ents[1].name == shared.bp_entity_name(t1_id, 3))
      and (bp_ents[2].name == shared.bp_entity_name(t1_id, 7))
      and (bp_ents[3].name == shared.entity_name(t1_id, "gtu", 4))
      and (bp_ents[4].name == shared.entity_name(t1_id, "utu", 3))
      and (bp_ents[5].name == shared.entity_name(t1_id, "utu", 11))
    if bp_ok and bp_ents then
      for _, be in ipairs(bp_ents) do
        local p = prototypes.entity[be.name]
        if not (p and p.allows_flipping) then
          bp_ok = false
        end
      end
    end
    bp_inv.destroy()

    local bp_gh = surface.create_entity({
      name = "entity-ghost",
      inner_name = shared.bp_entity_name(t1_id, 3),
      position = { 30.5, 0.5 },
      direction = D.north,
      mirror = true,
      force = "player",
    })
    local norm_gh = core.normalize_connector(bp_gh)
    local norm_gh_ok = norm_gh and norm_gh.valid
      and (norm_gh.type == "entity-ghost")
      and (norm_gh.ghost_type == "pipe-to-ground")
      and (norm_gh.ghost_name == shared.entity_name(t1_id, "gtu", 9))
      and (norm_gh.direction == D.north)
      and (not norm_gh.mirroring)
      and (core.get_connector_world_mask(norm_gh) == 9)

    local bp_real = surface.create_entity({
      name = shared.bp_entity_name(t1_id, 7),
      position = { 35.5, 0.5 },
      direction = D.south,
      mirror = true,
      force = "player",
    })
    local norm_real = core.normalize_connector(bp_real)
    local norm_real_ok = norm_real and norm_real.valid
      and (norm_real.type == "pipe-to-ground")
      and (norm_real.name == shared.entity_name(t1_id, "gtu", 13, D.south))
      and (norm_real.direction == D.south)
      and (not norm_real.mirroring)
      and (core.get_connector_world_mask(norm_real) == 7)

    local rot_n = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 45.5, 0.5 }, direction = D.north, force = "player" })
    rot_n.add_fluid(1, { name = ctx.FLUID_A, amount = 50 })
    rot_n.direction = D.east
    local rot_d = core.normalize_connector(rot_n)
    local rot_df = rot_d and rot_d.valid and rot_d.get_fluid(1) or nil
    local rot_norm_ok = rot_d and rot_d.valid
      and (rot_d.name == shared.entity_name(t1_id, "gtu", 3, D.east))
      and (rot_d.direction == D.east)
      and (core.get_connector_world_mask(rot_d) == 6)
      and (rot_df ~= nil and rot_df.name == ctx.FLUID_A and rot_df.amount >= 49)
    if rot_d and rot_d.valid then
      rot_d.direction = D.north
      local rot_back = core.normalize_connector(rot_d)
      rot_norm_ok = rot_norm_ok and rot_back and rot_back.valid
        and (rot_back.name == shared.entity_name(t1_id, "gtu", 3, D.north))
        and (rot_back.direction == D.north)
        and (core.get_connector_world_mask(rot_back) == 3)
    else
      rot_norm_ok = false
    end
    norm_real_ok = norm_real_ok and rot_norm_ok

    local gtu_item = shared.user_item_name(t1_id, "gtu")
    player.get_main_inventory().insert({ name = gtu_item, count = 10 })
    local prev_ent = surface.create_entity({
      name = shared.preview_name(t1_id, "gtu", 3),
      position = { 40.5, 0.5 },
      direction = D.north,
      mirror = true,
      force = "player",
    })
    local built_prev = core.apply_on_built(
      prev_ent,
      player,
      { tier = t1_id, kind = "gtu", is_auto = false, mask = 3, user_item = gtu_item },
      nil,
      nil
    )
    local prev_ok = built_prev and built_prev.valid
      and (built_prev.type == "pipe-to-ground")
      and (built_prev.name == shared.entity_name(t1_id, "gtu", 9))
      and (built_prev.direction == D.north)
      and (not built_prev.mirroring)
      and (core.get_connector_world_mask(built_prev) == 9)

    local ok = proto_ok and utu_flip_ok and gn_ok and eh_ok and ev_ok and gh_ok and bp_ok and norm_gh_ok and norm_real_ok and prev_ok
    return ok, string.format(
      "proto=%s utu=%s gn=%s eh=%s ev=%s gh=%s bp=%s norm_gh=%s norm_real=%s prev=%s",
      tostring(proto_ok), tostring(utu_flip_ok), tostring(gn_ok), tostring(eh_ok), tostring(ev_ok),
      tostring(gh_ok), tostring(bp_ok), tostring(norm_gh_ok), tostring(norm_real_ok), tostring(prev_ok)
    )
  end,
})

table.insert(cases, {
  name = "rotated_utu_wasd_cursor_toggle_math",
  description = "Manual Ctrl+W/A/S/D cursor mask toggling maps world bits consistently across all 4 UTU cursor directions",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local utu_item = shared.user_item_name(t1_id, "utu")
    player.get_main_inventory().insert({ name = utu_item, count = 20 })
    local rot_wasd_ok = true
    for idx, cdir in ipairs({ D.north, D.east, D.south, D.west }) do
      local gx = -40.5 + idx * 20
      local gy = 0.5 + idx * 4
      local c_auto = { tier = t1_id, kind = "utu", is_auto = true, mask = nil, user_item = utu_item }
      local dflt_w = shared.local_to_world(shared.DEFAULT_UTU_LOCAL_MASK, cdir)
      local lmask1, wmask1 = core.compute_toggled_cursor_mask(c_auto, surface, { x = gx, y = gy }, cdir, 1)
      local c_manual = { tier = t1_id, kind = "utu", is_auto = false, mask = lmask1, user_item = utu_item }
      local lmask2, wmask2 = core.compute_toggled_cursor_mask(c_manual, surface, { x = gx, y = gy }, cdir, 2)
      local exp_w1 = shared.toggle_bit(dflt_w, 1)
      local exp_w2 = shared.toggle_bit(exp_w1, 2)
      local built_u = ctx.sim_build(utu_item, { gx, gy }, cdir, lmask2)
      local placed_w = built_u and built_u.valid and core.get_connector_world_mask(built_u) or -1
      if wmask1 ~= exp_w1 or wmask2 ~= exp_w2 or (shared.local_to_world(lmask2, cdir) ~= exp_w2) or placed_w ~= exp_w2 then
        rot_wasd_ok = false
      end
    end
    return rot_wasd_ok, string.format("rot_wasd=%s", tostring(rot_wasd_ok))
  end,
})

table.insert(cases, {
  name = "manual_placement_over_ghost_revive_and_rollback",
  description = "Manual placement over a ghost preserves exact mask/direction without autoconnect, rolls back if unaffordable, and revives -cv pumps",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")

    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 3.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 7), position = { 0.5, 0.5 }, direction = D.east, force = "player" })
    inv.insert({ name = gtu_item, count = 1 })
    local rb_gh = ctx.sim_build(gtu_item, { 0.5, 0.5 }, D.north)
    local rb_ok = rb_gh and rb_gh.valid and core.is_ghost(rb_gh)
      and (rb_gh.ghost_name == shared.entity_name(t1_id, "gtu", 7, D.east))
      and (rb_gh.direction == D.east)
      and (inv.get_item_count(gtu_item) == 1)

    inv.insert({ name = gtu_item, count = 2 })
    local rev_ent = ctx.sim_build(gtu_item, { 0.5, 0.5 }, D.north)
    local dist_s_after = core.find_connector_at(surface, { 0.5, 3.5 })
    local rev_ok = rev_ent and rev_ent.valid and (not core.is_ghost(rev_ent))
      and (rev_ent.name == shared.entity_name(t1_id, "gtu", 7, D.east))
      and (rev_ent.direction == D.east)
      and (core.get_connector_world_mask(rev_ent) == 14)
      and (inv.get_item_count(gtu_item) == 1)
      and dist_s_after and (core.get_connector_world_mask(dist_s_after) == 0)

    local cv_rev_ok = true
    if script.active_mods["configurable-valves"] then
      local cv_gh_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 10.5, 0.5 }, direction = D.north, force = "player" })
      local cv_rev = core.replace_flow_control_auto(cv_gh_auto, player, { ghost_name = "cfh-ug-small-pump-1-cv", dir = D.east })
      local g_in = surface.find_entity("cfh-ug-pump-gauge-1-input", { 10.5, 0.5 })
      cv_rev_ok = (cv_rev and cv_rev.valid and (cv_rev.name == "cfh-ug-small-pump-1-cv") and (cv_rev.direction == D.east) and (g_in ~= nil)) == true
    end

    local ok = rb_ok and rev_ok and cv_rev_ok
    return ok, string.format("rb=%s rev=%s cv_rev=%s", tostring(rb_ok), tostring(rev_ok), tostring(cv_rev_ok))
  end,
})

return {
  name = "blueprints_flipping_and_ghosts",
  description = "Upgrade planner, blueprints, standalone/BP H/V flipping, rotated cursor math, and ghost revival",
  cases = cases,
}
