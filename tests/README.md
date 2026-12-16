# Compact Fluid Handling Test Suite (`tests/`)

Modular headless verification tests for Compact Fluid Handling. This directory is excluded from release `.zip` archives by `tools/package-mod.py`.

## Layout

- [manifest.lua](manifest.lua): Ordered list of active suite module names (pure data table, safe in all Factorio stages).
- [harness.lua](harness.lua): Creates an isolated `cfh-verify` lab-tile surface and mock player actor, resets entities/storage/inventory between every case, and provides shared helpers (`sim_build`, `fluid_seg`, `count_connected_underground`, `specs_for`, `make_mock_actor`).
- [runner.lua](runner.lua): Loads suites from `manifest.lua`, validates suite/case metadata, supports substring filtering, wraps each case in `pcall`, and reports `[CFH-TEST][PASS|FAIL] <suite>/<case>`.
- `suites/*.lua`: Domain-grouped test suites with descriptive `<suite>/<case>` names.

## Running Tests

Enable the **Enable developer & test commands** (`cfh-enable-dev-tools`) startup setting (only registered when `tests/manifest.lua` is present), then run in-game or headless:

- `/cfh-test` — Run all test suites and cases
- `/cfh-test list` — Print all suites and `<suite>/<case>` names
- `/cfh-test <filter>` — Run cases whose `<suite>/<case>` contains `<filter>` (e.g., `/cfh-test tier_isolation` or `/cfh-test midspan`)

Via remote interface:

- `remote.call("compact-fluid-handling", "run_tests")` — Run all tests
- `remote.call("compact-fluid-handling", "run_tests", "placement_guides")` — Run filtered tests
- `remote.call("compact-fluid-handling", "list_tests")` — Return structured suite/case metadata

## Adding Tests

1. **Adding a case to an existing domain:** Edit the corresponding file in `tests/suites/<suite>.lua` and append `{ name = "...", description = "...", run = function(ctx) ... return ok, detail end }` to `cases`. No other files need to be touched.
2. **Adding a new domain suite:** Create `tests/suites/<new_suite>.lua` returning `{ name = "<new_suite>", description = "...", cases = { ... } }` and add `"<new_suite>"` to [manifest.lua](manifest.lua).
