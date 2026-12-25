-- Fluid-system isolation across surface fluids, autopair/autoconnect, empty machine multi-hop BFS, and ghosts.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local D = defines.direction
---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "different_surface_fluids_do_not_autoconnect",
  description = "Two GTUs attached to pipes with different surface fluids never auto-connect underground",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })

    surface.create_entity({ name = reg_pipe, position = { 0.5, -0.5 }, force = "player" }).add_fluid(1, { name = ctx.FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 3.5, -0.5 }, force = "player" }).add_fluid(1, { name = ctx.FLUID_B, amount = 50 })

    local c1 = ctx.sim_build(shared.user_item_name(t1_id, "gtu"), { 0.5, 0.5 }, D.north)
    local c2 = ctx.sim_build(shared.user_item_name(t1_id, "gtu"), { 3.5, 0.5 }, D.north)

    local s1 = c1 and c1.valid and c1.get_fluid_segment_id(1)
    local s2 = c2 and c2.valid and c2.get_fluid_segment_id(1)
    local ok = c1.valid and c2.valid and (s1 ~= s2)
    return ok, string.format("isolated s1=%s s2=%s", tostring(s1), tostring(s2))
  end,
})

table.insert(cases, {
  name = "autopair_fallback_and_pump_filter_isolation",
  description = "Autopair prevents cross-fluid pairing, skips conflicting middle peers, strips conflicting fallback bits, and reads empty pump filters",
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

    -- (a) Autopair blocks conflicting GTU peer, while manual second-side toggle still pairs cleanly
    surface.create_entity({ name = reg_pipe, position = { 0.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 4.5, -0.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    local gA = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    local gB = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 4.5, 0.5 }, direction = D.north, force = "player" })

    gA = core.mutate_entity(gA, 2, player)
    local autopair_blocked_ok = gA and gA.valid and gB and gB.valid
      and (core.get_connector_world_mask(gA) == 2)
      and (core.get_connector_world_mask(gB) == 0)
      and (ctx.count_connected_underground(gA) == 0)

    gB = core.mutate_entity(gB, 8, player)
    local manual_pair_ok = gA and gA.valid and gB and gB.valid
      and (core.get_connector_world_mask(gB) == 8)
      and (ctx.count_connected_underground(gA) == 1)

    -- (b) Autopair skips incompatible middle perpendicular GTU and pairs with same-fluid peer beyond
    surface.create_entity({ name = reg_pipe, position = { 10.5, 4.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 12.5, 4.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = reg_pipe, position = { 14.5, 4.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })
    local sA1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 10.5, 5.5 }, direction = D.north, force = "player" })
    local sMid = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 12.5, 5.5 }, direction = D.north, force = "player" })
    local sA2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 14.5, 5.5 }, direction = D.north, force = "player" })

    sA1 = core.mutate_entity(sA1, 2, player)
    sA2 = core.find_connector_at(surface, { 14.5, 5.5 })
    local skip_ok = sA1 and sA1.valid and sMid and sMid.valid and sA2 and sA2.valid
      and (core.get_connector_world_mask(sA1) == 2)
      and (core.get_connector_world_mask(sMid) == 0)
      and (core.get_connector_world_mask(sA2) == 8)
      and (sA1.get_fluid_segment_id(1) == sA2.get_fluid_segment_id(1))
      and (sA1.get_fluid_segment_id(1) ~= sMid.get_fluid_segment_id(1))

    -- (c) Autoconnect fallback strips bit pointing directly into active opposing conflicting peer
    surface.create_entity({ name = reg_pipe, position = { 30.5, 9.5 }, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 30.5, 10.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = reg_pipe, position = { 25.5, 10.5 }, force = "player" }).add_fluid(1, { name = FLUID_A, amount = 50 })

    local proj_mask = core.compute_projected_mask(surface, { 26.5, 10.5 }, t1_id, "gtu", D.west)
    local built_fallback = ctx.sim_build(gtu_item, { 26.5, 10.5 }, D.west)
    local fallback_ok = (proj_mask == 0)
      and built_fallback and built_fallback.valid
      and (core.get_connector_world_mask(built_fallback) == 0)
      and (ctx.count_connected_underground(built_fallback) == 0)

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
    local pump1 = pump_name and surface.create_entity({ name = pump_name, position = { 60.5, 3.0 }, direction = D.north, force = "player" }) or nil
    local pump2 = pump_name and surface.create_entity({ name = pump_name, position = { 64.5, 3.0 }, direction = D.north, force = "player" }) or nil
    if pump1 and pump2 then
      pump1.set_fluid_filter(1, FLUID_A)
      pump2.set_fluid_filter(1, FLUID_B)
    end
    local gp1 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 60.5, 4.5 }, direction = D.north, force = "player" })
    local gp2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { 64.5, 4.5 }, direction = D.north, force = "player" })
    local detected_ok = (pump1 ~= nil)
      and (core.get_entity_fluid_id(gp1) == FLUID_A)
      and (core.get_entity_fluid_id(gp2) == FLUID_B)
    gp1 = core.mutate_entity(gp1, 2, player)
    local filter_block_ok = detected_ok and gp1 and gp1.valid and gp2 and gp2.valid
      and (core.get_connector_world_mask(gp1) == 2)
      and (core.get_connector_world_mask(gp2) == 0)

    local ok = autopair_blocked_ok and manual_pair_ok and skip_ok and fallback_ok and filter_block_ok
    return ok, string.format(
      "autopair_blk=%s manual=%s skip=%s fallback=%s(proj=%d) filter_blk=%s",
      tostring(autopair_blocked_ok), tostring(manual_pair_ok), tostring(skip_ok),
      tostring(fallback_ok), proj_mask, tostring(filter_block_ok)
    )
  end,
})

