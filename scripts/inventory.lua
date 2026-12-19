-- Quality-aware inventory accounting, cursor restoration, and cost budgeting
-- for Compact Fluid Handling.

local shared = require("shared")

local M = {}

---@param q CFH.QualityInput
---@return string
function M.normalize_quality(q)
  if type(q) == "string" then
    return (q ~= "") and q or "normal"
  end
  if type(q) == "userdata" then
    ---@cast q LuaQualityPrototype
    if q.valid and type(q.name) == "string" and q.name ~= "" then
      return q.name
    end
    return "normal"
  end
  if type(q) == "table" then
    local name = q.name
    if type(name) == "string" and name ~= "" then
      return name
    end
  end
  return "normal"
end

---@param entity LuaEntity?
---@return string
function M.entity_quality(entity)
  if not (entity and entity.valid) then return "normal" end
  return M.normalize_quality(entity.quality)
end

---@param player LuaPlayer?
---@return string
function M.cursor_quality(player)
  if not (player and player.valid) then return "normal" end
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read then
    return M.normalize_quality(cs.quality)
  end
  local cg = player.cursor_ghost
  if type(cg) == "table" or type(cg) == "userdata" then
    return M.normalize_quality(cg.quality)
  end
  return "normal"
end

---@param item_name string
---@param quality? CFH.QualityInput
---@return string
function M.make_item_key(item_name, quality)
  return tostring(item_name) .. "\0" .. M.normalize_quality(quality)
end

---@param key string
---@return string?, string
function M.parse_item_key(key)
  if type(key) ~= "string" then return nil, "normal" end
  local sep = key:find("\0", 1, true)
  if not sep then
    return key, "normal"
  end
  return key:sub(1, sep - 1), M.normalize_quality(key:sub(sep + 1))
end

---@param player LuaPlayer?
---@return boolean
function M.player_has_free_build(player)
  if not (player and player.valid) then return true end
  if player.cheat_mode then return true end
  if player.controller_type == defines.controllers.editor then return true end
  return false
end

---@param player LuaPlayer?
---@param item_name? string
---@param quality? CFH.QualityInput
---@return integer
function M.count_player_item(player, item_name, quality)
  if not (player and player.valid and item_name) then return 0 end
  local q = M.normalize_quality(quality)
  local total = 0
  local inv = player.get_main_inventory()
  if inv and inv.valid then
    total = total + inv.get_item_count({ name = item_name, quality = q })
  end
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read and cs.name == item_name and M.normalize_quality(cs.quality) == q then
    total = total + cs.count
  end
  return total
end

---@param player LuaPlayer?
---@param item_name? string
---@param delta integer
---@param quality? CFH.QualityInput
---@return integer, boolean
function M.adjust_player_item(player, item_name, delta, quality)
  if not (player and player.valid and item_name) or delta == 0 then
    return math.abs(delta or 0), true
  end
  if M.player_has_free_build(player) then
    return math.abs(delta), true
  end

  local q = M.normalize_quality(quality)
  if delta > 0 then
    local inserted = player.insert({ name = item_name, count = delta, quality = q })
    local rem = delta - inserted
    if rem > 0 and player.surface and player.surface.valid then
      player.surface.spill_item_stack({
        position = player.position,
        stack = { name = item_name, count = rem, quality = q },
        enable_looted = true,
        force = player.force,
        allow_belts = false,
      })
    end
    return delta, true
  end

  local need = -delta
  local removed = player.remove_item({ name = item_name, count = need, quality = q })
  local rem = need - removed
  if rem > 0 then
    local cs = player.cursor_stack
    if cs and cs.valid and cs.valid_for_read and cs.name == item_name and M.normalize_quality(cs.quality) == q then
      local take = math.min(rem, cs.count)
      if cs.count > take then
        cs.count = cs.count - take
      else
        cs.clear()
      end
      removed = removed + take
    end
  end
  return removed, (removed >= need)
end

---@param deltas table<string, integer>
---@param item_name? string
---@param delta integer
---@param quality? CFH.QualityInput
function M.add_delta(deltas, item_name, delta, quality)
  if not item_name or delta == 0 then return end
  local key = M.make_item_key(item_name, quality)
  local next_val = (deltas[key] or 0) + delta
  if next_val == 0 then
    deltas[key] = nil
  else
    deltas[key] = next_val
  end
end

