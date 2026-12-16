-- Pipe tier isolation (`cfh-isolate-pipe-tiers`) verification.

local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local D = defines.direction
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

      local ok = ug_manual_iso and tunnel_ok and auto_iso and ag_iso and tank_ok and guides_iso
      return ok, string.format(
        "iso=true manual=%s tunnel=%s auto=%s ag=%s tank=%s guides=%s",
        tostring(ug_manual_iso), tostring(tunnel_ok), tostring(auto_iso),
        tostring(ag_iso), tostring(tank_ok), tostring(guides_iso)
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

return {
  name = "tier_isolation",
  description = "Startup setting cfh-isolate-pipe-tiers behavior across connectors, pipes, tanks, and guides",
  cases = cases,
}
