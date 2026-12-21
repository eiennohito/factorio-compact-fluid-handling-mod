-- User-facing items, recipes, technologies, and custom-input bindings.

local shared = require("shared")
local sprites = require("prototypes.sprites")

local items = {}
local recipes = {}
local techs = {}

local defaults = shared.PACK_CONFIG.defaults

---@param name string
---@param rspec CFH.RecipeSpec
---@return table
local function build_recipe(name, rspec)
  local r = {
    type = "recipe",
    name = name,
    enabled = (rspec.enabled == true),
    energy_required = rspec.energy_required or 1,
    ingredients = util.table.deepcopy(rspec.ingredients),
    results = rspec.results and util.table.deepcopy(rspec.results) or { { type = "item", name = name, amount = 1 } },
  }
  local cats = rspec.categories or defaults.recipe_categories
  if cats then
    r.categories = util.table.deepcopy(cats)
  end
  if rspec.order then
    r.order = rspec.order
  end
  if rspec.subgroup then
    r.subgroup = rspec.subgroup
  end
  if rspec.surface_conditions then
    r.surface_conditions = util.table.deepcopy(rspec.surface_conditions)
  end
  return r
end

for idx, tier in ipairs(shared.TIERS) do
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
    subgroup = tier.subgroup,
    order = tier.gtu_item_order,
    place_result = shared.auto_name(tier.id, "gtu"),
    stack_size = tier.stack_size,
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
    subgroup = tier.subgroup,
    order = tier.utu_item_order,
    place_result = shared.auto_name(tier.id, "utu"),
    stack_size = tier.stack_size,
  })

  if tier.recipes and tier.recipes.gtu then
    table.insert(recipes, build_recipe(gtu_item, tier.recipes.gtu))
  end
  if tier.recipes and tier.recipes.utu then
    table.insert(recipes, build_recipe(utu_item, tier.recipes.utu))
  end

  local tspec = tier.tech
  if tspec then
    local effects = {
      { type = "unlock-recipe", recipe = gtu_item },
      { type = "unlock-recipe", recipe = utu_item },
    }
    if tspec.extra_unlocks then
      for _, recipe_name in ipairs(tspec.extra_unlocks) do
        table.insert(effects, { type = "unlock-recipe", recipe = recipe_name })
      end
    end

    local tech_proto = {
      type = "technology",
      name = tspec.name,
      icons = sprites.make_tech_icons(tier),
      localised_name = tspec.localised_name or { "technology-name.cfh-fluid-handling", tostring(idx) },
      localised_description = tspec.localised_description or { "technology-description.cfh-fluid-handling", tostring(tier.utu_distance) },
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
      order = tspec.order,
      prerequisites = util.table.deepcopy(tspec.prerequisites),
      effects = effects,
    }
    if tspec.unit then
      tech_proto.unit = util.table.deepcopy(tspec.unit)
    end
    if tspec.research_trigger then
      tech_proto.research_trigger = util.table.deepcopy(tspec.research_trigger)
    end
    if tspec.enabled ~= nil then
      tech_proto.enabled = tspec.enabled
    end
    table.insert(techs, tech_proto)
  end
end

for _, vcfg in ipairs(shared.VALVES) do
  local desc_key = vcfg.desc_key or "entity-description.cfh-ug-one-way-valve"
  table.insert(items, {
    type = "item",
    name = vcfg.name,
    icons = sprites.make_valve_icons(vcfg.plate_tint, vcfg.trim_tint),
    localised_name = vcfg.localised_name,
    localised_description = { desc_key, tostring(vcfg.distance) },
    subgroup = vcfg.subgroup,
    order = vcfg.item_order,
    place_result = vcfg.name .. "-auto",
    stack_size = vcfg.stack_size,
  })
  if vcfg.recipe then
    table.insert(recipes, build_recipe(vcfg.name, vcfg.recipe))
  end
end

for _, pcfg in ipairs(shared.PUMPS) do
  table.insert(items, {
    type = "item",
    name = pcfg.name,
    icons = sprites.make_pump_icons(pcfg.plate_tint, pcfg.trim_tint),
    localised_name = pcfg.localised_name,
    localised_description = { "entity-description.cfh-ug-pump", tostring(pcfg.distance) },
    subgroup = pcfg.subgroup,
    order = pcfg.item_order,
    place_result = pcfg.name .. "-auto",
    stack_size = pcfg.stack_size,
  })
  if pcfg.recipe then
    table.insert(recipes, build_recipe(pcfg.name, pcfg.recipe))
  end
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