table.insert(cases, {
  name = "empty_machine_multihop_crossing_isolation",
  description = "Empty/ghost multi-fluid machines resolve per-port fluid across multi-hop underground crossings without mixing",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id

    local inv = player.get_main_inventory()
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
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
        if fcnt >= 2 and rp.categories then
          for _, ep in pairs(prototypes.entity) do
            if ep.type == "assembling-machine" and ep.crafting_categories
              and ep.fluidbox_prototypes and #ep.fluidbox_prototypes >= 2
              and ep.tile_width <= 5 and ep.tile_height <= 5 then
              local can_craft = false
              for _, cat in ipairs(rp.categories) do
                if ep.crafting_categories[cat] then
                  can_craft = true
                  break
                end
              end
              if can_craft then
                return ep, rname
              end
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
      position = align_center(0.5, -40.5, mproto),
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

      local m1_pos = align_center(col_a - pa.ox, row_y - 5 - pa.oy, mproto)
      local m1 = spawn_machine(m1_pos, D.north)
      if not m1 then return false end
      local pa1 = read_port(m1, pa.fluid)
      if not pa1 then return false end
      local ia_top_pos = { col_a, m1.position.y + pa1.oy }
      spawn_conn("gtu", 4, ia_top_pos, pa1.dir)
      spawn_conn("utu", 5, { col_a, row_y }, D.north)

      local m2_pos = align_center(col_b - pb.ox, row_y + 5 - pb.oy, mproto)
      local m2 = spawn_machine(m2_pos, D.north)
      if not m2 then return false end
      local pb2 = read_port(m2, pb.fluid)
      if not pb2 then return false end
      local ib_top_pos = { col_b, m2.position.y + pb2.oy }
      spawn_conn("gtu", 1, ib_top_pos, pb2.dir)
      spawn_conn("utu", 5, { col_b, row_y }, D.north)

      local xdir = (pa.ox > 0) and D.south or D.north
      local px_off = (pa.ox > 0) and { ox = -pa.ox, oy = -pa.oy, dir = shared.opposite_dir(pa.dir) } or pa
      local m3_pos = align_center(col_x - px_off.ox, row_y - px_off.oy, mproto)
      local m3 = spawn_machine(m3_pos, xdir)
      if not m3 then return false end
      local pa3 = read_port(m3, pa.fluid)
      if not pa3 then return false end
      local x_pos = { m3.position.x + pa3.ox, m3.position.y + pa3.oy }

      local x_ent
      if mode == "autoconnect" then
        x_ent = ctx.sim_build(gtu_item, x_pos, pa3.dir)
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
        x_ent = core.apply_on_built(raw_gh, player, { tier = t1_id, kind = "gtu", is_auto = true, user_item = gtu_item }, nil, nil)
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

    local auto_ok = run_layout(-20.5, "autoconnect")
    local pair_ok = run_layout(0.5, "autopair")
    local ghost_ok = run_layout(20.5, "ghost")

    local ok = auto_ok and pair_ok and ghost_ok
    return ok, string.format(
      "auto=%s autopair=%s ghost=%s recipe=%s fluids=(%s,%s)",
      tostring(auto_ok), tostring(pair_ok), tostring(ghost_ok),
      tostring(rname), tostring(pa and pa.fluid), tostring(pb and pb.fluid)
    )
  end,
})

