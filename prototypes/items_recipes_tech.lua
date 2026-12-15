-- User-facing items, recipes, technologies, and custom-input bindings.

local shared = require("shared")
local sprites = require("prototypes.sprites")

local items = {}
local recipes = {}
local techs = {}

if shared.IS_NULLIUS then
  -- Nullius recipes & technologies
  local nullius_recipes = {
    n1 = {
      gtu = {
        { type = "item", name = "nullius-underground-pipe-2", amount = 1 },
        { type = "item", name = "nullius-steel-plate",        amount = 1 },
      },
      utu = {
        { type = "item", name = "nullius-underground-pipe-2", amount = 2 },
        { type = "item", name = "nullius-steel-plate",        amount = 2 },
        { type = "item", name = "nullius-rubber",             amount = 1 },
      },
      tech = {
        ingredients = {
          { "nullius-geology-pack",     1 },
          { "nullius-climatology-pack", 1 },
          { "nullius-mechanical-pack",  1 },
          { "nullius-electrical-pack",  1 },
        },
        count = 60,
        time = 20,
        prerequisites = { "nullius-checkpoint-freshwater" },
      },
    },
    n2 = {
      gtu = {
        { type = "item", name = "cfh-n1-gtu",                 amount = 1 },
        { type = "item", name = "nullius-underground-pipe-3", amount = 1 },
        { type = "item", name = "nullius-bearing",            amount = 1 },
      },
      utu = {
        { type = "item", name = "cfh-n1-utu",                 amount = 1 },
        { type = "item", name = "nullius-underground-pipe-3", amount = 2 },
        { type = "item", name = "nullius-steel-plate",        amount = 2 },
      },
      tech = {
        ingredients = {
          { "nullius-geology-pack",     1 },
          { "nullius-climatology-pack", 1 },
          { "nullius-mechanical-pack",  1 },
          { "nullius-chemical-pack",    1 },
        },
        count = 300,
        time = 30,
        prerequisites = { "nullius-checkpoint-large-tank", "nullius-compact-fluid-handling-1" },
      },
    },
    n3 = {
      gtu = {
        { type = "item", name = "cfh-n2-gtu",                 amount = 1 },
        { type = "item", name = "nullius-underground-pipe-4", amount = 1 },
      },
      utu = {
        { type = "item", name = "cfh-n2-utu",                 amount = 1 },
        { type = "item", name = "nullius-underground-pipe-4", amount = 2 },
      },
      tech = {
        ingredients = {
          { "nullius-geology-pack",     1 },
          { "nullius-climatology-pack", 1 },
          { "nullius-mechanical-pack",  1 },
          { "nullius-physics-pack",     1 },
        },
        count = 1200,
        time = 45,
        prerequisites = { "nullius-plumbing-6", "nullius-chemical-engineering-3", "nullius-compact-fluid-handling-2" },
      },
    },
  }

  for idx, tier in ipairs(shared.TIERS) do
    local spec = nullius_recipes[tier.id]
    local gtu_item = shared.user_item_name(tier.id, "gtu")
    local utu_item = shared.user_item_name(tier.id, "utu")
    local tech_order = tier.order
    local item_order = tier.item_order

    table.insert(items, {
      type = "item",
      name = gtu_item,
      icons = sprites.make_connector_icons(tier, "gtu"),
      localised_name = { "item-name.cfh-gtu", { "cfh-tier." .. tier.id } },
      localised_description = { "item-description.cfh-gtu", tostring(tier.gtu_distance) },
      custom_tooltip_fields = {
        {
          name = { "cfh.tooltip-underground-range" },
          value = { "cfh.tooltip-tiles", tostring(tier.gtu_distance) },
          order = 10,
        },
      },
      subgroup = "pipes",
      order = item_order .. "b",
      place_result = shared.auto_name(tier.id, "gtu"),
      stack_size = 50,
    })

    table.insert(items, {
      type = "item",
      name = utu_item,
      icons = sprites.make_connector_icons(tier, "utu"),
      localised_name = { "item-name.cfh-utu", { "cfh-tier." .. tier.id } },
      localised_description = { "item-description.cfh-utu", tostring(tier.utu_distance) },
      custom_tooltip_fields = {
        {
          name = { "cfh.tooltip-underground-range" },
          value = { "cfh.tooltip-tiles", tostring(tier.utu_distance) },
          order = 10,
        },
      },
      subgroup = "pipes",
      order = item_order .. "a",
      place_result = shared.auto_name(tier.id, "utu"),
      stack_size = 50,
    })

    table.insert(recipes, {
      type = "recipe",
      name = gtu_item,
      categories = { "small-crafting" },
      enabled = false,
      energy_required = 1.5,
      ingredients = spec.gtu,
      results = { { type = "item", name = gtu_item, amount = 1 } },
      order = item_order .. "b",
    })

    table.insert(recipes, {
      type = "recipe",
      name = utu_item,
      categories = { "small-crafting" },
      enabled = false,
      energy_required = 2.0,
      ingredients = spec.utu,
      results = { { type = "item", name = utu_item, amount = 1 } },
      order = item_order .. "a",
    })

    local effects = {
      { type = "unlock-recipe", recipe = gtu_item },
      { type = "unlock-recipe", recipe = utu_item },
    }

    table.insert(techs, {
      type = "technology",
      name = tier.tech_name,
      icons = sprites.make_tech_icons(tier),
      localised_name = { "technology-name.cfh-fluid-handling", tostring(idx) },
      localised_description = { "technology-description.cfh-fluid-handling", tostring(tier.utu_distance) },
      custom_tooltip_fields = {
        {
          name = { "cfh.tooltip-underground-range" },
          value = { "cfh.tooltip-tiles", tostring(tier.utu_distance) },
          order = 10,
        },
        {
          name = { "cfh.tooltip-controls" },
          value = { "cfh.tooltip-controls-value" },
          order = 20,
        },
      },
      order = tech_order,
      prerequisites = spec.tech.prerequisites,
      effects = effects,
      unit = {
        count = spec.tech.count,
        ingredients = spec.tech.ingredients,
        time = spec.tech.time,
      },
    })
  end

  -- Nullius underground small pumps
  local pump1_plate = { r = 0.78, g = 0.56, b = 0.44, a = 1 }
  local pump1_trim  = { r = 0.26, g = 0.82, b = 0.45, a = 1 }
  table.insert(items, {
    type = "item",
    name = "cfh-ug-small-pump-1",
    icons = sprites.make_pump_icons(pump1_plate, pump1_trim),
    localised_name = { "entity-name.cfh-ug-small-pump-t", "1" },
    localised_description = { "entity-description.cfh-ug-pump", tostring(shared.PUMP_NAMES["cfh-ug-small-pump-1"].distance) },
    subgroup = "pumping",
    order = "nullius-cd",
    place_result = "cfh-ug-small-pump-1-auto",
    stack_size = 20,
  })
  table.insert(recipes, {
    type = "recipe",
    name = "cfh-ug-small-pump-1",
    categories = { "small-crafting" },
    enabled = false,
    energy_required = 2.5,
    ingredients = {
      { type = "item", name = "nullius-small-pump-1",       amount = 1 },
      { type = "item", name = "nullius-underground-pipe-2", amount = 2 },
    },
    results = { { type = "item", name = "cfh-ug-small-pump-1", amount = 1 } },
    order = "nullius-cd",
  })

  local pump2_plate = { r = 0.92, g = 0.88, b = 0.72, a = 1 }
  local pump2_trim  = { r = 1.00, g = 0.82, b = 0.24, a = 1 }
  table.insert(items, {
    type = "item",
    name = "cfh-ug-small-pump-2",
    icons = sprites.make_pump_icons(pump2_plate, pump2_trim),
    localised_name = { "entity-name.cfh-ug-small-pump-t", "2" },
    localised_description = { "entity-description.cfh-ug-pump", tostring(shared.PUMP_NAMES["cfh-ug-small-pump-2"].distance) },
    subgroup = "pumping",
    order = "nullius-ce",
    place_result = "cfh-ug-small-pump-2-auto",
    stack_size = 20,
  })
  table.insert(recipes, {
    type = "recipe",
    name = "cfh-ug-small-pump-2",
    categories = { "small-crafting" },
    enabled = false,
    energy_required = 3,
    ingredients = {
      { type = "item", name = "cfh-ug-small-pump-1",        amount = 1 },
      { type = "item", name = "nullius-small-pump-2",       amount = 1 },
      { type = "item", name = "nullius-underground-pipe-4", amount = 2 },
    },
    results = { { type = "item", name = "cfh-ug-small-pump-2", amount = 1 } },
    order = "nullius-ce",
  })

