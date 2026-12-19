-- Ultracube: Age of Cube compatibility pack descriptor.

---@type CFH.CompatPack
return {
  id = "ultracube",
  name = "Ultracube",
  priority = 180,

  matches = function(env)
    return env.mods["Ultracube"] ~= nil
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
        recipe_categories = { "cube-fabricator-handcraft" },
        guide_order_prefix = "cube",
        default_guide_category = "cfh-guide-u1",
        hidden_item_subgroups = { other = true },
        kit_extra_items = {
          { name = "pipe", count = 100 },
          { name = "pipe-to-ground", count = 50 },
          { name = "cube-chemical-plant", count = 10 },
        },
      },

      tiers = {
        {
          id = "u1",
          next_tier = "u2",
          source_pipe = "pipe-to-ground",
          regular_pipe_item = "pipe",
          connection_category = "default",
          owns_source_pipes = false,
          gtu_distance = 13,
          utu_distance = 13,
          max_health = 150,
          volume = 100,
          plate_tint = { r = 0.66, g = 0.78, b = 0.78, a = 1 },
          trim_tint  = { r = 0.22, g = 0.84, b = 0.76, a = 1 },
          arrow_tint = { r = 0.45, g = 1.00, b = 0.90, a = 1 },
          order = "cube-a",
          item_order = "cube-a[pipe]-c[cfh-u1]",
          gtu_order_suffix = "-b",
          utu_order_suffix = "-a",
          tech_name = "cube-cfh-fluid-handling-1",
          stack_size = 50,
          recipes = {
            gtu = {
              energy_required = 1,
              order = "cube-a[pipe]-c[cfh-u1]-b",
              ingredients = {
                { type = "item", name = "pipe-to-ground",        amount = 1 },
                { type = "item", name = "cube-basic-matter-unit", amount = 2 },
              },
            },
            utu = {
              energy_required = 1.5,
              order = "cube-a[pipe]-c[cfh-u1]-a",
              ingredients = {
                { type = "item", name = "pipe-to-ground",        amount = 2 },
                { type = "item", name = "cube-basic-matter-unit", amount = 3 },
              },
            },
          },
          tech = {
            name = "cube-cfh-fluid-handling-1",
            order = "0-2-4",
            prerequisites = { "cube-fluid-handling" },
            unit = {
              count = 60,
              time = 10,
              ingredients = {
                { "cube-basic-contemplation-unit", 1 },
              },
            },
            extra_unlocks = { "cfh-ug-one-way-valve", "cfh-ug-small-pump-1" },
          },
        },
        {
          id = "u2",
          next_tier = nil,
          source_pipe = "pipe-to-ground",
          regular_pipe_item = "pipe",
          connection_category = "cfh-tier-u2",
          owns_source_pipes = false,
          gtu_distance = 25,
          utu_distance = 25,
          max_health = 250,
          volume = 150,
          plate_tint = { r = 0.48, g = 0.46, b = 0.64, a = 1 },
          trim_tint  = { r = 0.64, g = 0.42, b = 0.96, a = 1 },
          arrow_tint = { r = 0.80, g = 0.64, b = 1.00, a = 1 },
          source_pipe_tint = { r = 0.72, g = 0.68, b = 0.94, a = 1 },
          pit_pipe_tint    = { r = 0.64, g = 0.60, b = 0.88, a = 1 },
          order = "cube-b",
          item_order = "cube-a[pipe]-d[cfh-u2]",
          gtu_order_suffix = "-b",
          utu_order_suffix = "-a",
          tech_name = "cube-cfh-fluid-handling-2",
          stack_size = 50,
          recipes = {
            gtu = {
              energy_required = 1.5,
              order = "cube-a[pipe]-d[cfh-u2]-b",
              ingredients = {
                { type = "item", name = "cfh-u1-gtu",                   amount = 1 },
                { type = "item", name = "cube-sophisticated-matter-unit", amount = 1 },
                { type = "item", name = "cube-rare-metals",             amount = 2 },
              },
            },
            utu = {
              energy_required = 2,
              order = "cube-a[pipe]-d[cfh-u2]-a",
              ingredients = {
                { type = "item", name = "cfh-u1-utu",                   amount = 1 },
                { type = "item", name = "cube-sophisticated-matter-unit", amount = 2 },
                { type = "item", name = "cube-rare-metals",             amount = 2 },
              },
            },
          },
          tech = {
            name = "cube-cfh-fluid-handling-2",
            order = "2-1-7",
            prerequisites = { "cube-cfh-fluid-handling-1", "cube-sophisticated-matter-unit" },
            unit = {
              count = 180,
              time = 40,
              ingredients = {
                { "cube-basic-contemplation-unit",        1 },
                { "cube-fundamental-comprehension-card",  1 },
                { "cube-abstract-interrogation-card",     1 },
              },
            },
          },
        },
      },

      valve = {
        name = "cfh-ug-one-way-valve",
        tier_id = "u1",
        source_valve = nil,
        regular_pipe_name = "pipe",
        default_flow_rate = 300 / 60,
        max_health = 150,
        volume = 200,
        plate_tint = { r = 0.66, g = 0.78, b = 0.78, a = 1 },
        trim_tint  = { r = 0.96, g = 0.74, b = 0.20, a = 1 },
        item_order = "cube-b[pipe]-d[cfh-valve]",
        stack_size = 50,
        recipe = {
          energy_required = 1.5,
          order = "cube-b[pipe]-d[cfh-valve]",
          ingredients = {
            { type = "item", name = "pipe-to-ground",        amount = 2 },
            { type = "item", name = "cube-basic-matter-unit", amount = 2 },
            { type = "item", name = "cube-basic-motor-unit",  amount = 1 },
          },
        },
      },

      pumps = {
        {
          id = "1",
          name = "cfh-ug-small-pump-1",
          tier_id = "u1",
          source_pump = "pump",
          sync_from_source = true,
          sync_extent_pipe = "pipe-to-ground",
          gauge_base = "cfh-ug-pump-gauge-1",
          max_health = 180,
          volume = 500,
          pumping_speed = 250,
          energy_usage = "40kW",
          plate_tint = { r = 0.66, g = 0.78, b = 0.78, a = 1 },
          trim_tint  = { r = 0.22, g = 0.84, b = 0.76, a = 1 },
          localised_name = { "entity-name.cfh-ug-small-pump" },
          next_upgrade = nil,
          item_order = "cube-b[pipe]-e[cfh-pump]",
          stack_size = 50,
          recipe = {
            energy_required = 2,
            order = "cube-b[pipe]-e[cfh-pump]",
            ingredients = {
              { type = "item", name = "pump",           amount = 1 },
              { type = "item", name = "pipe-to-ground", amount = 2 },
            },
          },
        },
      },
    }
  end,

  on_data_updates = function(_ctx)
    local add_mystery_recipe = rawget(_G, "add_mystery_recipe")
    if type(add_mystery_recipe) == "function" then
      for _, name in ipairs({
        "cfh-u1-gtu",
        "cfh-u1-utu",
        "cfh-u2-gtu",
        "cfh-u2-utu",
        "cfh-ug-one-way-valve",
        "cfh-ug-small-pump-1",
      }) do
        if data.raw.item[name] then
          add_mystery_recipe(1, name, "pipe")
        end
      end
    end
  end,
}