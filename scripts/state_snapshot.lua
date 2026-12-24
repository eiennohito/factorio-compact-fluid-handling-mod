-- Shared fluid, circuit wire, control behavior, and undo-stack snapshot helpers.
-- Leaf runtime module (no dependency on scripts.core).

local util = require("util")

local M = {}

---@param p LuaPlayer | table | string | integer | nil
---@return LuaPlayer?
local function as_real_player(p)
  if type(p) == "userdata" then
    ---@cast p LuaPlayer
    if p.valid then
      return p
    end
  end
  return nil
end

---@param entity LuaEntity?
---@return CFH.FluidSnapshotEntry[]?
function M.snapshot_entity_fluids(entity)
  if not (entity and entity.valid and entity.type ~= "entity-ghost") then return nil end
  local cnt = entity.fluids_count or 0
  if cnt <= 0 then return nil end
  local snap = nil
  for i = 1, cnt do
    local f = entity.get_fluid(i)
    if f and f.name and f.amount and f.amount > 0 then
      ---@type CFH.FluidSnapshotEntry
      local entry = {
        index = i,
        name = f.name,
        amount = f.amount,
        temperature = f.temperature,
      }
      if entity.has_fluid_segment(i) then
        local seg_id = entity.get_fluid_segment_id(i)
        local seg_f = entity.get_fluid_segment_fluid(i)
        if seg_id and seg_f and seg_f.name == f.name and seg_f.amount and seg_f.amount > 0 then
          entry.seg_before_amount = seg_f.amount
          local nbrs = entity.get_fluid_box_neighbours(i)
          if nbrs then
            local peers = {}
            for _, nb in ipairs(nbrs) do
              local ne = nb.entity
              local nidx = nb.index
              if ne and ne.valid and nidx and ne ~= entity and ne.has_fluid_segment(nidx) then
                if ne.get_fluid_segment_id(nidx) == seg_id then
                  peers[#peers + 1] = { entity = ne, index = nidx }
                end
              end
            end
            if #peers > 0 then
              entry.peers = peers
            end
          end
        end
      end
      snap = snap or {}
      snap[#snap + 1] = entry
    end
  end
  return snap
end

---@param created LuaEntity?
---@param snap CFH.FluidSnapshotEntry[]?
function M.restore_entity_fluids(created, snap)
  if not (created and created.valid and created.type ~= "entity-ghost" and snap) then return end
  local created_cnt = created.fluids_count or 0
  for _, entry in ipairs(snap) do
    local lost = 0
    local target_idx = (entry.index <= created_cnt) and entry.index or nil
    if entry.seg_before_amount and entry.peers then
      local total_after = 0
      local counted_segs = {}
      for _, peer in ipairs(entry.peers) do
        local pe = peer.entity
        local pidx = peer.index
        if pe and pe.valid then
          if pe.has_fluid_segment(pidx) then
            local p_seg_id = pe.get_fluid_segment_id(pidx)
            if p_seg_id and not counted_segs[p_seg_id] then
              counted_segs[p_seg_id] = true
              local psf = pe.get_fluid_segment_fluid(pidx)
              if psf and psf.name == entry.name and psf.amount then
                total_after = total_after + psf.amount
              end
            end
          else
            local pf = pe.get_fluid(pidx)
            if pf and pf.name == entry.name and pf.amount then
              total_after = total_after + pf.amount
            end
          end
        end
      end
      if target_idx then
        if created.has_fluid_segment(target_idx) then
          local c_seg_id = created.get_fluid_segment_id(target_idx)
          if c_seg_id and not counted_segs[c_seg_id] then
            counted_segs[c_seg_id] = true
            local csf = created.get_fluid_segment_fluid(target_idx)
            if csf and csf.name == entry.name and csf.amount then
              total_after = total_after + csf.amount
            end
          end
        else
          local cf = created.get_fluid(target_idx)
          if cf and cf.name == entry.name and cf.amount then
            total_after = total_after + cf.amount
          end
        end
      end
      lost = entry.seg_before_amount - total_after
    else
      local cur_amt = 0
      if target_idx then
        local cf = created.get_fluid(target_idx)
        if cf and cf.name == entry.name and cf.amount then
          cur_amt = cf.amount
        end
      end
      lost = entry.amount - cur_amt
    end

    if lost > 1e-6 then
      ---@type Fluid
      local fluid = {
        name = entry.name,
        amount = lost,
        temperature = entry.temperature,
      }
      local added = 0
      if target_idx then
        added = created.add_fluid(target_idx, fluid) or 0
      end
      if added <= 0 then
        created.insert_fluid(fluid)
      end
    end
  end
end

---@param entity LuaEntity?
---@return CFH.WireAndCBSnapshot?
function M.snapshot_entity_wires_and_cb(entity)
  if not (entity and entity.valid and entity.type ~= "entity-ghost") then return nil end
  local wires = nil
  local wire_conns = entity.get_wire_connectors(false)
  if wire_conns then
    for cid, conn in pairs(wire_conns) do
      if conn and conn.valid then
        for _, wc in ipairs(conn.connections or {}) do
          local tgt = wc.target
          local owner = tgt and tgt.valid and tgt.owner
          if owner and owner.valid and owner ~= entity then
            wires = wires or {}
            wires[#wires + 1] = {
              cid = cid,
              target_entity = owner,
              target_cid = tgt.wire_connector_id,
              origin = wc.origin,
            }
          end
        end
      end
    end
  end

  local cb_snap = nil
  local cb = entity.get_control_behavior()
  if cb and cb.valid and cb.type == defines.control_behavior.type.single_fluid_box then
    ---@cast cb LuaSingleFluidBoxControlBehavior
    cb_snap = {
      circuit_exclusive_mode_of_operation = cb.circuit_exclusive_mode_of_operation,
      read_temperature = cb.read_temperature,
      temperature_signal = cb.temperature_signal and util.table.deepcopy(cb.temperature_signal) or nil,
    }
  end

  if not wires and not cb_snap then return nil end
  return {
    wires = wires,
    cb = cb_snap,
  }
end

---@param created LuaEntity?
---@param snap CFH.WireAndCBSnapshot?
function M.restore_entity_wires_and_cb(created, snap)
  if not (created and created.valid and created.type ~= "entity-ghost" and snap) then return end
  if snap.cb then
    local ncb = created.get_or_create_control_behavior()
    if ncb and ncb.valid and ncb.type == defines.control_behavior.type.single_fluid_box then
      ---@cast ncb LuaSingleFluidBoxControlBehavior
      if snap.cb.circuit_exclusive_mode_of_operation ~= nil then
        ncb.circuit_exclusive_mode_of_operation = snap.cb.circuit_exclusive_mode_of_operation
      end
      if snap.cb.read_temperature ~= nil then
        ncb.read_temperature = snap.cb.read_temperature
      end
      if snap.cb.temperature_signal ~= nil then
        ncb.temperature_signal = util.table.deepcopy(snap.cb.temperature_signal)
      end
    end
  end
  if snap.wires then
    for _, w in ipairs(snap.wires) do
      if w.target_entity and w.target_entity.valid and w.target_entity ~= created then
        local dst_conn = created.get_wire_connector(w.cid, true)
        local tgt_conn = w.target_entity.get_wire_connector(w.target_cid, false)
        if dst_conn and dst_conn.valid and tgt_conn and tgt_conn.valid then
          pcall(dst_conn.connect_to, tgt_conn, false, w.origin or defines.wire_origin.player)
        end
      end
    end
  end
end

---@param player LuaPlayer?
---@param surface LuaSurface?
---@param orig_name string?
---@param pos MapPosition
---@return LuaUndoRedoStack?, integer?, integer?
function M.find_stale_undo_action(player, surface, orig_name, pos)
  local real_player = as_real_player(player)
  local undo_stack = real_player and real_player.undo_redo_stack or nil
  if not (undo_stack and undo_stack.valid and surface and surface.valid) then
    return undo_stack, nil, nil
  end
  if undo_stack.get_undo_item_count() < 1 then
    return undo_stack, nil, nil
  end
  local actions = undo_stack.get_undo_item(1)
  if not actions then
    return undo_stack, nil, nil
  end
  local px = pos.x or pos[1]
  local py = pos.y or pos[2]
  for i = #actions, 1, -1 do
    local a = actions[i]
    if a and a.type == "built-entity"
      and (a.surface_index == nil or a.surface_index == surface.index)
      and (a.target == nil or (a.target.name == orig_name
        and a.target.position
        and math.abs(a.target.position.x - px) < 0.25
        and math.abs(a.target.position.y - py) < 0.25)) then
      return undo_stack, i, 1
    end
  end
  return undo_stack, nil, nil
end

---@param undo_stack LuaUndoRedoStack?
---@param stale_action_idx integer?
function M.remove_stale_undo_action(undo_stack, stale_action_idx)
  if stale_action_idx and undo_stack and undo_stack.valid then
    pcall(undo_stack.remove_undo_action, 1, stale_action_idx)
  end
end

return M