table.insert(cases, {
  name = "manual_hover_toggle_conflicting_peers",
  description = "Manual hover toggle opens own port into conflicting peer while keeping conflicting perpendicular peer closed",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local FLUID_A = ctx.FLUID_A
    local FLUID_B = ctx.FLUID_B

    player.get_main_inventory().insert({ name = shared.user_item_name(t1_id, "gtu"), count = 10 })

    local mt_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    surface.create_entity({ name = shared.entity_name(t1_id, "utu", 5), position = { 4.5, 0.5 }, direction = D.north, force = "player" }).add_fluid(1, { name = FLUID_B, amount = 50 })
    mt_a.add_fluid(1, { name = FLUID_A, amount = 50 })
    local mt_a_res, mt_a_ch = core.mutate_entity(mt_a, 2, player)
    local mt_bp_after = core.find_connector_at(surface, { 4.5, 0.5 })

    local mt_a2 = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 1), position = { 0.5, 5.5 }, direction = D.north, force = "player" })
    local mt_bo = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { 4.5, 5.5 }, direction = D.north, force = "player" })
    mt_a2.add_fluid(1, { name = FLUID_A, amount = 50 })
    mt_bo.add_fluid(1, { name = FLUID_B, amount = 50 })
    local mt_a2_res, mt_a2_ch = core.mutate_entity(mt_a2, 2, player)

    local ok = mt_a_ch and mt_a_res and (core.get_connector_world_mask(mt_a_res) == 3)
      and mt_bp_after and (core.get_connector_world_mask(mt_bp_after) == 5)
      and mt_a2_ch and mt_a2_res and (core.get_connector_world_mask(mt_a2_res) == 3)
    return ok, string.format("perp_mask=%s self2=%s",
      tostring(mt_bp_after and core.get_connector_world_mask(mt_bp_after)),
      tostring(mt_a2_res and core.get_connector_world_mask(mt_a2_res)))
  end,
})

table.insert(cases, {
  name = "ghost_underground_fluid_resolution",
  description = "get_entity_fluid_id resolves fluid identity across real-to-ghost underground connection",
  run = function(ctx)
    local surface = ctx.surface
    local t1_id = ctx.t1_id

    local real_a = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 2), position = { 0.5, 0.5 }, direction = D.north, force = "player" })
    real_a.add_fluid(1, { name = ctx.FLUID_A, amount = 50 })
    local gh_utu = surface.create_entity({ name = "entity-ghost", inner_name = shared.entity_name(t1_id, "utu", 8), position = { 4.5, 0.5 }, direction = D.north, force = "player" })
    local resolved = core.get_entity_fluid_id(gh_utu)
    return (core.fluid_base_name(resolved) == ctx.FLUID_A), string.format("resolved=%s", tostring(resolved))
  end,
})

