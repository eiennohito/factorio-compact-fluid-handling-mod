-- Shared constants, bitmask utilities, tier definitions, and naming helpers
-- Strictly Lua 5.2 (Factorio runtime): use bit32.* and math.floor only.

local M = {}

local D = defines.direction

M.MOD_PREFIX = "cfh-"

local compat = require("compat.init")
local active_pack, pack_config = compat.get_active()

M.PACK = active_pack
M.PACK_ID = active_pack.id
M.PACK_CONFIG = pack_config

local native_isolation = compat.is_native_pipe_tier_isolated(active_pack, pack_config)
local isolate_tiers = native_isolation
if (not native_isolation) and settings and settings.startup and settings.startup["cfh-isolate-pipe-tiers"] then
  isolate_tiers = (settings.startup["cfh-isolate-pipe-tiers"].value == true)
end
M.NATIVE_PIPE_TIER_ISOLATION = native_isolation
M.ISOLATE_PIPE_TIERS = isolate_tiers

-- Canonical entity direction for each underground mask (0..15).
-- Every underground entity defaults to North (direction = 0) when built/replaced
-- except when canonical alignment maps a single-bit or 2-bit mask to a specific dir.
-- Here we mirror the compact-fluid-spike mapping for smooth player rotation (R)
-- and blueprint compatibility.
---@type table<CFH.BitMask, CFH.CanonicalEntry>
M.CANONICAL_UG = {
  [0]  = { dir = D.north, local_mask = 0  },
  [1]  = { dir = D.north, local_mask = 1  },
  [2]  = { dir = D.east,  local_mask = 1  },
  [4]  = { dir = D.south, local_mask = 1  },
  [8]  = { dir = D.west,  local_mask = 1  },
  [3]  = { dir = D.north, local_mask = 3  },
  [6]  = { dir = D.east,  local_mask = 3  },
  [12] = { dir = D.south, local_mask = 3  },
  [9]  = { dir = D.west,  local_mask = 3  },
  [5]  = { dir = D.north, local_mask = 5  },
  [10] = { dir = D.east,  local_mask = 5  },
  [11] = { dir = D.north, local_mask = 11 },
  [7]  = { dir = D.east,  local_mask = 11 },
  [14] = { dir = D.south, local_mask = 11 },
  [13] = { dir = D.west,  local_mask = 11 },
  [15] = { dir = D.north, local_mask = 15 },
}

-- Bit indices: 1=N (1), 2=E (2), 4=S (4), 8=W (8)
---@type table<defines.direction, CFH.BitMask>
M.DIR_TO_BIT = {
  [D.north] = 1,
  [D.east]  = 2,
  [D.south] = 4,
  [D.west]  = 8,
}

---@type table<CFH.BitMask, defines.direction>
M.BIT_TO_DIR = {
  [1] = D.north,
  [2] = D.east,
  [4] = D.south,
  [8] = D.west,
}

---@type defines.direction[]
M.DIR_ORDER = { D.north, D.east, D.south, D.west }

---@type table<defines.direction, integer>
M.DIR_ORDER_INDEX = {
  [D.north] = 1,
  [D.east]  = 2,
  [D.south] = 3,
  [D.west]  = 4,
}

---@type table<defines.direction, { x: number, y: number }>
M.DIR_VECTOR = {
  [D.north] = { x = 0,  y = -1 },
  [D.east]  = { x = 1,  y = 0  },
  [D.south] = { x = 0,  y = 1  },
  [D.west]  = { x = -1, y = 0  },
}

-- Per-direction GTU ground-plate shift (in tiles) to center the faux-45-degree socket
-- under vanilla/modded pipe-to-ground ground flanges.
-- Do NOT move these offsets to adjust Alt-mode icon alignment; see dev/docs/internals/README.md.
---@type table<defines.direction, [number, number]>
M.GTU_PLATE_SHIFT = {
  [D.north] = { 0, -4.0 / 64 },
  [D.east]  = { 0,  3.5 / 64 },
  [D.south] = { 0,  2.5 / 64 },
  [D.west]  = { 0,  3.5 / 64 },
}

---@param dir defines.direction
---@return defines.direction
function M.opposite_dir(dir)
  if dir == D.north then return D.south end
  if dir == D.east  then return D.west  end
  if dir == D.south then return D.north end
  if dir == D.west  then return D.east  end
  return D.north
