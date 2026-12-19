-- Space Exploration (+ optional Krastorio 2) compatibility pack descriptor.

---@type CFH.CompatPack
return {
  id = "space_exploration",
  name = "Space Exploration",
  priority = 140,

  matches = function(env)
    return env.mods["space-exploration"] ~= nil
  end,

  features = {
    has_ug_valve = true,
    native_pipe_tier_isolation = false,
  },

  build = function(env)
    local has_k2 = (env.mods["Krastorio2"] ~= nil)
    local t1_dist = has_k2 and 22 or 13

    local t2_spec
    if has_k2 then
      t2_spec = {
        id = "s2",
        next_tier = nil,
        source_pipe = "kr-steel-pipe-to-ground",
        regular_pipe_item = "kr-steel-pipe",
        connection_category = "kr-steel-pipe",
        owns_source_pipes = false,
        se_allow_in_space = false,
        gtu_distance = 34,
        utu_distance = 34,
        max_health = 250,
        volume = 150,
        plate_tint = { r = 0.42, g = 0.50, b = 0.62, a = 1 },
        trim_tint  = { r = 0.24, g = 0.78, b = 0.95, a = 1 },
        arrow_tint = { r = 0.48, g = 0.95, b = 1.00, a = 1 },
        source_pipe_tint = { r = 0.68, g = 0.78, b = 0.94, a = 1 },
        pit_pipe_tint    = { r = 0.60, g = 0.70, b = 0.88, a = 1 },
        order = "b",
        item_order = "a[pipe]-e[cfh-s2]",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-2",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1,
            ingredients = {
              { type = "item", name = "kr-steel-pipe-to-ground", amount = 1 },
              { type = "item", name = "steel-plate",             amount = 2 },
            },
          },
          utu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "kr-steel-pipe-to-ground", amount = 2 },
              { type = "item", name = "steel-plate",             amount = 3 },
            },
          },
        },
        tech = {
          name = "cfh-fluid-handling-2",
          order = "d-a-cfh-2",
          prerequisites = { "cfh-fluid-handling-1", "kr-steel-fluid-handling" },
          unit = {
            count = 150,
            time = 30,
            ingredients = {
              { "kr-basic-tech-card",      1 },
              { "automation-science-pack", 1 },
              { "logistic-science-pack",   1 },
            },
          },
          extra_unlocks = { "cfh-ug-small-pump-2" },
        },
      }
    else
      t2_spec = {
        id = "s2",
        next_tier = nil,
        source_pipe = "pipe-to-ground",
        regular_pipe_item = "pipe",
        connection_category = "cfh-tier-s2",
        owns_source_pipes = false,
        se_allow_in_space = false,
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
        item_order = "a[pipe]-d[cfh-s2]",
        gtu_order_suffix = "-b",
        utu_order_suffix = "-a",
        tech_name = "cfh-fluid-handling-2",
        stack_size = 50,
        recipes = {
          gtu = {
            energy_required = 1,
            ingredients = {
              { type = "item", name = "cfh-s1-gtu",         amount = 1 },
              { type = "item", name = "steel-plate",        amount = 2 },
              { type = "item", name = "electronic-circuit", amount = 1 },
            },
          },
          utu = {
            energy_required = 1.5,
            ingredients = {
              { type = "item", name = "cfh-s1-utu",         amount = 1 },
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
      }
    end

    local space_tier = {
      id = "sp",
      next_tier = nil,
      source_pipe = "se-space-pipe-to-ground",
      regular_pipe_item = "se-space-pipe",
      connection_category = "default",
      owns_source_pipes = false,
      se_allow_in_space = true,
      gtu_distance = 10,
      utu_distance = 10,
      max_health = 200,
      volume = 100,
      plate_tint = { r = 0.84, g = 0.87, b = 0.92, a = 1 },
      trim_tint  = { r = 0.30, g = 0.68, b = 0.98, a = 1 },
      arrow_tint = { r = 0.62, g = 0.88, b = 1.00, a = 1 },
      order = "c",
      item_order = "a[pipe]-s[space]-c[cfh-sp]",
      gtu_order_suffix = "-b",
      utu_order_suffix = "-a",
      tech_name = "cfh-space-fluid-handling",
      stack_size = 50,
      recipes = {
        gtu = {
          energy_required = 2,
          ingredients = {
            { type = "item", name = "se-space-pipe-to-ground", amount = 1 },
            { type = "item", name = "se-space-pipe",           amount = 2 },
          },
        },
        utu = {
          energy_required = 3,
          ingredients = {
            { type = "item", name = "se-space-pipe-to-ground", amount = 2 },
            { type = "item", name = "se-space-pipe",           amount = 4 },
          },
        },
      },
      tech = {
        name = "cfh-space-fluid-handling",
        localised_name = { "technology-name.cfh-space-fluid-handling" },
        localised_description = { "technology-description.cfh-space-fluid-handling", "10" },
        order = "e-g-cfh",
        prerequisites = { "cfh-fluid-handling-1", "se-space-pipe" },
        unit = {
          count = 100,
          time = 60,
          ingredients = {
            { "automation-science-pack", 1 },
            { "logistic-science-pack",   1 },
            { "chemical-science-pack",   1 },
            { "se-rocket-science-pack",  1 },
          },
        },
      },
    }

    local pumps = {
      {
        id = "1",
        name = "cfh-ug-small-pump-1",
        tier_id = "s1",
        source_pump = "pump",
        sync_from_source = true,
        sync_extent_pipe = "pipe-to-ground",
        se_allow_in_space = true,
        gauge_base = "cfh-ug-pump-gauge-1",
        max_health = 180,
        volume = 400,
        pumping_speed = 20,
        energy_usage = "29kW",
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        trim_tint  = { r = 0.26, g = 0.82, b = 0.45, a = 1 },
        localised_name = has_k2 and { "entity-name.cfh-ug-small-pump-t", "1" } or { "entity-name.cfh-ug-small-pump" },
        next_upgrade = has_k2 and "cfh-ug-small-pump-2" or nil,
        item_order = "b[pipe]-f[cfh-pump-1]",
        stack_size = 50,
        recipe = {
          energy_required = 2,
          ingredients = {
            { type = "item", name = "pump",           amount = 1 },
            { type = "item", name = "pipe-to-ground", amount = 2 },
          },
        },
      },
    }

    if has_k2 then
      table.insert(pumps, {
        id = "2",
        name = "cfh-ug-small-pump-2",
        tier_id = "s2",
        source_pump = "kr-steel-pump",
        sync_from_source = true,
        sync_extent_pipe = "kr-steel-pipe-to-ground",
        se_allow_in_space = true,
        gauge_base = "cfh-ug-pump-gauge-2",
        max_health = 180,
        volume = 500,
        pumping_speed = 50,
        energy_usage = "50kW",
        plate_tint = { r = 0.42, g = 0.50, b = 0.62, a = 1 },
        trim_tint  = { r = 0.24, g = 0.78, b = 0.95, a = 1 },
        localised_name = { "entity-name.cfh-ug-small-pump-t", "2" },
        next_upgrade = nil,
        item_order = "b[pipe]-g[cfh-pump-2]",
        stack_size = 50,
        recipe = {
          energy_required = 2.5,
          ingredients = {
            { type = "item", name = "cfh-ug-small-pump-1",     amount = 1 },
            { type = "item", name = "kr-steel-pump",           amount = 1 },
            { type = "item", name = "kr-steel-pipe-to-ground", amount = 2 },
          },
        },
      })
    end

    return {
      defaults = {
        pipe_subgroup = "pipe",
        pump_subgroup = "pipe",
        valve_subgroup = "pipe",
        recipe_categories = nil,
        guide_order_prefix = nil,
        default_guide_category = "cfh-guide-s1",
        hidden_item_subgroups = { other = true },
        native_pipe_tier_isolation = has_k2,
        patch_non_pipe_entities = (not has_k2),
        cross_tier_categories = has_k2 and { "default", "kr-steel-pipe" } or nil,
        kit_extra_items = {
          { name = "pipe", count = 100 },
          { name = "pipe-to-ground", count = 50 },
          { name = "se-space-pipe", count = 100 },
          { name = "se-space-pipe-to-ground", count = 50 },
          { name = "chemical-plant", count = 10 },
        },
      },

      tiers = {
        {
          id = "s1",
          next_tier = "s2",
          source_pipe = "pipe-to-ground",
          regular_pipe_item = "pipe",
          connection_category = "default",
          owns_source_pipes = false,
          se_allow_in_space = false,
          gtu_distance = t1_dist,
          utu_distance = t1_dist,
          max_health = 150,
          volume = 100,
          plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
          trim_tint  = { r = 0.90, g = 0.56, b = 0.22, a = 1 },
          arrow_tint = { r = 1.00, g = 0.80, b = 0.24, a = 1 },
          order = "a",
          item_order = has_k2 and "a[pipe]-ba[cfh-s1]" or "a[pipe]-c[cfh-s1]",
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
        },
        t2_spec,
        space_tier,
      },

      valve = {
        name = "cfh-ug-one-way-valve",
        tier_id = "s1",
        source_valve = nil,
        regular_pipe_name = "pipe",
        se_allow_in_space = true,
        default_flow_rate = 300 / 60,
        max_health = 150,
        volume = 200,
        plate_tint = { r = 0.74, g = 0.75, b = 0.69, a = 1 },
        trim_tint  = { r = 0.96, g = 0.74, b = 0.20, a = 1 },
        item_order = "b[pipe]-e[cfh-valve]",
        stack_size = 50,
        recipe = {
          energy_required = 1.5,
          ingredients = {
            { type = "item", name = "pipe-to-ground",  amount = 2 },
            { type = "item", name = "iron-gear-wheel", amount = 1 },
          },
        },
      },

      pumps = pumps,
    }
  end,

  on_data_final_fixes = function(_ctx)
    -- Restore empty collision masks on invisible helper entities after SE's space-collision pass,
    -- and clear se_allow_in_space so Factorio's unused-prototype check stays clean.
    for _, t in pairs(data.raw) do
      if type(t) == "table" then
        for ename, proto in pairs(t) do
          if type(ename) == "string" and ename:match("^cfh%-") and type(proto) == "table" then
            proto.se_allow_in_space = nil
          end
        end
      end
    end
    if data.raw["pipe-to-ground"] then
      for ename, proto in pairs(data.raw["pipe-to-ground"]) do
        if type(ename) == "string" and ename:match("^cfh%-guide%-") then
          proto.collision_mask = { layers = {} }
        end
      end
    end
    if data.raw["storage-tank"] then
      for ename, proto in pairs(data.raw["storage-tank"]) do
        if type(ename) == "string" and ename:match("^cfh%-ug%-pump%-gauge%-") then
          proto.collision_mask = { layers = {} }
        end
      end
    end
  end,
}