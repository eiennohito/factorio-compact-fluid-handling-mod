-- Stage-safe underground valve builder for compatibility packs.
-- Pure Lua 5.2 only (no `defines` or `util` dependency), safe in settings, data, and control stages.

local M = {}

local MODE_META = {
  ["one-way"] = {
    name = "cfh-ug-one-way-valve",
    mode = "one-way",
    trim_tint = { r = 0.96, g = 0.74, b = 0.20, a = 1 },
    order_sfx = "-a",
    localised_name = { "entity-name.cfh-ug-one-way-valve" },
    desc_key = "entity-description.cfh-ug-one-way-valve",
  },
  ["overflow"] = {
    name = "cfh-ug-overflow-valve",
    mode = "overflow",
    threshold = 0.8,
    trim_tint = { r = 0.96, g = 0.36, b = 0.22, a = 1 },
    order_sfx = "-b",
    localised_name = { "entity-name.cfh-ug-overflow-valve" },
    desc_key = "entity-description.cfh-ug-overflow-valve",
  },
  ["top-up"] = {
    name = "cfh-ug-top-up-valve",
    mode = "top-up",
    threshold = 0.5,
    trim_tint = { r = 0.24, g = 0.78, b = 0.98, a = 1 },
    order_sfx = "-c",
    localised_name = { "entity-name.cfh-ug-top-up-valve" },
    desc_key = "entity-description.cfh-ug-top-up-valve",
  },
}

local VALVES_MOD_SOURCES = {
  { id = "one-way",  source_valve = "valves-one_way" },
  { id = "overflow", source_valve = "valves-overflow", threshold = 0.8 },
  { id = "top-up",   source_valve = "valves-top_up",   threshold = 0.5 },
}

---@class CFH.NativeValveEntry
---@field id "one-way" | "overflow" | "top-up"
---@field source_valve string
---@field threshold? number
---@field default_flow_rate? number
---@field volume? number

---@class CFH.BuildValvesOpts
---@field tier_id string
---@field plate_tint CFH.ColorRGBA
---@field regular_pipe_name? string
---@field ug_pipe_item? string
---@field subgroup? string
---@field item_order_prefix? string
---@field recipe_order_prefix? string
---@field unlock_in_tech? string
---@field se_allow_in_space? boolean
---@field allow_valves_mod? boolean
---@field volume? number
---@field default_flow_rate? number
---@field native_valves? CFH.NativeValveEntry[]

---@param env CFH.CompatEnv
---@param opts CFH.BuildValvesOpts
---@return CFH.ValveConfig[]
function M.build_valves(env, opts)
  ---@type CFH.NativeValveEntry[]?
  local source_entries = nil
  local register_valves_lib = false

  if opts.allow_valves_mod ~= false and env.mods["valves"] ~= nil then
    source_entries = VALVES_MOD_SOURCES
    register_valves_lib = (env.mods["valves-lib"] ~= nil)
  elseif opts.native_valves and #opts.native_valves > 0 then
    source_entries = opts.native_valves
  end

  if not source_entries then
    return {}
  end

  local order_prefix = opts.item_order_prefix or "b[pipe]-d[cfh-valve]"
  local ug_pipe_item = opts.ug_pipe_item or "pipe-to-ground"
  local reg_pipe_name = opts.regular_pipe_name or "pipe"
  local default_volume = opts.volume or 200
  local default_flow_rate = opts.default_flow_rate or 20

  ---@type CFH.ValveConfig[]
  local out = {}
  for _, src_entry in ipairs(source_entries) do
    local meta = MODE_META[src_entry.id]
    assert(meta ~= nil, "Unknown valve mode id: " .. tostring(src_entry.id))
    local recipe_order = opts.recipe_order_prefix and (opts.recipe_order_prefix .. meta.order_sfx) or nil
    table.insert(out, {
      id = src_entry.id,
      name = meta.name,
      tier_id = opts.tier_id,
      mode = meta.mode,
      threshold = (meta.mode ~= "one-way") and (src_entry.threshold or meta.threshold) or nil,
      source_valve = src_entry.source_valve,
      regular_pipe_name = reg_pipe_name,
      default_flow_rate = src_entry.default_flow_rate or default_flow_rate,
      max_health = 150,
      volume = src_entry.volume or default_volume,
      plate_tint = {
        r = opts.plate_tint.r,
        g = opts.plate_tint.g,
        b = opts.plate_tint.b,
        a = opts.plate_tint.a or 1,
      },
      trim_tint = {
        r = meta.trim_tint.r,
        g = meta.trim_tint.g,
        b = meta.trim_tint.b,
        a = meta.trim_tint.a or 1,
      },
      subgroup = opts.subgroup,
      item_order = order_prefix .. meta.order_sfx,
      stack_size = 50,
      unlock_in_tech = opts.unlock_in_tech,
      localised_name = { meta.localised_name[1] },
      desc_key = meta.desc_key,
      se_allow_in_space = opts.se_allow_in_space,
      register_valves_lib = register_valves_lib,
      recipe = {
        energy_required = 1.5,
        order = recipe_order,
        ingredients = {
          { type = "item", name = src_entry.source_valve, amount = 1 },
          { type = "item", name = ug_pipe_item,           amount = 2 },
        },
      },
    })
  end
  return out
end

return M
