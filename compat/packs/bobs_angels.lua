-- Bob's Logistics, Bob's + Angel's, and Artisanal Reskins: Bob's compatibility pack descriptor.

local compat_valves = require("compat.valves")

---@type CFH.CompatPack
return {
  id = "bobs_angels",
  name = "Bob's / Angel's",
  priority = 100,

  matches = function(env)
    return env.mods["boblogistics"] ~= nil
  end,

  features = {
    has_ug_valve = true,
    native_pipe_tier_isolation = false,
  },

  build = function(env)
    local has_plates = (env.mods["bobplates"] ~= nil)
    local has_angels = (env.mods["angelspetrochem"] ~= nil)

    local s = env.settings or {}
    local ug_overhaul = true
    if s["bobmods-logistics-ugdistanceoverhaul"] and s["bobmods-logistics-ugdistanceoverhaul"].value == false then
      ug_overhaul = false
    end
    local pipe_start = (s["bobmods-logistics-pipestarting"] and tonumber(s["bobmods-logistics-pipestarting"].value)) or 11
    local pipe_step = (s["bobmods-logistics-pipeperlevel"] and tonumber(s["bobmods-logistics-pipeperlevel"].value)) or 4

    ---@param level integer
    ---@return integer
    local function bob_dist(level)
      if ug_overhaul then
        return pipe_start + (level - 1) * pipe_step
      end
      return 10 + (level - 1) * 5
    end

    local d1 = bob_dist(1) + 2
    local d2 = bob_dist(2) + 2

    local tiers = {
      {
        id = "b1",
        next_tier = "b2",
        source_pipe = "pipe-to-ground",
        regular_pipe_item = "pipe",
        connection_category = "default",
        owns_source_pipes = false,
        gtu_distance = d1,
        utu_distance = d1,
        max_health = 150,
        volume = 100,
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        trim_tint  = { r = 0.90, g = 0.56, b = 0.22, a = 1 },
        arrow_tint = { r = 1.00, g = 0.80, b = 0.24, a = 1 },
        order = "a",
        item_order = "a[pipe]-c[cfh-b1]",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-1",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1,
            ingredients = {
              { type = "item", name = "pipe-to-ground", amount = 1 },
              { type = "item", name = "iron-plate",     amount = 2 },
            },
          },
          utu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "pipe-to-ground", amount = 2 },
              { type = "item", name = "iron-plate",     amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-1",
          order = "d-a-cfh-1",
          prerequisites = { "fluid-handling" },
          unit = {
            count = 50,
            time = 20,
            ingredients = {
              { "automation-science-pack", 1 },
              { "logistic-science-pack",   1 },
            },
          },
          extra_unlocks = { "cfh-ug-small-pump-1" },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "pipe",
          default_tier = 1,
          arrow_boost = 0.30,
        },
      },
      {
        id = "b2",
        next_tier = "b3",
        source_pipe = "bob-steel-pipe-to-ground",
        regular_pipe_item = "bob-steel-pipe",
        connection_category = "cfh-tier-b2",
        owns_source_pipes = false,
        gtu_distance = d2,
        utu_distance = d2,
        max_health = 200,
        volume = 125,
        plate_tint = { r = 0.48, g = 0.54, b = 0.64, a = 1 },
        trim_tint  = { r = 0.88, g = 0.24, b = 0.20, a = 1 },
        arrow_tint = { r = 1.00, g = 0.46, b = 0.34, a = 1 },
        order = "b",
        item_order = "a[pipe]-d[cfh-b2]",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-2",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1,
            ingredients = {
              { type = "item", name = "cfh-b1-gtu",               amount = 1 },
              { type = "item", name = "bob-steel-pipe-to-ground", amount = 1 },
              { type = "item", name = "steel-plate",              amount = 2 },
            },
          },
          utu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "cfh-b1-utu",               amount = 1 },
              { type = "item", name = "bob-steel-pipe-to-ground", amount = 2 },
              { type = "item", name = "steel-plate",              amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-2",
          order = "d-a-cfh-2",
          prerequisites = { "cfh-fluid-handling-1", "bob-fluid-handling-2" },
          unit = {
            count = 100,
            time = 30,
            ingredients = {
              { "automation-science-pack", 1 },
              { "logistic-science-pack",   1 },
              { "chemical-science-pack",   1 },
            },
          },
          extra_unlocks = { "cfh-ug-small-pump-2" },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "bob-steel-pipe",
          default_tier = 2,
          arrow_boost = 0.30,
        },
      },
    }

    if has_plates then
      local d3 = bob_dist(4) + 2
      local d4 = bob_dist(5) + 2
      table.insert(tiers, {
        id = "b3",
        next_tier = "b4",
        source_pipe = "bob-titanium-pipe-to-ground",
        regular_pipe_item = "bob-titanium-pipe",
        connection_category = "cfh-tier-b3",
        owns_source_pipes = false,
        gtu_distance = d3,
        utu_distance = d3,
        max_health = 300,
        volume = 150,
        plate_tint = { r = 0.42, g = 0.50, b = 0.62, a = 1 },
        trim_tint  = { r = 0.24, g = 0.78, b = 0.95, a = 1 },
        arrow_tint = { r = 0.48, g = 0.95, b = 1.00, a = 1 },
        order = "c",
        item_order = "a[pipe]-e[cfh-b3]",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-3",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1,
            ingredients = {
              { type = "item", name = "cfh-b2-gtu",                  amount = 1 },
              { type = "item", name = "bob-titanium-pipe-to-ground", amount = 1 },
              { type = "item", name = "bob-titanium-plate",          amount = 2 },
            },
          },
          utu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "cfh-b2-utu",                  amount = 1 },
              { type = "item", name = "bob-titanium-pipe-to-ground", amount = 2 },
              { type = "item", name = "bob-titanium-plate",          amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-3",
          order = "d-a-cfh-3",
          prerequisites = { "cfh-fluid-handling-2", "bob-titanium-processing", "bob-fluid-handling-3" },
          unit = {
            count = 150,
            time = 30,
            ingredients = {
              { "automation-science-pack", 1 },
              { "logistic-science-pack",   1 },
              { "chemical-science-pack",   1 },
              { "production-science-pack", 1 },
            },
          },
          extra_unlocks = { "cfh-ug-small-pump-3" },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "bob-titanium-pipe",
          default_tier = 4,
          arrow_boost = 0.30,
        },
      })
      table.insert(tiers, {
        id = "b4",
        next_tier = nil,
        source_pipe = "bob-copper-tungsten-pipe-to-ground",
        regular_pipe_item = "bob-copper-tungsten-pipe",
        connection_category = "cfh-tier-b4",
        owns_source_pipes = false,
        gtu_distance = d4,
        utu_distance = d4,
        max_health = 350,
        volume = 200,
        plate_tint = { r = 0.62, g = 0.56, b = 0.44, a = 1 },
        trim_tint  = { r = 0.46, g = 0.90, b = 0.32, a = 1 },
        arrow_tint = { r = 0.72, g = 1.00, b = 0.54, a = 1 },
        order = "d",
        item_order = "a[pipe]-f[cfh-b4]",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-4",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1,
            ingredients = {
              { type = "item", name = "cfh-b3-gtu",                         amount = 1 },
              { type = "item", name = "bob-copper-tungsten-pipe-to-ground", amount = 1 },
              { type = "item", name = "bob-copper-tungsten-alloy",          amount = 2 },
            },
          },
          utu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "cfh-b3-utu",                         amount = 1 },
              { type = "item", name = "bob-copper-tungsten-pipe-to-ground", amount = 2 },
              { type = "item", name = "bob-copper-tungsten-alloy",          amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-4",
          order = "d-a-cfh-4",
          prerequisites = { "cfh-fluid-handling-3", "bob-tungsten-processing", "bob-fluid-handling-4" },
          unit = {
            count = 200,
            time = 30,
            ingredients = {
              { "automation-science-pack", 1 },
              { "logistic-science-pack",   1 },
              { "chemical-science-pack",   1 },
              { "production-science-pack", 1 },
              { "utility-science-pack",    1 },
            },
          },
          extra_unlocks = { "cfh-ug-small-pump-4" },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "bob-copper-tungsten-pipe",
          default_tier = 5,
          arrow_boost = 0.30,
        },
      })
    else
      local d3 = bob_dist(3) + 2
      table.insert(tiers, {
        id = "b3",
        next_tier = nil,
        source_pipe = "bob-plastic-pipe-to-ground",
        regular_pipe_item = "bob-plastic-pipe",
        connection_category = "cfh-tier-b3",
        owns_source_pipes = false,
        gtu_distance = d3,
        utu_distance = d3,
        max_health = 250,
        volume = 150,
        plate_tint = { r = 0.42, g = 0.50, b = 0.62, a = 1 },
        trim_tint  = { r = 0.24, g = 0.78, b = 0.95, a = 1 },
        arrow_tint = { r = 0.48, g = 0.95, b = 1.00, a = 1 },
        order = "c",
        item_order = "a[pipe]-e[cfh-b3]",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-3",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1,
            ingredients = {
              { type = "item", name = "cfh-b2-gtu",                 amount = 1 },
              { type = "item", name = "bob-plastic-pipe-to-ground", amount = 1 },
              { type = "item", name = "plastic-bar",                amount = 2 },
            },
          },
          utu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "cfh-b2-utu",                 amount = 1 },
              { type = "item", name = "bob-plastic-pipe-to-ground", amount = 2 },
              { type = "item", name = "plastic-bar",                amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-3",
          order = "d-a-cfh-3",
          prerequisites = { "cfh-fluid-handling-2", "plastics", "bob-fluid-handling-3" },
          unit = {
            count = 150,
            time = 30,
            ingredients = {
              { "automation-science-pack", 1 },
              { "logistic-science-pack",   1 },
              { "chemical-science-pack",   1 },
              { "production-science-pack", 1 },
            },
          },
          extra_unlocks = { "cfh-ug-small-pump-3" },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "bob-plastic-pipe",
          default_tier = 3,
          arrow_boost = 0.30,
        },
      })
    end

    local top_tier_id = has_plates and "b4" or "b3"
    local top_ug_pipe = has_plates and "bob-copper-tungsten-pipe-to-ground" or "bob-plastic-pipe-to-ground"
    local pump3_ug_pipe = has_plates and "bob-titanium-pipe-to-ground" or "bob-plastic-pipe-to-ground"

    local pumps = {
      {
        id = "1",
        name = "cfh-ug-small-pump-1",
        tier_id = "b1",
        source_pump = "pump",
        sync_from_source = true,
        sync_extent_pipe = "pipe-to-ground",
        gauge_base = "cfh-ug-pump-gauge-1",
        max_health = 180,
        volume = 400,
        pumping_speed = 20,
        energy_usage = "29kW",
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        trim_tint  = { r = 0.26, g = 0.82, b = 0.45, a = 1 },
        localised_name = { "entity-name.cfh-ug-small-pump-t", "1" },
        next_upgrade = "cfh-ug-small-pump-2",
        item_order = has_angels and "b[pump]-e[cfh-pump-1]" or "b[pipe]-e[cfh-pump-1]",
        stack_size = 50,
        recipe = {
          energy_required = 2,
          ingredients = {
            { type = "item", name = "pump",           amount = 1 },
            { type = "item", name = "pipe-to-ground", amount = 2 },
          },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "pump",
          default_tier = 1,
          prog_tier = 2,
        },
      },
      {
        id = "2",
        name = "cfh-ug-small-pump-2",
        tier_id = "b2",
        source_pump = "bob-pump-2",
        sync_from_source = true,
        sync_extent_pipe = "bob-steel-pipe-to-ground",
        gauge_base = "cfh-ug-pump-gauge-2",
        max_health = 220,
        volume = 400,
        pumping_speed = 40,
        energy_usage = "50kW",
        plate_tint = { r = 0.48, g = 0.54, b = 0.64, a = 1 },
        trim_tint  = { r = 0.88, g = 0.24, b = 0.20, a = 1 },
        localised_name = { "entity-name.cfh-ug-small-pump-t", "2" },
        next_upgrade = "cfh-ug-small-pump-3",
        item_order = has_angels and "b[pump]-f[cfh-pump-2]" or "b[pipe]-f[cfh-pump-2]",
        stack_size = 50,
        recipe = {
          energy_required = 2,
          ingredients = {
            { type = "item", name = "cfh-ug-small-pump-1",      amount = 1 },
            { type = "item", name = "bob-pump-2",               amount = 1 },
            { type = "item", name = "bob-steel-pipe-to-ground", amount = 2 },
          },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "bob-pump-2",
          default_tier = 2,
          prog_tier = 3,
        },
      },
      {
        id = "3",
        name = "cfh-ug-small-pump-3",
        tier_id = "b3",
        source_pump = "bob-pump-3",
        sync_from_source = true,
        sync_extent_pipe = pump3_ug_pipe,
        gauge_base = "cfh-ug-pump-gauge-3",
        max_health = 260,
        volume = 400,
        pumping_speed = 60,
        energy_usage = "65kW",
        plate_tint = { r = 0.42, g = 0.50, b = 0.62, a = 1 },
        trim_tint  = { r = 0.24, g = 0.78, b = 0.95, a = 1 },
        localised_name = { "entity-name.cfh-ug-small-pump-t", "3" },
        next_upgrade = "cfh-ug-small-pump-4",
        item_order = has_angels and "b[pump]-g[cfh-pump-3]" or "b[pipe]-g[cfh-pump-3]",
        stack_size = 50,
        recipe = {
          energy_required = 2,
          ingredients = {
            { type = "item", name = "cfh-ug-small-pump-2", amount = 1 },
            { type = "item", name = "bob-pump-3",          amount = 1 },
            { type = "item", name = pump3_ug_pipe,         amount = 2 },
          },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "bob-pump-3",
          default_tier = 3,
          prog_tier = 4,
        },
      },
      {
        id = "4",
        name = "cfh-ug-small-pump-4",
        tier_id = top_tier_id,
        source_pump = "bob-pump-4",
        sync_from_source = true,
        sync_extent_pipe = top_ug_pipe,
        gauge_base = "cfh-ug-pump-gauge-4",
        max_health = 300,
        volume = 400,
        pumping_speed = 80,
        energy_usage = "75kW",
        plate_tint = { r = 0.62, g = 0.56, b = 0.44, a = 1 },
        trim_tint  = { r = 0.46, g = 0.90, b = 0.32, a = 1 },
        localised_name = { "entity-name.cfh-ug-small-pump-t", "4" },
        next_upgrade = nil,
        item_order = has_angels and "b[pump]-h[cfh-pump-4]" or "b[pipe]-h[cfh-pump-4]",
        stack_size = 50,
        unlock_in_tech = (not has_plates) and "bob-fluid-handling-4" or nil,
        recipe = {
          energy_required = 2,
          ingredients = {
            { type = "item", name = "cfh-ug-small-pump-3", amount = 1 },
            { type = "item", name = "bob-pump-4",          amount = 1 },
            { type = "item", name = top_ug_pipe,           amount = 2 },
          },
        },
        reskin = {
          required_mod = "reskins-bobs",
          ref_pipe = "bob-pump-4",
          default_tier = 4,
          prog_tier = 5,
        },
      },
    }

    return {
      defaults = {
        pipe_subgroup = "bob-pipe-to-ground",
        pump_subgroup = has_angels and "angels-fluid-control" or "energy-pipe-distribution",
        valve_subgroup = has_angels and "angels-fluid-control" or "bob-pipe",
        recipe_categories = nil,
        guide_order_prefix = nil,
        default_guide_category = "cfh-guide-b1",
        hidden_item_subgroups = { other = true },
        kit_extra_items = {
          { name = "pipe", count = 100 },
          { name = "pipe-to-ground", count = 50 },
          { name = "bob-steel-pipe", count = 100 },
          { name = "bob-steel-pipe-to-ground", count = 50 },
          { name = "chemical-plant", count = 10 },
        },
      },

      tiers = tiers,

      valves = compat_valves.build_valves(env, {
        tier_id = "b1",
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        regular_pipe_name = "pipe",
        ug_pipe_item = "pipe-to-ground",
        item_order_prefix = has_angels and "a[valve]-e[cfh-valve]" or "a[pipe]-e[cfh-valve]",
        unlock_in_tech = "cfh-fluid-handling-1",
        native_valves = has_angels and {
          { id = "one-way",  source_valve = "angels-valve-one-way",  volume = 1000 },
          { id = "overflow", source_valve = "angels-valve-overflow", threshold = 0.8, volume = 1000 },
          { id = "top-up",   source_valve = "angels-valve-top-up",   threshold = 0.5, volume = 1000 },
        } or {
          { id = "one-way",  source_valve = "bob-valve",          volume = 100 },
          { id = "overflow", source_valve = "bob-overflow-valve", threshold = 0.8, volume = 100 },
          { id = "top-up",   source_valve = "bob-topup-valve",    threshold = 0.8, volume = 100 },
        },
      }),

      pumps = pumps,
    }
  end,
}