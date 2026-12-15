-- Shared constants, bitmask utilities, tier definitions, and naming helpers
-- Strictly Lua 5.2 (Factorio runtime): use bit32.* and math.floor only.

local M = {}

local D = defines.direction

M.MOD_PREFIX = "cfh-"

local is_nullius = false
if mods and mods["nullius"] then
  is_nullius = true
elseif script and script.active_mods and script.active_mods["nullius"] then
  is_nullius = true
end
M.IS_NULLIUS = is_nullius

local isolate_tiers = false
if settings and settings.startup and settings.startup["cfh-isolate-pipe-tiers"] then
  isolate_tiers = (settings.startup["cfh-isolate-pipe-tiers"].value == true)
end
M.ISOLATE_PIPE_TIERS = isolate_tiers

-- Canonical entity direction for each underground mask (0..15).
-- Every underground entity defaults to North (direction = 0) when built/replaced
-- except when canonical alignment maps a single-bit or 2-bit mask to a specific dir.
-- Here we mirror the compact-fluid-spike mapping for smooth player rotation (R)
-- and blueprint compatibility.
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
M.DIR_TO_BIT = {
  [D.north] = 1,
  [D.east]  = 2,
  [D.south] = 4,
  [D.west]  = 8,
}

M.BIT_TO_DIR = {
  [1] = D.north,
  [2] = D.east,
  [4] = D.south,
  [8] = D.west,
}

M.DIR_ORDER = { D.north, D.east, D.south, D.west }

M.DIR_ORDER_INDEX = {
  [D.north] = 1,
  [D.east]  = 2,
  [D.south] = 3,
  [D.west]  = 4,
}

M.DIR_VECTOR = {
  [D.north] = { x = 0,  y = -1 },
  [D.east]  = { x = 1,  y = 0  },
  [D.south] = { x = 0,  y = 1  },
  [D.west]  = { x = -1, y = 0  },
}

function M.opposite_dir(dir)
  if dir == D.north then return D.south end
  if dir == D.east  then return D.west  end
  if dir == D.south then return D.north end
  if dir == D.west  then return D.east  end
  return D.north
end

function M.dir_to_bit(dir)
  return M.DIR_TO_BIT[dir] or 1
end

function M.has_bit(mask, bit_val)
  return bit32.band(mask, bit_val) ~= 0
end

function M.set_bit(mask, bit_val)
  return bit32.bor(mask, bit_val)
end

function M.clear_bit(mask, bit_val)
  return bit32.band(mask, bit32.bnot(bit_val))
end

function M.toggle_bit(mask, bit_val)
  return bit32.bxor(mask, bit_val)
end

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

function M.dir_to_quarter_steps(dir)
  if dir == D.north then return 0 end
  if dir == D.east  then return 1 end
  if dir == D.south then return 2 end
  if dir == D.west  then return 3 end
  return 0
end

M.LOCAL_TO_WORLD = {}
for lm = 0, 15 do
  M.LOCAL_TO_WORLD[lm] = {
    [D.north] = M.rotate_mask_cw(lm, 0),
    [D.east]  = M.rotate_mask_cw(lm, 1),
    [D.south] = M.rotate_mask_cw(lm, 2),
    [D.west]  = M.rotate_mask_cw(lm, 3),
  }
end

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

function M.world_to_local(world_mask, entity_dir)
  return M.rotate_mask_cw(world_mask, -M.dir_to_quarter_steps(entity_dir))
end

function M.flip_mask_h(mask)
  -- Swap E (2) and W (8), preserve N (1) and S (4)
  local res = bit32.band(mask, 5)
  if bit32.band(mask, 2) ~= 0 then res = bit32.bor(res, 8) end
  if bit32.band(mask, 8) ~= 0 then res = bit32.bor(res, 2) end
  return res
end

function M.flip_mask_v(mask)
  -- Swap N (1) and S (4), preserve E (2) and W (8)
  local res = bit32.band(mask, 10)
  if bit32.band(mask, 1) ~= 0 then res = bit32.bor(res, 4) end
  if bit32.band(mask, 4) ~= 0 then res = bit32.bor(res, 1) end
  return res
end

function M.flip_dir_h(dir)
  if dir == D.east then return D.west end
  if dir == D.west then return D.east end
  return dir
end

function M.flip_dir_v(dir)
  if dir == D.north then return D.south end
  if dir == D.south then return D.north end
  return dir
end

-- Chiral GTU local masks (where E and W ports differ, so normal+UG pipe-to-ground has no reflection symmetry)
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

function M.is_chiral_gtu_mask(mask)
  return M.CHIRAL_GTU_MASKS[mask] == true