table.insert(cases, {
  name = "bfs_dry_pipe_and_budget_exhaustion_cache_isolation",
  description = "BFS resolves 20-tile dry pipe run and >128-node budget exhaustion does not poison shared fluid_cache",
  run = function(ctx)
    local surface = ctx.surface
    local reg_pipe = ctx.reg_pipe
    local FLUID_A = ctx.FLUID_A

    if not prototypes.entity["infinity-pipe"] then
      return true, "skipped (no infinity-pipe)"
    end

    local ip20 = surface.create_entity({ name = "infinity-pipe", position = { -60.5, 0.5 }, force = "player" })
    ip20.set_infinity_pipe_filter({ name = FLUID_A, percentage = 1 })
    local near20, far20
    for i = 0, 19 do
      local p = surface.create_entity({ name = reg_pipe, position = { -59.5 + i, 0.5 }, force = "player" })
      if i == 0 then near20 = p end
      if i == 19 then far20 = p end
    end
    local fc20 = { by_uid = {}, by_seg = {} }
    local r_far20 = core.get_entity_fluid_id(far20, false, fc20)
    local r_near20 = core.get_entity_fluid_id(near20, false, fc20)

    local ip135 = surface.create_entity({ name = "infinity-pipe", position = { -60.5, 5.5 }, force = "player" })
    ip135.set_infinity_pipe_filter({ name = FLUID_A, percentage = 1 })
    local near135, far135
    for i = 0, 134 do
      local p = surface.create_entity({ name = reg_pipe, position = { -59.5 + i, 5.5 }, force = "player" })
      if i == 0 then near135 = p end
      if i == 134 then far135 = p end
    end
    local fc135 = { by_uid = {}, by_seg = {} }
    local r_far135 = core.get_entity_fluid_id(far135, false, fc135)
    local r_near135 = core.get_entity_fluid_id(near135, false, fc135)

    local ok = (core.fluid_base_name(r_far20) == FLUID_A) and (core.fluid_base_name(r_near20) == FLUID_A)
      and (r_far135 == nil) and (core.fluid_base_name(r_near135) == FLUID_A)
    return ok, string.format("far20=%s near20=%s far135=%s near135=%s",
      tostring(r_far20), tostring(r_near20), tostring(r_far135), tostring(r_near135))
  end,
})

