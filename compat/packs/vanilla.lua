-- Vanilla compatibility pack descriptor (fallback baseline).

---@type CFH.CompatPack
return {
  id = "vanilla",
  name = "Vanilla",
  priority = 0,

  matches = function(_env)
    return true
  end,

  features = {
    has_ug_valve = true,
    native_pipe_tier_isolation = false,
  },

  build = function(_env)
    return {
      defaults = {
        pipe_subgroup = "energy-pipe-distribution",
        pump_subgroup = "energy-pipe-distribution",
        valve_subgroup = "energy-pipe-distribution",
        recipe_categories = nil,
        guide_order_prefix = nil,
        default_guide_category = "cfh-guide-t1",
        hidden_item_subgroups = { other = true },
        kit_extra_items = {
          { name = "pipe", count = 100 },
          { name = "pipe-to-ground", count = 50 },
          { name = "chemical-plant", count = 10 },
        },
      },

      tiers = {
        {
          id = "t1",
          next_tier = "t2",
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
          order = "a",
          item_order = "a[pipe]-c[cfh-t1]",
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
              count = 75,
              time = 20,
              ingredients = {
                { "automation-science-pack", 1 },
                { "logistic-science-pack",   1 },
              },
            },
            extra_unlocks = { "cfh-ug-one-way-valve", "cfh-ug-small-pump-1" },
          },
          reskin = {
            default_tier = 1,
            arrow_boost = 0.30,
          },
        },
        {
          id = "t2",
          next_tier = nil,
          source_pipe = "pipe-to-ground",
          regular_pipe_item = "pipe",
          connection_category = "cfh-tier-t2",
          owns_source_pipes = false,
          gtu_distance = 25,
          utu_distance = 25,
          max_health = 250,
          volume = 150,
          plate_tint = { r = 0.42, g = 0.50, b = 0.62, a = 1 },
          trim_tint  = { r = 0.24, g = 0.78, b = 0.95, a = 1 },
          arrow_tint = { r = 0.48, g = 0.95, b = 1.00, a = 1 },
          source_pipe_tint = { r = 0.68, g = 0.78, b = 0.94, a = 1 },
          pit_pipe_tint    = { r = 0.60, g = 0.70, b = 0.88, a = 1 },
          order = "b",
          item_order = "a[pipe]-d[cfh-t2]",
          gtu_order_suffix = "-b",
          utu_order_suffix = "-a",
          tech_name = "cfh-fluid-handling-2",
          stack_size = 50,
          recipes = {
            gtu = {
              energy_required = 1,
              ingredients = {
                { type = "item", name = "cfh-t1-gtu",         amount = 1 },
                { type = "item", name = "steel-plate",        amount = 2 },
                { type = "item", name = "electronic-circuit", amount = 1 },
              },
            },
            utu = {
              energy_required = 1.5,
              ingredients = {
                { type = "item", name = "cfh-t1-utu",         amount = 1 },
                { type = "item", name = "steel-plate",        amount = 3 },
                { type = "item", name = "electronic-circuit", amount = 1 },
              },
            },
          },
          tech = {
            name = "cfh-fluid-handling-2",
            order = "d-a-cfh-2",
            prerequisites = { "cfh-fluid-handling-1", "chemical-science-pack" },
            unit = {
              count = 200,
              time = 30,
              ingredients = {
                { "automation-science-pack", 1 },
                { "logistic-science-pack",   1 },
                { "chemical-science-pack",   1 },
              },
            },
          },
          reskin = {
            default_tier = 2,
            arrow_boost = 0.30,
          },
        },
      },

      valve = {
        name = "cfh-ug-one-way-valve",
        tier_id = "t1",
        source_valve = nil,
        regular_pipe_name = "pipe",
        default_flow_rate = 300 / 60,
        max_health = 150,
        volume = 200,
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        trim_tint  = { r = 0.96, g = 0.74, b = 0.20, a = 1 },
        item_order = "b[pipe]-d[cfh-valve]",
        stack_size = 50,
        recipe = {
          energy_required = 1.5,
          ingredients = {
            { type = "item", name = "pipe-to-ground",  amount = 2 },
            { type = "item", name = "iron-gear-wheel", amount = 1 },
          },
        },
      },

      pumps = {
        {
          id = "1",
          name = "cfh-ug-small-pump-1",
          tier_id = "t1",
          source_pump = "pump",
          sync_from_source = false,
          gauge_base = "cfh-ug-pump-gauge-1",
          max_health = 150,
          volume = 200,
          pumping_speed = 10,
          energy_usage = "15kW",
          plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
          trim_tint  = { r = 0.26, g = 0.82, b = 0.45, a = 1 },
          localised_name = { "entity-name.cfh-ug-small-pump" },
          next_upgrade = nil,
          item_order = "b[pipe]-e[cfh-pump]",
          entity_order = nil,
          stack_size = 20,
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
