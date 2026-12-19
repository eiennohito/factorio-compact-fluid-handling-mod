-- Static registry of modpack compatibility descriptors.
-- Factorio forbids dynamic require() calls, so add each new pack descriptor
-- under compat/packs/<name>.lua and require it explicitly in this list.
-- Pack selection picks the matching descriptor with the highest `priority`.

---@type CFH.CompatPack[]
return {
  require("compat.packs.nullius"),
  require("compat.packs.ultracube"),
  require("compat.packs.pyanodons"),
  require("compat.packs.space_exploration"),
  require("compat.packs.krastorio2"),
  require("compat.packs.bobs_angels"),
  require("compat.packs.vanilla"),
}