end

---@param dir defines.direction
---@return CFH.BitMask
function M.dir_to_bit(dir)
  return M.DIR_TO_BIT[dir] or 1
end

---@param mask CFH.BitMask
---@param bit_val CFH.BitMask
---@return boolean
function M.has_bit(mask, bit_val)
  return bit32.band(mask, bit_val) ~= 0
end

---@param mask CFH.BitMask
---@param bit_val CFH.BitMask
---@return CFH.BitMask
function M.set_bit(mask, bit_val)
  return bit32.bor(mask, bit_val)
end

---@param mask CFH.BitMask
---@param bit_val CFH.BitMask
---@return CFH.BitMask
function M.clear_bit(mask, bit_val)
  return bit32.band(mask, bit32.bnot(bit_val))
end

---@param mask CFH.BitMask
---@param bit_val CFH.BitMask
---@return CFH.BitMask
function M.toggle_bit(mask, bit_val)
  return bit32.bxor(mask, bit_val)
end

---@param mask CFH.BitMask
---@return integer
function M.mask_popcount(mask)
  local c = 0
  for i = 0, 3 do
    if bit32.band(mask, bit32.lshift(1, i)) ~= 0 then
      c = c + 1
    end
  end
  return c
end

-- Rotate a 4-bit N/E/S/W mask clockwise by `steps` 90-degree turns.
---@param mask CFH.BitMask
---@param steps integer
---@return CFH.BitMask
function M.rotate_mask_cw(mask, steps)
  local s = steps % 4
  if s < 0 then s = s + 4 end
  if s == 0 then return bit32.band(mask, 15) end
  local res = 0
  for i = 0, 3 do
    local b = bit32.lshift(1, i)
    if bit32.band(mask, b) ~= 0 then
      local ni = (i + s) % 4
      res = bit32.bor(res, bit32.lshift(1, ni))
    end
  end
  return res
end

---@param dir defines.direction
---@return integer
function M.dir_to_quarter_steps(dir)
  if dir == D.north then return 0 end
  if dir == D.east  then return 1 end
  if dir == D.south then return 2 end
  if dir == D.west  then return 3 end
  return 0
end

---@type table<CFH.BitMask, table<defines.direction, CFH.BitMask>>
M.LOCAL_TO_WORLD = {}
for lm = 0, 15 do
  M.LOCAL_TO_WORLD[lm] = {
    [D.north] = M.rotate_mask_cw(lm, 0),
    [D.east]  = M.rotate_mask_cw(lm, 1),
    [D.south] = M.rotate_mask_cw(lm, 2),
    [D.west]  = M.rotate_mask_cw(lm, 3),
  }
end

---@param local_mask CFH.BitMask
---@param entity_dir defines.direction
---@return CFH.BitMask
function M.local_to_world(local_mask, entity_dir)
  local row = M.LOCAL_TO_WORLD[local_mask]
  if row then
    local mapped = row[entity_dir]
    if mapped ~= nil then
      return mapped
    end
  end
  return M.rotate_mask_cw(local_mask, M.dir_to_quarter_steps(entity_dir))
end

---@param world_mask CFH.BitMask
---@param entity_dir defines.direction
---@return CFH.BitMask
function M.world_to_local(world_mask, entity_dir)
  return M.rotate_mask_cw(world_mask, -M.dir_to_quarter_steps(entity_dir))
end

---@param mask CFH.BitMask
---@return CFH.BitMask
function M.flip_mask_h(mask)
  -- Swap E (2) and W (8), preserve N (1) and S (4)
  local res = bit32.band(mask, 5)
  if bit32.band(mask, 2) ~= 0 then res = bit32.bor(res, 8) end
  if bit32.band(mask, 8) ~= 0 then res = bit32.bor(res, 2) end
  return res
end

---@param mask CFH.BitMask
---@return CFH.BitMask
function M.flip_mask_v(mask)
  -- Swap N (1) and S (4), preserve E (2) and W (8)
  local res = bit32.band(mask, 10)
  if bit32.band(mask, 1) ~= 0 then res = bit32.bor(res, 4) end
  if bit32.band(mask, 4) ~= 0 then res = bit32.bor(res, 1) end
  return res
