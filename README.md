# Compact Fluid Handling

Compact **1×1** underground fluid connectors, an underground one-way valve, and an underground small pump for **Factorio 2.1+**, featuring automatic underground linking, live placement guides, per-port control, and fluid-system isolation.

---

## User Guide

### What It Adds

- **Surface Connector**: A `1×1` compact and modular connector with **1** surface pipe port and up to **4** configurable underground connections (`N / E / S / W`).
- **Underground Connector**: A `1×1` compact and modular underground connector linking up to **4** configurable underground directions (`N / E / S / W`) with no surface connection.
- **Underground One-Way Valve**: A `1×1` non-return valve whose input and output both travel underground (South → North when unrotated).
- **Underground Small Pump**: A `1×1` powered underground-to-underground I-type pump (defaults to plain pump mode; when **Configurable Valves** is active, cycling modes covers all 4 states: plain pump → overflow → top-up → one-way).

### Tiers & Reach

| Tier | Technology | Surface Connector Reach | Underground Connector Reach | Extras |
|---|---|---:|---:|---|
| **T1** | Compact Fluid Handling 1 | 13 | 13 | Unlocks Surface Connector, Underground Connector, Underground One-Way Valve (13), and Underground Small Pump (13) |
| **T2** | Compact Fluid Handling 2 | 25 | 25 | Longer reach, higher health, and larger fluid capacity |