table.insert(cases, {
  name = "temperature_aware_autoconnect_and_guides",
  description = "Autoconnect and guides distinguish multi-temperature fluids, keep unqualified filters compatible, and infer dry boiler/exchanger temperatures",
  run = function(ctx)
    local surface = ctx.surface
    local player = ctx.player
    local t1_id = ctx.t1_id
    local reg_pipe = ctx.reg_pipe

    -- Pick a multi-temperature fluid dynamically using prototype-based detection (prefer steam)
    local multi_fluid = nil
    local multi_cnt = 0
    local t_low, t_high = nil, nil
    for fname in pairs(prototypes.fluid) do
      if core.is_multi_temp_fluid(fname) then
        multi_cnt = multi_cnt + 1
        if not multi_fluid then
          multi_fluid = fname
        end
      end
    end
    local steam_p = prototypes.fluid["steam"]
    if steam_p and core.is_multi_temp_fluid("steam") then
      multi_fluid = "steam"
      t_low = math.floor(steam_p.default_temperature + 0.5)
      if steam_p.max_temperature >= 500 then
        t_high = 500
        if t_low < 165 and steam_p.max_temperature > 165 then
          t_low = 165
        end
      else
        t_high = math.floor(steam_p.max_temperature + 0.5)
      end
    elseif multi_fluid then
      local fp = prototypes.fluid[multi_fluid]
      t_low = math.floor(fp.default_temperature + 0.5)
      t_high = math.floor(fp.max_temperature + 0.5)
    end
    if not multi_fluid then
      return true, "skipped (no multi-temperature fluid)"
    end

    local water_mt = prototypes.fluid["water"] and core.is_multi_temp_fluid("water") or false
    local is_vanilla_fluids = (not script.active_mods["nullius"])
      and (not script.active_mods["bobplates"])
      and (not script.active_mods["angelsrefining"])
    local single_temp_ok = true
    if is_vanilla_fluids then
      single_temp_ok = core.is_multi_temp_fluid("steam")
        and (not water_mt)
        and (core.format_fluid_id("water", 15) == "water")
    end

    local id_low = core.format_fluid_id(multi_fluid, t_low)
    local id_high = core.format_fluid_id(multi_fluid, t_high)
    local id_drift = core.format_fluid_id(multi_fluid, t_high - 0.001)

    -- 1. Helper semantics
    local helper_ok = (id_low == multi_fluid .. "@" .. tostring(t_low))
      and (id_high == multi_fluid .. "@" .. tostring(t_high))
      and (id_drift == id_high)
      and (core.fluid_base_name(id_high) == multi_fluid)
      and (core.check_fluid_conflict(id_low, id_high) == true)
      and (core.check_fluid_conflict(id_high, multi_fluid) == false)
      and (core.check_fluid_conflict(multi_fluid, id_low) == false)
      and (core.fluids_compatible(id_high, multi_fluid) == true)
      and (core.fluids_compatible(id_low, id_high) == false)
      and (core.merge_fluid_id(multi_fluid, id_high) == id_high)
      and (core.merge_fluid_id(id_high, multi_fluid) == id_high)
      and (core.fluid_preference_score(id_high, id_high) == 2)
      and (core.fluid_preference_score(multi_fluid, id_high) == 2)
      and (core.fluid_preference_score(id_low, id_high) == 0)
      and (core.fluid_preference_score(nil, id_high) == 1)

    -- Helper to re-fetch CFH connector entity at a tile after peer mutation
    local function find_cfh_at(x, y)
      local list = surface.find_entities_filtered({ position = { x, y }, radius = 0.2 })
      for _, e in ipairs(list) do
        if e.valid and shared.parse_entity_name(e.name) then
          return e
        end
      end
      return nil
    end

    -- 2. Live filled connectors at t_low vs t_high: direct GTU refuses cross-temp and links matching temp
    local gtu_item = shared.user_item_name(t1_id, "gtu")
    local utu_item = shared.user_item_name(t1_id, "utu")
    player.get_main_inventory().insert({ name = gtu_item, count = 20 })
    player.get_main_inventory().insert({ name = utu_item, count = 20 })

    local p_low_src = surface.create_entity({ name = reg_pipe, position = { -60.5, 49.5 }, force = "player" })
    p_low_src.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_low })
    local p_high_peer = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { -57.5, 50.5 }, direction = D.north, force = "player" })
    p_high_peer.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_high })
    local p_low_peer = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { -63.5, 50.5 }, direction = D.north, force = "player" })
    p_low_peer.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_low })
    local gtu_mid = ctx.sim_build(gtu_item, { -60.5, 50.5 }, D.north)
    local p_low_after = find_cfh_at(-63.5, 50.5)
    local p_high_after = find_cfh_at(-57.5, 50.5)
    local live_sep_ok = (gtu_mid ~= nil and gtu_mid.valid)
      and (core.get_connector_world_mask(gtu_mid) == 8)
      and (p_low_after ~= nil and core.get_connector_world_mask(p_low_after) == 2)
      and (p_high_after ~= nil and core.get_connector_world_mask(p_high_after) == 0)

    -- 3. 2D perpendicular conflict (N = t_low, E = t_high) -> 0; hovering t_high pipe seeds cursor_fluid and picks E only
    local n_low = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 4), position = { -40.5, 67.5 }, direction = D.north, force = "player" })
    n_low.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_low })
    local e_high = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 8), position = { -36.5, 70.5 }, direction = D.north, force = "player" })
    e_high.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_high })
    local proj_ambig = core.compute_projected_mask(surface, { -40.5, 70.5 }, t1_id, "utu", D.north, nil, nil)

    local hover_pipe = surface.create_entity({ name = reg_pipe, position = { -40.5, 75.5 }, force = "player" })
    hover_pipe.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_high })
    storage.cursor_fluid = storage.cursor_fluid or {}
    storage.cursor_tier = storage.cursor_tier or {}
    storage.cursor_fluid[player.index] = nil
    storage.cursor_tier[player.index] = nil
    player.selected = hover_pipe
    local reach = shared.tier_distance(t1_id, "utu")
    local held_utu = {
      tier = t1_id,
      kind = "utu",
      reach = reach,
      category = shared.tier_connection_category(t1_id),
      parsed = { tier = t1_id, kind = "utu", is_auto = true, user_item = utu_item },
    }
    core.update_cursor_fluid_on_cursor_change(player, held_utu, false)
    local seeded = storage.cursor_fluid[player.index]
    local proj_seeded = core.compute_projected_mask(surface, { -40.5, 70.5 }, t1_id, "utu", D.north, nil, seeded)
    local conflict_2d_ok = (proj_ambig == 0) and (seeded == id_high) and (proj_seeded == 2)

    -- 4. Float-drift pipe connects cleanly to exact t_high pipe
    local drift_a = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { -20.5, 90.5 }, direction = D.north, force = "player" })
    drift_a.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_high - 0.001 })
    local drift_b = ctx.sim_build(utu_item, { -17.5, 90.5 }, D.north)
    local drift_a_after = find_cfh_at(-20.5, 90.5)
    local drift_ok = (drift_b ~= nil and drift_b.valid)
      and (drift_a_after ~= nil and core.get_connector_world_mask(drift_a_after) == 2)
      and (core.get_connector_world_mask(drift_b) == 8)

    -- 5. Qualified vs unqualified wildcard: dry filtered pump GTU connects to t_high, refines locked fluid, rejects t_low
    local pump_name = prototypes.entity["pump"] and "pump" or nil
    if not pump_name then
      for ename, ep in pairs(prototypes.entity) do
        if ep.type == "pump" and ep.tile_width == 1 and ep.tile_height == 2 then
          pump_name = ename
          break
        end
      end
    end
    local wildcard_ok = true
    if pump_name then
      local pump = surface.create_entity({ name = pump_name, position = { 5.5, 109.0 }, direction = D.north, force = "player" })
      pump.set_fluid_filter(1, multi_fluid)
      local high_peer = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { 8.5, 110.5 }, direction = D.north, force = "player" })
      high_peer.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_high })
      local low_peer = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { 5.5, 113.5 }, direction = D.north, force = "player" })
      low_peer.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_low })
      local wc_gtu = ctx.sim_build(gtu_item, { 5.5, 110.5 }, D.north)
      local high_after = find_cfh_at(8.5, 110.5)
      local low_after = find_cfh_at(5.5, 113.5)
      local wc_fluid = wc_gtu and wc_gtu.valid and core.get_entity_fluid_id(wc_gtu) or nil
      wildcard_ok = (wc_gtu ~= nil and wc_gtu.valid)
        and (core.get_connector_world_mask(wc_gtu) == 2)
        and (high_after ~= nil and core.get_connector_world_mask(high_after) == 8)
        and (low_after ~= nil and core.get_connector_world_mask(low_after) == 0)
        and (wc_fluid == id_high)
    end

    -- 6. Guide parity: opposing t_low/t_high clip; opposing t_high/unqualified dry filter do NOT clip
    local g_low = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { -60.5, 130.5 }, direction = D.north, force = "player" })
    g_low.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_low })
    local g_high = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { -55.5, 130.5 }, direction = D.north, force = "player" })
    g_high.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_high })
    local specs_clip = guides.build_dummy_specs(surface, { x = -58.0, y = 130.5 }, held_utu, nil, nil, nil, nil)
    local d_low = ctx.specs_for(specs_clip, g_low.position)
    local d_high = ctx.specs_for(specs_clip, g_high.position)
    local low_east_dist = d_low[D.east]
    local high_west_dist = d_high[D.west]
    local guide_clip_ok = (low_east_dist ~= nil and low_east_dist < 4)
      and (high_west_dist ~= nil and high_west_dist < 4)

    local guide_wc_ok = true
    if pump_name then
      local g_pump = surface.create_entity({ name = pump_name, position = { -20.5, 149.0 }, direction = D.north, force = "player" })
      g_pump.set_fluid_filter(1, multi_fluid)
      local g_wc = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { -20.5, 150.5 }, direction = D.north, force = "player" })
      local g_h2 = surface.create_entity({ name = shared.entity_name(t1_id, "utu", 0), position = { -15.5, 150.5 }, direction = D.north, force = "player" })
      g_h2.add_fluid(1, { name = multi_fluid, amount = 50, temperature = t_high })
      local specs_wc = guides.build_dummy_specs(surface, { x = -18.0, y = 150.5 }, held_utu, nil, nil, nil, nil)
      local d_wc = ctx.specs_for(specs_wc, g_wc.position)
      local d_h2 = ctx.specs_for(specs_wc, g_h2.position)
      local wc_east_dist = d_wc[D.east]
      local h2_west_dist = d_h2[D.west]
      guide_wc_ok = (wc_east_dist == 4) and (h2_west_dist == 4) and (g_wc.valid and g_h2.valid)
    end

    -- 7. Dry boiler (165°C) vs dry heat-exchanger (500°C) + turbine + ghost heat-exchanger
    local dry_boiler_ok = true
    local dry_boiler_msg = "skipped"
    if multi_fluid == "steam" and prototypes.entity["boiler"] and prototypes.entity["heat-exchanger"] then
      local boiler = surface.create_entity({ name = "boiler", position = { -40.5, 175.0 }, direction = D.north, force = "player" })
      local b_gtu = ctx.sim_build(gtu_item, { -40.5, 173.5 }, D.south)

      local he = surface.create_entity({ name = "heat-exchanger", position = { -35.5, 175.0 }, direction = D.north, force = "player" })
      local he_pipe = surface.create_entity({ name = reg_pipe, position = { -35.5, 173.5 }, force = "player" })
      local turb = prototypes.entity["steam-turbine"]
        and surface.create_entity({ name = "steam-turbine", position = { -35.5, 170.5 }, direction = D.north, force = "player" })
        or nil
      local he_gtu = ctx.sim_build(gtu_item, { -36.5, 173.5 }, D.east)

      local b_id = b_gtu and b_gtu.valid and core.get_entity_fluid_id(b_gtu) or nil
      local he_id = he_gtu and he_gtu.valid and core.get_entity_fluid_id(he_gtu) or nil

      local gh_he = surface.create_entity({ name = "entity-ghost", inner_name = "heat-exchanger", position = { -25.5, 175.0 }, direction = D.north, force = "player" })
      local gh_gtu = surface.create_entity({ name = shared.entity_name(t1_id, "gtu", 0), position = { -25.5, 173.5 }, direction = D.south, force = "player" })
      local gh_he_id = core.get_entity_fluid_id(gh_gtu)

      dry_boiler_ok = (boiler ~= nil and he ~= nil and he_pipe ~= nil and gh_he ~= nil)
        and (b_id == "steam@165")
        and (he_id == "steam@500")
        and (gh_he_id == "steam@500")
        and (core.get_connector_world_mask(b_gtu) == 0)
        and (core.get_connector_world_mask(he_gtu) == 0)
      dry_boiler_msg = string.format("b=%s he=%s gh=%s bm=%d hem=%d turb=%s",
        tostring(b_id), tostring(he_id), tostring(gh_he_id),
        b_gtu and core.get_connector_world_mask(b_gtu) or -1,
        he_gtu and core.get_connector_world_mask(he_gtu) or -1,
        tostring(turb ~= nil))
    end

    local ok = single_temp_ok and helper_ok and live_sep_ok and conflict_2d_ok and drift_ok
      and wildcard_ok and guide_clip_ok and guide_wc_ok and dry_boiler_ok
    return ok, string.format(
      "fluid=%s(%d/%d) mt_cnt=%d water_mt=%s single=%s helper=%s sep=%s 2d=%s(a=%d,s=%s,p=%d) drift=%s wc=%s gclip=%s(e=%s,w=%s,r=%d) gwc=%s dry=%s(%s)",
      multi_fluid, t_low, t_high, multi_cnt, tostring(water_mt), tostring(single_temp_ok),
      tostring(helper_ok), tostring(live_sep_ok),
      tostring(conflict_2d_ok), proj_ambig, tostring(seeded), proj_seeded,
      tostring(drift_ok), tostring(wildcard_ok),
      tostring(guide_clip_ok), tostring(low_east_dist), tostring(high_west_dist), reach,
      tostring(guide_wc_ok), tostring(dry_boiler_ok), dry_boiler_msg
    )
  end,
})

return {
  name = "fluid_isolation_and_multihop",
  description = "Fluid-system isolation, autopair fallbacks, multi-hop dry/ghost BFS, and cache safety",
  cases = cases,
}
