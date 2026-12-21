-- Stage-safe modpack compatibility resolver and config normalizer.
-- Pure Lua 5.2 only (no `defines` or `util` dependency), safe in settings, data, and control stages.

local registry = require("compat.registry")

local M = {}

---@param arr any[]?
---@return any[]
local function shallow_copy_array(arr)
  local out = {}
  if type(arr) == "table" then
    for i = 1, #arr do
      out[i] = arr[i]
    end
  end
  return out
end

---@generic T
---@param val T
---@return T
local function copy_table(val)
  if type(val) ~= "table" then
    return val
  end
  local out = {}
  for k, v in pairs(val) do
    out[k] = copy_table(v)
  end
  return out
end

---@return CFH.CompatPack[]
function M.get_registry()
  return registry
end

---@return CFH.CompatEnv
function M.detect_env()
  if script and script.active_mods then
    return {
      stage = "control",
      mods = script.active_mods,
      settings = settings and settings.startup or nil,
    }
  end
  return {
    stage = (settings and settings.startup) and "data" or "settings",
    mods = mods or {},
    settings = settings and settings.startup or nil,
  }
end

---@param env CFH.CompatEnv
---@return CFH.CompatPack
function M.select_pack(env)
  local best_pack = nil
  local best_priority = nil
  for i, pack in ipairs(registry) do
    assert(type(pack) == "table", "Pack descriptor #" .. tostring(i) .. " must be a table")
    assert(type(pack.id) == "string" and pack.id ~= "", "Pack descriptor #" .. tostring(i) .. " missing valid id")
    assert(type(pack.priority) == "number", "Pack '" .. pack.id .. "' missing numeric priority")
    assert(type(pack.matches) == "function", "Pack '" .. pack.id .. "' missing matches(env)")
    assert(type(pack.build) == "function", "Pack '" .. pack.id .. "' missing build(env)")

    if pack.matches(env) then
      if (not best_pack) or (pack.priority > best_priority) then
        best_pack = pack
        best_priority = pack.priority
      end
    end
  end
  if not best_pack then
    error("Compact Fluid Handling: no compatibility pack matched active mods")
  end
  return best_pack
end