end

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
function M.item_cost(_kind, mask)
  local k = M.mask_popcount(mask or 0)
  return math.max(1, k - 1)
end

-- Active tiers: Vanilla (t1, t2) vs Nullius (n1, n2, n3)
if is_nullius then
  M.TIERS = {
    {
      id = "n1",
      source_pipe = "nullius-underground-pipe-2",
      regular_pipe_item = "nullius-pipe-2",
      connection_category = "cfh-tier-n1",
      owns_source_pipes = true,
      gtu_distance = 18,
      utu_distance = 18,
      max_health = 200,
      volume = 400,
      plate_tint = { r = 0.78, g = 0.56, b = 0.44, a = 1 },
      trim_tint  = { r = 0.96, g = 0.44, b = 0.20, a = 1 },
      arrow_tint = { r = 1.00, g = 0.78, b = 0.30, a = 1 },
      order = "nullius-df",
      item_order = "nullius-e",
      tech_name = "nullius-compact-fluid-handling-1",
      unlock_tech = "nullius-checkpoint-freshwater",
    },
    {
      id = "n2",
      source_pipe = "nullius-underground-pipe-3",
      regular_pipe_item = "nullius-pipe-3",
      connection_category = "cfh-tier-n2",
      owns_source_pipes = true,
      gtu_distance = 24,
      utu_distance = 24,
      max_health = 250,
      volume = 400,
      plate_tint = { r = 0.44, g = 0.64, b = 0.88, a = 1 },
      trim_tint  = { r = 0.22, g = 0.86, b = 0.98, a = 1 },
      arrow_tint = { r = 0.65, g = 0.97, b = 1.00, a = 1 },
      order = "nullius-ek",
      item_order = "nullius-g",
      tech_name = "nullius-compact-fluid-handling-2",
      unlock_tech = "nullius-checkpoint-large-tank",
    },
    {
      id = "n3",
      source_pipe = "nullius-underground-pipe-4",
      regular_pipe_item = "nullius-pipe-4",
      connection_category = "cfh-tier-n3",
      owns_source_pipes = true,
      gtu_distance = 30,
      utu_distance = 30,
      max_health = 300,
      volume = 400,
      plate_tint = { r = 0.92, g = 0.88, b = 0.72, a = 1 },
      trim_tint  = { r = 1.00, g = 0.82, b = 0.24, a = 1 },
      arrow_tint = { r = 1.00, g = 0.96, b = 0.68, a = 1 },
      order = "nullius-fi",
      item_order = "nullius-i",
      tech_name = "nullius-compact-fluid-handling-3",
      unlock_tech = "nullius-chemical-engineering-3",
    },
  }
else
  M.TIERS = {
    {
      id = "t1",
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
      tech_name = "cfh-fluid-handling-1",
    },
    {
      id = "t2",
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
      order = "b",
      item_order = "a[pipe]-d[cfh-t2]",
      tech_name = "cfh-fluid-handling-2",
    },
  }
end

M.TIER_MAP = {}
for _, t in ipairs(M.TIERS) do
  M.TIER_MAP[t.id] = t
end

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

function M.tier_max_reach(tier_id)
  local t = tier_id and M.TIER_MAP[tier_id]
  if t then
    return math.max(t.gtu_distance, t.utu_distance)
  end
  return M.MAX_CFH_REACH
end

M.DEFAULT_GTU_LOCAL_MASK = 0 -- 0 underground ports (conservative default; surface port only)
M.DEFAULT_UTU_LOCAL_MASK = 0 -- 0 underground ports (conservative default)

function M.user_item_name(tier_id, kind)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind
end

function M.auto_name(tier_id, kind)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-auto"
end

function M.entity_name(tier_id, kind, mask)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-m" .. tostring(mask)
end

function M.preview_name(tier_id, kind, mask)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-m" .. tostring(mask) .. "-preview"
end

function M.bp_entity_name(tier_id, mask)
  return M.MOD_PREFIX .. tier_id .. "-gtu-m" .. tostring(mask) .. "-bp"
end

function M.cursor_item_name(tier_id, kind, mask)
  return M.MOD_PREFIX .. tier_id .. "-" .. kind .. "-m" .. tostring(mask) .. "-cursor"
end

function M.guide_ray_name(tier_id, dist)
  local d = math.max(1, math.floor(dist or 1))
  if M.ISOLATE_PIPE_TIERS and tier_id and M.TIER_MAP[tier_id] then
    d = math.min(d, M.tier_max_reach(tier_id))
    return M.MOD_PREFIX .. "guide-" .. tier_id .. "-d" .. tostring(d)
  end
  d = math.min(d, M.MAX_CFH_REACH)
  return M.MOD_PREFIX .. "guide-d" .. tostring(d)
end