end

---@param dir defines.direction
---@return defines.direction
function M.flip_dir_h(dir)
  if dir == D.east then return D.west end
  if dir == D.west then return D.east end
  return dir
end

---@param dir defines.direction
---@return defines.direction
function M.flip_dir_v(dir)
  if dir == D.north then return D.south end
  if dir == D.south then return D.north end
  return dir
end

-- Chiral GTU local masks (where E and W ports differ, so normal+UG pipe-to-ground has no reflection symmetry)
---@type table<CFH.BitMask, boolean>
M.CHIRAL_GTU_MASKS = {
  [2] = true,
  [3] = true,
  [6] = true,
  [7] = true,
  [8] = true,
  [9] = true,
  [12] = true,
  [13] = true,
}

---@param mask CFH.BitMask
---@return boolean
function M.is_chiral_gtu_mask(mask)
  return M.CHIRAL_GTU_MASKS[mask] == true
end

---@param kind CFH.ConnectorKind
---@param world_mask? CFH.BitMask
---@return CFH.CanonicalEntry
function M.canonical_for_world_mask(kind, world_mask)
  local wm = bit32.band(world_mask or 0, 15)
  if kind == "gtu" then
    return { dir = D.north, local_mask = wm }
  end
  local entry = M.CANONICAL_UG[wm]
  if entry then
    return { dir = entry.dir, local_mask = entry.local_mask }
  end
  return { dir = D.north, local_mask = wm }
end

-- Scaled item cost for a given connector kind ("gtu" or "utu") and port mask.
-- 0, 1, or 2 underground connections -> 1 item; 3 -> 2 items; 4 -> 3 items.
---@param _kind? CFH.ConnectorKind
---@param mask? CFH.BitMask
---@return integer
function M.item_cost(_kind, mask)
  local k = M.mask_popcount(mask or 0)
  return math.max(1, k - 1)
end

-- Active tiers from resolved compatibility pack
---@type CFH.TierConfig[]
M.TIERS = pack_config.tiers
---@type table<string, CFH.TierConfig>
M.TIER_MAP = pack_config.tier_map

---@param tier_id string
---@param kind CFH.ConnectorKind
---@return integer
function M.tier_distance(tier_id, kind)
  local t = M.TIER_MAP[tier_id]
  if not t then
    return kind == "utu" and 13 or 10
  end
  if kind == "utu" then
    return t.utu_distance
  end
  return t.gtu_distance
end

local max_cfh_reach = 0
for _, t in ipairs(M.TIERS) do
  if t.gtu_distance > max_cfh_reach then max_cfh_reach = t.gtu_distance end
  if t.utu_distance > max_cfh_reach then max_cfh_reach = t.utu_distance end
end
M.MAX_CFH_REACH = max_cfh_reach

---@param tier_id? string
---@return integer
function M.tier_max_reach(tier_id)
  local t = tier_id and M.TIER_MAP[tier_id]
  if t then
    return math.max(t.gtu_distance, t.utu_distance)
  end
  return M.MAX_CFH_REACH
end

M.DEFAULT_GTU_LOCAL_MASK = 0 -- 0 underground ports (conservative default; surface port only)
M.DEFAULT_UTU_LOCAL_MASK = 0 -- 0 underground ports (conservative default)

---@param tier_id string
---@param kind CFH.ConnectorKind
---@return string
function M.user_item_name(tier_id, kind)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind
end

---@param tier_id string
---@param kind CFH.ConnectorKind
---@return string
function M.auto_name(tier_id, kind)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-auto"
end

---@param tier_id string
---@param kind CFH.ConnectorKind
---@param mask CFH.BitMask
---@param dir? defines.direction
---@return string
function M.entity_name(tier_id, kind, mask, dir)
  local base = M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-m" .. tostring(mask)
  if kind == "gtu" and dir ~= nil and dir ~= D.north then
    return base .. "-d"
  end
  return base
end

---@param tier_id string
---@param kind CFH.ConnectorKind
---@param mask CFH.BitMask
---@return string[]
function M.all_real_entity_names(tier_id, kind, mask)
  if kind == "gtu" then
    return { M.entity_name(tier_id, "gtu", mask), M.entity_name(tier_id, "gtu", mask, D.south) }
  end
  return { M.entity_name(tier_id, kind, mask) }
