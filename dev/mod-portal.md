# Compact Fluid Handling

Keep underground pipes and their junctions below ground (where they belong). Built using only two basic items and an auto-connect system that minimizes the required number of clicks in most cases.

| Entity | Function |
| --- | --- |
| Underground Connector | Up to 4 underground ports (N/E/S/W) |
| Surface Connector | 1 surface port (machine, tank, or pipe) plus up to 4 underground ports |
| Underground Small Pump | 1×1 powered inline underground pump (supports overflow, top-up, and one-way modes with Configurable Valves) |
| Underground Valves | 1×1 underground one-way, overflow, and top-up valves; enabled when valves are active (either builtin in overhaul or popular mods), inheriting that mod's flow rates, thresholds, and settings |

![Vanilla connectors, pump, valves, and parallel underground junctions](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/vanilla-all-items.png)

## Placement and controls

The goal is Factorio-native building flow: place connectors and branch lines without stopping to swap fittings or manually wire every tile.

Auto-connect handles most of the work. It follows the line you are actively building, checks nearby pipes, machine recipes, and ghosts for fluid compatibility so different fluids do not merge, and turns existing straight runs or corners into T-junctions or 4-way crosses when you branch off them. Yellow guides show where a connector can reach and align while you aim; auto-connect decides the actual fluid-compatible links on placement.

![Auto-connect placement and 4-way junction morphing](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/anim-morphing.mp4)

![Fluid-aware crossing over an active heavy-oil line](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/anim-fluid-crossing.mp4)

| Action | Default controls |
| --- | --- |
| Toggle north, west, south, or east underground port | `Ctrl+W/A/S/D`, or `Ctrl+Arrow` |
| Adjust next placement | Use direction keys while holding a connector (auto-connect resumes after placing) |
| Rotate surface port or manual layout | `R` |
| Copy / paste / save layout | `Shift+RMB` / `Shift+LMB`, blueprints, ghosts, undo, and upgrade planners |

`R` rotates the current connector state while the `Ctrl+W/A/S/D` toggle keys always refer to map-absolute directions (`Ctrl+W` always toggles north, even if the connector is rotated east).

## Costs, ranges, and settings

- Vanilla / Space Age: research technology after Fluid handling. Tier 1 reaches 13 tiles, Tier 2 reaches 25 tiles. Both ends must be in range; ordinary pipes-to-ground also connect.
- Connector cost scales by open underground ports: 0–2 ports = 1 connector, 3 ports (T-junction) = 2 connectors, 4 ports (4-way cross) = 3 connectors. Removing connections refunds the difference.
- Startup setting to isolate pipe tiers for underground pipe weaving (different tiers will not connect to each other, even underground, while machines, tanks, pumps, and valves still connect across tiers).
- Per-player setting to auto-connect when placing underground pipes facing an existing connector (enabled by default).

## Overhaul compatibility

Includes tailored tiers, recipes, ranges, and tech progression for Vanilla/Space Age, [Nullius](https://mods.factorio.com/mod/nullius), [Krastorio 2](https://mods.factorio.com/mod/Krastorio2) / [Krastorio 2 Spaced Out](https://mods.factorio.com/mod/Krastorio2-spaced-out), [Bob's](https://mods.factorio.com/mod/boblogistics)/[Angel's](https://mods.factorio.com/mod/angelspetrochem), [Pyanodons](https://mods.factorio.com/mod/pyindustry), [Space Exploration](https://mods.factorio.com/mod/space-exploration), and [Ultracube](https://mods.factorio.com/mod/Ultracube), plus [Valves](https://mods.factorio.com/mod/valves) (`valves` + [valves-lib](https://mods.factorio.com/mod/valves-lib)), [Configurable Valves](https://mods.factorio.com/mod/configurable-valves), and [Reskins](https://mods.factorio.com/mod/reskins-framework) integration. Check in-game tooltips for per-overhaul ranges and equipment (for example, Nullius adds 3 connector tiers and 2 underground pumps with Configurable Valves support, and no separate underground valves).

![Nullius connector tiers and underground pumps](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/nullius-all-items.png)

## Examples

![Compact vanilla oil processing, cracking, sulfur, and sulfuric acid](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/vanilla-dense-refinery.png)

![Nullius bauxite processing array](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/nullius-bauxite-array.png)

![Nullius multi-fluid production block](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/nullius-dense-build.png)

![Nullius multi-tier beaconed distillation](https://raw.githubusercontent.com/eiennohito/factorio-compact-fluid-handling-mod/main/dev/media/nullius-multitier.png)

## Credits

Inspired by [Advanced Fluid Handling](https://mods.factorio.com/mod/underground-pipe-pack), which pioneered compact underground pipe junctions in Factorio.

## AI Usage Disclaimer

This mod was made with the help of AI Assisted coding.