function M.tier_connection_category(tier_id)
  if not M.ISOLATE_PIPE_TIERS then
    return "default"
  end
  local t = M.TIER_MAP[tier_id]
  return (t and t.connection_category) or "default"
end

function M.tier_guide_category(tier_id)
  if not M.ISOLATE_PIPE_TIERS then
    return "cfh-guide"
  end
  if tier_id and M.TIER_MAP[tier_id] then
    return "cfh-guide-" .. tier_id
  end
  return M.IS_NULLIUS and "cfh-guide-base" or "cfh-guide-t1"
end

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

local PARSE_ENTITY_CACHE = {}

-- Parse connector entity names:
--   "cfh-<tier>-<gtu|utu>-auto" -> { tier, kind, is_auto = true }
--   "cfh-<tier>-<gtu|utu>-m<mask>" -> { tier, kind, mask, is_auto = false }
--   "cfh-<tier>-<gtu|utu>-m<mask>-preview" -> { tier, kind, mask, is_preview = true }
--   "cfh-<tier>-gtu-m<mask>-bp" -> { tier, kind = "gtu", mask, is_bp = true }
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
    local t, k, m = name:match("^cfh%-([a-z0-9]+)%-(g?u?tu)%-m(%d+)$")
    if t and M.TIER_MAP[t] and (k == "gtu" or k == "utu") then
      res = { tier = t, kind = k, mask = tonumber(m), is_auto = false, is_preview = false, is_bp = false }
    end
  end

  PARSE_ENTITY_CACHE[name] = res or false
  return res
end

-- Parse item names placed in cursor:
--   "cfh-<tier>-<gtu|utu>" -> { tier, kind, user_item = name }
--   "cfh-<tier>-<gtu|utu>-m<mask>-cursor" -> { tier, kind, mask, user_item = ... }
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

function M.is_transient_entity(name)
  if type(name) ~= "string" then return false end
  if name:match("^cfh%-guide%-") then return true end
  if name:match("%-preview$") then return true end
  return false
end

local pump_valve_tier = is_nullius and "n1" or "t1"
local pump1_dist = M.tier_distance(pump_valve_tier, "utu")
local pump2_dist = M.tier_distance("n3", "utu")

M.PUMP_NAMES = {
  ["cfh-ug-small-pump-1"]    = { distance = pump1_dist, tier = pump_valve_tier },
  ["cfh-ug-small-pump-1-cv"] = { distance = pump1_dist, tier = pump_valve_tier },
  ["cfh-ug-small-pump-2"]    = { distance = pump2_dist, tier = "n3" },
  ["cfh-ug-small-pump-2-cv"] = { distance = pump2_dist, tier = "n3" },
}

M.PUMP_TO_CV = {
  ["cfh-ug-small-pump-1"] = "cfh-ug-small-pump-1-cv",
  ["cfh-ug-small-pump-2"] = "cfh-ug-small-pump-2-cv",
}

M.CV_TO_PUMP = {
  ["cfh-ug-small-pump-1-cv"] = "cfh-ug-small-pump-1",
  ["cfh-ug-small-pump-2-cv"] = "cfh-ug-small-pump-2",
}

M.HAS_UG_VALVE = not is_nullius
M.VALVE_NAME = "cfh-ug-one-way-valve"
M.VALVE_DISTANCE = pump1_dist

M.FLOW_CONTROL_ITEMS = {
  ["cfh-ug-small-pump-1"] = {
    auto = "cfh-ug-small-pump-1-auto",
    real = "cfh-ug-small-pump-1",
    kind = "pump",
    distance = pump1_dist,
    tier = pump_valve_tier,
  },
}
if M.HAS_UG_VALVE then
  M.FLOW_CONTROL_ITEMS[M.VALVE_NAME] = {
    auto = M.VALVE_NAME .. "-auto",
    real = M.VALVE_NAME,
    kind = "valve",
    distance = M.VALVE_DISTANCE,
    tier = pump_valve_tier,
  }
end
if is_nullius then
  M.FLOW_CONTROL_ITEMS["cfh-ug-small-pump-2"] = {
    auto = "cfh-ug-small-pump-2-auto",
    real = "cfh-ug-small-pump-2",
    kind = "pump",
    distance = pump2_dist,
    tier = "n3",
  }
end

M.FLOW_CONTROL_AUTO_TO_REAL = {}
for _, spec in pairs(M.FLOW_CONTROL_ITEMS) do
  M.FLOW_CONTROL_AUTO_TO_REAL[spec.auto] = spec
end

function M.is_flow_control_entity(name)
  if not name then return false end
  return M.PUMP_NAMES[name] ~= nil or (M.HAS_UG_VALVE and name == M.VALVE_NAME)
end

return M