end

---@param info? CFH.ParsedEntity
---@param dir? defines.direction
---@return boolean
function M.needs_gtu_icon_normalization(info, dir)
  if not info or info.kind ~= "gtu" or info.is_auto or info.is_preview or info.is_bp then
    return false
  end
  return (dir ~= nil and dir ~= D.north) ~= (info.is_down_shift == true)
end

---@param tier_id string
---@param kind CFH.ConnectorKind
---@param mask CFH.BitMask
---@return string
function M.preview_name(tier_id, kind, mask)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-m" .. tostring(mask) .. "-preview"
end

---@param tier_id string
---@param mask CFH.BitMask
---@return string
function M.bp_entity_name(tier_id, mask)
  return M.MOD_PREFIX .. tier_id .. "-gtu-m" .. tostring(mask) .. "-bp"
end

---@param tier_id string
---@param kind CFH.ConnectorKind
---@param mask CFH.BitMask
---@return string
function M.cursor_item_name(tier_id, kind, mask)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-m" .. tostring(mask) .. "-cursor"
end

---@param tier_id? string
---@param dist? number
---@return string
function M.guide_ray_name(tier_id, dist)
  local d = math.max(1, math.floor(dist or 1))
  if M.ISOLATE_PIPE_TIERS and tier_id and M.TIER_MAP[tier_id] then
    d = math.min(d, M.tier_max_reach(tier_id))
    return M.MOD_PREFIX .. "guide-" .. tier_id .. "-d" .. tostring(d)
  end
  d = math.min(d, M.MAX_CFH_REACH)
  return M.MOD_PREFIX .. "guide-d" .. tostring(d)
end

---@param tier_id? string
---@return string
function M.tier_connection_category(tier_id)
  if not M.ISOLATE_PIPE_TIERS then
    return "default"
  end
  local t = M.TIER_MAP[tier_id]
  return (t and t.connection_category) or "default"
end

---@param tier_id? string
---@return string
function M.tier_guide_category(tier_id)
  if not M.ISOLATE_PIPE_TIERS then
    return "cfh-guide"
  end
  if tier_id and M.TIER_MAP[tier_id] then
    return "cfh-guide-" .. tier_id
  end
  return M.PACK_CONFIG.defaults.default_guide_category
end

---@return string[]
function M.all_custom_tier_categories()
  local cats = {}
  local seen = {}
  for _, t in ipairs(M.TIERS) do
    local c = t.connection_category
    if c and c ~= "default" and not seen[c] then
      seen[c] = true
      table.insert(cats, c)
    end
  end
  return cats
end

---@return string[]
function M.all_tier_connection_categories()
  local override = M.PACK_CONFIG.defaults.cross_tier_categories
  if override and #override > 0 then
    local out = {}
    for i = 1, #override do
      out[i] = override[i]
    end
    return out
  end
  local cats = { "default" }
  local seen = { ["default"] = true }
  for _, t in ipairs(M.TIERS) do
    local c = t.connection_category
    if c and not seen[c] then
      seen[c] = true
      table.insert(cats, c)
    end
  end
  return cats
end

---@param spec? CFH.PumpConfig | CFH.ValveConfig
---@return boolean
function M.flow_control_is_cross_tier(spec)
  return not (spec and spec.connection_category)
end

---@param spec? CFH.PumpConfig | CFH.ValveConfig
---@return string
function M.flow_control_home_category(spec)
  if not M.ISOLATE_PIPE_TIERS then
    return "default"
  end
  if spec and spec.connection_category then
    return spec.connection_category
  end
  return M.tier_connection_category(spec and spec.tier_id)
end

---@param spec? CFH.PumpConfig | CFH.ValveConfig
---@return string
function M.flow_control_guide_category(spec)
  if not M.ISOLATE_PIPE_TIERS then
    return "cfh-guide"
  end
  if spec and spec.connection_category then
    return M.tier_guide_category(spec.tier_id)
  end
  return "cfh-guide"
end

---@type string[]
M.CROSS_TIER_CATEGORIES = M.ISOLATE_PIPE_TIERS and M.all_tier_connection_categories() or { "default" }
---@type table<string, integer>
M.CATEGORY_TO_INDEX = {}
for i, c in ipairs(M.CROSS_TIER_CATEGORIES) do
  M.CATEGORY_TO_INDEX[c] = i
