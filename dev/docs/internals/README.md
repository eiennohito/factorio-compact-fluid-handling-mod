# Connector internals

Start in [control.lua](../../../control.lua) for event dispatch. Most placement decisions live in [scripts/core.lua](../../../scripts/core.lua). When debugging a missing link, distinguish the proposed directions, the ports that were actually opened and the connections Factorio formed.

## From cursor to port mask

[shared.lua](../../../shared.lua) encodes north, east, south and west as bits 1, 2, 4 and 8. A surface connector (`gtu`) has a separate surface direction. An underground connector (`utu`) can represent the same world layout with a rotated canonical prototype. Compare world masks when checking a rotation, mirror or blueprint round trip.

The first manual toggle starts from `compute_projected_mask`. Subsequent toggles use the current preview. `compute_toggled_cursor_mask` flips and rotates the local mask into world coordinates, toggles the requested world bit and converts back relative to the cursor direction. For example, east plus west is 10 in world coordinates even when the local mask is 5.

## Choosing a target

[guides.lua](../../../scripts/guides.lua) and `scan_autoconnect_target` must agree on reach, category, blockers and fluid preference. A guide can predict a geometrically valid link even when the player lacks the items to build it.

1. Check that the distance fits **both** endpoints. If tier isolation is active, exclude incompatible categories before considering blockers. A different tier can pass through the same row.
2. Resolve the fluid at the relevant port. Check contents, segment and fluidbox filters, machine recipes and resource fluids. On a dry network the search can visit up to 128 nodes, including ghosts. Track the connected fluidbox index so a machine's other inputs and outputs cannot supply a false match. For small collision boxes, query the adjacent tile and check where the port actually lands.
3. Prefer a fluid match, then recent placements, then distance. Each player's history holds up to 16 entries for 3,600 ticks. North, east, south, west break direction ties. Once a dry junction chooses a known fluid, reconsider the remaining directions against that fluid.
4. Add the facing bit to each selected peer's existing or planned mask. If no branch survives, leave the new connector at mask 0.

### Reproducing a crossing

Put three connectors in one row. Feed the left one with water from the north and the middle one with oil from the north. Attach the right one to a surface port expecting water.

Scanning west from the right should skip the oil connector if it has only vertical ports. Give it an east or west port and the same scan should stop. Repeat with ghosts to exercise fluid inference without live contents.

For an existing span, `is_span_endpoint_split_eligible` checks recency at either end and compares the active cursor fluid with the span. Using the fluid inferred at the candidate tile here can cause a split that the guide never showed. Check `is_perp_shadowed` if a guide appears behind a nearer pair.

Manual edits have a separate rule. Fluid compatibility gates automatic changes to the far end. The player can still open the local port, so test explicit edits at both ends independently of auto-connect.

## Applying a change

- **Placement.** In `apply_on_built`, budget each branch together with any expansion at its far end. Each endpoint costs `max(1, open_underground_ports - 1)` items. Joining two existing corners can therefore require two additional items. Skip unaffordable branches while retaining affordable ones.
- **Editing.** For a paired toggle, aggregate local inventory changes by item and quality before replacing either end. See [inventory.lua](../../../scripts/inventory.lua). Check refunds as well as charges when testing settings paste and tier upgrades.
- **Remote construction.** Distinguish a ghost's planned mask from a real entity's current mask. Ghost edits can change the plan immediately. For a real peer outside player reach, inspect `queue_connector_upgrade`. A free change can take effect immediately while a cost change needs a robot job.
- **Replacement.** `replace_connector` uses a temporary `utu-auto` pipe when replacing an established real connector. This detaches stale underground links. Check health ratio, restored ports and overlay cleanup on failure.

## Graphics and Alt-mode icon alignment

Graphics follow a strict one-way hierarchy:

```text
pipe-to-ground bottom flange -> plate position -> chevrons -> Alt-mode fluid icon
```

1. **Plate position (`shared.GTU_PLATE_SHIFT`).** The vanilla/modded `pipe-to-ground` bottom flange defines where the GTU ground plate sits (`N: -4.0 / 64`, `E/W: +3.5 / 64`, `S: +2.5 / 64`). UTU, underground pumps, and underground valves inherit the unshifted base plate centered at `(64.0, 74.5)` (`+10.5 / 64` from tile center).
2. **Chevrons.** Directional chevrons and `higher-object-above` overlays (`core.sync_overlays`) are anchored to each plate's rim (`GTU_PLATE_SHIFT` for GTU, `{ 0, 0 }` for UTU, pumps, and valves).
3. **Alt-mode fluid icons (`icon_draw_specification`).** Icons sit centered inside the chevrons at `scale = 0.28`. Because Factorio's `icon_draw_specification.shift` is static per prototype and cannot vary by `entity.direction`, **do not move `GTU_PLATE_SHIFT` to chase icon alignment**. Instead, GTUs use two prototype variants with matched `icon_draw_specification` shifts:
   - `cfh-<tier>-gtu-m<M>` (North): `{ scale = 0.28, shift = { 0, 6.5 / 64 } }`
   - `cfh-<tier>-gtu-m<M>-d` (East / South / West): `{ scale = 0.28, shift = { 0, 13.5 / 64 } }`
   - `UTU` / `Pump` / `Valve`: `{ scale = 0.28, shift = { 0, 10.5 / 64 } }`

`core.normalize_connector` keeps each GTU entity on the variant matching its `entity.direction` on build, rotate, flip, and save migration (`cleanup_orphaned_auto_entities`). When only the GTU `-d` variant changes (`same_ports` in `core.replace_connector`), the `utu-auto` bridge is skipped so direct `fast_replace` preserves fluids inside the pipe.

## Compatibility packs

[compat/init.lua](../../../compat/init.lua) chooses the highest-priority matching descriptor in the [static registry](../../../compat/registry.lua). Register new descriptors there and keep detection usable during settings, data and control. For combined installs, inspect the winning descriptor first. Space Exploration handles its own Krastorio 2 branch.

| Descriptor | Connector reach in tiles | Cases worth checking |
| --- | --- | --- |
| [Nullius](../../../compat/packs/nullius.lua) | 18, 24, 30 | Two pumps, no valve |
| [Ultracube](../../../compat/packs/ultracube.lua) | 13, 25 | Crafting categories and unlocks |
| [Pyanodons](../../../compat/packs/pyanodons.lua) | 13, 36, 52 depending on modules | Niobium and high-temperature categories |
| [Space Exploration](../../../compat/packs/space_exploration.lua) | 13, 25 or 22, 34 with K2, plus 10 in space | Space placement and ground tier isolation |
| [Krastorio 2](../../../compat/packs/krastorio2.lua) | 22, 34 | Steel pipe category and pump speed |
| [Bob's and Angel's](../../../compat/packs/bobs_angels.lua) | Bob's distance settings | Three tiers, four with Bob's Plates |
| [Vanilla](../../../compat/packs/vanilla.lua) | 13, 25 | Space Age heating and underground collision masks |

Where a pack supplies native tier isolation, the startup toggle is omitted. Otherwise test both settings. Check direct pipe connections separately from machines, tanks and flow controls that can accept multiple categories.

## Regression checks

Use a disposable save with **Enable developer & test commands** enabled. Admins can use `/cfh-kit` for manual builds and `/cfh-test midspan` for a focused check. See the [test runner guide](../../../tests/README.md) for filtering and adding cases. The workspace packager excludes both `dev/` and `tests/`. Without the test manifest, the developer setting is absent.