else
  -- Vanilla recipes & technologies
  local vanilla_recipes = {
    t1 = {
      gtu = {
        { type = "item", name = "pipe-to-ground", amount = 1 },
        { type = "item", name = "iron-plate",     amount = 2 },
      },
      utu = {
        { type = "item", name = "pipe-to-ground", amount = 2 },
        { type = "item", name = "iron-plate",     amount = 3 },
      },
      tech = {
        ingredients = {
          { "automation-science-pack", 1 },
          { "logistic-science-pack",   1 },
        },
        count = 75,
        time = 20,
        prerequisites = { "fluid-handling" },
      },
    },
    t2 = {
      gtu = {
        { type = "item", name = "cfh-t1-gtu",      amount = 1 },
        { type = "item", name = "steel-plate",     amount = 2 },
        { type = "item", name = "electronic-circuit", amount = 1 },
      },
      utu = {
        { type = "item", name = "cfh-t1-utu",      amount = 1 },
        { type = "item", name = "steel-plate",     amount = 3 },
        { type = "item", name = "electronic-circuit", amount = 1 },
      },
      tech = {
        ingredients = {
          { "automation-science-pack", 1 },
          { "logistic-science-pack",   1 },
          { "chemical-science-pack",   1 },
        },
        count = 200,
        time = 30,
        prerequisites = { "cfh-fluid-handling-1", "chemical-science-pack" },
      },
    },
  }

  for idx, tier in ipairs(shared.TIERS) do
    local spec = vanilla_recipes[tier.id]
    local gtu_item = shared.user_item_name(tier.id, "gtu")
    local utu_item = shared.user_item_name(tier.id, "utu")

    table.insert(items, {
      type = "item",
      name = gtu_item,
      icons = sprites.make_connector_icons(tier, "gtu"),
      localised_name = { "item-name.cfh-gtu", { "cfh-tier." .. tier.id } },
      localised_description = { "item-description.cfh-gtu", tostring(tier.gtu_distance) },
      custom_tooltip_fields = {
        {
          name = { "cfh.tooltip-underground-range" },
          value = { "cfh.tooltip-tiles", tostring(tier.gtu_distance) },
          order = 10,
        },
      },
      subgroup = "energy-pipe-distribution",
      order = tier.item_order .. "-b",
      place_result = shared.auto_name(tier.id, "gtu"),
      stack_size = 50,
    })

    table.insert(items, {
      type = "item",
      name = utu_item,
      icons = sprites.make_connector_icons(tier, "utu"),
      localised_name = { "item-name.cfh-utu", { "cfh-tier." .. tier.id } },
      localised_description = { "item-description.cfh-utu", tostring(tier.utu_distance) },
      custom_tooltip_fields = {
        {
          name = { "cfh.tooltip-underground-range" },
          value = { "cfh.tooltip-tiles", tostring(tier.utu_distance) },
          order = 10,
        },
      },
      subgroup = "energy-pipe-distribution",
      order = tier.item_order .. "-a",
      place_result = shared.auto_name(tier.id, "utu"),
      stack_size = 50,
    })

    table.insert(recipes, {
      type = "recipe",
      name = gtu_item,
      enabled = false,
      energy_required = 1,
      ingredients = spec.gtu,
      results = { { type = "item", name = gtu_item, amount = 1 } },
    })

    table.insert(recipes, {
      type = "recipe",
      name = utu_item,
      enabled = false,
      energy_required = 1.5,
      ingredients = spec.utu,
      results = { { type = "item", name = utu_item, amount = 1 } },
    })

    local effects = {
      { type = "unlock-recipe", recipe = gtu_item },
      { type = "unlock-recipe", recipe = utu_item },
    }
    if idx == 1 then
      table.insert(effects, { type = "unlock-recipe", recipe = shared.VALVE_NAME })
      table.insert(effects, { type = "unlock-recipe", recipe = "cfh-ug-small-pump-1" })
    end

    table.insert(techs, {
      type = "technology",
      name = tier.tech_name,
      icons = sprites.make_tech_icons(tier),
      localised_name = { "technology-name.cfh-fluid-handling", tostring(idx) },
      localised_description = { "technology-description.cfh-fluid-handling", tostring(tier.utu_distance) },
      custom_tooltip_fields = {
        {
          name = { "cfh.tooltip-underground-range" },
          value = { "cfh.tooltip-tiles", tostring(tier.utu_distance) },
          order = 10,
        },
        {
          name = { "cfh.tooltip-controls" },
          value = { "cfh.tooltip-controls-value" },
          order = 20,
        },
      },
      order = "d-a-cfh-" .. tostring(idx),
      prerequisites = spec.tech.prerequisites,
      effects = effects,
      unit = {
        count = spec.tech.count,
        ingredients = spec.tech.ingredients,
        time = spec.tech.time,
      },
    })
  end

  local t1 = shared.TIERS[1]
  local valve_trim = { r = 0.96, g = 0.74, b = 0.20, a = 1 }
  table.insert(items, {
    type = "item",
    name = shared.VALVE_NAME,
    icons = sprites.make_valve_icons(t1.plate_tint, valve_trim),
    localised_name = { "entity-name.cfh-ug-one-way-valve" },
    localised_description = { "entity-description.cfh-ug-one-way-valve", tostring(shared.VALVE_DISTANCE) },
    subgroup = "energy-pipe-distribution",
    order = "b[pipe]-d[cfh-valve]",
    place_result = shared.VALVE_NAME .. "-auto",
    stack_size = 50,
  })
  table.insert(recipes, {
    type = "recipe",
    name = shared.VALVE_NAME,
    enabled = false,
    energy_required = 1.5,
    ingredients = {
      { type = "item", name = "pipe-to-ground", amount = 2 },
      { type = "item", name = "iron-gear-wheel", amount = 1 },
    },
    results = { { type = "item", name = shared.VALVE_NAME, amount = 1 } },
  })

  local pump_trim = { r = 0.26, g = 0.82, b = 0.45, a = 1 }
  table.insert(items, {
    type = "item",
    name = "cfh-ug-small-pump-1",
    icons = sprites.make_pump_icons(t1.plate_tint, pump_trim),
    localised_name = { "entity-name.cfh-ug-small-pump" },
    localised_description = { "entity-description.cfh-ug-pump", tostring(shared.PUMP_NAMES["cfh-ug-small-pump-1"].distance) },
    subgroup = "energy-pipe-distribution",
    order = "b[pipe]-e[cfh-pump]",
    place_result = "cfh-ug-small-pump-1-auto",
    stack_size = 20,
  })
  table.insert(recipes, {
    type = "recipe",
    name = "cfh-ug-small-pump-1",
    enabled = false,
    energy_required = 2,
    ingredients = {
      { type = "item", name = "pump",           amount = 1 },
      { type = "item", name = "pipe-to-ground", amount = 2 },
    },
    results = { { type = "item", name = "cfh-ug-small-pump-1", amount = 1 } },
  })
