-- Headless verification test suite (V1 - V26) for Compact Fluid Handling.
-- Compatible with both Vanilla and Nullius + configurable-valves modes.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")
local drag = require("scripts.drag")

local M = {}

local D = defines.direction

local function fluid_seg(ent)
  if not (ent and ent.valid) then return nil end
  if not ent.has_fluid_segment(1) then return nil end
  return ent.get_fluid_segment_id(1)
end

local function pick_two_fluids()
  local fa = prototypes.fluid["water"] and "water" or nil
  local fb = prototypes.fluid["petroleum-gas"] and "petroleum-gas" or (prototypes.fluid["steam"] and "steam" or nil)
  for fname, _ in pairs(prototypes.fluid) do
    if not fa then
      fa = fname
    elseif (not fb) and fname ~= fa then
      fb = fname
    end
  end
  return fa, fb
end

local function count_connected_underground(entity)
  if not (entity and entity.valid) then return 0, {} end
  local cnt = 0
  local targets = {}
  local conns = entity.get_fluid_box_pipe_connections(1)
  if not conns then return 0, targets end
  for _, c in ipairs(conns) do
    if c.connection_type == "underground" and (c.target_owner or c.target) then
      local owner = c.target_owner or c.target
      if owner and owner.valid then
        cnt = cnt + 1
        table.insert(targets, owner.name)
      end
    end
  end
  return cnt, targets
end

local function make_test_actor(surface)
  local real_p = game.get_player(1)
  if real_p and real_p.valid then
    return real_p, false
  end
  local inv = game.create_inventory(40)
  local cursor_inv = game.create_inventory(1)
  local actor
  actor = {
    valid = true,
    index = 1,
    cheat_mode = false,
    controller_type = defines.controllers.god,
    surface = surface,
    position = { x = 0, y = 0 },
    force = game.forces.player,
    cursor_stack = cursor_inv[1],
    cursor_ghost = nil,
    _last_flying_text = nil,
    is_cursor_blueprint = function() return false end,
    get_main_inventory = function() return inv end,
    insert = function(stack) return inv.insert(stack) end,
    remove_item = function(stack) return inv.remove(stack) end,
    clear_cursor = function()
      local st = cursor_inv[1]
      if st and st.valid and st.valid_for_read then
        local ins = inv.insert(st)
        if ins >= st.count then
          st.clear()
        elseif ins > 0 then
          st.count = st.count - ins
        end
      end
      return not (cursor_inv[1].valid_for_read)
    end,
    create_local_flying_text = function(opts)
      actor._last_flying_text = opts
    end,
    teleport = function() end,
    _destroy = function()
      if cursor_inv and cursor_inv.valid then cursor_inv.destroy() end
      if inv and inv.valid then inv.destroy() end
    end,
  }
  return actor, true
end