---@param pack CFH.CompatPack
---@param raw_cfg CFH.RawPackConfig
---@param _env? CFH.CompatEnv
---@return CFH.PackConfig
function M.normalize_config(pack, raw_cfg, _env)
  assert(type(raw_cfg) == "table", "Pack '" .. pack.id .. "' build(env) must return a table")

  local raw_defaults = raw_cfg.defaults or {}
  local defaults = {
    pipe_subgroup = raw_defaults.pipe_subgroup or "energy-pipe-distribution",
    pump_subgroup = raw_defaults.pump_subgroup or raw_defaults.pipe_subgroup or "energy-pipe-distribution",
    valve_subgroup = raw_defaults.valve_subgroup or raw_defaults.pipe_subgroup or "energy-pipe-distribution",
    recipe_categories = raw_defaults.recipe_categories and shallow_copy_array(raw_defaults.recipe_categories) or nil,
    guide_order_prefix = raw_defaults.guide_order_prefix,
    default_guide_category = raw_defaults.default_guide_category,
    hidden_item_subgroups = raw_defaults.hidden_item_subgroups and copy_table(raw_defaults.hidden_item_subgroups) or { other = true },
    kit_extra_items = raw_defaults.kit_extra_items and copy_table(raw_defaults.kit_extra_items) or {},
    patch_non_pipe_entities = (raw_defaults.patch_non_pipe_entities ~= false),
    cross_tier_categories = raw_defaults.cross_tier_categories and shallow_copy_array(raw_defaults.cross_tier_categories) or nil,
    native_pipe_tier_isolation = raw_defaults.native_pipe_tier_isolation,
  }

  local raw_tiers = raw_cfg.tiers or {}
  assert(type(raw_tiers) == "table" and #raw_tiers >= 1, "Pack '" .. pack.id .. "' must define at least 1 tier")

  local tiers = {}
  local tier_map = {}
  for idx, raw_t in ipairs(raw_tiers) do
    local t = copy_table(raw_t)
    assert(type(t.id) == "string" and t.id:match("^[a-z0-9]+$"), "Pack '" .. pack.id .. "' tier #" .. tostring(idx) .. " invalid id")
    assert(not tier_map[t.id], "Pack '" .. pack.id .. "' duplicate tier id: " .. t.id)

    t.regular_pipe_entity = t.regular_pipe_entity or t.regular_pipe_item
    t.connection_category = t.connection_category or "default"
    t.owns_source_pipes = (t.owns_source_pipes == true)
    if t.owns_source_pipes then
      if not t.owned_pipes then
        t.owned_pipes = t.regular_pipe_entity and { t.regular_pipe_entity } or {}
      end
      if not t.owned_ug_pipes then
        t.owned_ug_pipes = t.source_pipe and { t.source_pipe } or {}
      end
    else
      t.owned_pipes = t.owned_pipes or {}
      t.owned_ug_pipes = t.owned_ug_pipes or {}
    end

    t.subgroup = t.subgroup or defaults.pipe_subgroup
    t.stack_size = t.stack_size or 50
    local io = t.item_order or t.id
    t.item_order = io
    t.gtu_item_order = t.gtu_item_order or (io .. (t.gtu_order_suffix or "-b"))
    t.utu_item_order = t.utu_item_order or (io .. (t.utu_order_suffix or "-a"))
    t.tech_name = t.tech_name or (t.tech and t.tech.name)

    tiers[idx] = t
    tier_map[t.id] = t
  end

  for _, t in ipairs(tiers) do
    if t.next_tier ~= nil then
      assert(tier_map[t.next_tier] ~= nil, "Pack '" .. pack.id .. "' tier '" .. t.id .. "' references unknown next_tier '" .. tostring(t.next_tier) .. "'")
    end
  end

  if not defaults.default_guide_category then
    local default_tier = nil
    for _, t in ipairs(tiers) do
      if t.connection_category == "default" then
        default_tier = t
        break
      end
    end
    defaults.default_guide_category = default_tier and ("cfh-guide-" .. default_tier.id) or "cfh-guide-base"
  end

  local valves = {}
  local seen_valve_ids = {}
  for idx, raw_v in ipairs(raw_cfg.valves or {}) do
    local v = copy_table(raw_v)
    v.id = tostring(v.id or v.mode or "one-way")
    assert(not seen_valve_ids[v.id], "Pack '" .. pack.id .. "' duplicate valve id: " .. v.id)
    seen_valve_ids[v.id] = true
    assert(type(v.name) == "string" and v.name ~= "", "Pack '" .. pack.id .. "' valve '" .. v.id .. "' missing name")
    assert(v.tier_id and tier_map[v.tier_id], "Pack '" .. pack.id .. "' valve '" .. v.name .. "' references unknown tier_id '" .. tostring(v.tier_id) .. "'")
    v.mode = v.mode or "one-way"
    v.distance = v.distance or tier_map[v.tier_id].utu_distance
    v.volume = v.volume or 200
    v.max_health = v.max_health or 150
    v.default_flow_rate = v.default_flow_rate or 20
    v.regular_pipe_name = v.regular_pipe_name or tier_map[v.tier_id].regular_pipe_entity or "pipe"
    v.subgroup = v.subgroup or defaults.valve_subgroup
    v.stack_size = v.stack_size or 50
    v.localised_name = v.localised_name or { "entity-name.cfh-ug-one-way-valve" }
    v.desc_key = v.desc_key or "entity-description.cfh-ug-one-way-valve"
    valves[idx] = v
  end

  local pumps = {}
  local seen_pump_ids = {}
  for idx, raw_p in ipairs(raw_cfg.pumps or {}) do
    local p = copy_table(raw_p)
    assert(p.id ~= nil and tostring(p.id) ~= "", "Pack '" .. pack.id .. "' pump #" .. tostring(idx) .. " missing id")
    p.id = tostring(p.id)
    assert(not seen_pump_ids[p.id], "Pack '" .. pack.id .. "' duplicate pump id: " .. p.id)
    seen_pump_ids[p.id] = true
    assert(type(p.name) == "string" and p.name ~= "", "Pack '" .. pack.id .. "' pump '" .. p.id .. "' missing name")
    assert(p.tier_id and tier_map[p.tier_id], "Pack '" .. pack.id .. "' pump '" .. p.name .. "' references unknown tier_id '" .. tostring(p.tier_id) .. "'")
    p.gauge_base = p.gauge_base or ("cfh-ug-pump-gauge-" .. p.id)
    p.distance = p.distance or tier_map[p.tier_id].utu_distance
    p.subgroup = p.subgroup or defaults.pump_subgroup
    p.stack_size = p.stack_size or 20
    p.volume = p.volume or 200
    p.max_health = p.max_health or 150
    p.pumping_speed = p.pumping_speed or 10
    p.energy_usage = p.energy_usage or "15kW"
    p.localised_name = p.localised_name or { "entity-name.cfh-ug-small-pump" }
    pumps[idx] = p
  end

  return {
    defaults = defaults,
    tiers = tiers,
    tier_map = tier_map,
    valves = valves,
    pumps = pumps,
  }
end

---@param env? CFH.CompatEnv
---@return CFH.CompatPack, CFH.PackConfig, CFH.CompatEnv
function M.resolve(env)
  local resolved_env = env or M.detect_env()
  local pack = M.select_pack(resolved_env)
  local raw_cfg = pack.build(resolved_env)
  local config = M.normalize_config(pack, raw_cfg, resolved_env)
  return pack, config, resolved_env
end

---@type CFH.CompatPack?
local cached_pack = nil
---@type CFH.PackConfig?
local cached_config = nil
---@type CFH.CompatEnv?
local cached_env = nil

---@param pack? CFH.CompatPack
---@param config? CFH.PackConfig
---@return boolean
function M.is_native_pipe_tier_isolated(pack, config)
  if config and config.defaults and config.defaults.native_pipe_tier_isolation ~= nil then
    return config.defaults.native_pipe_tier_isolation == true
  end
  return (pack and pack.features and pack.features.native_pipe_tier_isolation == true) == true
end

---@return CFH.CompatPack
function M.get_active_pack()
  local env = M.detect_env()
  return M.select_pack(env)
end

---@return CFH.CompatPack, CFH.PackConfig, CFH.CompatEnv
function M.get_active()
  if cached_pack and cached_config and cached_env then
    return cached_pack, cached_config, cached_env
  end
  local pack, config, env = M.resolve(M.detect_env())
  cached_pack = pack
  cached_config = config
  cached_env = env
  return pack, config, env
end

---@param hook_name "register_settings" | "on_data" | "on_data_updates" | "on_data_final_fixes"
---@param extra_ctx? table<string, any>
function M.run_hook(hook_name, extra_ctx)
  local pack, config, env = M.get_active()
  local hook = pack[hook_name]
  if type(hook) ~= "function" then
    return
  end
  local ctx = {
    pack = pack,
    config = config,
    env = env,
  }
  if type(extra_ctx) == "table" then
    for k, v in pairs(extra_ctx) do
      ctx[k] = v
    end
  end
  hook(ctx)
end

return M
