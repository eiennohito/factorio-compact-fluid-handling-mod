# Compact Fluid Handling

Compact Fluid Handling (CFH) brings the underground junctions of **Advanced Fluid Handling** to Factorio 2.1 with a simpler building workflow. Where AFH gives you separate fittings to select and rotate, CFH lets you build every straight, corner, T-junction and four-way junction with **two connector types**.

| Use this 1×1 connector | When you need |
| --- | --- |
| **Underground Connector** | Up to four underground connections, with adjacent surface pipes left alone |
| **Surface Connector** | The same underground options plus one surface connection to a machine or pipe |

Add an underground pump or one-way valve when you need flow control.

## Placement and controls

Follow the yellow guides and place a connector. CFH picks the underground directions automatically, favoring compatible pipes you just placed and avoiding known fluid conflicts. It can use a machine's recipe to tell which fluid belongs on an empty line.

To override a connection, hold **Ctrl** and press a movement key. The directions are **absolute**. Even after you rotate a connector to face east, **Ctrl + W** still toggles north.

| Action | Default controls |
| --- | --- |
| Toggle north, west, south or east | **Ctrl + W, A, S or D**, respectively, or **Ctrl + an arrow key** |
| Adjust the next placement | Use the direction keys while holding a connector. Auto-connect resumes after placement. |
| Edit a connector or ghost | Hover with an empty hand and use the same shortcuts. |
| Rotate the surface port or a manual layout | **R** |
| Reuse a layout | **Shift + right-click** to copy, **Shift + left-click** to paste, or save a blueprint |

See the [player guide](dev/mod-portal.md) for a building example, connector costs and overhaul support.

## Reporting a connection problem

Include your Factorio and mod versions, active overhauls and pipe tier settings. A small blueprint helps reproduce the layout. Include the order you placed or pipetted the pipes, which ones were ghosts, and what the yellow guides showed. Placement history can change which pipe wins when several are in range.

## Working from source

The repository root is the mod directory. For a development install, link it into your Factorio mods directory as `compact-fluid-handling`. Use a separate test save.

- [Test suite](tests/README.md) covers running individual cases and adding regression tests.
- [Implementation notes](dev/docs/internals/README.md) trace a placement from preview through fluid checks and inventory changes.