end

---@type table<string, CFH.ParsedEntity | false>
local PARSE_ENTITY_CACHE = {}

-- Parse connector entity names:
--   "cfh-<tier>-<gtu|utu>-auto" -> { tier, kind, is_auto = true }
--   "cfh-<tier>-<gtu|utu>-m<mask>" -> { tier, kind, mask, is_auto = false }
--   "cfh-<tier>-<gtu|utu>-m<mask>-preview" -> { tier, kind, mask, is_preview = true }
--   "cfh-<tier>-gtu-m<mask>-bp" -> { tier, kind = "gtu", mask, is_bp = true }
---@param name? string
---@return CFH.ParsedEntity?
function M.parse_entity_name(name)
  if type(name) ~= "string" then return nil end
  local cached = PARSE_ENTITY_CACHE[name]
  if cached ~= nil then
    return cached or nil
  end

  local res = nil
  local tier, kind = name:match("^cfh%-([a-z0-9]+)%-(gtu)%-auto$")
  if not tier then
    tier, kind = name:match("^cfh%-([a-z0-9]+)%-(utu)%-auto$")
  end
  if tier and M.TIER_MAP[tier] then
    local dflt = (kind == "gtu") and M.DEFAULT_GTU_LOCAL_MASK or M.DEFAULT_UTU_LOCAL_MASK
    res = { tier = tier, kind = kind, mask = dflt, is_auto = true, is_preview = false, is_bp = false }
  end

  if not res then
    local t, k, m = name:match("^cfh%-([a-z0-9]+)%-(g?u?tu)%-m(%d+)%-preview$")
    if t and M.TIER_MAP[t] and (k == "gtu" or k == "utu") then
      res = { tier = t, kind = k, mask = tonumber(m), is_auto = false, is_preview = true, is_bp = false }
    end
  end

  if not res then
    local bt, bm = name:match("^cfh%-([a-z0-9]+)%-gtu%-m(%d+)%-bp$")
    if bt and M.TIER_MAP[bt] then
      res = { tier = bt, kind = "gtu", mask = tonumber(bm), is_auto = false, is_preview = false, is_bp = true }
    end
  end

  if not res then
    local dt, dm = name:match("^cfh%-([a-z0-9]+)%-gtu%-m(%d+)%-d$")
    if dt and M.TIER_MAP[dt] then
      res = { tier = dt, kind = "gtu", mask = tonumber(dm), is_auto = false, is_preview = false, is_bp = false, is_down_shift = true }
    end
  end

  if not res then
    local t, k, m = name:match("^cfh%-([a-z0-9]+)%-(g?u?tu)%-m(%d+)$")
    if t and M.TIER_MAP[t] and (k == "gtu" or k == "utu") then
      res = { tier = t, kind = k, mask = tonumber(m), is_auto = false, is_preview = false, is_bp = false, is_down_shift = false }
    end
  end

  PARSE_ENTITY_CACHE[name] = res or false
  return res
end

-- Parse item names placed in cursor:
--   "cfh-<tier>-<gtu|utu>" -> { tier, kind, user_item = name }
--   "cfh-<tier>-<gtu|utu>-m<mask>-cursor" -> { tier, kind, mask, user_item = ... }
---@param name? string
---@return CFH.ParsedItem?
function M.parse_item_name(name)
  if type(name) ~= "string" then return nil end
  local tier, kind = name:match("^cfh%-([a-z0-9]+)%-(gtu)$")
  if not tier then
    tier, kind = name:match("^cfh%-([a-z0-9]+)%-(utu)$")
  end
  if tier and M.TIER_MAP[tier] then
    return {
      tier = tier,
      kind = kind,
      is_auto = true,
      mask = nil,
      user_item = M.user_item_name(tier, kind),
    }
  end

  local t, k, m = name:match("^cfh%-([a-z0-9]+)%-(g?u?tu)%-m(%d+)%-cursor$")
  if t and M.TIER_MAP[t] and (k == "gtu" or k == "utu") then
    return {
      tier = t,
      kind = k,
      is_auto = false,
      mask = tonumber(m),
      user_item = M.user_item_name(t, k),
    }
  end

  return nil
