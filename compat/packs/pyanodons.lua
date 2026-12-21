-- Pyanodons (pyindustry + optional pycoalprocessing / pyhightech) compatibility pack descriptor.

local compat_valves = require("compat.valves")

---@type CFH.CompatPack
return {
  id = "pyanodons",
  name = "Pyanodons",
  priority = 160,

  matches = function(env)
    return env.mods["pyindustry"] ~= nil
  end,

  features = {
    has_ug_valve = true,
    native_pipe_tier_isolation = true,
  },

  build = function(env)
    local has_coal = (env.mods["pycoalprocessing"] ~= nil)
    local has_ht = (env.mods["pyhightech"] ~= nil and has_coal)

    local cross_cats = { "default", "niobium-pipe" }
    if has_ht then
      table.insert(cross_cats, "ht-pipes")
    end

    local p1_ingredients = has_coal and {
      { "automation-science-pack", 1 },
    } or {
      { "automation-science-pack", 1 },
      { "logistic-science-pack",   1 },
    }

    local tiers = {
      {
        id = "p1",
        next_tier = "p2",
        source_pipe = "pipe-to-ground",
        regular_pipe_item = "pipe",
        connection_category = "default",
        owns_source_pipes = false,
        gtu_distance = 13,
        utu_distance = 13,
        max_health = 150,
        volume = 100,
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        trim_tint  = { r = 0.90, g = 0.56, b = 0.22, a = 1 },
        arrow_tint = { r = 1.00, g = 0.80, b = 0.24, a = 1 },
        subgroup = "energy-pipe-distribution",
        order = "a",
        item_order = "a[pipe]-c[cfh-p1]",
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
            count = 40,
            time = 20,
            ingredients = p1_ingredients,
          },
          extra_unlocks = { "cfh-ug-small-pump-1" },
        },
      },
      {
        id = "p2",
        next_tier = has_ht and "p3" or nil,
        source_pipe = "niobium-pipe-to-ground",
        regular_pipe_item = "niobium-pipe",
        connection_category = "niobium-pipe",
        owns_source_pipes = false,
        gtu_distance = 36,
        utu_distance = 36,
        max_health = 200,
        volume = 100,
        plate_tint = { r = 0.42, g = 0.50, b = 0.62, a = 1 },
        trim_tint  = { r = 0.24, g = 0.78, b = 0.95, a = 1 },
        arrow_tint = { r = 0.48, g = 0.95, b = 1.00, a = 1 },
        source_pipe_tint = { r = 0.68, g = 0.78, b = 0.94, a = 1 },
        pit_pipe_tint    = { r = 0.60, g = 0.70, b = 0.88, a = 1 },
        subgroup = "py-pipes",
        order = "b",
        item_order = "pipe[niobium]b-cfh",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-2",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "niobium-pipe-to-ground", amount = 1 },
              { type = "item", name = has_coal and "niobium-plate" or "copper-plate", amount = 2 },
            },
          },
          utu = {
            energy_required = 2,
            ingredients = {
              { type = "item", name = "niobium-pipe-to-ground", amount = 2 },
              { type = "item", name = has_coal and "niobium-plate" or "copper-plate", amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-2",
          order = "d-a-cfh-2",
          prerequisites = has_coal and { "cfh-fluid-handling-1", "niobium" } or { "cfh-fluid-handling-1", "py-storage-tanks" },
          unit = {
            count = 150,
            time = 30,
            ingredients = {
              { "automation-science-pack", 2 },
              { "logistic-science-pack",   1 },
            },
          },
        },
      },
    }

    if has_ht then
      table.insert(tiers, {
        id = "p3",
        next_tier = nil,
        source_pipe = "ht-pipes-to-ground",
        regular_pipe_item = "ht-pipes",
        connection_category = "ht-pipes",
        owns_source_pipes = false,
        gtu_distance = 52,
        utu_distance = 52,
        max_health = 250,
        volume = 100,
        plate_tint = { r = 0.86, g = 0.78, b = 0.58, a = 1 },
        trim_tint  = { r = 0.96, g = 0.44, b = 0.20, a = 1 },
        arrow_tint = { r = 1.00, g = 0.82, b = 0.34, a = 1 },
        subgroup = "py-pipes",
        order = "c",
        item_order = "pipe[niobium]d-cfh",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-3",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 2,
            ingredients = {
              { type = "item", name = "ht-pipes-to-ground", amount = 1 },
              { type = "item", name = "plastic-bar",        amount = 2 },
            },
          },
          utu = {
            energy_required = 2.5,
            ingredients = {
              { type = "item", name = "ht-pipes-to-ground", amount = 2 },
              { type = "item", name = "plastic-bar",        amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-3",
          order = "d-a-cfh-3",
          prerequisites = { "cfh-fluid-handling-2", "coal-processing-3" },
          unit = {
            count = 300,
            time = 30,
            ingredients = {
              { "automation-science-pack", 3 },
              { "logistic-science-pack",   2 },
              { "chemical-science-pack",   1 },
            },
          },
        },
      })
    end

    return {
      defaults = {
        pipe_subgroup = "py-pipes",
        pump_subgroup = "energy-pipe-distribution",
        valve_subgroup = "py-pipes",
        recipe_categories = nil,
        guide_order_prefix = nil,
        default_guide_category = "cfh-guide-p1",
        hidden_item_subgroups = { other = true },
        patch_non_pipe_entities = false,
        cross_tier_categories = cross_cats,
        kit_extra_items = {
          { name = "pipe", count = 100 },
          { name = "pipe-to-ground", count = 50 },
          { name = "niobium-pipe", count = 100 },
          { name = "niobium-pipe-to-ground", count = 50 },
          { name = "chemical-plant", count = 10 },
        },
      },

      tiers = tiers,

      valves = compat_valves.build_valves(env, {
        tier_id = "p1",
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        regular_pipe_name = "pipe",
        ug_pipe_item = "pipe-to-ground",
        subgroup = "py-pipes",
        item_order_prefix = "pipe[niobium]-flow-d",
        unlock_in_tech = "cfh-fluid-handling-1",
        native_valves = {
          { id = "one-way",  source_valve = "py-check-valve",     default_flow_rate = 12000 / 60, volume = 100 },
          { id = "overflow", source_valve = "py-overflow-valve",  threshold = 0.8, default_flow_rate = 12000 / 60, volume = 100 },
          { id = "top-up",   source_valve = "py-underflow-valve", threshold = 0.8, default_flow_rate = 12000 / 60, volume = 100 },
        },
      }),

      pumps = {
        {
          id = "1",
          name = "cfh-ug-small-pump-1",
          tier_id = "p1",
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
          localised_name = { "entity-name.cfh-ug-small-pump" },
          next_upgrade = nil,
          subgroup = "energy-pipe-distribution",
          item_order = "b[pipe]-e[cfh-pump]",
          stack_size = 50,
          recipe = {
            energy_required = 2,
            ingredients = {
              { type = "item", name = "pump",           amount = 1 },
              { type = "item", name = "pipe-to-ground", amount = 2 },
            },
          },
        },
      },
    }
  end,
}