-- Check whether player can pay all negative deltas (costs).
-- deltas map: item_key -> signed delta (negative = consume, positive = refund).
---@param player LuaPlayer?
---@param deltas table<string, integer>
---@return boolean, string?, integer?, integer?, string?
function M.can_afford_deltas(player, deltas)
  if M.player_has_free_build(player) then return true end
  for key, delta in pairs(deltas) do
    if delta < 0 then
      local item_name, qual = M.parse_item_key(key)
      local need = -delta
      local have = M.count_player_item(player, item_name, qual)
      if have < need then
        return false, item_name, need, have, qual
      end
    end
  end
  return true
end

---@param player LuaPlayer?
---@param deltas table<string, integer>
---@return boolean
function M.apply_cost_deltas(player, deltas)
  if M.player_has_free_build(player) then return true end
  -- Refunds first, then removals (so inventory slots free up first if needed)
  for key, delta in pairs(deltas) do
    if delta > 0 then
      local item_name, qual = M.parse_item_key(key)
      M.adjust_player_item(player, item_name, delta, qual)
    end
  end
  local all_ok = true
  for key, delta in pairs(deltas) do
    if delta < 0 then
      local item_name, qual = M.parse_item_key(key)
      local _, ok = M.adjust_player_item(player, item_name, delta, qual)
      if not ok then
        all_ok = false
      end
    end
  end
  return all_ok
end

---@param player LuaPlayer?
---@param pos? MapPosition
---@param missing_item? string
---@param need? integer
---@param have? integer
function M.notify_insufficient(player, pos, missing_item, need, have)
  if not (player and player.valid) then return end
  local target_pos = pos or player.position
  local item_proto = missing_item and prototypes.item[missing_item] or nil
  local item_label = (item_proto and item_proto.localised_name) or { "item-name." .. tostring(missing_item) }
  player.create_local_flying_text({
    text = { "cfh.not-enough-items", item_label, tostring(need), tostring(have) },
    position = { target_pos.x, target_pos.y - 0.6 },
    color = { r = 1, g = 0.35, b = 0.3 },
  })
end

--- Losslessly return any real item stack in cursor to inventory (or spill on ground).
--- Hidden `*-cursor` items are transient proxies and are cleared directly.
---@param player LuaPlayer?
---@return boolean
function M.safe_return_cursor_to_inventory(player)
  if not (player and player.valid) then return true end
  local cs = player.cursor_stack
  if not (cs and cs.valid and cs.valid_for_read) then return true end

  local pi = shared.parse_item_name(cs.name)
  if pi and not pi.is_auto then
    cs.clear()
    return true
  end

  if player.clear_cursor and player.clear_cursor() and not cs.valid_for_read then
    return true
  end

  local inv = player.get_main_inventory()
  if inv and inv.valid and cs.valid_for_read then
    local ins = inv.insert(cs)
    if ins >= cs.count then
      cs.clear()
      return true
    elseif ins > 0 then
      cs.count = cs.count - ins
    end
  end

  if player.surface and player.surface.valid and cs.valid_for_read then
    player.surface.spill_item_stack({
      position = player.position,
      stack = cs,
      enable_looted = true,
      force = player.force,
      allow_belts = false,
    })
    cs.clear()
    return true
  end

  return not cs.valid_for_read
end

--- Swap a hidden `*-cursor` proxy back into the player's real `user_item` stack without losing items.
---@param player LuaPlayer?
---@param cinfo? CFH.CursorInfo
---@param quality? CFH.QualityInput
function M.restore_cursor_to_user_item(player, cinfo, quality)
  if not (player and player.valid and cinfo) or cinfo.is_auto then return end
  local q = M.normalize_quality(quality or cinfo.quality)
  local cs = player.cursor_stack
  if cs and cs.valid and cs.valid_for_read then
    local pi = shared.parse_item_name(cs.name)
    if pi and not pi.is_auto then
      cs.clear()
    else
      return
    end
  end

  if player.cursor_ghost then
    player.cursor_ghost = { name = cinfo.user_item, quality = q }
    return
  end

  if cs and cs.valid and not cs.valid_for_read then
    local inv = player.get_main_inventory()
    local st = inv and inv.valid and inv.find_item_stack({ name = cinfo.user_item, quality = q }) or nil
    if st and st.valid and st.valid_for_read then
      cs.swap_stack(st)
    else
      player.cursor_ghost = { name = cinfo.user_item, quality = q }
    end
  end
end

return M
