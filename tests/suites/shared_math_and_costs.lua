-- Shared helper math: bitmask rotations/flips, canonical orientations, name parsing, and item cost scaling.

local shared = require("shared")

---@type CFH.TestCase[]
local cases = {}

table.insert(cases, {
  name = "bitmask_rotation_flip_canonical_parsing_and_costs",
  description = "Bitmask rotation/flip, canonical UTU mapping, entity/item name parsing, and scaled connector costs",
  run = function(_ctx)
    local t1_id = _ctx.t1_id
    local t2_id = _ctx.t2_id

    local pe = shared.parse_entity_name(shared.entity_name(t1_id, "gtu", 7))
    local pu = shared.parse_entity_name(shared.auto_name(t1_id, "utu"))
    local pi = shared.parse_item_name(shared.user_item_name(t1_id, "gtu"))
    local pc = shared.parse_item_name(shared.cursor_item_name(t2_id, "utu", 11))

    local math_ok = (shared.rotate_mask_cw(1, 1) == 2)
      and (shared.rotate_mask_cw(1, -1) == 8)
      and (shared.flip_mask_h(2) == 8)
      and (shared.flip_mask_v(1) == 4)
      and (shared.item_cost("gtu", 0) == 1) and (shared.item_cost("gtu", 1) == 1)
      and (shared.item_cost("gtu", 3) == 1) and (shared.item_cost("gtu", 7) == 2) and (shared.item_cost("gtu", 15) == 3)
      and (shared.item_cost("utu", 0) == 1) and (shared.item_cost("utu", 1) == 1)
      and (shared.item_cost("utu", 3) == 1) and (shared.item_cost("utu", 7) == 2) and (shared.item_cost("utu", 15) == 3)

    local canon_ok = true
    for m = 1, 15 do
      local c = shared.canonical_for_world_mask("utu", m)
      if shared.local_to_world(c.local_mask, c.dir) ~= m then
        canon_ok = false
      end
    end

    local item_proto = prototypes.item[shared.user_item_name(t1_id, "gtu")]
    local proto_guard_ok = (shared.parse_item_name(item_proto --[[@as any]]) == nil)
      and (shared.parse_item_name(item_proto and item_proto.name) ~= nil)

    local parse_ok = pe and pe.tier == t1_id and pe.kind == "gtu" and pe.mask == 7
      and pu and pu.tier == t1_id and pu.kind == "utu" and pu.is_auto
      and pi and pi.tier == t1_id and pi.kind == "gtu" and pi.is_auto
      and pc and pc.tier == t2_id and pc.kind == "utu" and pc.mask == 11 and not pc.is_auto
      and proto_guard_ok

    return (math_ok and canon_ok and parse_ok), "shared helpers verified"
  end,
})

return {
  name = "shared_math_and_costs",
  description = "Bitmask math, canonical orientation mapping, name parsing, and scaled item costs",
  cases = cases,
}
