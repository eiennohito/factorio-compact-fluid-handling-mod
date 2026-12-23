# Compact Fluid Handling Test Suite (`tests/`)

Modular headless verification tests for Compact Fluid Handling using the shared workspace runner (`dev-mods/workspace-test-harness/`). This directory is excluded from release `.zip` archives by `tools/package-mod.py`.

## Layout

- [manifest.lua](manifest.lua): Ordered list of active suite module names (pure data table, safe in all Factorio stages).
- [harness.lua](harness.lua): Creates an isolated `cfh-verify` lab-tile surface and mock player actor, resets entities/storage/inventory between every case, and provides shared helpers (`sim_build`, `fluid_seg`, `count_connected_underground`, `specs_for`, `make_mock_actor`).
- `suites/*.lua`: Domain-grouped test suites with descriptive `<suite>/<case>` names.
- `profiles/*.json`: Declarative headless run profiles (`base`, `pumps-valves`, `tier-isolation`, `nullius`, `bobs-angels`) specifying DLCs, optional mods, startup settings, and `on_configuration_changed` checks.

The suite runner itself lives in the non-portal dev mod `dev-mods/workspace-test-harness/` and is registered in `control.lua` via `require("__workspace-test-harness__.runner").register(...)`.

## Running Tests

Via the unified workspace runner:

- `./tools/test-mod.py compact-fluid-handling --list-profiles` — List declarative test profiles
- `./tools/test-mod.py compact-fluid-handling --all-profiles` — Run all enabled profiles (recommended pre-release gate)
- `./tools/test-mod.py compact-fluid-handling --profile <name>` — Run one profile (e.g. `base`, `pumps-valves`, `tier-isolation`, `nullius`, `bobs-angels`)
- `./tools/test-mod.py compact-fluid-handling --profile base --filter midspan` — Filter matching cases

In-game in a dev profile (with `workspace-test-harness` linked via `./tools/link-mod.sh --profile <name> workspace-test-harness`):

- `/ws-test compact-fluid-handling` — Run all suites
- `/ws-test compact-fluid-handling list` — List all suites and cases
- `/ws-test compact-fluid-handling <filter>` — Filter matching cases
- `/cfh-test` and `/cfh-kit` — Available when `cfh-enable-dev-tools` is enabled (with `/cfh-test` requiring `workspace-test-harness`)
- `remote.call("compact-fluid-handling-tests", "run", filter)` — Standard workspace test interface

## Adding Tests

1. **Adding a case to an existing domain:** Edit the corresponding file in `tests/suites/<suite>.lua` and append `{ name = "...", description = "...", run = function(ctx) ... return ok, detail end }` to `cases`. No other files need to be touched.
2. **Adding a new domain suite:** Create `tests/suites/<new_suite>.lua` returning `{ name = "<new_suite>", description = "...", cases = { ... } }` and add `"<new_suite>"` to [manifest.lua](manifest.lua).
3. **Adding a new test profile:** Create `tests/profiles/<name>.json` with `description`, `dlcs`, `mods`, `settings`, and `config_change`.