function M.run_all()
  local orig_surface = game.surfaces["cfh-verify"]
  if orig_surface and orig_surface.valid then
    game.delete_surface(orig_surface)
  end
  local surface = game.create_surface("cfh-verify", {
    width = 256,
    height = 256,
    default_enable_all_autoplace_controls = false,
  })
  surface.generate_with_lab_tiles = true
  surface.always_day = true
  surface.request_to_generate_chunks({ 0, 0 }, 5)
  surface.force_generate_chunk_requests()

  local player, is_mock = make_test_actor(surface)
  local prev_surface = (not is_mock) and player.surface or nil
  local prev_pos = (not is_mock) and { x = player.position.x, y = player.position.y } or nil
  local prev_cheat = (not is_mock) and player.cheat_mode or false
  if not is_mock then
    player.teleport({ 0, 0 }, surface)
  end
  player.cheat_mode = false

  local t1 = shared.TIERS[1]
  local t2 = shared.TIERS[2]
  local t1_id = t1.id
  local t2_id = t2.id
  local reg_pipe = t1.regular_pipe_item or "pipe"
  local FLUID_A, FLUID_B = pick_two_fluids()

  local total = 0
  local passed = 0
  local results = {}

  local function check(id, ok, msg)
    total = total + 1
    if ok then passed = passed + 1 end
    local status = ok and "PASS" or "FAIL"
    local line = string.format("[CFH-VERIFY][%s] %s: %s", id, status, msg or "")
    print(line)
    log(line)
    table.insert(results, { id = id, ok = ok, msg = msg })
  end

  local function sim_build(item_name, pos, dir, mask_cursor, recent_set, preferred_fluid)
    local norm_pos = { x = pos.x or pos[1], y = pos.y or pos[2] }
    local is_auto = (mask_cursor == nil)
    local e_name = is_auto and shared.auto_name(t1_id, item_name:match("%-gtu") and "gtu" or "utu")
      or shared.preview_name(t1_id, item_name:match("%-gtu") and "gtu" or "utu", mask_cursor)
    local pinfo = shared.parse_item_name(item_name)
    if pinfo then
      e_name = is_auto and shared.auto_name(pinfo.tier, pinfo.kind) or shared.preview_name(pinfo.tier, pinfo.kind, mask_cursor)
    end

    local snap_replaced = nil
    local ex, ex_info = core.find_connector_at(surface, norm_pos)
    if ex and ex.valid and ex_info and not ex_info.is_preview then
      local is_gh = core.is_ghost(ex)
      local wmask = core.get_connector_world_mask(ex)
      snap_replaced = {
        tier = ex_info.tier,
        kind = ex_info.kind,
        dir = ex.direction,
        wmask = wmask,
        old_local_mask = ex_info.is_auto and ((ex_info.kind == "gtu") and shared.DEFAULT_GTU_LOCAL_MASK or shared.DEFAULT_UTU_LOCAL_MASK) or ex_info.mask,
        old_cost = is_gh and 0 or (ex_info.is_auto and 1 or shared.item_cost(ex_info.kind, wmask)),
        health_ratio = core.get_health_ratio(ex),
        was_ghost = is_gh,
        tick = game.tick,
      }
      -- Simulate C++ fast_replace inventory exchange for real entities (ghosts refund 0)
      if (not is_gh) and not core.player_has_free_build(player) then
        local old_item = shared.user_item_name(ex_info.tier, ex_info.kind)
        core.adjust_player_item(player, old_item, snap_replaced.old_cost)
      end
    end

    if is_auto and pinfo and not core.player_has_free_build(player) then
      core.adjust_player_item(player, pinfo.user_item, -1)
    end

    local raw = surface.create_entity({
      name = e_name,
      position = norm_pos,
      direction = dir or D.north,
      force = "player",
      player = (type(player) == "userdata") and player or nil,
      fast_replace = (snap_replaced ~= nil),
      spill = false,
      create_build_effect_smoke = false,
    })

    local cinfo = pinfo and {
      tier = pinfo.tier,
      kind = pinfo.kind,
      is_auto = is_auto,
      mask = mask_cursor,
      user_item = pinfo.user_item,
    } or nil

    local built_e = core.apply_on_built(raw, player, cinfo, snap_replaced, recent_set or {}, preferred_fluid)
    return built_e
  end

  -- V1: Basic fluid connection between GTU and vanilla/source underground pipe
  do
    local g1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    -- Standard pipe-to-ground at D.north has surface North and underground South (toward g1)
    local p1 = surface.create_entity({ name = t1.source_pipe, position = { 0.5, -5.5 }, direction = D.north, force = "player" })
    g1.add_fluid(1, { name = FLUID_A, amount = 50 })
    local s_g = g1.get_fluid_segment_id(1)
    local s_p = p1.get_fluid_segment_id(1)
    local f_p = p1.get_fluid(1)
    local ok = (s_g == s_p) and f_p and f_p.name == FLUID_A
    check("V1", ok, string.format("tier=%s s_g=%s s_p=%s", t1_id, tostring(s_g), tostring(s_p)))
  end

  -- V2: Multi-direction GTU (m15) & UTU (m11) cross connection
  do
    local hub = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 15), position = { 10.5, 0.5 }, direction = D.north, force = "player" })
    local n_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 10.5, -3.5 }, direction = D.north, force = "player" })
    local e_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 14.5, 0.5 }, direction = D.north, force = "player" })
    local s_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 10.5, 4.5 }, direction = D.north, force = "player" })
    local w_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 6.5, 0.5 }, direction = D.north, force = "player" })
    hub.add_fluid(1, { name = FLUID_A, amount = 80 })
    local cnt, _ = count_connected_underground(hub)
    local sh = hub.get_fluid_segment_id(1)
    local ok = (cnt == 4)
      and n_p.get_fluid_segment_id(1) == sh
      and e_p.get_fluid_segment_id(1) == sh
      and s_p.get_fluid_segment_id(1) == sh
      and w_p.get_fluid_segment_id(1) == sh
    check("V2", ok, string.format("hub_conns=%d", cnt))
  end

  -- V3: replace_connector bridges cleanly without fluid mixing or crash when detaching stale port
  do
    local c = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 20.5, 0.5 }, direction = D.north, force = "player" })
    local b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 24.5, 0.5 }, direction = D.north, force = "player" })
    c.add_fluid(1, { name = FLUID_A, amount = 50 })
    b.add_fluid(1, { name = FLUID_A, amount = 50 })
    local nc = core.replace_connector(c, t1_id, "gtu", 1, D.north)
    local ok = nc and nc.valid and b.valid and (nc.get_fluid_segment_id(1) ~= b.get_fluid_segment_id(1))
    check("V3", ok, string.format("detached=%s", tostring(ok)))
  end

  -- V4: Safe replace when neighbor has different fluid (no fluid mixing crash)
  do
    local c = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 30.5, 0.5 }, direction = D.north, force = "player" })
    local o = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 33.5, 0.5 }, direction = D.north, force = "player" })
    c.add_fluid(1, { name = FLUID_A, amount = 40 })
    o.add_fluid(1, { name = FLUID_B, amount = 40 })
    local conflict = core.check_fluid_conflict(FLUID_A, FLUID_B)
    local s_c = c.get_fluid_segment_id(1)
    local s_o = o.get_fluid_segment_id(1)
    check("V4", conflict and s_c ~= s_o, string.format("conflict=%s s_c=%s s_o=%s", tostring(conflict), tostring(s_c), tostring(s_o)))
  end

  -- V5: Upgrade planner (next_upgrade preserved across masks on T1->T2 / N1->N2)
  do
    local e1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 40.5, 0.5 }, direction = D.north, force = "player" })
    local e2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 11), position = { 42.5, 0.5 }, direction = D.north, force = "player" })
    local inv = game.create_inventory(2)
    inv[1].set_stack("upgrade-planner")
    surface.upgrade_area({ area = { { 39, -1 }, { 44, 2 } }, force = "player", item = inv[1] })
    local u1 = e1.get_upgrade_target()
    local u2 = e2.get_upgrade_target()
    inv.destroy()
    local ok = e1.to_be_upgraded() and e2.to_be_upgraded()
      and u1 and u1.name == shared.entity_name(t2_id, "gtu", 7)
      and u2 and u2.name == shared.entity_name(t2_id, "utu", 11)
    check("V5", ok, string.format("u1=%s u2=%s", tostring(u1 and u1.name), tostring(u2 and u2.name)))
  end

  -- V6: Blueprint capture & build preserves direction + port masks cleanly
  do
    local e1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 6), position = { 50.5, 0.5 }, direction = D.east, force = "player" })
    local e2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 3), position = { 52.5, 0.5 }, direction = D.south, force = "player" })
    local inv = game.create_inventory(2)
    inv[1].set_stack("blueprint")
    inv[1].create_blueprint({ surface = surface, force = "player", area = { { 49, -1 }, { 54, 2 } } })
    local bp_peer = surface.create_entity({ name = t1.source_pipe, position = { 60.5, 4.5 }, direction = D.south, force = "player" })
    local built = inv[1].build_blueprint({
      surface = surface,
      force = "player",
      position = { 60.5, 0.5 },
      build_mode = defines.build_mode.superforced,
      skip_fog_of_war = true,
      raise_built = true,
    })
    inv.destroy()
    local g_gtu = core.find_connector_at(surface, { 59.5, 0.5 }) or built[1]
    local ok = bp_peer.valid and e1.valid and e2.valid and (#built == 2)
      and built[1].valid and built[1].type == "entity-ghost"
      and built[2].valid and built[2].type == "entity-ghost"
      and (built[1].ghost_name == shared.entity_name(t1_id, "gtu", 6) or built[2].ghost_name == shared.entity_name(t1_id, "gtu", 6))
    check("V6", ok, string.format("bp_built=%d", #built))
  end

  -- V7: Ghost prototype placeable_by scaled counts
  do
    local g1 = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 15), position = { 70.5, 0.5 }, force = "player" })
    local g2 = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "utu", 11), position = { 72.5, 0.5 }, force = "player" })
    local p1 = g1.ghost_prototype.items_to_place_this[1]
    local p2 = g2.ghost_prototype.items_to_place_this[1]
    local ok = p1 and p1.name == shared.user_item_name(t1_id, "gtu") and p1.count == 3
      and p2 and p2.name == shared.user_item_name(t1_id, "utu") and p2.count == 2
    check("V7", ok, string.format("gtu_m15_cnt=%s utu_m11_cnt=%s", tostring(p1 and p1.count), tostring(p2 and p2.count)))
  end

  -- V8: Shared bitmask math, canonical mapping, parse_entity_name / parse_item_name & cost
  do
    local pe = shared.parse_entity_name(shared.entity_name(t1_id, "gtu", 7))
    local pu = shared.parse_entity_name(shared.auto_name(t1_id, "utu"))
    local pi = shared.parse_item_name(shared.user_item_name(t1_id, "gtu"))
    local pc = shared.parse_item_name(shared.cursor_item_name(t2_id, "utu", 11))
    local math_ok = (shared.rotate_mask_cw(1, 1) == 2)
      and (shared.rotate_mask_cw(1, -1) == 8)
      and (shared.flip_mask_h(2) == 8)
      and (shared.flip_mask_v(1) == 4)
      and (shared.item_cost("gtu", 0) == 1) and (shared.item_cost("gtu", 1) == 1)
      and (shared.item_cost("gtu", 3) == 1) and (shared.item_cost("gtu", 7) == 2) and (shared.item_cost("gtu", 15) == 3)
      and (shared.item_cost("utu", 0) == 1) and (shared.item_cost("utu", 1) == 1)
      and (shared.item_cost("utu", 3) == 1) and (shared.item_cost("utu", 7) == 2) and (shared.item_cost("utu", 15) == 3)
    local canon_ok = true
    for m = 1, 15 do
      local c = shared.canonical_for_world_mask("utu", m)
      if shared.local_to_world(c.local_mask, c.dir) ~= m then
        canon_ok = false
      end
    end
    local item_proto = prototypes.item[shared.user_item_name(t1_id, "gtu")]
    local proto_guard_ok = (shared.parse_item_name(item_proto) == nil)
      and (shared.parse_item_name(item_proto and item_proto.name) ~= nil)
    local parse_ok = pe and pe.tier == t1_id and pe.kind == "gtu" and pe.mask == 7
      and pu and pu.tier == t1_id and pu.kind == "utu" and pu.is_auto
      and pi and pi.tier == t1_id and pi.kind == "gtu" and pi.is_auto
      and pc and pc.tier == t2_id and pc.kind == "utu" and pc.mask == 11 and not pc.is_auto
      and proto_guard_ok
    check("V8", math_ok and canon_ok and parse_ok, "shared helpers verified")
  end

  -- V9: 4 chained GTUs & 4 chained UTUs in a line cost 4 each (1,1,1,1), not 6
  do
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local inv = player.get_main_inventory()
    inv.clear()
    inv.insert({ name = gtu_item, count = 10 })
    inv.insert({ name = utu_item, count = 10 })

    local pA = surface.create_entity({ name = reg_pipe, position = { 0.5, 20.5 }, force = "player" })
    pA.add_fluid(1, { name = FLUID_A, amount = 50 })
    local pB = surface.create_entity({ name = reg_pipe, position = { 3.5, 20.5 }, force = "player" })
    pB.add_fluid(1, { name = FLUID_A, amount = 50 })
    local pC = surface.create_entity({ name = reg_pipe, position = { 6.5, 20.5 }, force = "player" })
    pC.add_fluid(1, { name = FLUID_A, amount = 50 })
    local pD = surface.create_entity({ name = reg_pipe, position = { 9.5, 20.5 }, force = "player" })
    pD.add_fluid(1, { name = FLUID_A, amount = 50 })

    -- Place 4 chained GTUs in a single line (1, 1, 1, 1 -> remaining 9, 8, 7, 6)
    sim_build(gtu_item, { 0.5, 21.5 }, D.north)
    local after_1 = inv.get_item_count(gtu_item)
    sim_build(gtu_item, { 3.5, 21.5 }, D.north)
    local after_2 = inv.get_item_count(gtu_item)
    sim_build(gtu_item, { 6.5, 21.5 }, D.north)
    local after_3 = inv.get_item_count(gtu_item)
    sim_build(gtu_item, { 9.5, 21.5 }, D.north)
    local after_4 = inv.get_item_count(gtu_item)

    local c1 = core.find_connector_at(surface, { 0.5, 21.5 })
    local c2 = core.find_connector_at(surface, { 3.5, 21.5 })
    local c3 = core.find_connector_at(surface, { 6.5, 21.5 })
    local c4 = core.find_connector_at(surface, { 9.5, 21.5 })

    local m1 = core.get_connector_world_mask(c1)
    local m2 = core.get_connector_world_mask(c2)
    local m3 = core.get_connector_world_mask(c3)
    local m4 = core.get_connector_world_mask(c4)

    local s1 = c1 and c1.valid and c1.get_fluid_segment_id(1)
    local s2 = c2 and c2.valid and c2.get_fluid_segment_id(1)
    local s3 = c3 and c3.valid and c3.get_fluid_segment_id(1)
    local s4 = c4 and c4.valid and c4.get_fluid_segment_id(1)

    -- Place 4 chained UTUs in a single line (isolated at x=-40..-31, y=45.5 -> remaining 9, 8, 7, 6)
    sim_build(utu_item, { -40.5, 45.5 }, D.north)
    local ua1 = inv.get_item_count(utu_item)
    sim_build(utu_item, { -37.5, 45.5 }, D.north)
    local ua2 = inv.get_item_count(utu_item)
    sim_build(utu_item, { -34.5, 45.5 }, D.north)
    local ua3 = inv.get_item_count(utu_item)
    sim_build(utu_item, { -31.5, 45.5 }, D.north)
    local ua4 = inv.get_item_count(utu_item)

    local u1 = core.find_connector_at(surface, { -40.5, 45.5 })
    local u4 = core.find_connector_at(surface, { -31.5, 45.5 })
    local us1 = u1 and u1.valid and u1.get_fluid_segment_id(1)
    local us4 = u4 and u4.valid and u4.get_fluid_segment_id(1)

    local gtu_cost_ok = (after_1 == 9) and (after_2 == 8) and (after_3 == 7) and (after_4 == 6)
    local utu_cost_ok = (ua1 == 9) and (ua2 == 8) and (ua3 == 7) and (ua4 == 6) and (us1 ~= nil and us1 ~= false) and (us1 == us4)
    local ok = (s1 ~= nil and s1 ~= false) and (s1 == s2) and (s2 == s3) and (s3 == s4)
      and gtu_cost_ok and utu_cost_ok and (m1 == 2) and (m2 == 10) and (m3 == 10) and (m4 == 8)
    check("V9", ok, string.format("bus_segs=%s,%s,%s,%s masks=(%d,%d,%d,%d) gtu_inv=(%d,%d,%d,%d) utu_inv=(%d,%d,%d,%d)",
      tostring(s1), tostring(s2), tostring(s3), tostring(s4), m1, m2, m3, m4, after_1, after_2, after_3, after_4, ua1, ua2, ua3, ua4))
  end

  -- V10: Fluid isolation: two adjacent/opposing GTUs with different surface fluids MUST NOT autoconnect
  do
    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })

    local pA = surface.create_entity({ name = reg_pipe, position = { 10.5, 20.5 }, force = "player" })
    pA.add_fluid(1, { name = FLUID_A, amount = 50 })
    local pB = surface.create_entity({ name = reg_pipe, position = { 13.5, 20.5 }, force = "player" })
    pB.add_fluid(1, { name = FLUID_B, amount = 50 })

    local c1 = sim_build(shared.user_item_name(t1_id, "gtu"), { 10.5, 21.5 }, D.north)
    local c2 = sim_build(shared.user_item_name(t1_id, "gtu"), { 13.5, 21.5 }, D.north)

    local s1 = c1 and c1.valid and c1.get_fluid_segment_id(1)
    local s2 = c2 and c2.valid and c2.get_fluid_segment_id(1)
    local ok = c1.valid and c2.valid and (s1 ~= s2)
    check("V10", ok, string.format("isolated s1=%s s2=%s", tostring(s1), tostring(s2)))
  end

  -- V11: Third inline connector joins existing same-fluid underground pipeline cleanly
  do
    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })

    local g1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 20.5, 21.5 }, direction = D.north, force = "player" })
    local g3 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 26.5, 21.5 }, direction = D.north, force = "player" })
    g1.add_fluid(1, { name = FLUID_A, amount = 50 })
    local sp2 = surface.create_entity({ name = reg_pipe, position = { 23.5, 20.5 }, force = "player" })
    sp2.add_fluid(1, { name = FLUID_A, amount = 50 })
    local g2 = sim_build(shared.user_item_name(t1_id, "gtu"), { 23.5, 21.5 }, D.north, nil, nil, FLUID_A)
    local s1 = g1.get_fluid_segment_id(1)
    local s2 = g2 and g2.valid and g2.get_fluid_segment_id(1)
    local s3 = g3.get_fluid_segment_id(1)
    local ok = (s1 == s2) and (s2 == s3)
    check("V11", ok, string.format("inline_3=%s,%s,%s", tostring(s1), tostring(s2), tostring(s3)))
  end

  -- V12: Hover toggle twice without cursor re-selection (Ctrl+S -> Ctrl+S simulation)
  do
    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    local e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 30.5, 21.5 }, direction = D.north, force = "player" })
    local e1, ch1 = core.mutate_entity(e, 4, player) -- toggle S ON -> mask 5
    local m1 = core.get_connector_world_mask(e1)
    local e2, ch2 = core.mutate_entity(e1, 4, player) -- toggle S OFF -> mask 1
    local m2 = core.get_connector_world_mask(e2)
    check("V12", ch1 and ch2 and m1 == 5 and m2 == 1, string.format("m1=%d m2=%d", m1, m2))
  end

  -- V13: Guides dummy lifecycle + cfh-guide category prototypes (spawn near source_pipe/pipe-to-ground/cfh connector + clear)
  do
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
      return spec.scale and math.abs(spec.scale - 0.36) < 0.01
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
      and proto_icon_spec_ok(shared.entity_name(t1_id, "utu", 3))
      and ((not shared.HAS_UG_VALVE) or proto_icon_spec_ok(shared.VALVE_NAME))
      and proto_icon_spec_ok("cfh-ug-small-pump-1")

    -- Verify runtime higher-object-above overlay creation and cleanup on real GTU(S, world S port -> local mask 1)
    local ov_ent = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 41.5, 21.5 }, direction = D.south, force = "player" })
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

    local vg = surface.create_entity({ name = t1.source_pipe, position = { 40.5, 16.5 }, direction = D.north, force = "player" })
    local vb = surface.create_entity({ name = "pipe-to-ground", position = { 37.5, 16.5 }, direction = D.north, force = "player" })
    local vc = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 43.5, 21.5 }, direction = D.north, force = "player" })

    if is_mock then
      player.position = { x = 40.5, y = 21.5 }
    else
      player.teleport({ 40.5, 21.5 }, surface)
    end
    player.cursor_ghost = shared.user_item_name(t1_id, "gtu")
    guides.refresh_for_player(player)

    local spawned_cnt = #(storage.guides[player.index] and storage.guides[player.index].dummies or {})
    guides.clear(player.index)
    player.cursor_ghost = nil
    if is_mock then
      player.position = { x = 0, y = 0 }
    end

    local remaining = surface.find_entities_filtered({ area = { { 36, 15 }, { 45, 23 } } })
    local left_guides = 0
    for _, re in ipairs(remaining) do
      if shared.is_transient_entity(re.name) or re.name:match("^cfh%-guide%-") then
        left_guides = left_guides + 1
      end
    end
    local min_spawn = (shared.IS_NULLIUS and shared.ISOLATE_PIPE_TIERS) and 2 or 3
    check("V13", proto_cat_ok and vg.valid and vb.valid and vc.valid and spawned_cnt >= min_spawn and left_guides == 0,
      string.format("cat=%s spawned=%d left=%d", tostring(proto_cat_ok), spawned_cnt, left_guides))
  end

  -- V14: Health ratio preservation across port toggle & tier upgrade
  do
    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    inv.insert({ name = shared.user_item_name(t2_id, "gtu"), count = 10 })

    local e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 50.5, 21.5 }, direction = D.north, force = "player" })
    e.health = e.max_health * 0.5
    local e_tog = core.mutate_entity(e, 2, player)
    local r1 = core.get_health_ratio(e_tog)
    local e_up = core.replace_connector(e_tog, t2_id, "gtu", core.get_connector_world_mask(e_tog), e_tog.direction)
    core.set_health_ratio(e_up, r1)
    local r2 = core.get_health_ratio(e_up)
    local ok = math.abs(r1 - 0.5) < 0.05 and math.abs(r2 - 0.5) < 0.05 and (e_up.max_health == t2.max_health)
    check("V14", ok, string.format("r1=%.2f r2=%.2f max_hp=%s", r1, r2, tostring(e_up.max_health)))
  end

  -- V15: Paired toggle on opposing CFH connectors (enable & disable affects both sides, vanilla unaffected)
  do
    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })

    local a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 60.5, 21.5 }, direction = D.north, force = "player" })
    local b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 64.5, 21.5 }, direction = D.north, force = "player" })
    local v = surface.create_entity({ name = t1.source_pipe, position = { 56.5, 21.5 }, direction = D.west, force = "player" })

    -- Toggle East ON on `a` -> should also open West on `b`
    local a1 = core.mutate_entity(a, 2, player)
    local b_now = core.find_connector_at(surface, { 64.5, 21.5 })
    local ma1 = core.get_connector_world_mask(a1)
    local mb1 = core.get_connector_world_mask(b_now)

    -- Toggle East OFF on `a1` -> should also close West on `b_now`
    local a2 = core.mutate_entity(a1, 2, player)
    local b_after = core.find_connector_at(surface, { 64.5, 21.5 })
    local ma2 = core.get_connector_world_mask(a2)
    local mb2 = core.get_connector_world_mask(b_after)

    local ok = (ma1 == 3) and (mb1 == 9) and (ma2 == 1) and (mb2 == 1) and v.valid
    check("V15", ok, string.format("on=(%d,%d) off=(%d,%d)", ma1, mb1, ma2, mb2))
  end

  -- V16: Tier upgrade fast_replace preserves surface orientation + UG mask, cursor storage-tank no auto-rotate, no duplicate entity stacking
  do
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

    local old_e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 70.5, 21.5 }, direction = D.east, force = "player" })
    local can_fr = surface.can_fast_replace({ name = shared.auto_name(t2_id, "gtu"), position = { 70.5, 21.5 }, direction = D.north, force = "player" })
    local replaced = sim_build(shared.user_item_name(t2_id, "gtu"), { 70.5, 21.5 }, D.north)
    local u_built = sim_build(shared.user_item_name(t1_id, "utu"), { 75.5, 21.5 }, D.north)

    local cnt_gtu = #surface.find_entities_filtered({ position = { 70.5, 21.5 } })
    local cnt_utu = #surface.find_entities_filtered({ position = { 75.5, 21.5 } })
    local ok = no_autorot_ok and can_fr
      and replaced and replaced.valid and replaced.direction == D.east and core.get_connector_world_mask(replaced) == 10
      and shared.parse_entity_name(replaced.name).tier == t2_id
      and u_built and u_built.valid and cnt_gtu == 1 and cnt_utu == 1
    check("V16", ok, string.format("tank=%s fr=%s dir=%s wmask=%d cnt=(%d,%d)",
      tostring(no_autorot_ok), tostring(can_fr), tostring(replaced and replaced.direction),
      replaced and core.get_connector_world_mask(replaced) or -1, cnt_gtu, cnt_utu))
  end

  -- V17: Hand build on pipe end connects automatically (`pipe` neighbor surface + opposing UG)
  do
    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })

    local sp = surface.create_entity({ name = reg_pipe, position = { 80.5, 20.5 }, force = "player" })
    sp.add_fluid(1, { name = FLUID_A, amount = 50 })
    local opp = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 84.5, 21.5 }, direction = D.north, force = "player" })
    local built = sim_build(shared.user_item_name(t1_id, "gtu"), { 80.5, 21.5 }, D.north)
    local ok = built and built.valid and (built.get_fluid_segment_id(1) == opp.get_fluid_segment_id(1)) and (sp.get_fluid_segment_id(1) == built.get_fluid_segment_id(1))
    check("V17", ok, "surface+ug autoconnect")
  end

  -- V18: Explicit cursor mask & ghost entity toggle (no inventory mutation for ghosts)
  do
    local inv = player.get_main_inventory()
    inv.clear()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 5 })

    local gh = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 1), position = { 90.5, 21.5 }, direction = D.north, force = "player" })
    local gh2, ch = core.mutate_entity(gh, 2, player)
    local items_left = core.count_player_item(player, shared.user_item_name(t1_id, "gtu"))
    local ok = ch and gh2 and gh2.valid and core.get_connector_world_mask(gh2) == 3 and (items_left == 5)
    check("V18", ok, string.format("ghost_mask=%d items_left=%d", gh2 and core.get_connector_world_mask(gh2) or -1, items_left))
  end

  -- V19: Settings paste copies world mask cleanly + orphaned *-auto cleanup
  do
    local inv = player.get_main_inventory()
    inv.insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })
    local src = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 100.5, 21.5 }, direction = D.north, force = "player" })
    local dst = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 104.5, 21.5 }, direction = D.north, force = "player" })
    core.handle_settings_paste(src, dst, player)
    local dst_after = core.find_connector_at(surface, { 104.5, 21.5 })

    local dup_a = surface.create_entity({ name = shared.auto_name(t1_id, "utu"), position = { 112.5, 21.5 }, direction = D.north, force = "player" })
    local dup_m = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 3), position = { 112.5, 21.5 }, direction = D.north, force = "player" })
    core.cleanup_orphaned_auto_entities()
    local rem = surface.find_entities_filtered({ position = { 112.5, 21.5 } })
    local cleanup_ok = dup_m.valid and (not dup_a.valid) and (#rem == 1) and (rem[1].name == shared.entity_name(t1_id, "utu", 3))

    local ok = dst_after and dst_after.valid and core.get_connector_world_mask(dst_after) == 7 and cleanup_ok
    check("V19", ok, string.format("dst_mask=%d cleanup=%s",
      dst_after and core.get_connector_world_mask(dst_after) or -1, tostring(cleanup_ok)))
  end

  -- V20: Scaled item cost accounting (GTU & UTU max(1,k-1), toggle deduct/refund, insufficient-items block, upgrade budget)
  do
    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_t2   = shared.user_item_name(t2_id, "gtu")

    inv.clear()
    inv.insert({ name = gtu_item, count = 4 })

    -- Build GTU stub (mask 1 -> cost 1), toggle +E (3->cost 1, free 2nd!), +S (7->cost 2), +W (15->cost 3)
    local ge = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 40.5 }, direction = D.north, force = "player" })
    inv.remove({ name = gtu_item, count = 1 }) -- left: 3
    ge = core.mutate_entity(ge, 2, player) -- 2 ports: cost still 1, delta 0 -> left 3
    local c_after_2 = inv.get_item_count(gtu_item)
    ge = core.mutate_entity(ge, 4, player) -- 3 ports: cost 2, delta -1 -> left 2
    ge = core.mutate_entity(ge, 8, player) -- 4 ports: cost 3, delta -1 -> left 1
    local c_after_4 = inv.get_item_count(gtu_item)

    -- Refund check: toggle W OFF -> mask 7 (3 ports, cost 2, delta +1 -> left 2)
    ge = core.mutate_entity(ge, 8, player)
    local c_refund = inv.get_item_count(gtu_item)

    -- Insufficient check: try toggle W back ON when only 0 left!
    inv.remove({ name = gtu_item, count = c_refund }) -- left: 0
    if is_mock then player._last_flying_text = nil end
    local ge_blocked, ch_blocked = core.mutate_entity(ge, 8, player)
    local msg_ok = true
    if is_mock then
      local ft = player._last_flying_text
      local tx = ft and ft.text
      msg_ok = (tx ~= nil) and (tx[1] == "cfh.not-enough-items") and (type(tx[2]) == "table") and (tx[2][1] == "item-name.cfh-gtu")
    end
    local blocked_ok = (not ch_blocked) and core.get_connector_world_mask(ge_blocked) == 7 and msg_ok

    -- UTU scaling check: 1 port -> cost 1, 2 ports -> cost 1 (free 2nd!), 3 ports -> cost 2 (-1 item), 4 ports -> cost 3 (-1 item)
    inv.clear()
    inv.insert({ name = utu_item, count = 2 })
    local ue = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 5.5, 40.5 }, direction = D.north, force = "player" })
    ue = core.mutate_entity(ue, 2, player) -- 2 ports: cost still 1, delta 0 -> 2 left
    local u_left_2ports = inv.get_item_count(utu_item)
    ue = core.mutate_entity(ue, 4, player) -- 3 ports: cost 2, delta -1 -> 1 left
    local u_left_3ports = inv.get_item_count(utu_item)
    ue = core.mutate_entity(ue, 8, player) -- 4 ports: cost 3, delta -1 -> 0 left
    local u_left_4ports = inv.get_item_count(utu_item)

    -- Unaffordable T1->T2 upgrade rollback check (T1 mask 15 cost=3, only 2 T2 items -> must roll back!)
    inv.clear()
    inv.insert({ name = gtu_t2, count = 2 })
    local up_target = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 15), position = { 10.5, 40.5 }, direction = D.north, force = "player" })
    local up_res = sim_build(gtu_t2, { 10.5, 40.5 }, D.north)
    local rollback_ok = up_res and up_res.valid
      and shared.parse_entity_name(up_res.name).tier == t1_id
      and inv.get_item_count(gtu_t2) == 2
      and inv.get_item_count(gtu_item) == 0

    local ok = (c_after_2 == 3) and (c_after_4 == 1) and (c_refund == 2) and blocked_ok
      and (u_left_2ports == 2) and (u_left_3ports == 1) and (u_left_4ports == 0)
      and rollback_ok
    check("V20", ok, string.format(
      "gtu=(%d,%d,%d) blk=%s utu=(%d,%d,%d) rb=%s",
      c_after_2, c_after_4, c_refund, tostring(blocked_ok), u_left_2ports, u_left_3ports, u_left_4ports, tostring(rollback_ok)
    ))
  end

  -- V21: Unified connector/valve/pump reach (`underpipe + 1 + tier * 2`), underground valve & small pump flow + Nullius/configurable-valves checks
  do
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

    -- Test exact UTU & GTU boundary: connects at distance == D, does NOT connect at D + 1
    local u1 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 2), position = { 0.5, 60.5 }, direction = D.north, force = "player" })
    local u2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 0.5 + utu_d, 60.5 }, direction = D.north, force = "player" })
    local u3_too_far = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 0.5 + utu_d + 1, 62.5 }, direction = D.north, force = "player" })
    local u0_base = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 2), position = { 0.5, 62.5 }, direction = D.north, force = "player" })
    u1.add_fluid(1, { name = FLUID_A, amount = 50 })

    local g1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 64.5 }, direction = D.north, force = "player" })
    local g2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 0.5 + gtu_d, 64.5 }, direction = D.north, force = "player" })
    local g3_too_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 0.5 + gtu_d + 1, 66.5 }, direction = D.north, force = "player" })
    local g0_base = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 66.5 }, direction = D.north, force = "player" })
    g1.add_fluid(1, { name = FLUID_A, amount = 50 })

    local boundary_ok = (u1.get_fluid_segment_id(1) == u2.get_fluid_segment_id(1))
      and (u0_base.get_fluid_segment_id(1) ~= u3_too_far.get_fluid_segment_id(1))
      and (g1.get_fluid_segment_id(1) == g2.get_fluid_segment_id(1))
      and (g0_base.get_fluid_segment_id(1) ~= g3_too_far.get_fluid_segment_id(1))

    -- Valve (vanilla only) + Underground Small Pump exist & connect South(input) -> North(output)
    local actual_rate = 0
    local valve_ok
    if shared.HAS_UG_VALVE then
      local v_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 40.5, 57.5 }, direction = D.north, force = "player" })
      local v_ent = surface.create_entity({ name = shared.VALVE_NAME, position = { 40.5, 60.5 }, direction = D.north, force = "player" })
      local v_in  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 40.5, 63.5 }, direction = D.north, force = "player" })
      local v_neighbors = (v_ent.valid and v_ent.fluidbox_neighbours and v_ent.fluidbox_neighbours[1]) or {}
      local v_proto = prototypes.entity[shared.VALVE_NAME]
      actual_rate = v_proto and v_proto.get_valve_flow_rate() or -1
      local setting_rate = settings.startup["cfh-ug-valve-flow-rate"] and settings.startup["cfh-ug-valve-flow-rate"].value or 0
      local exp_rate = 5
      if setting_rate > 0 then
        exp_rate = setting_rate / 60
      elseif shared.IS_NULLIUS and prototypes.entity["nullius-one-way-valve"] then
        exp_rate = prototypes.entity["nullius-one-way-valve"].get_valve_flow_rate()
      end
      local rate_ok = (math.abs(actual_rate - exp_rate) < 0.001)
      valve_ok = v_in.valid and v_ent.valid and v_out.valid and (v_ent.type == "valve") and (#v_neighbors == 2) and rate_ok
    else
      valve_ok = (prototypes.entity[shared.VALVE_NAME] == nil)
        and (prototypes.entity[shared.VALVE_NAME .. "-auto"] == nil)
        and (prototypes.item[shared.VALVE_NAME] == nil)
        and (prototypes.recipe[shared.VALVE_NAME] == nil)
    end

    local p_ent = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 45.5, 60.5 }, direction = D.north, force = "player" })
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

    local ok = reach_ok and boundary_ok and valve_ok and pump_ok and cv_ok and nullius_ok and stack_ok
    check("V21", ok, string.format(
      "reach=(%d,%d) boundary=%s valve=%s(%.1f/s) pump=%s cv=%s nullius=%s stack=(%d==%d)",
      gtu_d, utu_d, tostring(boundary_ok), tostring(valve_ok), actual_rate * 60, tostring(pump_ok), tostring(cv_ok), tostring(nullius_ok),
      gtu_item_p and gtu_item_p.stack_size or -1, ref_pipe_item and ref_pipe_item.stack_size or -1
    ))
  end

  -- V22: Native pipette resolves to base user_item (`*-gtu` / `*-utu`) & cursor helpers conserve items (0 loss)
  do
    local inv = player.get_main_inventory()
    local cs = player.cursor_stack
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_cursor = shared.cursor_item_name(t1_id, "gtu", 3)

    local ge = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 0.5, 80.5 }, direction = D.north, force = "player" })
    local ue = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 11), position = { 10.5, 80.5 }, direction = D.north, force = "player" })

    -- 1) Placed entity prototypes resolve pipette target (`items_to_place_this`) to base user_item, and handle_pipette override is removed
    local gp = ge.prototype.items_to_place_this and ge.prototype.items_to_place_this[1]
    local up = ue.prototype.items_to_place_this and ue.prototype.items_to_place_this[1]
    local base_pipette_ok = (core.handle_pipette == nil)
      and gp and (gp.name == gtu_item)
      and up and (up.name == utu_item)

    -- 2) Single-stack cursor return conserves all 50 items
    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    inv.insert({ name = gtu_item, count = 50 })
    local st1 = inv.find_item_stack(gtu_item)
    cs.swap_stack(st1)
    local ret_single_ok = core.safe_return_cursor_to_inventory(player)
    local cnt_single = core.count_player_item(player, gtu_item)
    local single_ok = ret_single_ok and (cnt_single == 50) and (not cs.valid_for_read)

    -- 3) Multi-stack cursor return conserves all 150 items
    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    inv.insert({ name = utu_item, count = 150 })
    local st2 = inv.find_item_stack(utu_item)
    cs.swap_stack(st2)
    local ret_multi_ok = core.safe_return_cursor_to_inventory(player)
    local cnt_multi = core.count_player_item(player, utu_item)
    local multi_ok = ret_multi_ok and (cnt_multi == 150) and (not cs.valid_for_read)

    -- 4) Restore cursor to user_item after manual build conserves real stack (42) and restores ghost safely (0 items)
    inv.clear()
    cs.clear()
    player.cursor_ghost = gtu_cursor
    core.restore_cursor_to_user_item(player, { tier = t1_id, kind = "gtu", is_auto = false, mask = 3, user_item = gtu_item })
    local cg = player.cursor_ghost
    local cg_name = cg and (type(cg) == "string" and cg or (type(cg.name) == "string" and cg.name or (cg.name and cg.name.name))) or nil
    local ghost_ok = (core.count_player_item(player, gtu_item) == 0) and (not cs.valid_for_read) and (cg_name == gtu_item)

    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    inv.insert({ name = gtu_item, count = 42 })
    cs.set_stack({ name = gtu_cursor, count = 1 })
    core.restore_cursor_to_user_item(player, { tier = t1_id, kind = "gtu", is_auto = false, mask = 3, user_item = gtu_item })
    local cnt_restore = core.count_player_item(player, gtu_item)
    local restore_ok = (cnt_restore == 42) and cs.valid_for_read and (cs.name == gtu_item) and (cs.count == 42)

    cs.clear()
    player.cursor_ghost = nil

    local ok = base_pipette_ok and single_ok and multi_ok and ghost_ok and restore_ok
    check("V22", ok, string.format(
      "base=%s single=%d multi=%d ghost=%s restore=%d",
      tostring(base_pipette_ok), cnt_single, cnt_multi, tostring(ghost_ok), cnt_restore
    ))
  end

  -- V23: Autopair connect and autoconnect fallback prevent cross-fluid connections (manual pairing still works)
  do
    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.clear()
    inv.insert({ name = gtu_item, count = 40 })
    inv.insert({ name = utu_item, count = 40 })

    -- (a) Autopair blocks conflicting GTU peer, while manual second-side toggle still pairs cleanly
    surface.create_entity({ name = reg_pipe, position = { 0.5, 95.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 4.5, 95.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    local gA = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 96.5 }, direction = D.north, force = "player" })
    local gB = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 4.5, 96.5 }, direction = D.north, force = "player" })

    gA = core.mutate_entity(gA, 2, player)
    local autopair_blocked_ok = gA and gA.valid and gB and gB.valid
      and (core.get_connector_world_mask(gA) == 2)
      and (core.get_connector_world_mask(gB) == 0)
      and (count_connected_underground(gA) == 0)

    gB = core.mutate_entity(gB, 8, player)
    local manual_pair_ok = gA and gA.valid and gB and gB.valid
      and (core.get_connector_world_mask(gB) == 8)
      and (count_connected_underground(gA) == 1)

    -- (b) Autopair skips incompatible middle perpendicular GTU and pairs with same-fluid peer beyond
    surface.create_entity({ name = reg_pipe, position = { 10.5, 99.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 12.5, 99.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 14.5, 99.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local sA1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 10.5, 100.5 }, direction = D.north, force = "player" })
    local sMid = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 12.5, 100.5 }, direction = D.north, force = "player" })
    local sA2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 14.5, 100.5 }, direction = D.north, force = "player" })

    sA1 = core.mutate_entity(sA1, 2, player)
    sA2 = core.find_connector_at(surface, { 14.5, 100.5 })
    local skip_ok = sA1 and sA1.valid and sMid and sMid.valid and sA2 and sA2.valid
      and (core.get_connector_world_mask(sA1) == 2)
      and (core.get_connector_world_mask(sMid) == 0)
      and (core.get_connector_world_mask(sA2) == 8)
      and (sA1.get_fluid_segment_id(1) == sA2.get_fluid_segment_id(1))
      and (sA1.get_fluid_segment_id(1) ~= sMid.get_fluid_segment_id(1))

    -- (c) Autoconnect fallback strips bit pointing directly into active opposing conflicting peer
    surface.create_entity({ name = reg_pipe, position = { 30.5, 104.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 30.5, 105.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = reg_pipe, position = { 25.5, 105.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })

    local proj_mask = core.compute_projected_mask(surface, { 26.5, 105.5 }, t1_id, "gtu", D.west)
    local built_fallback = sim_build(gtu_item, { 26.5, 105.5 }, D.west)
    local fallback_ok = (proj_mask == 0)
      and built_fallback and built_fallback.valid
      and (core.get_connector_world_mask(built_fallback) == 0)
      and (count_connected_underground(built_fallback) == 0)

    -- (d) Empty pumps with different fluid filters block autopair across adjacent empty GTUs
    local pump_name = prototypes.entity["pump"] and "pump" or nil
    if not pump_name then
      for ename, ep in pairs(prototypes.entity) do
        if ep.type == "pump" and ep.tile_width == 1 and ep.tile_height == 2 then
          pump_name = ename
          break
        end
      end
    end
    local pump1 = pump_name and surface.create_entity({ name = pump_name, position = { 60.5, 98.0 }, direction = D.north, force = "player" }) or nil
    local pump2 = pump_name and surface.create_entity({ name = pump_name, position = { 64.5, 98.0 }, direction = D.north, force = "player" }) or nil
    if pump1 and pump2 then
      pump1.set_fluid_filter(1, FLUID_A)
      pump2.set_fluid_filter(1, FLUID_B)
    end
    local gp1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 60.5, 99.5 }, direction = D.north, force = "player" })
    local gp2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 64.5, 99.5 }, direction = D.north, force = "player" })
    local detected_ok = (pump1 ~= nil)
      and (core.get_entity_fluid_id(gp1) == FLUID_A)
      and (core.get_entity_fluid_id(gp2) == FLUID_B)
    gp1 = core.mutate_entity(gp1, 2, player)
    local filter_block_ok = detected_ok and gp1 and gp1.valid and gp2 and gp2.valid
      and (core.get_connector_world_mask(gp1) == 2)
      and (core.get_connector_world_mask(gp2) == 0)

    local ok = autopair_blocked_ok and manual_pair_ok and skip_ok and fallback_ok and filter_block_ok
    check("V23", ok, string.format(
      "autopair_blk=%s manual=%s skip=%s fallback=%s(proj=%d) filter_blk=%s",
      tostring(autopair_blocked_ok), tostring(manual_pair_ok), tostring(skip_ok),
      tostring(fallback_ok), proj_mask, tostring(filter_block_ok)
    ))
  end

  -- V24: Empty consumer/producer & multi-hop fluid-system isolation (autoconnect, autopair, ghosts)
  -- Layout:
  --   I(a)_top
  --   I(a)_bot   I(b)_bot   x (gtu on empty machine port for fluid a)
  -- Verifies x connects/autopairs to I(a)_bot, skipping I(b)_bot, with 0 fluid in pipes/machines.
  do
    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.clear()
    inv.insert({ name = gtu_item, count = 40 })
    inv.insert({ name = utu_item, count = 40 })

    local function find_dual_fluid_setup()
      if prototypes.entity["chemical-plant"] and prototypes.recipe["sulfur"] then
        return prototypes.entity["chemical-plant"], "sulfur"
      end
      for rname, rp in pairs(prototypes.recipe) do
        local fset, fcnt = {}, 0
        for _, ing in ipairs(rp.ingredients or {}) do
          if ing.type == "fluid" and not fset[ing.name] then
            fset[ing.name] = true
            fcnt = fcnt + 1
          end
        end
        for _, prd in ipairs(rp.products or {}) do
          if prd.type == "fluid" and not fset[prd.name] then
            fset[prd.name] = true
            fcnt = fcnt + 1
          end
        end
        if fcnt >= 2 and rp.category then
          for _, ep in pairs(prototypes.entity) do
            if ep.type == "assembling-machine" and ep.crafting_categories and ep.crafting_categories[rp.category]
              and ep.fluidbox_prototypes and #ep.fluidbox_prototypes >= 2
              and ep.tile_width <= 5 and ep.tile_height <= 5 then
              return ep, rname
            end
          end
        end
      end
      return nil, nil
    end

    local function align_center(x, y, ep)
      local ax = (ep.tile_width % 2 == 0) and math.floor(x + 0.5) or (math.floor(x) + 0.5)
      local ay = (ep.tile_height % 2 == 0) and math.floor(y + 0.5) or (math.floor(y) + 0.5)
      return { x = ax, y = ay }
    end

    local function read_port(machine, target_fluid)
      for i = 1, (machine.fluids_count or 0) do
        local flt = machine.get_fluid_filter(i)
        if flt and flt.name and (not target_fluid or flt.name == target_fluid) then
          local conns = machine.get_fluid_box_pipe_connections(i)
          local c = conns and conns[1]
          if c and c.connection_type == "normal" and c.target_position and c.position then
            local tx = math.floor(c.target_position.x) + 0.5
            local ty = math.floor(c.target_position.y) + 0.5
            local px = math.floor(c.position.x) + 0.5
            local py = math.floor(c.position.y) + 0.5
            local dx = px - tx
            local dy = py - ty
            local gdir = D.north
            if math.abs(dx) >= math.abs(dy) then
              gdir = (dx > 0) and D.east or D.west
            else
              gdir = (dy > 0) and D.south or D.north
            end
            return {
              fluid = flt.name,
              ox = tx - machine.position.x,
              oy = ty - machine.position.y,
              dir = gdir,
            }
          end
        end
      end
      return nil
    end

    local mproto, rname = find_dual_fluid_setup()
    local probe_m = mproto and surface.create_entity({
      name = mproto.name,
      position = align_center(0.5, 145.5, mproto),
      direction = D.north,
      force = "player",
      recipe = rname,
    }) or nil
    local pa = probe_m and read_port(probe_m, nil) or nil
    local pb = nil
    if probe_m and pa then
      for i = 1, (probe_m.fluids_count or 0) do
        local flt = probe_m.get_fluid_filter(i)
        if flt and flt.name and flt.name ~= pa.fluid then
          pb = read_port(probe_m, flt.name)
          if pb then break end
        end
      end
    end
    if probe_m and probe_m.valid then probe_m.destroy() end

    -- Run sub-cases (a) autoconnect, (b) autopair, (c) ghost autoconnect
    local function run_layout(row_y, mode)
      if not (mproto and pa and pb) then return false end
      local is_ghost = (mode == "ghost")
      local col_a = 0.5
      local col_b = 3.5
      local col_x = 6.5

      local function spawn_machine(pos, mdir)
        if is_ghost then
          return surface.create_entity({
            name = "entity-ghost",
            inner_name = mproto.name,
            position = pos,
            direction = mdir,
            force = "player",
            recipe = rname,
          })
        end
        return surface.create_entity({
          name = mproto.name,
          position = pos,
          direction = mdir,
          force = "player",
          recipe = rname,
        })
      end

      local function spawn_conn(kind, world_mask, pos, dir)
        local lmask = (kind == "gtu") and shared.world_to_local(world_mask, dir) or shared.canonical_for_world_mask("utu", world_mask).local_mask
        local udir = (kind == "gtu") and dir or shared.canonical_for_world_mask("utu", world_mask).dir
        local cname = shared.entity_name(t1_id, kind, lmask)
        if is_ghost then
          return surface.create_entity({
            name = "entity-ghost",
            inner_name = cname,
            position = pos,
            direction = udir,
            force = "player",
          })
        end
        return surface.create_entity({
          name = cname,
          position = pos,
          direction = udir,
          force = "player",
        })
      end

      -- Machine 1 (I(a)) North of row_y
      local m1_pos = align_center(col_a - pa.ox, row_y - 5 - pa.oy, mproto)
      local m1 = spawn_machine(m1_pos, D.north)
      local pa1 = read_port(m1, pa.fluid)
      local ia_top_pos = { col_a, m1.position.y + pa1.oy }
      spawn_conn("gtu", 4, ia_top_pos, pa1.dir) -- South underground port
      spawn_conn("utu", 5, { col_a, row_y }, D.north) -- I(a)_bot N+S

      -- Machine 2 (I(b)) South of row_y
      local m2_pos = align_center(col_b - pb.ox, row_y + 5 - pb.oy, mproto)
      local m2 = spawn_machine(m2_pos, D.north)
      local pb2 = read_port(m2, pb.fluid)
      local ib_top_pos = { col_b, m2.position.y + pb2.oy }
      spawn_conn("gtu", 1, ib_top_pos, pb2.dir) -- North underground port
      spawn_conn("utu", 5, { col_b, row_y }, D.north) -- I(b)_bot N+S

      -- Machine 3 (x consumer/producer of fluid a) oriented so body extends East/South away from col_b
      local xdir = (pa.ox > 0) and D.south or D.north
      local px_off = (pa.ox > 0) and { ox = -pa.ox, oy = -pa.oy, dir = shared.opposite_dir(pa.dir) } or pa
      local m3_pos = align_center(col_x - px_off.ox, row_y - px_off.oy, mproto)
      local m3 = spawn_machine(m3_pos, xdir)
      local pa3 = read_port(m3, pa.fluid)
      local x_pos = { m3.position.x + pa3.ox, m3.position.y + pa3.oy }

      local x_ent
      if mode == "autoconnect" then
        x_ent = sim_build(gtu_item, x_pos, pa3.dir)
      elseif mode == "autopair" then
        x_ent = surface.create_entity({
          name = shared.entity_name(t1_id, "gtu", 0),
          position = x_pos,
          direction = pa3.dir,
          force = "player",
        })
        x_ent = core.mutate_entity(x_ent, 8, player)
      else
        local raw_gh = surface.create_entity({
          name = "entity-ghost",
          inner_name = shared.auto_name(t1_id, "gtu"),
          position = x_pos,
          direction = pa3.dir,
          force = "player",
        })
        x_ent = core.apply_on_built(raw_gh, player, { tier = t1_id, kind = "gtu", is_auto = true }, nil, nil)
      end

      local ia_bot = core.find_connector_at(surface, { col_a, row_y })
      local ib_bot = core.find_connector_at(surface, { col_b, row_y })
      if not (x_ent and x_ent.valid and ia_bot and ia_bot.valid and ib_bot and ib_bot.valid) then
        return false
      end

      local mx = core.get_connector_world_mask(x_ent)
      local ma = core.get_connector_world_mask(ia_bot)
      local mb = core.get_connector_world_mask(ib_bot)
      local masks_ok = (mx == 8) and (ma == 7) and (mb == 5)
      if is_ghost then
        return masks_ok
      end
      local sa = ia_bot.get_fluid_segment_id(1)
      local sb = ib_bot.get_fluid_segment_id(1)
      local sx = x_ent.get_fluid_segment_id(1)
      return masks_ok and (sx ~= nil) and (sx == sa) and (sx ~= sb)
    end

    local auto_ok = run_layout(150.5, "autoconnect")
    local pair_ok = run_layout(170.5, "autopair")
    local ghost_ok = run_layout(190.5, "ghost")

    local ok = auto_ok and pair_ok and ghost_ok
    check("V24", ok, string.format(
      "auto=%s autopair=%s ghost=%s recipe=%s fluids=(%s,%s)",
      tostring(auto_ok), tostring(pair_ok), tostring(ghost_ok),
      tostring(rname), tostring(pa and pa.fluid), tostring(pb and pb.fluid)
    ))
  end

  -- V25: Pipe tier isolation (`cfh-isolate-pipe-tiers`)
  do
    local inv = player.get_main_inventory()
    local gtu_t1 = shared.user_item_name(t1_id, "gtu")
    local gtu_t2 = shared.user_item_name(t2_id, "gtu")
    inv.clear()
    inv.insert({ name = gtu_t1, count = 20 })
    inv.insert({ name = gtu_t2, count = 20 })

    if shared.ISOLATE_PIPE_TIERS then
      -- (a) Different-tier connectors do not connect underground (manual or autopair) and tunnel past each other
      local m1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 212.5 }, direction = D.north, force = "player" })
      local m2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 8), position = { 3.5, 212.5 }, direction = D.north, force = "player" })
      m1.add_fluid(1, { name = FLUID_A, amount = 50 })
      local ug_manual_iso = (count_connected_underground(m1) == 0) and (m1.get_fluid_segment_id(1) ~= m2.get_fluid_segment_id(1))

      local g_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 210.5 }, direction = D.north, force = "player" })
      local g_t2_mid = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 8), position = { 2.5, 210.5 }, direction = D.north, force = "player" })
      local g_t1_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 5.5, 210.5 }, direction = D.north, force = "player" })
      g_t1 = core.mutate_entity(g_t1, 2, player)
      g_t1_far = core.find_connector_at(surface, { 5.5, 210.5 })
      local tunnel_ok = g_t1 and g_t1.valid and g_t2_mid and g_t2_mid.valid and g_t1_far and g_t1_far.valid
        and (core.get_connector_world_mask(g_t1) == 2)
        and (core.get_connector_world_mask(g_t2_mid) == 8)
        and (core.get_connector_world_mask(g_t1_far) == 8)
        and (g_t1.get_fluid_segment_id(1) == g_t1_far.get_fluid_segment_id(1))
        and (g_t1.get_fluid_segment_id(1) ~= g_t2_mid.get_fluid_segment_id(1))

      local blk_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 12.5, 214.5 }, direction = D.north, force = "player" })
      local built_t2 = sim_build(gtu_t2, { 15.5, 214.5 }, D.north)
      local auto_iso = blk_t1.valid and built_t2 and built_t2.valid
        and (count_connected_underground(built_t2) == 0)
        and (blk_t1.get_fluid_segment_id(1) ~= built_t2.get_fluid_segment_id(1))

      -- (b) Different-tier pipes/GTUs do not connect aboveground
      local rp1 = surface.create_entity({ name = reg_pipe, position = { 25.5, 209.5 }, force = "player" })
      local ag_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 0), position = { 25.5, 210.5 }, direction = D.north, force = "player" })
      rp1.add_fluid(1, { name = FLUID_A, amount = 50 })
      local ag_iso = (rp1.get_fluid_segment_id(1) ~= ag_t2.get_fluid_segment_id(1))
      if shared.IS_NULLIUS and t2.regular_pipe_item and prototypes.entity[t2.regular_pipe_item] then
        local np1 = surface.create_entity({ name = reg_pipe, position = { 30.5, 209.5 }, force = "player" })
        local np2 = surface.create_entity({ name = t2.regular_pipe_item, position = { 30.5, 210.5 }, force = "player" })
        np1.add_fluid(1, { name = FLUID_A, amount = 50 })
        ag_iso = ag_iso and (np1.get_fluid_segment_id(1) ~= np2.get_fluid_segment_id(1))
      end

      -- (c) Storage tanks still connect to both tiers
      local tank = surface.create_entity({ name = "storage-tank", position = { 40.5, 210.5 }, direction = D.north, force = "player" })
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
      local g_only_t1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 55.5, 210.5 }, direction = D.north, force = "player" })
      local g_only_t2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 4), position = { 58.5, 210.5 }, direction = D.north, force = "player" })
      local specs = guides.build_dummy_specs(surface, { x = 57.5, y = 210.5 }, {
        tier = t2_id,
        kind = "gtu",
        reach = shared.tier_distance(t2_id, "gtu"),
        category = shared.tier_connection_category(t2_id),
      }, 16, nil)
      local saw_t1, saw_t2 = false, false
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.y - 210.5) < 0.2 then
          if math.abs(sp.position.x - 55.5) < 0.2 then saw_t1 = true end
          if math.abs(sp.position.x - 58.5) < 0.2 then saw_t2 = true end
        end
      end
      local guides_iso = g_only_t1.valid and g_only_t2.valid and (not saw_t1) and saw_t2

      local ok = ug_manual_iso and tunnel_ok and auto_iso and ag_iso and tank_ok and guides_iso
      check("V25", ok, string.format(
        "iso=true manual=%s tunnel=%s auto=%s ag=%s tank=%s guides=%s",
        tostring(ug_manual_iso), tostring(tunnel_ok), tostring(auto_iso),
        tostring(ag_iso), tostring(tank_ok), tostring(guides_iso)
      ))
    else
      local c1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 210.5 }, direction = D.north, force = "player" })
      local c2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 8), position = { 3.5, 210.5 }, direction = D.north, force = "player" })
      c1.add_fluid(1, { name = FLUID_A, amount = 50 })
      local ok = c1.valid and c2.valid and (c1.get_fluid_segment_id(1) == c2.get_fluid_segment_id(1))
      check("V25", ok, string.format("iso=false cross_tier=%s", tostring(ok)))
    end
  end

  -- V26: Underground pump default "just pump" + I-only guides + 4-state CV cycle & rotated UTU WASD cursor math
  do
    -- (a) Underground pump default mode, I-only underground ports & passive guides
    local p_in  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 70.5, 213.5 }, direction = D.north, force = "player" })
    local p_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 70.5, 207.5 }, direction = D.north, force = "player" })
    local pump  = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 70.5, 210.5 }, direction = D.north, force = "player" })
    local pump_cb = pump and pump.valid and pump.get_control_behavior()
    local default_plain_ok = pump and pump.valid
      and (pump.name == "cfh-ug-small-pump-1")
      and (not (pump_cb and pump_cb.circuit_enable_disable))
      and (p_in.get_fluid_segment_id(1) ~= p_out.get_fluid_segment_id(1))
    local p_conns, _ = count_connected_underground(pump)
    default_plain_ok = default_plain_ok and (p_conns == 2)

    -- Unconnected plain pump produces exact I-like passive guide rays (N+S => union mask 5), never E/W
    local lone_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 76.5, 210.5 }, direction = D.north, force = "player" })
    local held_t1 = { tier = t1_id, kind = "gtu", reach = shared.tier_distance(t1_id, "gtu"), category = shared.tier_connection_category(t1_id) }
    local function count_i_rays(specs)
      local cnt, umask = 0, 0
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.x - 76.5) < 0.2 and math.abs(sp.position.y - 210.5) < 0.2 then
          cnt = cnt + 1
          umask = bit32.bor(umask, sp.world_mask or 0)
        end
      end
      return cnt == 2 and umask == 5
    end
    local pump_guide_ok = count_i_rays(guides.build_dummy_specs(surface, { x = 76.5, y = 210.5 }, held_t1, 10, nil))

    -- 4-state configurable-valves cycle on lone_pump (if configurable-valves is active)
    local cv_cycle_ok = true
    if script.active_mods["configurable-valves"] then
      -- Press 1: plain -> -cv (overflow)
      lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
      local cb1 = lone_pump and lone_pump.valid and lone_pump.get_control_behavior()
      local cond1 = cb1 and cb1.circuit_condition
      local st_ov = lone_pump and lone_pump.valid and (lone_pump.name == "cfh-ug-small-pump-1-cv")
        and cond1 and cond1.first_signal and cond1.first_signal.name == "signal-I" and (not cond1.second_signal) and cond1.comparator == ">"

      -- Passive guide on -cv (from its 2 hidden gauges at same tile) deduplicates to exact N+S I-like rays
      pump_guide_ok = pump_guide_ok and count_i_rays(guides.build_dummy_specs(surface, { x = 76.5, y = 210.5 }, held_t1, 10, nil))

      -- Simulate configurable-valves switching overflow -> top_up -> one_way -> overflow wrap, then our toggle_pump_cv_mode hook
      local st_top, st_one, st_back = false, false, false
      if cb1 then
        cb1.circuit_condition = { comparator = "<", first_signal = { type = "virtual", name = "signal-O" }, constant = 20 }
        lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
        st_top = lone_pump and lone_pump.valid and (lone_pump.name == "cfh-ug-small-pump-1-cv")

        cb1.circuit_condition = { comparator = ">", first_signal = { type = "virtual", name = "signal-I" }, second_signal = { type = "virtual", name = "signal-O" } }
        lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
        st_one = lone_pump and lone_pump.valid and storage.cv_pump_was_one_way and (storage.cv_pump_was_one_way[lone_pump.unit_number] == true)

        -- Configurable-valves wraps one_way -> overflow; our handler detects was_one_way and returns to plain pump
        cb1.circuit_condition = { comparator = ">", first_signal = { type = "virtual", name = "signal-I" }, constant = 80 }
        lone_pump = core.toggle_pump_cv_mode(lone_pump, player)
        local g1 = surface.find_entity("cfh-ug-pump-gauge-1-input", { 76.5, 210.5 })
        local g2 = surface.find_entity("cfh-ug-pump-gauge-1-output", { 76.5, 210.5 })
        local tc1 = surface.find_entity("valves-tiny-combinator-input", { 76.5, 210.5 })
        local tc2 = surface.find_entity("valves-tiny-combinator-output", { 76.5, 210.5 })
        st_back = lone_pump and lone_pump.valid and (lone_pump.name == "cfh-ug-small-pump-1")
          and (g1 == nil) and (g2 == nil) and (tc1 == nil) and (tc2 == nil)
      end
      cv_cycle_ok = st_ov and st_top and st_one and st_back
    end

    -- (b) Rotated / pipetted UTU WASD cursor math across all 4 cursor directions
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.clear()
    inv.insert({ name = utu_item, count = 20 })
    local rot_wasd_ok = true
    for idx, cdir in ipairs({ D.north, D.east, D.south, D.west }) do
      local gx = 90.5 + idx * 20
      local gy = 210.5 + idx * 4
      local c_auto = { tier = t1_id, kind = "utu", is_auto = true, mask = nil, user_item = utu_item }
      -- Default rotated projection at empty tile is local N+S rotated to world `cdir`
      local dflt_w = shared.local_to_world(shared.DEFAULT_UTU_LOCAL_MASK, cdir)
      -- Press Ctrl+W (world North = 1)
      local lmask1, wmask1 = core.compute_toggled_cursor_mask(c_auto, surface, { x = gx, y = gy }, cdir, 1)
      local c_manual = { tier = t1_id, kind = "utu", is_auto = false, mask = lmask1, user_item = utu_item }
      -- Press Ctrl+D (world East = 2)
      local lmask2, wmask2 = core.compute_toggled_cursor_mask(c_manual, surface, { x = gx, y = gy }, cdir, 2)
      local exp_w1 = shared.toggle_bit(dflt_w, 1)
      local exp_w2 = shared.toggle_bit(exp_w1, 2)
      local built_u = sim_build(utu_item, { gx, gy }, cdir, lmask2)
      local placed_w = built_u and built_u.valid and core.get_connector_world_mask(built_u) or -1
      if wmask1 ~= exp_w1 or wmask2 ~= exp_w2 or (shared.local_to_world(lmask2, cdir) ~= exp_w2) or placed_w ~= exp_w2 then
        rot_wasd_ok = false
      end
    end

    local ok = default_plain_ok and pump_guide_ok and cv_cycle_ok and rot_wasd_ok
    check("V26", ok, string.format(
      "plain=%s guide=%s cv_cycle=%s rot_wasd=%s",
      tostring(default_plain_ok), tostring(pump_guide_ok), tostring(cv_cycle_ok), tostring(rot_wasd_ok)
    ))
  end

  -- V27: Standalone & blueprint flippability for GTU (symmetric + chiral proxies) and UTU while preserving native pipes on map
  do
    -- 1 & 2) Prototype types & allows_flipping flags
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

    -- 3) Standalone flips (UTU native H/V; chiral GTU real N & E H/V; chiral GTU ghost; no double-flip on UTU)
    local utu_s = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 3), position = { 0.5, 225.5 }, direction = D.north, force = "player" })
    local utu_h = utu_s.flip({ horizontal = true })
    local dir_utu_h = utu_s.direction
    local utu_v = utu_s.flip({ horizontal = false })
    local dir_utu_v = utu_s.direction
    local _, utu_skip = core.flip_entity_in_place(utu_s, true)
    local utu_flip_ok = utu_h and utu_v and (dir_utu_h == D.west) and (dir_utu_v == D.south) and (not utu_skip)

    local g_n = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 5.5, 225.5 }, direction = D.north, force = "player" })
    local flipped_gn, ok_gn = core.flip_entity_in_place(g_n, true)
    local gn_ok = ok_gn and flipped_gn and flipped_gn.valid
      and (flipped_gn.type == "pipe-to-ground")
      and (flipped_gn.name == shared.entity_name(t1_id, "gtu", 9))
      and (flipped_gn.direction == D.north)
      and (not flipped_gn.mirroring)
      and (core.get_connector_world_mask(flipped_gn) == 9)

    local g_eh = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 10.5, 225.5 }, direction = D.east, force = "player" })
    local f_eh, ok_eh = core.flip_entity_in_place(g_eh, true)
    local eh_ok = ok_eh and f_eh and f_eh.valid
      and (f_eh.type == "pipe-to-ground")
      and (f_eh.name == shared.entity_name(t1_id, "gtu", 9))
      and (f_eh.direction == D.west)
      and (core.get_connector_world_mask(f_eh) == 12)

    local g_ev = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 15.5, 225.5 }, direction = D.east, force = "player" })
    local f_ev, ok_ev = core.flip_entity_in_place(g_ev, false)
    local ev_ok = ok_ev and f_ev and f_ev.valid
      and (f_ev.type == "pipe-to-ground")
      and (f_ev.name == shared.entity_name(t1_id, "gtu", 9))
      and (f_ev.direction == D.east)
      and (core.get_connector_world_mask(f_ev) == 3)

    local g_gh = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 7), position = { 20.5, 225.5 }, direction = D.north, force = "player" })
    local f_gh, ok_gh = core.flip_entity_in_place(g_gh, true)
    local gh_ok = ok_gh and f_gh and f_gh.valid
      and (f_gh.type == "entity-ghost")
      and (f_gh.ghost_type == "pipe-to-ground")
      and (f_gh.ghost_name == shared.entity_name(t1_id, "gtu", 13))
      and (f_gh.direction == D.north)
      and (core.get_connector_world_mask(f_gh) == 13)

    -- 4) Mixed blueprint conversion to `-bp` proxies for chiral GTUs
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
    local bp_ok = bp_conv and (type(bp_ents) == "table") and (#bp_ents == 5)
      and (bp_ents[1].name == shared.bp_entity_name(t1_id, 3))
      and (bp_ents[2].name == shared.bp_entity_name(t1_id, 7))
      and (bp_ents[3].name == shared.entity_name(t1_id, "gtu", 4))
      and (bp_ents[4].name == shared.entity_name(t1_id, "utu", 3))
      and (bp_ents[5].name == shared.entity_name(t1_id, "utu", 11))
    if bp_ok then
      for _, be in ipairs(bp_ents) do
        local p = prototypes.entity[be.name]
        if not (p and p.allows_flipping) then
          bp_ok = false
        end
      end
    end
    bp_inv.destroy()

    -- 5) Mirrored `*-bp` ghost and real normalization back into genuine `pipe-to-ground`
    local bp_gh = surface.create_entity({
      name = "entity-ghost",
      inner_name = shared.bp_entity_name(t1_id, 3),
      position = { 30.5, 225.5 },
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
      position = { 35.5, 225.5 },
      direction = D.south,
      mirror = true,
      force = "player",
    })
    local norm_real = core.normalize_connector(bp_real)
    local norm_real_ok = norm_real and norm_real.valid
      and (norm_real.type == "pipe-to-ground")
      and (norm_real.name == shared.entity_name(t1_id, "gtu", 13))
      and (norm_real.direction == D.south)
      and (not norm_real.mirroring)
      and (core.get_connector_world_mask(norm_real) == 7)

    -- 6) Mirrored chiral `-preview` cursor build produces genuine `pipe-to-ground`
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local inv = player.get_main_inventory()
    inv.clear()
    inv.insert({ name = gtu_item, count = 10 })
    local prev_ent = surface.create_entity({
      name = shared.preview_name(t1_id, "gtu", 3),
      position = { 40.5, 225.5 },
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
    check("V27", ok, string.format(
      "proto=%s utu=%s gn=%s eh=%s ev=%s gh=%s bp=%s norm_gh=%s norm_real=%s prev=%s",
      tostring(proto_ok), tostring(utu_flip_ok), tostring(gn_ok), tostring(eh_ok), tostring(ev_ok),
      tostring(gh_ok), tostring(bp_ok), tostring(norm_gh_ok), tostring(norm_real_ok), tostring(prev_ok)
    ))
  end

  -- V28: Autoconnect biases toward recently placed connectors/underground pipes, then falls back to nearest
  do
    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.clear()
    inv.insert({ name = gtu_item, count = 40 })
    inv.insert({ name = utu_item, count = 40 })
    storage.recent_placed = storage.recent_placed or {}

    -- 1) Same-axis bias over closer perpendicular connector
    local a1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 240.5 }, direction = D.north, force = "player" })
    local b1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 3.5, 240.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    local c1 = sim_build(gtu_item, { 6.5, 240.5 }, D.north)
    local b1_now = core.find_connector_at(surface, { 3.5, 240.5 })
    local a1_now = core.find_connector_at(surface, { 0.5, 240.5 })
    local base_nearest_ok = c1 and c1.valid and b1_now and b1_now.valid and a1_now and a1_now.valid
      and (c1.get_fluid_segment_id(1) == b1_now.get_fluid_segment_id(1))
      and (c1.get_fluid_segment_id(1) ~= a1_now.get_fluid_segment_id(1))

    local a2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 244.5 }, direction = D.north, force = "player" })
    local b2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 3.5, 244.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, a2)
    local c2 = sim_build(gtu_item, { 6.5, 244.5 }, D.north, nil, core.get_player_recent_set(player))
    local a2_now = core.find_connector_at(surface, { 0.5, 244.5 })
    local b2_now = core.find_connector_at(surface, { 3.5, 244.5 })
    local bias_same_axis_ok = c2 and c2.valid and a2_now and a2_now.valid and b2_now and b2_now.valid
      and (c2.get_fluid_segment_id(1) == a2_now.get_fluid_segment_id(1))
      and (c2.get_fluid_segment_id(1) ~= b2_now.get_fluid_segment_id(1))
      and (core.get_connector_world_mask(b2_now) == 4)

    -- 2) Most-recently-placed wins on same axis (r1 recorded after r2 -> picks r1 even though r2 is closer)
    local r1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 248.5 }, direction = D.north, force = "player" })
    local r2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 3.5, 248.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, r2)
    core.record_recent_placed(player, r1)
    local c3 = sim_build(gtu_item, { 6.5, 248.5 }, D.north, nil, core.get_player_recent_set(player))
    local r1_now = core.find_connector_at(surface, { 0.5, 248.5 })
    local r2_now = core.find_connector_at(surface, { 3.5, 248.5 })
    local newest_wins_ok = c3 and c3.valid and r1_now and r1_now.valid and r2_now and r2_now.valid
      and (c3.get_fluid_segment_id(1) == r1_now.get_fluid_segment_id(1))
      and (c3.get_fluid_segment_id(1) ~= r2_now.get_fluid_segment_id(1))

    -- 3) Physical blocker still stops ray (closer active opposing port p_mid blocks tunneling to recent p_far)
    local p_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 0.5, 252.5 }, direction = D.north, force = "player" })
    local p_mid = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 3.5, 252.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, p_far)
    local c4 = sim_build(gtu_item, { 6.5, 252.5 }, D.north, nil, core.get_player_recent_set(player))
    local p_far_now = core.find_connector_at(surface, { 0.5, 252.5 })
    local blocker_ok = c4 and c4.valid and p_mid.valid and p_far_now and p_far_now.valid
      and (c4.get_fluid_segment_id(1) == p_mid.get_fluid_segment_id(1))
      and (c4.get_fluid_segment_id(1) ~= p_far_now.get_fluid_segment_id(1))

    -- 4) Cross-axis fluid locking favors recently placed West peer (FLUID_B) over closer North (FLUID_A),
    --    and re-scans East past perpendicular FLUID_A pipe to join East FLUID_B peer -> world mask E|W = 10.
    local pn = surface.create_entity({ name = reg_pipe, position = { 10.5, 259.5 }, force = "player" })
    pn.add_fluid(1, { name = FLUID_A, amount = 50 })
    local gn = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 10.5, 260.5 }, direction = D.north, force = "player" })

    local pw = surface.create_entity({ name = reg_pipe, position = { 5.5, 261.5 }, force = "player" })
    pw.add_fluid(1, { name = FLUID_B, amount = 50 })
    local gw = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 5.5, 262.5 }, direction = D.north, force = "player" })

    local pemid = surface.create_entity({ name = reg_pipe, position = { 12.5, 261.5 }, force = "player" })
    pemid.add_fluid(1, { name = FLUID_A, amount = 50 })
    local gemid = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 12.5, 262.5 }, direction = D.north, force = "player" })

    local pe = surface.create_entity({ name = reg_pipe, position = { 14.5, 261.5 }, force = "player" })
    pe.add_fluid(1, { name = FLUID_B, amount = 50 })
    local ge = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 14.5, 262.5 }, direction = D.north, force = "player" })

    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, gw)
    local c5 = sim_build(utu_item, { 10.5, 262.5 }, D.north, nil, core.get_player_recent_set(player), FLUID_B)
    local gw_now = core.find_connector_at(surface, { 5.5, 262.5 })
    local ge_now = core.find_connector_at(surface, { 14.5, 262.5 })
    local gn_now = core.find_connector_at(surface, { 10.5, 260.5 })
    local cross_axis_ok = c5 and c5.valid and gw_now and gw_now.valid and ge_now and ge_now.valid and gn_now and gn_now.valid
      and (core.get_connector_world_mask(c5) == 10)
      and (c5.get_fluid_segment_id(1) == gw_now.get_fluid_segment_id(1))
      and (c5.get_fluid_segment_id(1) == ge_now.get_fluid_segment_id(1))
      and (c5.get_fluid_segment_id(1) ~= gn_now.get_fluid_segment_id(1))

    -- 5) remove_recent_placed restores nearest-target fallback
    local d_far = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 20.5, 240.5 }, direction = D.north, force = "player" })
    local d_near = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 23.5, 240.5 }, direction = D.north, force = "player" })
    local self_cat = shared.tier_connection_category(t1_id)
    local reach = shared.tier_distance(t1_id, "gtu")
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, d_far)
    local hit_rec = core.scan_autoconnect_target(surface, { 26.5, 240.5 }, D.west, reach, nil, self_cat, core.get_player_recent_set(player))
    core.remove_recent_placed(surface.index, d_far.position)
    local hit_fallback = core.scan_autoconnect_target(surface, { 26.5, 240.5 }, D.west, reach, nil, self_cat, core.get_player_recent_set(player))
    local remove_ok = hit_rec and (hit_rec.entity == d_far) and hit_fallback and (hit_fallback.entity == d_near)

    storage.recent_placed[player.index] = nil

    local ok = base_nearest_ok and bias_same_axis_ok and newest_wins_ok and blocker_ok and cross_axis_ok and remove_ok
    check("V28", ok, string.format(
      "nearest=%s bias=%s newest=%s blk=%s cross=%s remove=%s",
      tostring(base_nearest_ok), tostring(bias_same_axis_ok), tostring(newest_wins_ok),
      tostring(blocker_ok), tostring(cross_axis_ok), tostring(remove_ok)
    ))
  end

  -- V29: Exact-length clipped guides, A / K-L-M / X shadowing, cursor fluid filtering, and safe mid-span splitting
  do
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.clear()
    inv.insert({ name = utu_item, count = 40 })
    storage.recent_placed = storage.recent_placed or {}
    local held_utu = { tier = t1_id, kind = "utu", reach = shared.tier_distance(t1_id, "utu"), category = shared.tier_connection_category(t1_id) }

    local function specs_for(specs, pos)
      local by_dir = {}
      local cnt = 0
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.x - pos.x) < 0.2 and math.abs(sp.position.y - pos.y) < 0.2 then
          by_dir[sp.direction] = sp.length
          cnt = cnt + 1
        end
      end
      return by_dir, cnt
    end

    -- 1) Exact-length clipped guides (never overshoot opposing blocker; adjacent blocker yields 0)
    local c_left = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 275.5 }, direction = D.north, force = "player" })
    local c_blk  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 4.5, 275.5 }, direction = D.north, force = "player" })
    local c_adj  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 5.5, 275.5 }, direction = D.north, force = "player" })
    local clip_specs = guides.build_dummy_specs(surface, { x = 3.5, y = 275.5 }, held_utu, 16, nil, nil, nil)
    local d_left = specs_for(clip_specs, c_left.position)
    local d_blk  = specs_for(clip_specs, c_blk.position)
    local clip_ok = (d_left[D.east] == 3) and (d_blk[D.east] == nil)

    -- 2) A / K-L-M / X scenario (guides AND placement prefer recent empty A across I-type FLUID_A L without touching L)
    local conn_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 20.5, 272.5 }, direction = D.north, force = "player" })
    local conn_k = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 17.5, 275.5 }, direction = D.north, force = "player" })
    local conn_l = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = { 20.5, 275.5 }, direction = D.north, force = "player" })
    local conn_m = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 23.5, 275.5 }, direction = D.north, force = "player" })
    conn_k.add_fluid(1, { name = FLUID_A, amount = 50 })

    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, conn_a)
    local rset = core.get_player_recent_set(player)
    local klm_specs = guides.build_dummy_specs(surface, { x = 20.5, y = 276.5 }, held_utu, 16, nil, rset, nil)
    local d_a = specs_for(klm_specs, conn_a.position)
    local d_l = specs_for(klm_specs, conn_l.position)
    local klm_guide_ok = (d_a[D.south] ~= nil and d_a[D.south] >= 6)
      and (d_l[D.south] == nil)
      and (d_l[D.north] == nil)

    local conn_x = sim_build(utu_item, { 20.5, 278.5 }, D.north, nil, rset)
    local a_after = core.find_connector_at(surface, { 20.5, 272.5 })
    local l_after = core.find_connector_at(surface, { 20.5, 275.5 })
    local klm_place_ok = conn_x and conn_x.valid and a_after and a_after.valid and l_after and l_after.valid
      and (core.get_connector_world_mask(conn_x) == 1)
      and (core.get_connector_world_mask(l_after) == 10)
      and (conn_x.get_fluid_segment_id(1) == a_after.get_fluid_segment_id(1))
      and (conn_x.get_fluid_segment_id(1) ~= l_after.get_fluid_segment_id(1))

    -- 3 & 4) Cursor-session fluid filtering on guides + safe mid-span splitting
    local s1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 40.5, 275.5 }, direction = D.north, force = "player" })
    local s2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 48.5, 275.5 }, direction = D.north, force = "player" })
    local s_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 44.5, 271.5 }, direction = D.north, force = "player" })
    s1.add_fluid(1, { name = FLUID_A, amount = 50 })
    s_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    storage.recent_placed[player.index] = nil

    -- Dry context: NO mid-span split guides on connected s1<->s2; s_b still shows South guide
    local dry_specs = guides.build_dummy_specs(surface, { x = 44.5, y = 275.5 }, held_utu, 12, nil, nil, nil)
    local d_s1_dry = specs_for(dry_specs, s1.position)
    local d_s2_dry = specs_for(dry_specs, s2.position)
    local d_sb_dry = specs_for(dry_specs, s_b.position)
    local no_dry_midspan_guide = (d_s1_dry[D.east] == nil) and (d_s2_dry[D.west] == nil) and (d_sb_dry[D.south] == shared.tier_distance(t1_id, "gtu"))

    -- Active FLUID_A context: prioritizes FLUID_A (unlocks clipped length-7 mid-span guides on s1<->s2)
    -- while STILL showing fallback s_b (FLUID_B) South guide (priority, not override — guides must not lie)
    local fa_specs = guides.build_dummy_specs(surface, { x = 44.5, y = 275.5 }, held_utu, 12, nil, nil, FLUID_A)
    local d_s1_fa = specs_for(fa_specs, s1.position)
    local d_s2_fa = specs_for(fa_specs, s2.position)
    local d_sb_fa = specs_for(fa_specs, s_b.position)
    local fa_filter_ok = (d_s1_fa[D.east] == 7) and (d_s2_fa[D.west] == 7) and (d_sb_fa[D.south] == shared.tier_distance(t1_id, "gtu"))

    -- Dry UTU placed on s1<->s2 (x=44.5, y=275.5) while s_b is NOT connected North: wait, test dry UTU away from s_b at y=282.5 first!
    local m1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 40.5, 285.5 }, direction = D.north, force = "player" })
    local m2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 48.5, 285.5 }, direction = D.north, force = "player" })
    m1.add_fluid(1, { name = FLUID_A, amount = 50 })
    local dry_mid = sim_build(utu_item, { 44.5, 285.5 }, D.north)
    local m1_after_dry = core.find_connector_at(surface, { 40.5, 285.5 })
    local m2_after_dry = core.find_connector_at(surface, { 48.5, 285.5 })
    local no_dry_split_ok = dry_mid and dry_mid.valid and m1_after_dry and m2_after_dry
      and (fluid_seg(m1_after_dry) == fluid_seg(m2_after_dry))
      and (fluid_seg(dry_mid) ~= fluid_seg(m1_after_dry))
    if dry_mid and dry_mid.valid then dry_mid.destroy() end

    -- UTU locking FLUID_B from North recent peer placed on m1<->m2 must NOT split FLUID_A span
    local m_north_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 44.5, 281.5 }, direction = D.north, force = "player" })
    m_north_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, m_north_b)
    local b_mid = sim_build(utu_item, { 44.5, 285.5 }, D.north, nil, core.get_player_recent_set(player))
    local no_b_split_ok = b_mid and b_mid.valid
      and (core.get_connector_world_mask(b_mid) == 1)
      and (b_mid.get_fluid_segment_id(1) ~= m1_after_dry.get_fluid_segment_id(1))
    if b_mid and b_mid.valid then b_mid.destroy() end
    if m_north_b and m_north_b.valid then m_north_b.destroy() end

    -- UTU locking FLUID_A from South recent peer (with active FLUID_A cursor context) splits FLUID_A span into 3-way junction
    local m_south_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 44.5, 289.5 }, direction = D.north, force = "player" })
    m_south_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, m_south_a)
    local a_mid = sim_build(utu_item, { 44.5, 285.5 }, D.north, nil, core.get_player_recent_set(player), FLUID_A)
    local m1_after_a = core.find_connector_at(surface, { 40.5, 285.5 })
    local m2_after_a = core.find_connector_at(surface, { 48.5, 285.5 })
    local a_split_ok = a_mid and a_mid.valid and m1_after_a and m2_after_a
      and (core.get_connector_world_mask(a_mid) == 14)
      and (a_mid.get_fluid_segment_id(1) == m1_after_a.get_fluid_segment_id(1))
      and (a_mid.get_fluid_segment_id(1) == m2_after_a.get_fluid_segment_id(1))

    storage.recent_placed[player.index] = nil

    local ok = clip_ok and klm_guide_ok and klm_place_ok and no_dry_midspan_guide and fa_filter_ok and no_dry_split_ok and no_b_split_ok and a_split_ok
    check("V29", ok, string.format(
      "clip=%s klm_g=%s klm_p=%s no_dry_g=%s fa_flt=%s no_dry_s=%s no_b_s=%s a_split=%s",
      tostring(clip_ok), tostring(klm_guide_ok), tostring(klm_place_ok), tostring(no_dry_midspan_guide),
      tostring(fa_filter_ok), tostring(no_dry_split_ok), tostring(no_b_split_ok), tostring(a_split_ok)
    ))
  end

  -- V30: Remote-view / out-of-reach robotic upgrade jobs (order_upgrade, chained toggles, cancel, downgrade, paste, ghost-peer)
  do
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    local r_inv = game.create_inventory(20)
    r_inv.insert({ name = gtu_item, count = 10 })
    r_inv.insert({ name = utu_item, count = 10 })

    local remote_p = {
      valid = true,
      index = 91,
      cheat_mode = false,
      controller_type = defines.controllers.remote,
      surface = surface,
      position = { x = 0, y = 0 },
      force = game.forces.player,
      cursor_stack = nil,
      cursor_ghost = nil,
      is_cursor_blueprint = function() return false end,
      get_main_inventory = function() return r_inv end,
      insert = function(stack) return r_inv.insert(stack) end,
      remove_item = function(stack) return r_inv.remove(stack) end,
      create_local_flying_text = function() end,
    }
    local far_char_p = {
      valid = true,
      index = 92,
      cheat_mode = false,
      controller_type = defines.controllers.character,
      surface = surface,
      position = { x = 0, y = 0 },
      force = game.forces.player,
      cursor_stack = nil,
      cursor_ghost = nil,
      can_reach_entity = function() return false end,
      is_cursor_blueprint = function() return false end,
      get_main_inventory = function() return r_inv end,
      insert = function(stack) return r_inv.insert(stack) end,
      remove_item = function(stack) return r_inv.remove(stack) end,
      create_local_flying_text = function() end,
    }

    -- 1. Zero-delta UTU & GTU remote toggles (m1 -> m3, cost 1 -> 1) apply immediately with 0 inventory delta
    local utu_zero = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 10.5, 295.5 }, direction = D.north, force = "player" })
    local uz_res, uz_chg = core.mutate_entity(utu_zero, 2, remote_p)
    local gtu_zero = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 12.5, 295.5 }, direction = D.north, force = "player" })
    local gz_res, gz_chg = core.mutate_entity(gtu_zero, 2, remote_p)
    local zero_ok = uz_chg and uz_res and uz_res.valid
      and (not uz_res.to_be_upgraded())
      and (core.get_connector_world_mask(uz_res) == 3)
      and gz_chg and gz_res and gz_res.valid
      and (not gz_res.to_be_upgraded())
      and (core.get_connector_world_mask(gz_res) == 3)
      and (r_inv.get_item_count(utu_item) == 10)
      and (r_inv.get_item_count(gtu_item) == 10)

    -- 2. +1 GTU remote toggle (m3 -> m11, cost 1 -> 2), chained (+1 -> m15, cost 3), and toggled back -> cancels
    local g_single = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 3), position = { 14.5, 295.5 }, direction = D.north, force = "player" })
    local gs1, gok1 = core.mutate_entity(g_single, 8, remote_p)
    local tgt1 = (gs1 and gs1.valid and gs1.to_be_upgraded()) and gs1.get_upgrade_target() or nil
    local ov1 = (gs1 and gs1.valid and gs1.unit_number and storage.overlays) and storage.overlays[gs1.unit_number] or nil
    local queue_ok = gok1 and (gs1 == g_single) and gs1.to_be_upgraded()
      and tgt1 ~= nil and (tgt1.name == shared.entity_name(t1_id, "gtu", 11))
      and (ov1 ~= nil and #ov1 >= 2)
      and (r_inv.get_item_count(gtu_item) == 10)

    local gs2, gok2 = core.mutate_entity(g_single, 4, remote_p)
    local tgt2 = (gs2 and gs2.valid and gs2.to_be_upgraded()) and gs2.get_upgrade_target() or nil
    local chain_ok = gok2 and (gs2 == g_single) and gs2.to_be_upgraded()
      and tgt2 ~= nil and (tgt2.name == shared.entity_name(t1_id, "gtu", 15))

    local _, gok3 = core.mutate_entity(g_single, 4, remote_p)
    local tgt3 = g_single.to_be_upgraded() and g_single.get_upgrade_target() or nil
    local _, gok4 = core.mutate_entity(g_single, 8, remote_p)
    local cancel_ok = gok3 and gok4
      and (tgt3 ~= nil and tgt3.name == shared.entity_name(t1_id, "gtu", 11))
      and (not g_single.to_be_upgraded())
      and (core.get_connector_world_mask(g_single) == 3)
      and (r_inv.get_item_count(gtu_item) == 10)

    -- 3. Out-of-reach character paired peer remote toggle (m9+m5 -> m11+m13, cost 1 -> 2) & cancel before bot arrival
    local g_pa = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 9), position = { 20.5, 295.5 }, direction = D.north, force = "player" })
    local g_pb = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 24.5, 295.5 }, direction = D.north, force = "player" })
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

    -- 4. Downgrade (-1) queues order_upgrade & simulated bot apply_upgrade() drops old connection + keeps fluid + cleans old overlay
    local g_down = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 30.5, 295.5 }, direction = D.north, force = "player" })
    core.sync_overlays(g_down)
    local down_old_uid = g_down.unit_number
    local g_south = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 30.5, 298.5 }, direction = D.north, force = "player" })
    g_down.add_fluid(1, { name = FLUID_A, amount = 50 })
    local pre_ug = core.get_connected_underground_mask(g_down)

    local _, down_q_ok = core.mutate_entity(g_down, 4, remote_p)
    local down_tgt = g_down.to_be_upgraded() and g_down.get_upgrade_target() or nil
    local up_ent = g_down.apply_upgrade()
    local f_after = (up_ent and up_ent.valid) and up_ent.get_fluid(1) or nil
    local down_ok = (pre_ug == 4) and down_q_ok
      and (down_tgt ~= nil and down_tgt.name == shared.entity_name(t1_id, "gtu", 3))
      and (up_ent and up_ent.valid and up_ent.name == shared.entity_name(t1_id, "gtu", 3))
      and (not up_ent.to_be_upgraded())
      and (core.get_connected_underground_mask(up_ent) == 0)
      and (f_after ~= nil and f_after.name == FLUID_A and f_after.amount >= 49)
      and ((not down_old_uid) or up_ent.unit_number == down_old_uid or storage.overlays[down_old_uid] == nil)
      and (r_inv.get_item_count(gtu_item) == 10)
    if g_south and g_south.valid then
      core.clear_overlays(g_south.unit_number)
    end

    -- 5. Non-canonical robot UTU upgrade gets canonicalized via script_raised_built / on_robot_built_entity
    local u_nc = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 1), position = { 40.5, 295.5 }, direction = D.east, force = "player" })
    u_nc.order_upgrade({ force = "player", target = shared.entity_name(t1_id, "utu", 14) })
    u_nc.apply_upgrade()
    local u_after, u_after_info = core.find_connector_at(surface, { 40.5, 295.5 })
    local nc_ok = u_after and u_after.valid and u_after_info
      and (core.get_connector_world_mask(u_after) == 13)
      and (u_after.direction == D.west)
      and (u_after_info.mask == 11)

    -- 6. Remote Shift+LMB settings paste & ghost next to real peer upgrade queue
    local gp_src = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 7), position = { 48.5, 295.5 }, direction = D.north, force = "player" })
    local gp_dst = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 50.5, 295.5 }, direction = D.north, force = "player" })
    core.handle_settings_paste(gp_src, gp_dst, remote_p)
    local pt_dst = gp_dst.to_be_upgraded() and gp_dst.get_upgrade_target() or nil
    local paste_ok = gp_dst.to_be_upgraded()
      and (pt_dst ~= nil and pt_dst.name == shared.entity_name(t1_id, "gtu", 7))
      and (r_inv.get_item_count(gtu_item) == 10)

    local g_real_p = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 5), position = { 56.5, 295.5 }, direction = D.north, force = "player" })
    local gh_auto = surface.create_entity({ name = "entity-ghost", inner_name = shared.auto_name(t1_id, "gtu"), position = { 58.5, 295.5 }, direction = D.north, force = "player" })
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
    check("V30", ok, string.format(
      "zero=%s q=%s chain=%s cancel=%s pair_q=%s pair_c=%s down=%s nc=%s paste=%s gh_peer=%s",
      tostring(zero_ok), tostring(queue_ok), tostring(chain_ok), tostring(cancel_ok),
      tostring(pair_q_ok), tostring(pair_cancel_ok), tostring(down_ok), tostring(nc_ok),
      tostring(paste_ok), tostring(ghost_peer_ok)
    ))
  end

  -- V31: Guide truthfulness & soft fluid priority across pipetted cursor contexts (Rule of Guides #1)
  do
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    inv.clear()
    inv.insert({ name = utu_item, count = 40 })
    inv.insert({ name = gtu_item, count = 20 })
    storage.recent_placed = storage.recent_placed or {}
    storage.recent_placed[player.index] = nil
    local held_utu = { tier = t1_id, kind = "utu", reach = shared.tier_distance(t1_id, "utu"), category = shared.tier_connection_category(t1_id) }

    local function specs_for(specs, pos)
      local by_dir = {}
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.x - pos.x) < 0.2 and math.abs(sp.position.y - pos.y) < 0.2 then
          by_dir[sp.direction] = sp.length
        end
      end
      return by_dir
    end

    -- 1. Isolated different-fluid fallback: preferred_fluid = FLUID_A still shows FLUID_B guide AND connects to it
    local iso_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 5.5, 312.5 }, direction = D.north, force = "player" })
    iso_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local iso_specs = guides.build_dummy_specs(surface, { x = 5.5, y = 315.5 }, held_utu, 12, nil, nil, FLUID_A)
    local d_iso = specs_for(iso_specs, iso_b.position)
    local iso_built = sim_build(utu_item, { 5.5, 315.5 }, D.north, nil, nil, FLUID_A)
    local iso_b_after = core.find_connector_at(surface, { 5.5, 312.5 })
    local isolated_ok = (d_iso[D.south] == shared.tier_distance(t1_id, "gtu"))
      and iso_built and iso_built.valid and iso_b_after and iso_b_after.valid
      and (core.get_connector_world_mask(iso_built) == 1)
      and (iso_built.get_fluid_segment_id(1) == iso_b_after.get_fluid_segment_id(1))

    -- 2. Same-axis priority & shadowing without recent_set: p_a (FLUID_A, rear) + p_b (FLUID_B, perp mid)
    local pa_pos = { x = 25.5, y = 312.5 }
    local pb_pos = { x = 25.5, y = 315.5 }
    local p_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = pa_pos, direction = D.north, force = "player" })
    p_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    local p_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = pb_pos, direction = D.north, force = "player" })
    p_b.add_fluid(1, { name = FLUID_B, amount = 50 })

    -- 2a) preferred_fluid = FLUID_A: p_a South passes through p_b, p_b South shadowed (nil), p_b North clipped to nil (0) by FLUID_A priority; build connects to p_a
    local s2a = guides.build_dummy_specs(surface, { x = 25.5, y = 316.5 }, held_utu, 12, nil, nil, FLUID_A)
    local d2a_a = specs_for(s2a, pa_pos)
    local d2a_b = specs_for(s2a, pb_pos)
    local x2a = sim_build(utu_item, { 25.5, 318.5 }, D.north, nil, nil, FLUID_A)
    local pa_2a = core.find_connector_at(surface, pa_pos)
    local pb_2a = core.find_connector_at(surface, pb_pos)
    local axis_pa_ok = (d2a_a[D.south] ~= nil and d2a_a[D.south] >= 6)
      and (d2a_b[D.south] == nil) and (d2a_b[D.north] == nil)
      and x2a and x2a.valid and pa_2a and pb_2a
      and (core.get_connector_world_mask(x2a) == 1)
      and (core.get_connector_world_mask(pb_2a) == 10)
      and (x2a.get_fluid_segment_id(1) == pa_2a.get_fluid_segment_id(1))
    if x2a and x2a.valid then x2a.destroy() end
    -- Restore clean p_a (wmask=8, FLUID_A) for 2b
    local pa_cur = core.find_connector_at(surface, pa_pos)
    if pa_cur and pa_cur.valid then pa_cur.destroy() end
    p_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = pa_pos, direction = D.north, force = "player" })
    p_a.add_fluid(1, { name = FLUID_A, amount = 50 })

    -- 2b) preferred_fluid = FLUID_B: p_a South clipped to nil (0) by FLUID_B priority, p_b South shown (== reach); build connects to p_b
    local s2b = guides.build_dummy_specs(surface, { x = 25.5, y = 316.5 }, held_utu, 12, nil, nil, FLUID_B)
    local d2b_a = specs_for(s2b, pa_pos)
    local d2b_b = specs_for(s2b, pb_pos)
    local x2b = sim_build(utu_item, { 25.5, 318.5 }, D.north, nil, nil, FLUID_B)
    local pb_2b = core.find_connector_at(surface, pb_pos)
    local axis_pb_ok = (d2b_a[D.south] == nil)
      and (d2b_b[D.south] == held_utu.reach)
      and x2b and x2b.valid and pb_2b
      and (core.get_connector_world_mask(x2b) == 1)
      and (x2b.get_fluid_segment_id(1) == pb_2b.get_fluid_segment_id(1))
    if x2b and x2b.valid then x2b.destroy() end
    -- Restore clean perpendicular p_b with wmask=10 and FLUID_B for 2c
    local pb_cur = core.find_connector_at(surface, pb_pos)
    if pb_cur and pb_cur.valid then pb_cur.destroy() end
    p_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = pb_pos, direction = D.north, force = "player" })
    p_b.add_fluid(1, { name = FLUID_B, amount = 50 })

    -- 2c) preferred_fluid = nil (dry): Voronoi splits 3-tile gap as p_a South=1, p_b North=1, p_b South shown; build at 318.5 connects to p_b
    local s2c = guides.build_dummy_specs(surface, { x = 25.5, y = 316.5 }, held_utu, 12, nil, nil, nil)
    local d2c_a = specs_for(s2c, pa_pos)
    local d2c_b = specs_for(s2c, pb_pos)
    local x2c = sim_build(utu_item, { 25.5, 318.5 }, D.north, nil, nil, nil)
    local pb_2c = core.find_connector_at(surface, pb_pos)
    local axis_dry_ok = (d2c_a[D.south] == 1) and (d2c_b[D.north] == 1)
      and (d2c_b[D.south] == held_utu.reach)
      and x2c and x2c.valid and pb_2c
      and (core.get_connector_world_mask(x2c) == 1)
      and (x2c.get_fluid_segment_id(1) == pb_2c.get_fluid_segment_id(1))

    -- 3. Cross-axis priority vs fallback: c_b (FLUID_B, North dist 2) vs c_a (FLUID_A, East dist 4)
    local c_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 50.5, 313.5 }, direction = D.north, force = "player" })
    c_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local c_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 54.5, 315.5 }, direction = D.north, force = "player" })
    c_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    local x3a = sim_build(utu_item, { 50.5, 315.5 }, D.north, nil, nil, FLUID_A)
    local ca_after = core.find_connector_at(surface, { 54.5, 315.5 })
    local cross_a_ok = x3a and x3a.valid and ca_after and ca_after.valid
      and (core.get_connector_world_mask(x3a) == 2)
      and (x3a.get_fluid_segment_id(1) == ca_after.get_fluid_segment_id(1))
    if x3a and x3a.valid then x3a.destroy() end

    local x3dry = sim_build(utu_item, { 50.5, 315.5 }, D.north, nil, nil, nil)
    local cb_after = core.find_connector_at(surface, { 50.5, 313.5 })
    local cross_dry_ok = x3dry and x3dry.valid and cb_after and cb_after.valid
      and (core.get_connector_world_mask(x3dry) == 0)
      and (fluid_seg(x3dry) ~= fluid_seg(cb_after))

    -- 4. Mid-span split parity across FLUID_B, nil, and FLUID_A (recent_set = nil)
    local ms1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 70.5, 315.5 }, direction = D.north, force = "player" })
    local ms2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 78.5, 315.5 }, direction = D.north, force = "player" })
    ms1.add_fluid(1, { name = FLUID_A, amount = 50 })

    local sg_b = guides.build_dummy_specs(surface, { x = 74.5, y = 315.5 }, held_utu, 12, nil, nil, FLUID_B)
    local ms_b = sim_build(utu_item, { 74.5, 315.5 }, D.north, nil, nil, FLUID_B)
    local ms1_b = core.find_connector_at(surface, { 70.5, 315.5 })
    local split_b_ok = (specs_for(sg_b, ms1.position)[D.east] == nil)
      and (specs_for(sg_b, ms2.position)[D.west] == nil)
      and ms_b and ms_b.valid and ms1_b and (fluid_seg(ms_b) ~= fluid_seg(ms1_b))
    if ms_b and ms_b.valid then ms_b.destroy() end

    local sg_dry = guides.build_dummy_specs(surface, { x = 74.5, y = 315.5 }, held_utu, 12, nil, nil, nil)
    local ms_dry = sim_build(utu_item, { 74.5, 315.5 }, D.north, nil, nil, nil)
    local ms1_dry = core.find_connector_at(surface, { 70.5, 315.5 })
    local split_dry_ok = (specs_for(sg_dry, ms1.position)[D.east] == nil)
      and (specs_for(sg_dry, ms2.position)[D.west] == nil)
      and ms_dry and ms_dry.valid and ms1_dry and (fluid_seg(ms_dry) ~= fluid_seg(ms1_dry))
    if ms_dry and ms_dry.valid then ms_dry.destroy() end

    local sg_a = guides.build_dummy_specs(surface, { x = 74.5, y = 315.5 }, held_utu, 12, nil, nil, FLUID_A)
    local ms_a = sim_build(utu_item, { 74.5, 315.5 }, D.north, nil, nil, FLUID_A)
    local ms1_a = core.find_connector_at(surface, { 70.5, 315.5 })
    local ms2_a = core.find_connector_at(surface, { 78.5, 315.5 })
    local split_a_ok = (specs_for(sg_a, ms1.position)[D.east] == 7)
      and (specs_for(sg_a, ms2.position)[D.west] == 7)
      and ms_a and ms_a.valid and ms1_a and ms2_a
      and (core.get_connector_world_mask(ms_a) == 10)
      and (ms_a.get_fluid_segment_id(1) == ms1_a.get_fluid_segment_id(1))
      and (ms_a.get_fluid_segment_id(1) == ms2_a.get_fluid_segment_id(1))

    -- 5. GTU adjacent surface source_fluid (FLUID_B) overrides stale preferred_fluid (FLUID_A)
    local src_pipe = surface.create_entity({ name = reg_pipe, position = { 100.5, 314.5 }, force = "player" })
    src_pipe.add_fluid(1, { name = FLUID_B, amount = 50 })
    local peer_s_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 100.5, 319.5 }, direction = D.north, force = "player" })
    peer_s_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    local peer_w_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 96.5, 315.5 }, direction = D.north, force = "player" })
    peer_w_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local g_src = sim_build(gtu_item, { 100.5, 315.5 }, D.north, nil, nil, FLUID_A)
    local pw_after = core.find_connector_at(surface, { 96.5, 315.5 })
    local source_override_ok = g_src and g_src.valid and pw_after and pw_after.valid
      and (core.get_connector_world_mask(g_src) == 8)
      and (g_src.get_fluid_segment_id(1) == pw_after.get_fluid_segment_id(1))

    -- 6. Pipetted preferred_fluid (FLUID_A) beats stale higher recent_rank (FLUID_B) in both guides & placement
    local rec_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = { 125.5, 315.5 }, direction = D.north, force = "player" })
    rec_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local old_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 125.5, 312.5 }, direction = D.north, force = "player" })
    old_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, rec_b)
    local rset_b = core.get_player_recent_set(player)
    local s6 = guides.build_dummy_specs(surface, { x = 125.5, y = 316.5 }, held_utu, 12, nil, rset_b, FLUID_A)
    local d6_a = specs_for(s6, old_a.position)
    local d6_b = specs_for(s6, rec_b.position)
    local x6 = sim_build(utu_item, { 125.5, 318.5 }, D.north, nil, rset_b, FLUID_A)
    local old_a_after = core.find_connector_at(surface, { 125.5, 312.5 })
    local rec_b_after = core.find_connector_at(surface, { 125.5, 315.5 })
    local pref_over_rec_ok = (d6_a[D.south] ~= nil and d6_a[D.south] >= 6)
      and (d6_b[D.south] == nil)
      and x6 and x6.valid and old_a_after and rec_b_after
      and (core.get_connector_world_mask(x6) == 1)
      and (core.get_connector_world_mask(rec_b_after) == 10)
      and (x6.get_fluid_segment_id(1) == old_a_after.get_fluid_segment_id(1))

    -- 7. Isolated perpendicular I-connector (FLUID_B) with unrelated preferred_fluid (FLUID_A)
    -- Must NOT self-shadow against the transient m0/auto placement at origin
    local p_perp = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 160.5, 315.5 }, direction = D.north, force = "player" })
    p_perp.add_fluid(1, { name = FLUID_B, amount = 50 })
    local sg_perp = guides.build_dummy_specs(surface, { x = 168.5, y = 315.5 }, held_utu, 16, nil, nil, FLUID_A)
    local d_perp = specs_for(sg_perp, p_perp.position)
    local x_perp = sim_build(utu_item, { 168.5, 315.5 }, D.north, nil, nil, FLUID_A)
    local p_perp_after = core.find_connector_at(surface, { 160.5, 315.5 })
    local iso_perp_ok = (d_perp[D.east] ~= nil and d_perp[D.east] >= 8)
      and x_perp and x_perp.valid and p_perp_after and p_perp_after.valid
      and (core.get_connector_world_mask(x_perp) == 8)
      and (core.get_connector_world_mask(p_perp_after) == 7)
      and (x_perp.get_fluid_segment_id(1) == p_perp_after.get_fluid_segment_id(1))
    if x_perp and x_perp.valid then x_perp.destroy() end
    if p_perp_after and p_perp_after.valid then p_perp_after.destroy() end

    -- 8. Perpendicular I-connector L (FLUID_B) shadowed across origin X by higher-priority A (FLUID_A) beyond X
    local l_sh = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 160.5, 315.5 }, direction = D.north, force = "player" })
    l_sh.add_fluid(1, { name = FLUID_B, amount = 50 })
    local a_sh = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 169.5, 315.5 }, direction = D.north, force = "player" })
    a_sh.add_fluid(1, { name = FLUID_A, amount = 50 })
    local sg_sh = guides.build_dummy_specs(surface, { x = 164.5, y = 315.5 }, held_utu, 16, nil, nil, FLUID_A)
    local d_l_sh = specs_for(sg_sh, l_sh.position)
    local d_a_sh = specs_for(sg_sh, a_sh.position)
    local scan_w_sh = core.scan_autoconnect_target(surface, { x = 164.5, y = 315.5 }, D.west, held_utu.reach, nil, shared.tier_connection_category(t1_id), nil, FLUID_A)
    local x_sh = sim_build(utu_item, { 164.5, 315.5 }, D.north, nil, nil, FLUID_A)
    local l_sh_after = core.find_connector_at(surface, { 160.5, 315.5 })
    local a_sh_after = core.find_connector_at(surface, { 169.5, 315.5 })
    local iso_perp_sh_ok = (d_l_sh[D.east] == nil)
      and (d_a_sh[D.west] ~= nil and d_a_sh[D.west] >= 5)
      and (scan_w_sh == nil)
      and x_sh and x_sh.valid and l_sh_after and a_sh_after
      and (core.get_connector_world_mask(x_sh) == 2)
      and (core.get_connector_world_mask(l_sh_after) == 5)
      and (x_sh.get_fluid_segment_id(1) == a_sh_after.get_fluid_segment_id(1))
    if x_sh and x_sh.valid then x_sh.destroy() end
    if l_sh_after and l_sh_after.valid then l_sh_after.destroy() end
    if a_sh_after and a_sh_after.valid then a_sh_after.destroy() end

    storage.recent_placed[player.index] = nil

    local ok = isolated_ok and axis_pa_ok and axis_pb_ok and axis_dry_ok and cross_a_ok and cross_dry_ok and split_b_ok and split_dry_ok and split_a_ok and source_override_ok and pref_over_rec_ok and iso_perp_ok and iso_perp_sh_ok
    check("V31", ok, string.format(
      "iso=%s ax_a=%s ax_b=%s ax_dry=%s cr_a=%s cr_dry=%s sp_b=%s sp_dry=%s sp_a=%s src=%s pref_rec=%s iso_p=%s iso_psh=%s",
      tostring(isolated_ok), tostring(axis_pa_ok), tostring(axis_pb_ok), tostring(axis_dry_ok),
      tostring(cross_a_ok), tostring(cross_dry_ok), tostring(split_b_ok), tostring(split_dry_ok),
      tostring(split_a_ok), tostring(source_override_ok), tostring(pref_over_rec_ok),
      tostring(iso_perp_ok), tostring(iso_perp_sh_ok)
    ))
  end

  -- V32: CV pump 4-dir gauge sync + cycling, 1D Voronoi clipping, 2D crossing winner markers, manual/ghost/pipette fixes
  do
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    inv.clear()
    inv.insert({ name = utu_item, count = 40 })
    inv.insert({ name = gtu_item, count = 40 })
    storage.recent_placed = storage.recent_placed or {}
    storage.recent_placed[player.index] = nil

    local gtu_reach = shared.tier_distance(t1_id, "gtu")
    local utu_reach = shared.tier_distance(t1_id, "utu")
    local self_cat = shared.tier_connection_category(t1_id)
    local held_gtu = { tier = t1_id, kind = "gtu", reach = gtu_reach, category = self_cat, parsed = { tier = t1_id, kind = "gtu", is_auto = true } }
    local held_utu = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat, parsed = { tier = t1_id, kind = "utu", is_auto = true } }

    local function specs_for(specs, pos)
      local by_dir = {}
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.x - pos.x) < 0.2 and math.abs(sp.position.y - pos.y) < 0.2 then
          by_dir[sp.direction] = sp.length
        end
      end
      return by_dir
    end

    -- 1. CV pump 4-direction gauge alignment (N/E/S/W) + 4-state cycling starting from one_way
    local pump_cv_ok = true
    if script.active_mods["configurable-valves"] then
      local g1i = prototypes.entity["cfh-ug-pump-gauge-1-input"]
      local g1o = prototypes.entity["cfh-ug-pump-gauge-1-output"]
      if not (g1i and g1i.two_direction_only == false and g1o and g1o.two_direction_only == false) then
        pump_cv_ok = false
      end
      if shared.IS_NULLIUS then
        local g2i = prototypes.entity["cfh-ug-pump-gauge-2-input"]
        local g2o = prototypes.entity["cfh-ug-pump-gauge-2-output"]
        if not (g2i and g2i.two_direction_only == false and g2o and g2o.two_direction_only == false) then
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
        local p_in  = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", dd.in_m),  position = { dd.x + dd.in_off[1],  335.5 + dd.in_off[2] },  direction = D.north, force = "player" })
        local p_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", dd.out_m), position = { dd.x + dd.out_off[1], 335.5 + dd.out_off[2] }, direction = D.north, force = "player" })
        local p_cv  = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { dd.x, 335.5 }, direction = dd.dir, force = "player", raise_built = true })
        local gi = surface.find_entity("cfh-ug-pump-gauge-1-input", { dd.x, 335.5 })
        local go = surface.find_entity("cfh-ug-pump-gauge-1-output", { dd.x, 335.5 })
        if not (p_cv and p_cv.valid and gi and gi.valid and go and go.valid
          and gi.direction == dd.dir and go.direction == dd.dir
          and gi.get_fluid_segment_id(1) == p_in.get_fluid_segment_id(1)
          and go.get_fluid_segment_id(1) == p_out.get_fluid_segment_id(1)
          and gi.get_fluid_segment_id(1) ~= go.get_fluid_segment_id(1)) then
          pump_cv_ok = false
        end
      end

      -- Test 4-state cycle when initial CV state is one_way (West facing)
      local lp = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 65.5, 335.5 }, direction = D.west, force = "player", raise_built = true })
      lp = core.toggle_pump_cv_mode(lp, player)
      local lgi = surface.find_entity("cfh-ug-pump-gauge-1-input", { 65.5, 335.5 })
      local lgo = surface.find_entity("cfh-ug-pump-gauge-1-output", { 65.5, 335.5 })
      if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1-cv" and lgi and lgi.direction == D.west and lgo and lgo.direction == D.west) then
        pump_cv_ok = false
      else
        local cb = lp.get_control_behavior()
        if cb then
          cb.circuit_condition = { comparator = ">", first_signal = { type = "virtual", name = "signal-I" }, second_signal = { type = "virtual", name = "signal-O" } }
        end
        lp = core.toggle_pump_cv_mode(lp, player) -- step 2 (must stay -cv even from one_way)
        if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1-cv") then pump_cv_ok = false end
        lp = core.toggle_pump_cv_mode(lp, player) -- step 3 (must stay -cv)
        if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1-cv") then pump_cv_ok = false end
        lp = core.toggle_pump_cv_mode(lp, player) -- step 4 -> wraps back to plain
        local g_left1 = surface.find_entity("cfh-ug-pump-gauge-1-input", { 65.5, 335.5 })
        local tc_left1 = surface.find_entity("valves-tiny-combinator-input", { 65.5, 335.5 })
        if not (lp and lp.valid and lp.name == "cfh-ug-small-pump-1" and g_left1 == nil and tc_left1 == nil) then
          pump_cv_ok = false
        end
      end

      -- Regular configurable-valves pumps/valves retain their wired tiny combinators after CFH build hooks run
      local reg_cv_targets = {
        { name = "configurable-valve", pos = { 75.5, 335.0 } },
      }
      if shared.IS_NULLIUS then
        table.insert(reg_cv_targets, { name = "nullius-togglable-small-pump-1", pos = { 79.5, 335.5 } })
        table.insert(reg_cv_targets, { name = "nullius-togglable-pump-1", pos = { 83.5, 335.0 } })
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

      -- Fast-replacing a cfh-ug-small-pump-1-cv with a CFH GTU cleans up orphaned CFH gauges and tiny combinators
      local repl_pos = { 89.5, 335.5 }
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
    end

    -- 2. 1D opposing conflicting-fluid Voronoi/priority clipping (zero overlap)
    -- 2a) dist = gtu_reach + 1: active_fluid yields opponent completely to 0 (nil)
    local va1_pos = { x = 5.5, y = 355.5 }
    local vb1_pos = { x = 5.5 + gtu_reach + 1, y = 355.5 }
    local va1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = va1_pos, direction = D.north, force = "player" })
    local vb1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = vb1_pos, direction = D.north, force = "player" })
    va1.add_fluid(1, { name = FLUID_A, amount = 50 })
    vb1.add_fluid(1, { name = FLUID_B, amount = 50 })
    local sv1_a = guides.build_dummy_specs(surface, { x = 10.5, y = 355.5 }, held_gtu, gtu_reach + 10, nil, nil, FLUID_A)
    local sv1_b = guides.build_dummy_specs(surface, { x = 10.5, y = 355.5 }, held_gtu, gtu_reach + 10, nil, nil, FLUID_B)
    local voronoi_yield_ok = (specs_for(sv1_a, va1_pos)[D.east] == gtu_reach)
      and (specs_for(sv1_a, vb1_pos)[D.west] == nil)
      and (specs_for(sv1_b, vb1_pos)[D.west] == gtu_reach)
      and (specs_for(sv1_b, va1_pos)[D.east] == nil)

    -- 2b) dist = even span > gtu_reach and <= 2 * gtu_reach: dry splits cleanly with 0 overlap, and placement matches boundary
    local d_even = gtu_reach + 2 + (gtu_reach % 2)
    local half_a = math.floor((d_even - 1) / 2)
    local half_b = math.floor(d_even / 2)
    local va2_pos = { x = 35.5, y = 355.5 }
    local vb2_pos = { x = 35.5 + d_even, y = 355.5 }
    local va2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = va2_pos, direction = D.north, force = "player" })
    local vb2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = vb2_pos, direction = D.north, force = "player" })
    va2.add_fluid(1, { name = FLUID_A, amount = 50 })
    vb2.add_fluid(1, { name = FLUID_B, amount = 50 })
    local sv2_dry = guides.build_dummy_specs(surface, { x = 35.5 + half_a, y = 355.5 }, held_gtu, d_even + 6, nil, nil, nil)
    local sv2_fa  = guides.build_dummy_specs(surface, { x = 35.5 + half_a, y = 355.5 }, held_gtu, d_even + 6, nil, nil, FLUID_A)
    local voronoi_part_ok = (specs_for(sv2_dry, va2_pos)[D.east] == half_a)
      and (specs_for(sv2_dry, vb2_pos)[D.west] == half_b)
      and (specs_for(sv2_fa, va2_pos)[D.east] == gtu_reach)
      and (specs_for(sv2_fa, vb2_pos)[D.west] == (d_even - gtu_reach - 1))
    -- Verify actual placement at boundary tiles matches the exact guide winner
    local b_left = sim_build(utu_item, { 35.5 + half_a, 355.5 }, D.north, nil, nil, nil)
    local va2_after = core.find_connector_at(surface, va2_pos)
    voronoi_part_ok = voronoi_part_ok and b_left and b_left.valid and va2_after and (b_left.get_fluid_segment_id(1) == va2_after.get_fluid_segment_id(1))
    if b_left and b_left.valid then b_left.destroy() end
    local b_right = sim_build(utu_item, { 35.5 + half_a + 1, 355.5 }, D.north, nil, nil, nil)
    local vb2_after = core.find_connector_at(surface, vb2_pos)
    voronoi_part_ok = voronoi_part_ok and b_right and b_right.valid and vb2_after and (b_right.get_fluid_segment_id(1) == vb2_after.get_fluid_segment_id(1))

    -- 3. 2D conflicting crossing autoconnect (cursor fluid priority overrides default closer winner; phantom dots removed)
    local ch = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 5.5, 375.5 }, direction = D.north, force = "player" })
    local cv = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 9.5, 372.5 }, direction = D.north, force = "player" })
    ch.add_fluid(1, { name = FLUID_A, amount = 50 })
    cv.add_fluid(1, { name = FLUID_B, amount = 50 })

    local x_dry = sim_build(utu_item, { 9.5, 375.5 }, D.north, nil, nil, nil)
    local cv_after = core.find_connector_at(surface, { 9.5, 372.5 })
    local dry_matches_marker = x_dry and x_dry.valid and cv_after
      and (core.get_connector_world_mask(x_dry) == 0)
      and (fluid_seg(x_dry) ~= fluid_seg(cv_after))
    if x_dry and x_dry.valid then x_dry.destroy() end
    local x_fa = sim_build(utu_item, { 9.5, 375.5 }, D.north, nil, nil, FLUID_A)
    local ch_after = core.find_connector_at(surface, { 5.5, 375.5 })
    local fa_matches_marker = x_fa and x_fa.valid and ch_after and (x_fa.get_fluid_segment_id(1) == ch_after.get_fluid_segment_id(1))
    local crossing_ok = (guides.compute_crossing_markers == nil)
      and (guides.spawn_crossing_markers == nil)
      and dry_matches_marker and fa_matches_marker

    -- 4. Manual cursor guides (only open port), ghost fluid resolution, and reset_recent_to_entity
    local m_gtu = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 5.5, 395.5 }, direction = D.north, force = "player" })
    local held_manual = { tier = t1_id, kind = "gtu", reach = gtu_reach, category = self_cat, parsed = { tier = t1_id, kind = "gtu", is_auto = false, mask = 1 } }
    local sp_man = guides.build_dummy_specs(surface, { x = 5.5, y = 395.5 }, held_manual, 12, nil, nil, nil)
    local dm = specs_for(sp_man, m_gtu.position)
    local manual_ok = (dm[D.north] == gtu_reach) and (dm[D.east] == nil) and (dm[D.south] == nil) and (dm[D.west] == nil)

    local real_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 20.5, 395.5 }, direction = D.north, force = "player" })
    real_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    local gh_utu = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "utu", 8), position = { 24.5, 395.5 }, direction = D.north, force = "player" })
    local ghost_fluid_ok = (core.get_entity_fluid_id(gh_utu) == FLUID_A)

    local rec1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 30.5, 395.5 }, direction = D.north, force = "player" })
    core.record_recent_placed(player, rec1)
    core.reset_recent_to_entity(player, real_a)
    local rset_reset = core.get_player_recent_set(player) or {}
    local k_rec1 = core.tile_key(surface.index, rec1.position)
    local k_reala = core.tile_key(surface.index, real_a.position)
    local reset_recent_ok = (rset_reset[k_rec1] == nil) and (rset_reset[k_reala] ~= nil)

    storage.recent_placed[player.index] = nil

    local ok = pump_cv_ok and voronoi_yield_ok and voronoi_part_ok and crossing_ok and manual_ok and ghost_fluid_ok and reset_recent_ok
    check("V32", ok, string.format(
      "pump_cv=%s vor_y=%s vor_p=%s cross=%s man=%s gh_f=%s rst_r=%s",
      tostring(pump_cv_ok), tostring(voronoi_yield_ok), tostring(voronoi_part_ok),
      tostring(crossing_ok), tostring(manual_ok), tostring(ghost_fluid_ok), tostring(reset_recent_ok)
    ))
  end

  -- V33: Underground pumps & valve cursor proxies, guides (open/mid-span/no-closed/tier-iso), and auto-replace
  do
    local inv = player.get_main_inventory()
    local cs = player.cursor_stack
    local function specs_for(specs, pos)
      local by_dir = {}
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.x - pos.x) < 0.2 and math.abs(sp.position.y - pos.y) < 0.2 then
          by_dir[sp.direction] = sp.length
        end
      end
      return by_dir
    end

    -- 1. Prototype integrity for *-auto storage-tank proxies and real items/entities
    local fc_names = { "cfh-ug-small-pump-1" }
    if shared.HAS_UG_VALVE then
      table.insert(fc_names, shared.VALVE_NAME)
    end
    if shared.IS_NULLIUS then
      table.insert(fc_names, "cfh-ug-small-pump-2")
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

    -- 2. get_held_connector recognizes pump/valve cursor stack & cursor ghost
    local held_api_ok = true
    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    for _, fname in ipairs(fc_names) do
      local fc = shared.FLOW_CONTROL_ITEMS[fname]
      cs.set_stack({ name = fname, count = 1 })
      local h1 = guides.get_held_connector(player)
      cs.clear()
      player.cursor_ghost = fname
      local h2 = guides.get_held_connector(player)
      player.cursor_ghost = nil
      local exp_cat = shared.tier_connection_category(fc.tier)
      if not (h1 and h1.is_flow_control and h1.tier == fc.tier and h1.reach == fc.distance and h1.category == exp_cat
        and h2 and h2.is_flow_control and h2.tier == fc.tier and h2.reach == fc.distance and h2.category == exp_cat) then
        held_api_ok = false
      end
    end

    -- 3. Guide specs for held pump/valve: open ports, NO closed ports, mid-span connected, pass perp, tier-isolated
    local pump1_fc = shared.FLOW_CONTROL_ITEMS["cfh-ug-small-pump-1"]
    local p_reach = pump1_fc.distance
    local t1_gtu_reach = shared.tier_distance(t1_id, "gtu")
    local eff_gtu_pump = math.min(t1_gtu_reach, p_reach)
    local t1_cat = shared.tier_connection_category(t1_id)

    -- 3a) Open GTU (South only) + closed side + perp closed GTU at y=417.5 + opposing vanilla/Nullius PTG (dir=south -> UG port faces north)
    local open_gtu = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 5.5, 415.5 }, direction = D.north, force = "player" })
    local perp_gtu = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 5.5, 417.5 }, direction = D.north, force = "player" })
    local van_ptg  = surface.create_entity({ name = t1.source_pipe, position = { 5.5, 421.5 }, direction = D.south, force = "player" })

    -- 3b) Connected mid-span span A(S,y=415.5) <---> B(N,y=421.5) (distance 6)
    local span_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 15.5, 415.5 }, direction = D.north, force = "player" })
    local span_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 15.5, 421.5 }, direction = D.north, force = "player" })
    span_a.add_fluid(1, { name = FLUID_A, amount = 50 })

    -- 3c) Placed pump (and -cv pump if CV enabled)
    local placed_pump = surface.create_entity({ name = "cfh-ug-small-pump-1", position = { 25.5, 418.5 }, direction = D.north, force = "player", raise_built = true })
    local placed_cv = nil
    if script.active_mods["configurable-valves"] then
      placed_cv = surface.create_entity({ name = "cfh-ug-small-pump-1-cv", position = { 31.5, 418.5 }, direction = D.east, force = "player", raise_built = true })
    end

    cs.set_stack({ name = "cfh-ug-small-pump-1", count = 1 })
    local held_p1 = guides.get_held_connector(player)
    local p1_specs = guides.build_dummy_specs(surface, { x = 18.5, y = 418.5 }, held_p1, 24, nil, nil, nil)
    cs.clear()

    local d_open = specs_for(p1_specs, open_gtu.position)
    local d_perp = specs_for(p1_specs, perp_gtu.position)
    local d_van  = specs_for(p1_specs, van_ptg.position)
    local d_span_a = specs_for(p1_specs, span_a.position)
    local d_span_b = specs_for(p1_specs, span_b.position)
    local d_pump   = specs_for(p1_specs, placed_pump.position)
    local guides_p1_ok = (d_open[D.south] == 5) and (d_open[D.north] == nil) and (d_open[D.east] == nil) and (d_open[D.west] == nil)
      and (d_perp[D.east] == eff_gtu_pump) and (d_perp[D.south] == nil) and (d_perp[D.north] == nil)
      and (d_van[D.north] == 5) and (d_van[D.south] == nil)
      and (d_span_a[D.south] == 5) and (d_span_b[D.north] == 5)
      and (d_pump[D.north] == p_reach) and (d_pump[D.south] == p_reach) and (d_pump[D.east] == nil)
    if placed_cv then
      local d_cv = specs_for(p1_specs, placed_cv.position)
      guides_p1_ok = guides_p1_ok and (d_cv[D.east] == p_reach) and (d_cv[D.west] == p_reach) and (d_cv[D.north] == nil)
    end

    -- Check valve held connector gives identical open-port rays (when underground valve is enabled)
    local guides_valve_ok = true
    if shared.HAS_UG_VALVE then
      cs.set_stack({ name = shared.VALVE_NAME, count = 1 })
      local held_v = guides.get_held_connector(player)
      local v_specs = guides.build_dummy_specs(surface, { x = 5.5, y = 418.5 }, held_v, 16, nil, nil, nil)
      cs.clear()
      local dv_open = specs_for(v_specs, open_gtu.position)
      guides_valve_ok = (dv_open[D.south] == 5) and (dv_open[D.west] == nil)
    end

    -- Nullius tier isolation & Tier-4 specs check on pump-2 vs n1/n2/n3 GTUs
    local tier_iso_ok = true
    if shared.IS_NULLIUS and prototypes.item["cfh-ug-small-pump-2"] then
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
        local gn1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 45.5, 415.5 }, direction = D.north, force = "player" })
        local gn2 = surface.create_entity({ name = shared.entity_name(t2_id, "gtu", 4), position = { 48.5, 415.5 }, direction = D.north, force = "player" })
        local gn3 = surface.create_entity({ name = shared.entity_name(t3_id, "gtu", 4), position = { 51.5, 415.5 }, direction = D.north, force = "player" })
        cs.set_stack({ name = "cfh-ug-small-pump-2", count = 1 })
        local held_p2 = guides.get_held_connector(player)
        local p2_specs = guides.build_dummy_specs(surface, { x = 48.5, y = 415.5 }, held_p2, 16, nil, nil, nil)
        cs.clear()
        local dn1 = specs_for(p2_specs, gn1.position)
        local dn2 = specs_for(p2_specs, gn2.position)
        local dn3 = specs_for(p2_specs, gn3.position)
        tier_iso_ok = tier_iso_ok and (dn1[D.south] == nil) and (dn2[D.south] == nil) and (dn3[D.south] == shared.tier_distance(t3_id, "gtu"))
      end
    end

    -- 4. Auto-replace *-auto -> real entity / ghost, mid-span split, and anti-mix rejection
    local mid_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 15.5, 418.5 }, direction = D.north, force = "player" })
    local mid_real = core.replace_flow_control_auto(mid_auto, player)
    local mid_split_ok = mid_real and mid_real.valid and (mid_real.name == "cfh-ug-small-pump-1")
      and (mid_real.direction == D.north)
      and (count_connected_underground(mid_real) == 2)
      and (span_a.get_fluid_segment_id(1) ~= span_b.get_fluid_segment_id(1))

    local gh_p_auto = surface.create_entity({ name = "entity-ghost", inner_name = "cfh-ug-small-pump-1-auto", position = { 55.5, 418.5 }, direction = D.west, force = "player" })
    local gh_p_real = core.replace_flow_control_auto(gh_p_auto, player)
    local fc_replace_ok = gh_p_real and gh_p_real.valid and (gh_p_real.type == "entity-ghost") and (gh_p_real.ghost_name == "cfh-ug-small-pump-1") and (gh_p_real.direction == D.west)
    if shared.HAS_UG_VALVE then
      local gh_v_auto = surface.create_entity({ name = "entity-ghost", inner_name = shared.VALVE_NAME .. "-auto", position = { 58.5, 418.5 }, direction = D.south, force = "player" })
      local gh_v_real = core.replace_flow_control_auto(gh_v_auto, player)
      local real_v_auto = surface.create_entity({ name = shared.VALVE_NAME .. "-auto", position = { 61.5, 418.5 }, direction = D.east, force = "player" })
      local real_v = core.replace_flow_control_auto(real_v_auto, player)
      fc_replace_ok = fc_replace_ok
        and gh_v_real and gh_v_real.valid and (gh_v_real.type == "entity-ghost") and (gh_v_real.ghost_name == shared.VALVE_NAME) and (gh_v_real.direction == D.south)
        and real_v and real_v.valid and (real_v.name == shared.VALVE_NAME) and (real_v.direction == D.east)
    end

    -- Anti-mix rejection between opposing FLUID_A (north) and FLUID_B (south) ports
    -- Place them `half` tiles away from center so each reaches the pump (`half <= p_reach`)
    -- without directly connecting to each other (`2 * half > p_reach`).
    local mix_half = p_reach - 2
    local mix_in = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 70.5, 418.5 + mix_half }, direction = D.north, force = "player" })
    local mix_out = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 70.5, 418.5 - mix_half }, direction = D.north, force = "player" })
    mix_in.add_fluid(1, { name = FLUID_B, amount = 50 })
    mix_out.add_fluid(1, { name = FLUID_A, amount = 50 })
    inv.clear()
    local mix_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 70.5, 418.5 }, direction = D.north, force = "player" })
    local mix_res = core.replace_flow_control_auto(mix_auto, player)
    local mix_reject_ok = (mix_res == nil)
      and (mix_in.get_fluid_segment_id(1) ~= mix_out.get_fluid_segment_id(1))
      and (surface.find_entity("cfh-ug-small-pump-1", { 70.5, 418.5 }) == nil)
      and (surface.find_entity("cfh-ug-small-pump-1-auto", { 70.5, 418.5 }) == nil)
      and (inv.get_item_count("cfh-ug-small-pump-1") == 1)

    local ok = proto_ok and held_api_ok and guides_p1_ok and guides_valve_ok and tier_iso_ok and mid_split_ok and fc_replace_ok and mix_reject_ok
    check("V33", ok, string.format(
      "proto=%s held=%s p1=%s valve=%s iso=%s split=%s repl=%s mix=%s",
      tostring(proto_ok), tostring(held_api_ok), tostring(guides_p1_ok), tostring(guides_valve_ok),
      tostring(tier_iso_ok), tostring(mid_split_ok), tostring(fc_replace_ok), tostring(mix_reject_ok)
    ))
  end

  -- V34: Dense 10x10 grid incremental dummy reuse, exact parity with build_dummy_specs, & refresh profiling
  do
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    inv.clear()
    inv.insert({ name = utu_item, count = 40 })
    guides.clear(player.index)
    storage.recent_placed = storage.recent_placed or {}
    storage.recent_placed[player.index] = nil
    storage.cursor_fluid = storage.cursor_fluid or {}
    storage.cursor_fluid[player.index] = nil

    for row = 0, 9 do
      local py = 440.5 + row * 2
      for col = 0, 9 do
        local px = -90.5 + col * 2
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

    if is_mock then
      player.position = { x = -81.5, y = 449.5 }
    else
      player.teleport({ -81.5, 449.5 }, surface)
    end
    player.cursor_ghost = utu_item
    guides.refresh_for_player(player)

    local g_store = storage.guides and storage.guides[player.index] or nil
    local old_map = g_store and g_store.dummy_map or {}
    local tracked_uids = {}
    local tracked_count = 0
    for k, entry in pairs(old_map) do
      -- Exclude bottom-most row (y=458.5 -> y2=917) and edge col (x=-68.5)
      if not k:match(":917:") and entry.entity and entry.entity.valid and entry.entity.unit_number then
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
    local built_edge = sim_build(utu_item, { -68.5, 458.5 }, D.north)
    guides.refresh_for_player(player, nil, { x = -68.5, y = 458.5 })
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
    local expected_specs = guides.build_dummy_specs(surface, player.position, held_now, nil, nil, core.get_player_recent_set(player), storage.cursor_fluid[player.index])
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

    player.cursor_ghost = nil
    guides.clear(player.index)
    if is_mock then
      player.position = { x = 0, y = 0 }
    end

    local ok = (built_edge ~= nil and built_edge.valid) and reuse_ok and parity_ok and cache_ok
    local prof_str = prof and serpent.line(prof, { comment = false }) or "n/a"
    check("V34", ok, string.format(
      "reused=%d/%d parity=%s cache=%s dummies=%d prof=%s",
      reused_count, tracked_count, tostring(parity_ok), tostring(cache_ok), actual_cnt, prof_str
    ))
  end

  -- V35: UTU drag-to-place in a line (max-reach I-chains, obstacle hop, pass-under, sideways bus guard, 90-deg turn, ghosts)
  do
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    local utu_reach = shared.tier_distance(t1_id, "utu")
    local utu_auto_name = shared.auto_name(t1_id, "utu")

    local function sim_drag_step(pos, cursor_dir, is_moving, is_ghost)
      local auto_ent
      if is_ghost then
        auto_ent = surface.create_entity({
          name = "entity-ghost",
          inner_name = utu_auto_name,
          position = pos,
          direction = cursor_dir,
          force = "player",
        })
      else
        if not core.player_has_free_build(player) then
          core.adjust_player_item(player, utu_item, -1)
        end
        auto_ent = surface.create_entity({
          name = utu_auto_name,
          position = pos,
          direction = cursor_dir,
          force = "player",
        })
      end
      local auto_info = shared.parse_entity_name(utu_auto_name)
      local suppress_drag_restart = false
      if is_moving then
        local handled, d_ent, _, sup = drag.handle_drag_build(auto_ent, player, auto_info, cursor_dir)
        suppress_drag_restart = (sup == true)
        if handled then
          return d_ent
        end
      end
      local final_e, lfluid = core.apply_on_built(auto_ent, player, { tier = t1_id, kind = "utu", is_auto = true, user_item = utu_item }, nil, nil, nil)
      if final_e and final_e.valid then
        if not suppress_drag_restart then
          drag.start_session(player, final_e, auto_info, cursor_dir, lfluid)
        end
      else
        drag.clear(player.index)
      end
      return final_e
    end

    -- 1. Straight max-reach line drag: x = 0.5 .. (2 * utu_reach + 5.5) along y = 480.5 with D.east
    inv.clear()
    player.cursor_stack.clear()
    inv.insert({ name = utu_item, count = 40 })
    drag.clear(player.index)
    local line1_end = 2 * utu_reach + 5
    sim_drag_step({ 0.5, 480.5 }, D.east, false, false)
    for x = 1, line1_end do
      sim_drag_step({ x + 0.5, 480.5 }, D.east, true, false)
    end
    drag.clear(player.index)

    local e0 = core.find_connector_at(surface, { 0.5, 480.5 })
    local e1 = core.find_connector_at(surface, { utu_reach + 0.5, 480.5 })
    local e2 = core.find_connector_at(surface, { 2 * utu_reach + 0.5, 480.5 })
    local e3 = core.find_connector_at(surface, { line1_end + 0.5, 480.5 })
    local l_inv = core.count_player_item(player, utu_item)
    local mid_strays = 0
    for x = 1, line1_end - 1 do
      if x ~= utu_reach and x ~= 2 * utu_reach and core.find_connector_at(surface, { x + 0.5, 480.5 }) then
        mid_strays = mid_strays + 1
      end
    end
    local s0 = e0 and e0.valid and e0.get_fluid_segment_id(1) or nil
    local line1_ok = e0 and e1 and e2 and e3
      and (core.get_connector_world_mask(e0) == 2)
      and (core.get_connector_world_mask(e1) == 10)
      and (core.get_connector_world_mask(e2) == 10)
      and (core.get_connector_world_mask(e3) == 8)
      and (mid_strays == 0)
      and (s0 ~= nil) and (e1.get_fluid_segment_id(1) == s0) and (e2.get_fluid_segment_id(1) == s0) and (e3.get_fluid_segment_id(1) == s0)
      and (l_inv == 36)

    -- 2. Obstacle hop: wall/pipe occupying x = utu_reach on y = 505.5
    inv.clear()
    player.cursor_stack.clear()
    inv.insert({ name = utu_item, count = 20 })
    drag.clear(player.index)
    local obs = prototypes.entity["stone-wall"] and "stone-wall" or "pipe"
    surface.create_entity({ name = obs, position = { utu_reach + 0.5, 505.5 }, force = "player" })
    sim_drag_step({ 0.5, 505.5 }, D.east, false, false)
    for x = 1, utu_reach + 4 do
      if x ~= utu_reach then
        sim_drag_step({ x + 0.5, 505.5 }, D.east, true, false)
      end
    end
    drag.clear(player.index)
    local h0 = core.find_connector_at(surface, { 0.5, 505.5 })
    local hm = core.find_connector_at(surface, { utu_reach - 0.5, 505.5 })
    local he = core.find_connector_at(surface, { utu_reach + 4.5, 505.5 })
    local h_inv = core.count_player_item(player, utu_item)
    local hop_ok = h0 and hm and he
      and (core.get_connector_world_mask(h0) == 2)
      and (core.get_connector_world_mask(hm) == 10)
      and (core.get_connector_world_mask(he) == 8)
      and (h0.get_fluid_segment_id(1) == he.get_fluid_segment_id(1))
      and (h_inv == 17)

    -- 3. Perpendicular pass-under: N-S UTU at (utu_reach + 3.5, 530.5), drag E-W across x = 0..utu_reach+7
    inv.clear()
    player.cursor_stack.clear()
    inv.insert({ name = utu_item, count = 20 })
    drag.clear(player.index)
    local perp = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { utu_reach + 3.5, 530.5 }, direction = D.north, force = "player" })
    sim_drag_step({ 0.5, 530.5 }, D.east, false, false)
    for x = 1, utu_reach + 7 do
      if x ~= utu_reach + 3 then
        sim_drag_step({ x + 0.5, 530.5 }, D.east, true, false)
      end
    end
    drag.clear(player.index)
    local pu0 = core.find_connector_at(surface, { 0.5, 530.5 })
    local pu_mid = core.find_connector_at(surface, { utu_reach + 0.5, 530.5 })
    local pu1 = core.find_connector_at(surface, { utu_reach + 7.5, 530.5 })
    local pass_strays = 0
    for x = 1, utu_reach + 6 do
      if x ~= utu_reach and x ~= utu_reach + 3 and core.find_connector_at(surface, { x + 0.5, 530.5 }) then
        pass_strays = pass_strays + 1
      end
    end
    local p_inv = core.count_player_item(player, utu_item)
    local pass_ok = perp and perp.valid and (core.get_connector_world_mask(perp) == 5)
      and pu0 and pu_mid and pu1
      and (core.get_connector_world_mask(pu0) == 2)
      and (core.get_connector_world_mask(pu_mid) == 10)
      and (core.get_connector_world_mask(pu1) == 8)
      and (pass_strays == 0)
      and (pu0.get_fluid_segment_id(1) == pu_mid.get_fluid_segment_id(1))
      and (pu0.get_fluid_segment_id(1) == pu1.get_fluid_segment_id(1))
      and (pu0.get_fluid_segment_id(1) ~= perp.get_fluid_segment_id(1))
      and (p_inv == 17)

    -- 4. Automatic parallel bus detection: 4 parallel N-S ports at y=551.5, drag E across y=555.5 keeps all 4 perpendicular without R gating
    inv.clear()
    player.cursor_stack.clear()
    inv.insert({ name = utu_item, count = 20 })
    drag.clear(player.index)
    for x = 0, 3 do
      surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { x + 0.5, 551.5 }, direction = D.north, force = "player" })
    end
    sim_drag_step({ 0.5, 555.5 }, D.east, false, false)
    for x = 1, 3 do
      sim_drag_step({ x + 0.5, 555.5 }, D.east, true, false)
    end
    drag.clear(player.index)
    local bus_cnt = 0
    local bus_masks = {}
    for x = 0, 3 do
      local bu = core.find_connector_at(surface, { x + 0.5, 555.5 })
      local wm = (bu and bu.valid) and core.get_connector_world_mask(bu) or -1
      bus_masks[#bus_masks + 1] = tostring(wm)
      if bu and bu.valid and shared.has_bit(wm, 1) then
        bus_cnt = bus_cnt + 1
      end
    end
    local bus_ok = (bus_cnt == 4)

    -- 5. 90-degree corner turn: drag E (0..4, y=580.5) then S (4, y=581.5..584.5)
    inv.clear()
    player.cursor_stack.clear()
    inv.insert({ name = utu_item, count = 20 })
    drag.clear(player.index)
    sim_drag_step({ 0.5, 580.5 }, D.east, false, false)
    for x = 1, 4 do
      sim_drag_step({ x + 0.5, 580.5 }, D.east, true, false)
    end
    for y = 581, 584 do
      sim_drag_step({ 4.5, y + 0.5 }, D.east, true, false)
    end
    drag.clear(player.index)
    local c_start = core.find_connector_at(surface, { 0.5, 580.5 })
    local c_turn  = core.find_connector_at(surface, { 4.5, 580.5 })
    local c_end   = core.find_connector_at(surface, { 4.5, 584.5 })
    local c_inv = core.count_player_item(player, utu_item)
    local corner_ok = c_start and c_turn and c_end
      and (core.get_connector_world_mask(c_start) == 2)
      and (core.get_connector_world_mask(c_turn) == 12)
      and (core.get_connector_world_mask(c_end) == 1)
      and (c_start.get_fluid_segment_id(1) == c_end.get_fluid_segment_id(1))
      and (c_inv == 17)

    -- 6. Shift+LMB ghost drag across utu_reach + 4 tiles -> 0 items consumed, ghosts at 0, utu_reach, utu_reach + 4
    inv.clear()
    player.cursor_stack.clear()
    inv.insert({ name = utu_item, count = 10 })
    drag.clear(player.index)
    sim_drag_step({ 0.5, 608.5 }, D.east, false, true)
    for x = 1, utu_reach + 4 do
      sim_drag_step({ x + 0.5, 608.5 }, D.east, true, true)
    end
    drag.clear(player.index)
    local g0 = core.find_connector_at(surface, { 0.5, 608.5 })
    local g1 = core.find_connector_at(surface, { utu_reach + 0.5, 608.5 })
    local g2 = core.find_connector_at(surface, { utu_reach + 4.5, 608.5 })
    local g_stray = 0
    for x = 1, utu_reach + 3 do
      if x ~= utu_reach and core.find_connector_at(surface, { x + 0.5, 608.5 }) then
        g_stray = g_stray + 1
      end
    end
    local g_inv = core.count_player_item(player, utu_item)
    local ghost_drag_ok = g0 and g1 and g2
      and core.is_ghost(g0) and core.is_ghost(g1) and core.is_ghost(g2)
      and (core.get_connector_world_mask(g0) == 2)
      and (core.get_connector_world_mask(g1) == 10)
      and (core.get_connector_world_mask(g2) == 8)
      and (g_stray == 0)
      and (g_inv == 10)

    -- 7. Drag starting with created_by_moving=true (e.g. after dragging off an obstacle) -> starts session and chains cleanly
    inv.clear()
    player.cursor_stack.clear()
    inv.insert({ name = utu_item, count = 20 })
    drag.clear(player.index)
    local ms_end = utu_reach + 3
    for x = 0, ms_end do
      sim_drag_step({ x + 0.5, 750.5 }, D.east, true, false)
    end
    drag.clear(player.index)
    local ms0 = core.find_connector_at(surface, { 0.5, 750.5 })
    local ms1 = core.find_connector_at(surface, { utu_reach + 0.5, 750.5 })
    local ms2 = core.find_connector_at(surface, { ms_end + 0.5, 750.5 })
    local ms_strays = 0
    for x = 1, ms_end - 1 do
      if x ~= utu_reach and core.find_connector_at(surface, { x + 0.5, 750.5 }) then
        ms_strays = ms_strays + 1
      end
    end
    local ms_inv = core.count_player_item(player, utu_item)
    local ms_ok = ms0 and ms1 and ms2
      and (core.get_connector_world_mask(ms0) == 2)
      and (core.get_connector_world_mask(ms1) == 10)
      and (core.get_connector_world_mask(ms2) == 8)
      and (ms_strays == 0)
      and (ms_inv == 17)

    -- 8. Small cursor stack (3 items across utu_reach + 1 tiles): refunds restore empty cursor_stack directly
    inv.clear()
    drag.clear(player.index)
    local cs = player.cursor_stack
    cs.set_stack({ name = utu_item, count = 3 })
    local ss_end = utu_reach + 1
    local ss_cursor_kept = true
    for x = 0, ss_end do
      if not (cs and cs.valid and cs.valid_for_read and cs.name == utu_item and cs.count >= 1) then
        ss_cursor_kept = false
        break
      end
      if cs.count > 1 then
        cs.count = cs.count - 1
      else
        cs.clear()
      end
      local auto_ent = surface.create_entity({ name = utu_auto_name, position = { x + 0.5, 780.5 }, direction = D.east, force = "player" })
      local auto_info = shared.parse_entity_name(utu_auto_name)
      local handled, _, _, sup = false, nil, nil, false
      if x > 0 then
        handled, _, _, sup = drag.handle_drag_build(auto_ent, player, auto_info, D.east)
      end
      if not handled then
        local final_e, lfluid = core.apply_on_built(auto_ent, player, { tier = t1_id, kind = "utu", is_auto = true, user_item = utu_item }, nil, nil, nil)
        if final_e and final_e.valid and not sup then
          drag.start_session(player, final_e, auto_info, D.east, lfluid)
        end
      end
    end
    local ss0 = core.find_connector_at(surface, { 0.5, 780.5 })
    local ss1 = core.find_connector_at(surface, { utu_reach + 0.5, 780.5 })
    local ss2 = core.find_connector_at(surface, { ss_end + 0.5, 780.5 })
    local ss_strays = 0
    for x = 1, ss_end - 1 do
      if x ~= utu_reach and core.find_connector_at(surface, { x + 0.5, 780.5 }) then
        ss_strays = ss_strays + 1
      end
    end
    local small_stack_ok = ss_cursor_kept and ss0 and ss1 and ss2
      and (core.get_connector_world_mask(ss0) == 2)
      and (core.get_connector_world_mask(ss1) == 10)
      and (core.get_connector_world_mask(ss2) == 8)
      and (ss_strays == 0)
      and (not cs.valid_for_read)
      and (inv.get_item_count(utu_item) == 0)
    cs.clear()
    drag.clear(player.index)

    -- 9. Tile-edge find_connector_at isolation (positive & negative coords)
    local te_pos = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { 0.5, 810.5 }, direction = D.north, force = "player" })
    local te_neg = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { -1.5, 810.5 }, direction = D.north, force = "player" })
    local edge_ok = te_pos and te_neg
      and (core.find_connector_at(surface, { 1.05, 810.5 }) == nil)
      and (core.find_connector_at(surface, { 1.01, 810.5 }) == nil)
      and (core.find_connector_at(surface, { -0.05, 810.5 }) == nil)
      and (core.find_connector_at(surface, { -2.05, 810.5 }) == nil)
      and (core.find_connector_at(surface, { 0.05, 810.5 }) == te_pos)
      and (core.find_connector_at(surface, { 0.95, 810.5 }) == te_pos)
      and (core.find_connector_at(surface, { -1.05, 810.5 }) == te_neg)
      and (core.find_connector_at(surface, { -1.95, 810.5 }) == te_neg)

    -- 10. drag.preserve_on_noop_replace on trail/anchor fast-replace & perpendicular pass-over
    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    inv.insert({ name = utu_item, count = 20 })
    drag.clear(player.index)
    local pr_perp = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 4.5, 830.5 }, direction = D.north, force = "player" })
    sim_drag_step({ 0.5, 830.5 }, D.east, false, false)
    sim_drag_step({ 1.5, 830.5 }, D.east, true, false)
    local pr_trail_old = core.find_connector_at(surface, { 1.5, 830.5 })
    local pr_trail_wmask = pr_trail_old and core.get_connector_world_mask(pr_trail_old) or 8
    if not core.player_has_free_build(player) then
      core.adjust_player_item(player, utu_item, shared.item_cost("utu", pr_trail_wmask) - 1)
    end
    local pr_trail_auto = surface.create_entity({
      name = utu_auto_name,
      position = { 1.5, 830.5 },
      direction = D.east,
      force = "player",
      fast_replace = true,
      spill = false,
      create_build_effect_smoke = false,
    })
    local pr_trail_new = core.apply_on_built(pr_trail_auto, player, { tier = t1_id, kind = "utu", is_auto = true, user_item = utu_item }, {
      tier = t1_id,
      kind = "utu",
      dir = D.north,
      pos = { x = 1.5, y = 830.5 },
      wmask = pr_trail_wmask,
      old_local_mask = 0,
      old_cost = shared.item_cost("utu", pr_trail_wmask),
      health_ratio = 1,
      was_ghost = false,
      tick = game.tick,
    }, nil, nil)
    local pr_keep1 = drag.preserve_on_noop_replace(player.index, pr_trail_new, shared.parse_entity_name(utu_auto_name), false)
    if not core.player_has_free_build(player) then
      core.adjust_player_item(player, utu_item, shared.item_cost("utu", 5) - 1)
    end
    local pr_perp_auto = surface.create_entity({
      name = utu_auto_name,
      position = { 4.5, 830.5 },
      direction = D.east,
      force = "player",
      fast_replace = true,
      spill = false,
      create_build_effect_smoke = false,
    })
    local pr_perp_new = core.apply_on_built(pr_perp_auto, player, { tier = t1_id, kind = "utu", is_auto = true, user_item = utu_item }, {
      tier = t1_id,
      kind = "utu",
      dir = D.north,
      pos = { x = 4.5, y = 830.5 },
      wmask = 5,
      old_local_mask = 5,
      old_cost = 1,
      health_ratio = 1,
      was_ghost = false,
      tick = game.tick,
    }, nil, nil)
    local pr_keep2 = drag.preserve_on_noop_replace(player.index, pr_perp_new, shared.parse_entity_name(utu_auto_name), false)
    sim_drag_step({ 6.5, 830.5 }, D.east, true, false)
    drag.clear(player.index)
    local pr0 = core.find_connector_at(surface, { 0.5, 830.5 })
    local pr_mid = core.find_connector_at(surface, { 1.5, 830.5 })
    local pr_end = core.find_connector_at(surface, { 6.5, 830.5 })
    local preserve_ok = pr_keep1 and pr_keep2 and pr_perp_new and pr_perp_new.valid
      and pr0 and (pr_mid == nil) and pr_end
      and (core.get_connector_world_mask(pr0) == 2)
      and (core.get_connector_world_mask(pr_end) == 8)
      and (core.get_connector_world_mask(pr_perp_new) == 5)

    -- 11. Auto-ghost cursor fallback refund: cursor_ghost set when stack empties, refund restores cursor_stack
    inv.clear()
    cs.clear()
    player.cursor_ghost = nil
    drag.clear(player.index)
    cs.set_stack({ name = utu_item, count = 3 })
    local ag_end = utu_reach + 1
    local ag_cursor_kept = true
    for x = 0, ag_end do
      if not (cs and cs.valid and cs.valid_for_read and cs.name == utu_item and cs.count >= 1) then
        ag_cursor_kept = false
        break
      end
      if cs.count > 1 then
        cs.count = cs.count - 1
      else
        cs.clear()
        player.cursor_ghost = utu_item
      end
      local auto_ent = surface.create_entity({ name = utu_auto_name, position = { x + 0.5, 850.5 }, direction = D.east, force = "player" })
      local auto_info = shared.parse_entity_name(utu_auto_name)
      local handled, _, _, sup = false, nil, nil, false
      if x > 0 then
        handled, _, _, sup = drag.handle_drag_build(auto_ent, player, auto_info, D.east)
      end
      if not handled then
        local final_e, lfluid = core.apply_on_built(auto_ent, player, { tier = t1_id, kind = "utu", is_auto = true, user_item = utu_item }, nil, nil, nil)
        if final_e and final_e.valid and not sup then
          drag.start_session(player, final_e, auto_info, D.east, lfluid)
        end
      end
    end
    local ag0 = core.find_connector_at(surface, { 0.5, 850.5 })
    local ag1 = core.find_connector_at(surface, { utu_reach + 0.5, 850.5 })
    local ag2 = core.find_connector_at(surface, { ag_end + 0.5, 850.5 })
    local ag_strays = 0
    for x = 1, ag_end - 1 do
      if x ~= utu_reach and core.find_connector_at(surface, { x + 0.5, 850.5 }) then
        ag_strays = ag_strays + 1
      end
    end
    local auto_ghost_ok = ag_cursor_kept and ag0 and ag1 and ag2
      and (core.get_connector_world_mask(ag0) == 2)
      and (core.get_connector_world_mask(ag1) == 10)
      and (core.get_connector_world_mask(ag2) == 8)
      and (ag_strays == 0)
      and (not cs.valid_for_read)
      and (inv.get_item_count(utu_item) == 0)
    cs.clear()
    player.cursor_ghost = nil
    drag.clear(player.index)

    local ok = line1_ok and hop_ok and pass_ok and bus_ok and corner_ok and ghost_drag_ok and ms_ok and small_stack_ok and edge_ok and preserve_ok and auto_ghost_ok
    check("V35", ok, string.format(
      "line=%s(%s,%s,%s,%s,tot=%d) hop=%s(%s,%s,%s,tot=%d) pass=%s(%s,%s,%s,stray=%d,tot=%d) bus=%s(cnt=%d,m=%s) corner=%s(%s,%s,%s,tot=%d) ghost=%s(%s,%s,%s,inv=%d) mstart=%s(%s,%s,%s,stray=%d,tot=%d) sstack=%s(kept=%s,m=%s,%s,%s,stray=%d,cs=%d,inv=%d) edge=%s preserve=%s aghost=%s(kept=%s,m=%s,%s,%s,stray=%d)",
      tostring(line1_ok),
      tostring(e0 and core.get_connector_world_mask(e0)),
      tostring(e1 and core.get_connector_world_mask(e1)),
      tostring(e2 and core.get_connector_world_mask(e2)),
      tostring(e3 and core.get_connector_world_mask(e3)),
      l_inv,
      tostring(hop_ok),
      tostring(h0 and core.get_connector_world_mask(h0)),
      tostring(hm and core.get_connector_world_mask(hm)),
      tostring(he and core.get_connector_world_mask(he)),
      h_inv,
      tostring(pass_ok),
      tostring(pu0 and core.get_connector_world_mask(pu0)),
      tostring(pu_mid and core.get_connector_world_mask(pu_mid)),
      tostring(pu1 and core.get_connector_world_mask(pu1)),
      pass_strays,
      p_inv,
      tostring(bus_ok), bus_cnt, table.concat(bus_masks, "/"),
      tostring(corner_ok),
      tostring(c_start and core.get_connector_world_mask(c_start)),
      tostring(c_turn and core.get_connector_world_mask(c_turn)),
      tostring(c_end and core.get_connector_world_mask(c_end)),
      c_inv,
      tostring(ghost_drag_ok),
      tostring(g0 and core.get_connector_world_mask(g0)),
      tostring(g1 and core.get_connector_world_mask(g1)),
      tostring(g2 and core.get_connector_world_mask(g2)),
      g_inv,
      tostring(ms_ok),
      tostring(ms0 and core.get_connector_world_mask(ms0)),
      tostring(ms1 and core.get_connector_world_mask(ms1)),
      tostring(ms2 and core.get_connector_world_mask(ms2)),
      ms_strays,
      ms_inv,
      tostring(small_stack_ok),
      tostring(ss_cursor_kept),
      tostring(ss0 and core.get_connector_world_mask(ss0)),
      tostring(ss1 and core.get_connector_world_mask(ss1)),
      tostring(ss2 and core.get_connector_world_mask(ss2)),
      ss_strays,
      (cs and cs.valid and cs.valid_for_read) and cs.count or 0,
      inv.get_item_count(utu_item),
      tostring(edge_ok),
      tostring(preserve_ok),
      tostring(auto_ghost_ok),
      tostring(ag_cursor_kept),
      tostring(ag0 and core.get_connector_world_mask(ag0)),
      tostring(ag1 and core.get_connector_world_mask(ag1)),
      tostring(ag2 and core.get_connector_world_mask(ag2)),
      ag_strays
    ))
  end

  -- V36: Guide Truth Contract (live C++ A/K-L-M/X, m0 defaults, conservative GTU/tail, symmetric/manual midspan, pump/valve clip, toggle mixing, ghost revive, drag/upgrade guides)
  do
    local inv = player.get_main_inventory()
    local utu_item = shared.user_item_name(t1_id, "utu")
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_reach = shared.tier_distance(t1_id, "utu")
    local gtu_reach = shared.tier_distance(t1_id, "gtu")
    local self_cat = shared.tier_connection_category(t1_id)
    local held_utu = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat }

    local function specs_for(specs, pos)
      local by_dir = {}
      local cnt = 0
      for _, sp in ipairs(specs) do
        if math.abs(sp.position.x - pos.x) < 0.2 and math.abs(sp.position.y - pos.y) < 0.2 then
          by_dir[sp.direction] = sp.length
          cnt = cnt + 1
        end
      end
      return by_dir, cnt
    end

    -- 36a. Live C++ A / K-L-M / X engine pairing + in-between placement
    local ga = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 10.5, 640.5 }, direction = D.north, force = "player" })
    local gk = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 7.5, 643.5 }, direction = D.north, force = "player" })
    local gl = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 10), position = { 10.5, 643.5 }, direction = D.north, force = "player" })
    local gm = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 13.5, 643.5 }, direction = D.north, force = "player" })
    gk.add_fluid(1, { name = FLUID_A, amount = 50 })

    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, ga)
    local rset_a = core.get_player_recent_set(player)
    local s36a = guides.build_dummy_specs(surface, { x = 10.5, y = 646.5 }, held_utu, 16, nil, rset_a, nil)
    local spawned_36a = guides.spawn_dummies(surface, s36a, "player")
    local x_auto = surface.create_entity({ name = shared.auto_name(t1_id, "utu"), position = { 10.5, 646.5 }, direction = D.north, force = "player" })
    local cpp_paired_a = false
    if x_auto and x_auto.valid then
      local conns = x_auto.get_fluid_box_pipe_connections(1)
      if conns then
        for _, c in ipairs(conns) do
          local owner = c.target_owner or c.target
          if c.connection_type == "underground" and owner and owner.valid
            and owner.name:match("^cfh%-guide%-")
            and math.abs(owner.position.x - 10.5) < 0.2
            and math.abs(owner.position.y - 640.5) < 0.2 then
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

    inv.clear()
    inv.insert({ name = utu_item, count = 20 })
    inv.insert({ name = gtu_item, count = 20 })
    local x_bet = sim_build(utu_item, { 10.5, 642.5 }, D.north, nil, rset_a)
    local ga_after = core.find_connector_at(surface, { 10.5, 640.5 })
    local gl_after = core.find_connector_at(surface, { 10.5, 643.5 })
    local cpp_klm_ok = cpp_paired_a and x_bet and x_bet.valid and ga_after and gl_after
      and (core.get_connector_world_mask(x_bet) == 1)
      and (core.get_connector_world_mask(gl_after) == 10)
      and (x_bet.get_fluid_segment_id(1) == ga_after.get_fluid_segment_id(1))
    for _, e in ipairs({ x_bet, ga_after, gk, gl_after, gm }) do
      if e and e.valid then e.destroy() end
    end
    storage.recent_placed[player.index] = nil

    -- 36b. Isolated m0 defaults + 4-way guides + second connector opens 0 -> 2
    local iso_g = sim_build(gtu_item, { 25.5, 640.5 }, D.east)
    local iso_u1 = sim_build(utu_item, { 30.5, 650.5 }, D.north)
    local _, u1_guide_cnt = specs_for(guides.build_dummy_specs(surface, { x = 30.5, y = 650.5 }, held_utu, 12, nil, nil, nil), { x = 30.5, y = 650.5 })
    local u1_init_ok = iso_u1 and iso_u1.valid and (core.get_connector_world_mask(iso_u1) == 0)
    local iso_u2 = sim_build(utu_item, { 34.5, 650.5 }, D.north)
    local u1_after = core.find_connector_at(surface, { 30.5, 650.5 })
    local m0_ok = iso_g and iso_g.valid and (core.get_connector_world_mask(iso_g) == 0)
      and u1_init_ok and (u1_guide_cnt == 4)
      and u1_after and u1_after.valid and (core.get_connector_world_mask(u1_after) == 2)
      and iso_u2 and iso_u2.valid and (core.get_connector_world_mask(iso_u2) == 8)
      and (fluid_seg(u1_after) ~= nil) and (fluid_seg(u1_after) == fluid_seg(iso_u2))

    -- 36c. Conservative GTU source_fluid + shadowed tail parity
    local sp_w = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 50.5, 640.5 }, direction = D.north, force = "player" })
    local sp_e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 58.5, 640.5 }, direction = D.north, force = "player" })
    sp_w.add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 54.5, 639.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local gtu_mid = sim_build(gtu_item, { 54.5, 640.5 }, D.north, nil, nil, nil)
    local sp_w_after = core.find_connector_at(surface, { 50.5, 640.5 })

    local sh_a_x = 50.5
    local sh_b_x = 50.5 + gtu_reach - 3
    local sh_z_x = 50.5 + gtu_reach + 3
    local sh_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { sh_a_x, 650.5 }, direction = D.north, force = "player" })
    local sh_b = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { sh_b_x, 650.5 }, direction = D.north, force = "player" })
    storage.recent_placed[player.index] = nil
    core.record_recent_placed(player, sh_a)
    local sh_rset = core.get_player_recent_set(player)
    local sh_specs = guides.build_dummy_specs(surface, { x = sh_a_x + gtu_reach, y = 650.5 }, held_utu, gtu_reach + 10, nil, sh_rset, nil)
    local d_shb = specs_for(sh_specs, sh_b.position)
    local sh_z = sim_build(utu_item, { sh_z_x, 650.5 }, D.north, nil, sh_rset, nil)
    local sh_b_after = core.find_connector_at(surface, { sh_b_x, 650.5 })
    storage.recent_placed[player.index] = nil
    local cons_ok = gtu_mid and gtu_mid.valid and (core.get_connector_world_mask(gtu_mid) == 0)
      and sp_w_after and (fluid_seg(gtu_mid) ~= fluid_seg(sp_w_after))
      and (d_shb[D.east] == nil)
      and sh_z and sh_z.valid and (core.get_connector_world_mask(sh_z) == 0)
      and (fluid_seg(sh_z) ~= fluid_seg(sh_b_after))
      and sh_b_after and (core.get_connector_world_mask(sh_b_after) == 5)

    -- 36d. Symmetric mid-span guides + manual mid-span guides + pump/valve conflict clip
    local sym_e1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 10.5, 670.5 }, direction = D.north, force = "player" })
    local sym_e2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 18.5, 670.5 }, direction = D.north, force = "player" })
    sym_e1.add_fluid(1, { name = FLUID_A, amount = 50 })
    core.record_recent_placed(player, sym_e1)
    local sym_specs = guides.build_dummy_specs(surface, { x = 14.5, y = 670.5 }, held_utu, 12, nil, core.get_player_recent_set(player), nil)
    local d_se1 = specs_for(sym_specs, sym_e1.position)
    local d_se2 = specs_for(sym_specs, sym_e2.position)
    storage.recent_placed[player.index] = nil

    local held_man = { tier = t1_id, kind = "utu", reach = utu_reach, category = self_cat, parsed = { tier = t1_id, kind = "utu", is_auto = false, mask = 10 } }
    local man_specs = guides.build_dummy_specs(surface, { x = 14.5, y = 670.5 }, held_man, 12, nil, nil, nil)
    local dm_se1 = specs_for(man_specs, sym_e1.position)
    local dm_se2 = specs_for(man_specs, sym_e2.position)

    local fc_p = shared.FLOW_CONTROL_ITEMS["cfh-ug-small-pump-1"]
    local fc_dist = fc_p.distance
    local pc_span = fc_dist + 2
    local pc_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 30.5, 666.5 }, direction = D.north, force = "player" })
    local pc_b = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 30.5, 666.5 + pc_span }, direction = D.north, force = "player" })
    pc_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    pc_b.add_fluid(1, { name = FLUID_B, amount = 50 })
    local held_fc = { tier = fc_p.tier, kind = fc_p.kind, reach = fc_dist, category = shared.tier_connection_category(fc_p.tier), is_flow_control = true }
    local fc_specs = guides.build_dummy_specs(surface, { x = 30.5, y = 666.5 + math.floor(pc_span / 2) }, held_fc, pc_span + 6, nil, nil, nil)
    local dfc_a = specs_for(fc_specs, pc_a.position)
    local dfc_b = specs_for(fc_specs, pc_b.position)
    local fc_no_overlap = ((dfc_a[D.south] or 0) + (dfc_b[D.north] or 0)) < pc_span
    local mid_fc_ok = (d_se1[D.east] == 7) and (d_se2[D.west] == 7)
      and (dm_se1[D.east] == 7) and (dm_se2[D.west] == 7)
      and fc_no_overlap

    -- 36e. Manual hover toggle WASD: conflicting closed perp stays closed; conflicting open peer still allows self toggle
    local mt_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 50.5, 670.5 }, direction = D.north, force = "player" })
    local mt_bp = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 54.5, 670.5 }, direction = D.north, force = "player" })
    mt_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    mt_bp.add_fluid(1, { name = FLUID_B, amount = 50 })
    local mt_a_res, mt_a_ch = core.mutate_entity(mt_a, 2, player)
    local mt_bp_after = core.find_connector_at(surface, { 54.5, 670.5 })

    local mt_a2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 50.5, 675.5 }, direction = D.north, force = "player" })
    local mt_bo = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 54.5, 675.5 }, direction = D.north, force = "player" })
    mt_a2.add_fluid(1, { name = FLUID_A, amount = 50 })
    mt_bo.add_fluid(1, { name = FLUID_B, amount = 50 })
    local mt_a2_res, mt_a2_ch = core.mutate_entity(mt_a2, 2, player)
    local toggle_ok = mt_a_ch and mt_a_res and (core.get_connector_world_mask(mt_a_res) == 3)
      and mt_bp_after and (core.get_connector_world_mask(mt_bp_after) == 5)
      and mt_a2_ch and mt_a2_res and (core.get_connector_world_mask(mt_a2_res) == 3)

    -- 36f. Manual placement over a ghost: exact revive, zero autoconnect, rollback when short, -cv revive
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 70.5, 673.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "gtu", 7), position = { 70.5, 670.5 }, direction = D.east, force = "player" })
    inv.clear()
    inv.insert({ name = gtu_item, count = 1 })
    local rb_gh = sim_build(gtu_item, { 70.5, 670.5 }, D.north)
    local rb_ok = rb_gh and rb_gh.valid and core.is_ghost(rb_gh)
      and (rb_gh.ghost_name == shared.entity_name(t1_id, "gtu", 7))
      and (rb_gh.direction == D.east)
      and (inv.get_item_count(gtu_item) == 1)

    inv.insert({ name = gtu_item, count = 2 }) -- total 3
    local rev_ent = sim_build(gtu_item, { 70.5, 670.5 }, D.north)
    local dist_s_after = core.find_connector_at(surface, { 70.5, 673.5 })
    local rev_ok = rev_ent and rev_ent.valid and (not core.is_ghost(rev_ent))
      and (rev_ent.name == shared.entity_name(t1_id, "gtu", 7))
      and (rev_ent.direction == D.east)
      and (core.get_connector_world_mask(rev_ent) == 14)
      and (inv.get_item_count(gtu_item) == 1)
      and dist_s_after and (core.get_connector_world_mask(dist_s_after) == 0)

    local cv_rev_ok = true
    if script.active_mods["configurable-valves"] then
      local cv_gh_auto = surface.create_entity({ name = "cfh-ug-small-pump-1-auto", position = { 80.5, 670.5 }, direction = D.north, force = "player" })
      local cv_rev = core.replace_flow_control_auto(cv_gh_auto, player, { ghost_name = "cfh-ug-small-pump-1-cv", dir = D.east })
      local g_in = surface.find_entity("cfh-ug-pump-gauge-1-input", { 80.5, 670.5 })
      cv_rev_ok = cv_rev and cv_rev.valid and (cv_rev.name == "cfh-ug-small-pump-1-cv") and (cv_rev.direction == D.east) and (g_in ~= nil)
    end
    local ghost_revive_ok = rb_ok and rev_ok and cv_rev_ok

    -- 36g. Active drag-axis-only guides + queued robot-upgrade planned mask in guides
    local d_anc = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 2), position = { 10.5, 700.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "utu", 8), position = { 18.5, 700.5 }, direction = D.north, force = "player" })
    local d_side = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { 14.5, 696.5 }, direction = D.north, force = "player" })
    local mock_drag = {
      surface_index = surface.index,
      tier = t1_id,
      reach = utu_reach,
      is_ghost = false,
      anchor_pos = { x = 10.5, y = 700.5 },
      anchor_entity = d_anc,
      axis = "x",
      drag_dir = D.east,
      last_tick = game.tick,
    }
    local d_specs = guides.build_dummy_specs(surface, { x = 14.5, y = 700.5 }, held_utu, 16, nil, nil, nil, mock_drag)
    local d_anc_s = specs_for(d_specs, d_anc.position)
    local d_side_s = specs_for(d_specs, d_side.position)

    local q_e = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 30.5, 720.5 }, direction = D.north, force = "player" })
    q_e.order_upgrade({ force = "player", target = shared.entity_name(t1_id, "gtu", 2) })
    local q_west_blk = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 26.5, 720.5 }, direction = D.north, force = "player" })
    local held_man_gtu = { tier = t1_id, kind = "gtu", reach = gtu_reach, category = self_cat, parsed = { tier = t1_id, kind = "gtu", is_auto = false, mask = 2 } }
    local q_specs_man = guides.build_dummy_specs(surface, { x = 30.5, y = 720.5 }, held_man_gtu, 12, nil, nil, nil)
    local q_specs_auto = guides.build_dummy_specs(surface, { x = 30.5, y = 720.5 }, held_utu, 12, nil, nil, nil)
    local d_qe = specs_for(q_specs_man, q_e.position)
    local d_qwblk = specs_for(q_specs_auto, q_west_blk.position)
    local drag_up_ok = (d_anc_s[D.east] == 7) and (d_side_s[D.south] == nil)
      and (d_qe[D.east] == gtu_reach) and (d_qe[D.west] == nil) and (d_qe[D.north] == nil)
      and (d_qwblk[D.east] == 3)

    local m0_dbg = m0_ok and "true" or string.format("false(g=%s,u1i=%s,cnt=%s,u1a=%s,u2=%s,s=%s:%s)",
      tostring(iso_g and iso_g.valid and core.get_connector_world_mask(iso_g)),
      tostring(u1_init_ok), tostring(u1_guide_cnt),
      tostring(u1_after and core.get_connector_world_mask(u1_after)),
      tostring(iso_u2 and core.get_connector_world_mask(iso_u2)),
      tostring(fluid_seg(u1_after)), tostring(fluid_seg(iso_u2)))
    local ok = cpp_klm_ok and m0_ok and cons_ok and mid_fc_ok and toggle_ok and ghost_revive_ok and drag_up_ok
    check("V36", ok, string.format(
      "cpp_klm=%s m0=%s cons=%s mid_fc=%s toggle=%s rev=%s drag_up=%s",
      tostring(cpp_klm_ok), m0_dbg,
      tostring(cons_ok), tostring(mid_fc_ok),
      tostring(toggle_ok), tostring(ghost_revive_ok), tostring(drag_up_ok)
    ))
  end

  -- Cleanup player & temporary surface
  guides.clear(player.index)
  if storage.recent_placed then
    storage.recent_placed[player.index] = nil
  end
  if storage.cursor_fluid then
    storage.cursor_fluid[player.index] = nil
  end
  if storage.cursor_tier then
    storage.cursor_tier[player.index] = nil
  end
  player.get_main_inventory().clear()
  if is_mock then
    player._destroy()
  else
    player.cheat_mode = prev_cheat
    player.teleport(prev_pos, prev_surface)
  end
  if surface and surface.valid then
    game.delete_surface(surface)
  end

  local all_ok = (passed == total)
  local summary = string.format("[CFH-VERIFY][SUMMARY] all_ok=%s passed=%d tests=%d nullius=%s cv=%s",
    tostring(all_ok), passed, total, tostring(shared.IS_NULLIUS), tostring(script.active_mods["configurable-valves"] ~= nil))
  print(summary)
  log(summary)
  return all_ok, results
end

return M