end

---@param name? string
---@return boolean
function M.is_transient_entity(name)
  if type(name) ~= "string" then return false end
  if name:match("^cfh%-guide%-") then return true end
  if name:match("%-preview$") then return true end
  return false
end

---@type CFH.PumpConfig[]
M.PUMPS = pack_config.pumps
---@type table<string, CFH.PumpConfig>
M.PUMP_MAP = {}
for _, p in ipairs(M.PUMPS) do
  M.PUMP_MAP[p.name] = p
end

---@type CFH.ValveConfig[]
M.VALVES = pack_config.valves
---@type table<string, CFH.ValveConfig>
M.VALVE_MAP = {}
for _, vcfg in ipairs(M.VALVES) do
  M.VALVE_MAP[vcfg.name] = vcfg
end
---@type CFH.ValveConfig?
M.VALVE = M.VALVES[1]
---@type boolean
M.HAS_UG_VALVE = (#M.VALVES > 0)
---@type string
M.VALVE_NAME = (M.VALVES[1] and M.VALVES[1].name) or "cfh-ug-one-way-valve"
---@type integer
M.VALVE_DISTANCE = (M.VALVES[1] and M.VALVES[1].distance) or 0

---@param base_name string
---@param in_cat? string
---@param out_cat? string
---@param is_cv? boolean
---@return string
function M.flow_control_variant_name(base_name, in_cat, out_cat, is_cv)
  local spec = M.PUMP_MAP[base_name] or M.VALVE_MAP[base_name] or nil
  local home_cat = M.flow_control_home_category(spec)
  if not (M.ISOLATE_PIPE_TIERS and M.flow_control_is_cross_tier(spec) and #M.CROSS_TIER_CATEGORIES > 1) then
    return is_cv and (base_name .. "-cv") or base_name
  end
  local ic = (in_cat and M.CATEGORY_TO_INDEX[in_cat]) and in_cat or home_cat
  local oc = (out_cat and M.CATEGORY_TO_INDEX[out_cat]) and out_cat or home_cat
  if ic == home_cat and oc == home_cat then
    return is_cv and (base_name .. "-cv") or base_name
  end
  return base_name .. "-c" .. tostring(M.CATEGORY_TO_INDEX[ic]) .. "-" .. tostring(M.CATEGORY_TO_INDEX[oc]) .. (is_cv and "-cv" or "")
end

---@param spec CFH.PumpConfig | CFH.ValveConfig
---@return CFH.FlowControlVariant[]
function M.flow_control_variants(spec)
  local home_cat = M.flow_control_home_category(spec)
  if not (M.ISOLATE_PIPE_TIERS and M.flow_control_is_cross_tier(spec) and #M.CROSS_TIER_CATEGORIES > 1) then
    return {
      {
        name = spec.name,
        cv_name = spec.name .. "-cv",
        gauge_base = spec.gauge_base,
        in_cat = home_cat,
        out_cat = home_cat,
        is_canonical = true,
      },
    }
  end
  local out = {}
  for in_idx, in_cat in ipairs(M.CROSS_TIER_CATEGORIES) do
    for out_idx, out_cat in ipairs(M.CROSS_TIER_CATEGORIES) do
      local is_canon = (in_cat == home_cat and out_cat == home_cat)
      local sfx = is_canon and "" or ("-c" .. tostring(in_idx) .. "-" .. tostring(out_idx))
      table.insert(out, {
        name = spec.name .. sfx,
        cv_name = spec.name .. sfx .. "-cv",
        gauge_base = spec.gauge_base and (spec.gauge_base .. sfx) or nil,
        in_cat = in_cat,
        out_cat = out_cat,
        is_canonical = is_canon,
      })
    end
  end
  return out
end

---@type table<string, CFH.FlowControlSpec>
M.PUMP_NAMES = {}
---@type table<string, string>
M.PUMP_TO_CV = {}
---@type table<string, string>
M.CV_TO_PUMP = {}
---@type table<string, string?>
M.CV_PUMP_GAUGE_BASE = {}
---@type table<string, CFH.FlowControlSpec>
M.VALVE_NAMES = {}
---@type table<string, CFH.FlowControlItemSpec>
M.FLOW_CONTROL_ITEMS = {}
---@type table<string, CFH.FlowControlSpec>
M.FLOW_CONTROL_SPEC = {}
---@type table<string, string>
M.FLOW_CONTROL_BASE = {}

for _, p in ipairs(M.PUMPS) do
  local cross_tier = M.flow_control_is_cross_tier(p)
  for _, v in ipairs(M.flow_control_variants(p)) do
    local p_entry = {
      id = p.id,
      base_name = p.name,
      kind = "pump",
      distance = p.distance,
      tier = p.tier_id,
      gauge_base = v.gauge_base,
      in_cat = v.in_cat,
      out_cat = v.out_cat,
      cross_tier = cross_tier,
      is_canonical = v.is_canonical,
      is_cv = false,
    }
    local cv_entry = {
      id = p.id,
      base_name = p.name,
      kind = "pump",
      distance = p.distance,
      tier = p.tier_id,
      gauge_base = v.gauge_base,
      in_cat = v.in_cat,
      out_cat = v.out_cat,
      cross_tier = cross_tier,
      is_canonical = v.is_canonical,
      is_cv = true,
    }
    M.PUMP_NAMES[v.name] = p_entry
    M.PUMP_NAMES[v.cv_name] = cv_entry
    M.PUMP_TO_CV[v.name] = v.cv_name
    M.CV_TO_PUMP[v.cv_name] = v.name
    M.CV_PUMP_GAUGE_BASE[v.cv_name] = v.gauge_base
    M.FLOW_CONTROL_SPEC[v.name] = p_entry
    M.FLOW_CONTROL_SPEC[v.cv_name] = cv_entry
    M.FLOW_CONTROL_BASE[v.name] = p.name
    M.FLOW_CONTROL_BASE[v.cv_name] = p.name
  end
  M.FLOW_CONTROL_ITEMS[p.name] = {
    auto = p.name .. "-auto",
    real = p.name,
    kind = "pump",
    distance = p.distance,
    tier = p.tier_id,
    cross_tier = cross_tier,
  }
end

for _, vcfg in ipairs(M.VALVES) do
  local cross_tier = M.flow_control_is_cross_tier(vcfg)
  for _, v in ipairs(M.flow_control_variants(vcfg)) do
    local v_entry = {
      id = vcfg.id,
      base_name = vcfg.name,
      kind = "valve",
      distance = vcfg.distance,
      tier = vcfg.tier_id,
      in_cat = v.in_cat,
      out_cat = v.out_cat,
      cross_tier = cross_tier,
      is_canonical = v.is_canonical,
      is_cv = false,
    }
    M.VALVE_NAMES[v.name] = v_entry
    M.FLOW_CONTROL_SPEC[v.name] = v_entry
    M.FLOW_CONTROL_BASE[v.name] = vcfg.name
  end
  M.FLOW_CONTROL_ITEMS[vcfg.name] = {
    auto = vcfg.name .. "-auto",
    real = vcfg.name,
    kind = "valve",
    distance = vcfg.distance,
    tier = vcfg.tier_id,
    cross_tier = cross_tier,
  }
end

---@type table<string, CFH.FlowControlItemSpec>
M.FLOW_CONTROL_AUTO_TO_REAL = {}
for _, spec in pairs(M.FLOW_CONTROL_ITEMS) do
  M.FLOW_CONTROL_AUTO_TO_REAL[spec.auto] = spec
end

---@param name? string
---@return string?
function M.flow_control_base_name(name)
  return name and M.FLOW_CONTROL_BASE[name] or nil
end

---@param name? string
---@return boolean
function M.is_flow_control_entity(name)
  if not name then return false end
  return M.FLOW_CONTROL_SPEC[name] ~= nil
end

M.PTG_AUTO_PREFIX = "cfh-ptg-auto-"

---@param ptg_name string
---@return string
function M.ptg_auto_name(ptg_name)
  return M.PTG_AUTO_PREFIX .. ptg_name
end

---@param name? string
---@return string?
function M.ptg_real_name(name)
  if type(name) ~= "string" then return nil end
  local plen = #M.PTG_AUTO_PREFIX
  if name:sub(1, plen) == M.PTG_AUTO_PREFIX then
    return name:sub(plen + 1)
  end
  return nil
end

return M