In **Nullius**, Surface/Underground Connectors and Underground Small Pumps 1 & 2 share unified ranges per tier: **Mk 1** (`18` tiles), **Mk 2** (`24` tiles), and **Mk 3** (`30` tiles), while the Underground One-Way Valve is omitted (Nullius's surface valve is a Tier 0 item).

### Controls & Workflow

1. **Smart Auto-Connect Placement**
   Building a connector normally—from inventory, ghost cursor, or pipette (`Q`)—builds in smart auto-connect mode. On placement, it scans `N / E / S / W` for compatible underground targets (other connectors, pipe-to-grounds, underground pumps, and underground valves), preferring targets you placed most recently before falling back to the nearest compatible target, and opens only the matching ports.
   - Pressing **Rotate (`R`)** on a **GTU** turns its surface connection side.
   - Pressing **Rotate (`R`)** on an **UTU** rotates manual preview ports (`Ctrl+W/A/S/D`); isolated auto-placed UTUs default to `0` underground ports.

2. **Directional Guides**
   Whenever you hold a connector item or ghost, yellow underground guide rays appear around your cursor showing exact valid placement reach (clipped cleanly at blocking pipes, filtered to match the fluid of the last connector or pipe you placed or pipetted, and suppressed on shadowed crossings so the yellow lines match what placement actually connects).

3. **Manual Port Toggling (`Ctrl+W / A / S / D` or `Ctrl+Up / Right / Down / Left`)**
   - **While holding a connector:** switches into manual preview mode and toggles that `N / E / S / W` underground port before placement. Once placed, your cursor returns to smart auto-connect mode.
   - **While hovering a placed connector (real or ghost) with an empty hand:** toggles that `N / E / S / W` port and automatically pairs (or closes) the matching opposite port on a compatible peer along that direction.

4. **Blueprints, Flipping, Upgrades & Copy-Paste**
   - **Blueprints** paste connectors with their saved port layouts intact and show guides without adding new auto-connections. Both GTUs and UTUs can be flipped horizontally and vertically (`H` / `V`) inside blueprints.
   - **Flip (`H` / `V`)** mirrors both manual cursor previews and placed real or ghost connectors (GTUs and UTUs alike) while keeping placed connectors as standard pipes with the native pipe GUI and Alt-mode fluid icon.
   - **Upgrading** (placing a higher tier over an existing connector) preserves open underground ports and charges the difference.
   - **Copy-Paste Settings (`Shift+RMB` → `Shift+LMB`)** transfers a connector's underground port layout onto another connector, adjusting item cost for any added or removed ports.

### Item Cost Scaling

Every connector includes up to **2** underground connections in the base `1` item. Opening a **3rd** or **4th** direction charges `+1` extra item each, and closing ports or mining refunds the full cost:

| Active Underground Ports | Total Item Cost |
|---:|---:|
| 0 – 2 | **1** |
| 3 | **2** |
| 4 | **3** |

### Settings, Commands & Supported Mods

- **Startup Setting — `Underground one-way valve flow rate (fluid/s)`**: Defaults to `0` (automatic: `300 fluid/s`), or can be set manually from `1` to `24000`.
- **Startup Setting — `Prevent connections between different pipe tiers`**: Disabled by default (automatically hidden/enabled when an active modpack separates pipe tiers natively). When active, pipes and underground connectors of different tiers do not connect aboveground or underground, while crafting machines, tanks, and pumps/valves (both surface and underground) continue connecting across all tiers.
- **Console Commands (Dev Setting):** When the dev `tests/` suite is present and **Enable developer & test commands** (`cfh-enable-dev-tools`) is enabled at startup (disabled by default; `tests/` and the setting are omitted from packaged release archives), registers `/cfh-kit` (admin, spawns a starter test kit) and `/cfh-test [filter|list]` (admin, lists or runs modular tests under `tests/suites/`).
- **Supported Mods:**
  - **Nullius** (full tier/recipe/tech integration)
  - **Configurable Valves**
  - **Artisanal Reskins** (`reskins-framework` / `reskins-nullius`)
  - **Squeak Through 2**

---

## Deeper Rules: Complex Cases & Scenarios

### 1. Multi-Hop & Dry/Ghost Fluid Resolution

Auto-connect and autopairing avoid connecting fluid systems that carry different fluids—even when pipes and machines are **completely empty** or **still ghosts**:

- **Direct & machine filters:** Fluid identity is read from live fluid contents, segment fluids/filters, fluidbox filters (including crafting-machine recipe inputs/outputs, boilers, generators, and pump filters), offshore pumps, infinity pipes, and mining drills (checking resource output products or required mining fluids).
- **Multi-hop traversal across empty networks:** When a pipe, GTU, UTU, or valve/pump is empty and unfiltered on its own, resolution walks connected fluidboxes up to **128** nodes across real↔real, ghost↔ghost, and real↔ghost surface and underground connections.
- **No bleed across machine ports:** Traversal follows specific connected fluidbox indices rather than all ports of an entity, so a multi-fluid crafting machine never mixes the fluid identity of one input/output port with another.
- **Shrunk collision boxes:** Surface-adjacent detection queries the full adjacent tile square rather than a single center point, then matches the exact pipe connection landing on the connector tile, so shrunk entity hitboxes (such as with Squeak Through 2) resolve reliably.

### 2. Multi-Fluid Crossing, Blocking & Manual Override

Consider an empty or ghost crossing layout where vertical connectors bring fluid `a` and fluid `b` down into a horizontal bus row, and `x` is a GTU attached to a machine port expecting fluid `a`:

```text
I(a)_top

I(a)_bot    I(b)_bot    x
```

- **Skipping perpendicular incompatible lines:** When `x` auto-connects West (or autopairs West when hovered), it resolves its own fluid as `a`. Scanning West sees `I(b)_bot` first, resolves its underground network back up to `I(b)_top` (`b`), sees `b != a`, and **skips past `I(b)_bot`** because `I(b)_bot` has no West- or East-facing underground port on that axis. It then reaches `I(a)_bot` (`a`) and connects/autopairs cleanly while preserving `I(a)_bot`'s vertical ports.
- **Blocking on active axis ports:**
  - If an opposing port already faces `x` along the scan ray and carries a different fluid, scanning along that axis stops immediately—Factorio's underground line of sight cannot tunnel through an active opposing port.
  - Similarly, a connector along the ray that already has an underground port facing *away* in the scan direction blocks skipping beyond it if fluids conflict.
  - A farther compatible peer shadowed behind a closer active underground pair on the same axis is also ignored.
- **Safe mid-span splitting:** An already-connected underground span (`A ↔ B`) will only auto-split when your active cursor fluid matches that span (after placing or pipetting a matching pipe/connector) or when touching a recently placed endpoint, preserving 1:1 parity with placement guides. Dropping an unrelated connector over an invisible crossing jump leaves `A ↔ B` intact instead of silently mixing fluids (you can still split any span manually with `Ctrl+W/A/S/D`).
- **Fluidless connectors, recent-placement bias & sequential locking:** Auto-connect tracks up to `16` recently placed connectors or underground pipes per player (for `60` seconds). Both along each scan axis and when resolving `N / E / S / W` priority, reachable recently placed targets take precedence over older closer targets (most recently placed first), then auto-connect falls back to the nearest compatible target when no recent target is reachable—always respecting active axis blockers. Placement guides mirror this rule by hiding shadowed crossing rays behind a recently placed connector so rays draw straight through perpendicular pipes to your active anchor. When an empty/unfiltered connector spans multiple directions, the highest-priority fluid-bearing peer locks the fluid identity first, and any remaining conflicted or unlocked direction is re-scanned for a compatible peer so one junction cannot bridge two different fluid systems in a single placement.
- **Manual pairing override:** Toggling a port **ON** on a hovered connector only filters **autopairing** the remote peer by fluid compatibility; opening the hovered connector's **own** toggled port is always permitted (assuming inventory is sufficient). Toggling one side ON manually and then toggling the other side ON manually lets you intentionally pair two different fluid systems when needed.

### 3. Default Fallback & Connection Range

- Factorio links two underground ports only when `distance <= min(reach_A, reach_B)` and an unblocked line of sight exists.
- If auto-connect finds **no** compatible targets (or all valid targets are skipped due to insufficient items), the connector falls back conservatively to `0` underground ports (`m0`) so it never accidentally bridges into an unrelated nearby line.

### 4. Connected Peers & Real/Ghost Boundaries

- **Port unioning:** Auto-connecting to an existing CFH peer (real or ghost) unions the newly linked direction onto its existing/planned ports so existing underground lines stay intact.
- **Real vs. ghost boundaries:** Fluid resolution reads freely across both real and ghost neighbours. When placing a real connector, auto-connect only mutates real peers (or queues robot upgrades when out of reach). When placing a ghost (e.g., from remote view), auto-connect updates ghost peers immediately and expands real peers via `queue_connector_upgrade` (zero-cost port swaps execute immediately; cost-changing expansions queue a construction-robot upgrade).

### 5. Inventory Affordability & Atomic Toggles

- **Auto-connect partial acceptance:** Candidate directions are evaluated in priority order (matching preferred fluid, most recently placed, shortest distance, then `N, E, S, W`), budgeting cumulative extra item cost for both the placed connector (`3rd` and `4th` ports) and any peer port expansion (`2nd → 3rd`, `3rd → 4th`). Each connection is opened only if inventory covers both sides; otherwise that branch is skipped while keeping affordable links.
- **Hovered toggles & upgrades:** `Ctrl+W/A/S/D` on a hovered connector, tier upgrades, and copy-paste check total item deltas across all affected entities first—if inventory cannot cover the cost, no partial change is left behind (and upgrades roll back cleanly).
- **Clean underground detachment:** When changing an existing connector's active ports, CFH bridges through a neutral transitional pipe so stale C++ underground links detach deterministically before applying the final port configuration, preserved health ratio, and item deltas.

### 6. Pipe Tier Isolation (`Prevent connections between different pipe tiers`)

- When enabled at startup, each pipe/connector tier uses its own dedicated connection category (`default` for base/Tier 1, separate tier categories for higher tiers and Nullius pipe tiers).
- Different-tier pipes and connectors never connect aboveground or underground, ignore each other during auto-connect, autopairing, and placement guides, and allow underground runs of one tier to pass freely beneath connectors of another tier.
- Crafting machines, boilers, generators, storage tanks, offshore pumps, infinity pipes, and pumps/valves (both surface and underground) automatically accept all tier categories so buildings and flow-control devices can bridge across pipe tiers (in-place upgrades between tiers also remain valid).