end

data:extend(items)
data:extend(recipes)
data:extend(techs)

-- Custom inputs for toggling underground connections (cursor & hovered entity)
data:extend({
  {
    type = "custom-input",
    name = "cfh-toggle-n",
    key_sequence = "CONTROL + W",
    block_modifiers = false,
    consuming = "game-only",
    order = "a",
  },
  {
    type = "custom-input",
    name = "cfh-toggle-e",
    key_sequence = "CONTROL + D",
    block_modifiers = false,
    consuming = "game-only",
    order = "b",
  },
  {
    type = "custom-input",
    name = "cfh-toggle-s",
    key_sequence = "CONTROL + S",
    block_modifiers = false,
    consuming = "game-only",
    order = "c",
  },
  {
    type = "custom-input",
    name = "cfh-toggle-w",
    key_sequence = "CONTROL + A",
    block_modifiers = false,
    consuming = "game-only",
    order = "d",
  },
  {
    type = "custom-input",
    name = "cfh-toggle-n-alt",
    key_sequence = "CONTROL + UP",
    block_modifiers = false,
    consuming = "game-only",
    order = "e",
  },
  {
    type = "custom-input",
    name = "cfh-toggle-e-alt",
    key_sequence = "CONTROL + RIGHT",
    block_modifiers = false,
    consuming = "game-only",
    order = "f",
  },
  {
    type = "custom-input",
    name = "cfh-toggle-s-alt",
    key_sequence = "CONTROL + DOWN",
    block_modifiers = false,
    consuming = "game-only",
    order = "g",
  },
  {
    type = "custom-input",
    name = "cfh-toggle-w-alt",
    key_sequence = "CONTROL + LEFT",
    block_modifiers = false,
    consuming = "game-only",
    order = "h",
  },
  {
    type = "custom-input",
    name = "cfh-flip-h",
    key_sequence = "",
    linked_game_control = "flip-horizontal",
    consuming = "none",
    order = "i",
  },
  {
    type = "custom-input",
    name = "cfh-flip-v",
    key_sequence = "",
    linked_game_control = "flip-vertical",
    consuming = "none",
    order = "j",
  },
})
