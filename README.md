# Compact Fluid Handling

Keep underground pipes and their junctions below ground (where they belong). Built using only two basic items and an auto-connect system that minimizes the required number of clicks in most cases.

| Entity | Function |
| --- | --- |
| Underground Connector | Up to 4 underground ports (N/E/S/W) |
| Surface Connector | 1 surface port (machine, tank, or pipe) plus up to 4 underground ports |
| Underground Small Pump | 1×1 powered inline underground pump (supports overflow, top-up, and one-way modes with Configurable Valves) |
| Underground Valves | 1×1 underground one-way, overflow, and top-up valves; enabled when Valves (`valves`) or an overhaul with built-in valves (Bob's, Angel's, Pyanodons) is active, inheriting that mod's flow rates, thresholds, and settings |

![Vanilla connectors, pump, valves, and parallel underground junctions](dev/media/vanilla-all-items.png)

## Placement and controls

The goal is Factorio-native building flow: place connectors and branch lines without stopping to swap fittings or manually wire every tile.

Auto-connect handles most of the work. It follows the line you are actively building, checks nearby pipes, machine recipes, and ghosts for fluid compatibility so different fluids do not merge, and turns existing straight runs or corners into T-junctions or 4-way crosses when you branch off them. Yellow guides show where a connector can reach and align while you aim; auto-connect decides the actual fluid-compatible links on placement.

Demo clips: [auto-connect and 4-way morphing](dev/media/anim-morphing.mp4), [fluid-aware crossing](dev/media/anim-fluid-crossing.mp4).

When you want explicit control, `R` rotates the current connector state while the `Ctrl+W/A/S/D` toggle keys always refer to map-absolute directions (`Ctrl+W` always toggles north, even if the connector is rotated east).

| Action | Default controls |
| --- | --- |
| Toggle north, west, south, or east underground port | `Ctrl+W`, `Ctrl+A`, `Ctrl+S`, `Ctrl+D`, or `Ctrl+Arrow` |
| Adjust next placement | Use direction keys while holding a connector (auto-connect resumes after placing) |
| Edit an existing connector or ghost | Hover with an empty hand and use the same shortcuts (linked neighbor updates when possible) |
| Rotate surface port or manual layout | `R` |
| Copy / paste / save layout | `Shift+RMB` / `Shift+LMB`, blueprints, ghosts, undo, and upgrade planners |

See [dev/mod-portal.md](dev/mod-portal.md) for connector costs, ranges, startup settings, and overhaul compatibility.

## Examples

![Compact vanilla oil processing, cracking, sulfur, and sulfuric acid](dev/media/vanilla-dense-refinery.png)

![Nullius connector tiers and underground pumps](dev/media/nullius-all-items.png)

![Nullius bauxite processing array](dev/media/nullius-bauxite-array.png)

![Nullius multi-fluid production block](dev/media/nullius-dense-build.png)

![Nullius multi-tier beaconed distillation](dev/media/nullius-multitier.png)

## Reporting a connection problem

Include your Factorio and mod versions, active overhauls, and pipe tier settings. A small blueprint helps reproduce the layout. Include the order you placed or pipetted the pipes, which ones were ghosts, and what the yellow guides showed—placement history can change which pipe wins when several are in range.

## Working from source

The repository root is the mod directory. For a standalone install, link it into your Factorio mods directory as `compact-fluid-handling` and use a separate test save.

For static checks, LuaLS typechecking, packaging, and running the multi-profile headless test suite, clone this repository into `mods/compact-fluid-handling` inside [factorio-dev-workspace](https://github.com/eiennohito/factorio-dev-workspace):

```bash
git clone https://github.com/eiennohito/factorio-compact-fluid-handling-mod.git mods/compact-fluid-handling
./tools/check-mod.py compact-fluid-handling --strict
./tools/test-mod.py compact-fluid-handling --all-profiles
```

- [Test suite](tests/README.md) covers running individual profiles/cases and adding regression tests.
- [Implementation notes](dev/docs/internals/README.md) trace a placement from preview through fluid checks and inventory changes.

## Credits

Inspired by Advanced Fluid Handling, which pioneered compact underground pipe junctions in Factorio.

## License

Licensed under the [MIT License](LICENSE).

## AI Usage Disclaimer & Contributions

This mod was made with the help of AI Assisted coding.
AI assisted contributions are accepted and welcome, but PRs and issues should be human-submitted.