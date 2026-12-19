-- Modular test suite runner for Compact Fluid Handling.

local shared = require("shared")
local harness = require("tests.harness")
local manifest = require("tests.manifest")

local M = {}

---@return CFH.TestSuite[]
local function load_suites()
  local suites = {}
  local seen_suites = {}
  for _, suite_name in ipairs(manifest) do
    assert(type(suite_name) == "string" and suite_name ~= "", "Invalid suite name in tests.manifest")
    assert(not seen_suites[suite_name], "Duplicate suite name in tests.manifest: " .. suite_name)
    seen_suites[suite_name] = true

    local suite = require("tests.suites." .. suite_name)
    assert(type(suite) == "table", "Suite did not return a table: " .. suite_name)
    assert(suite.name == suite_name, string.format("Suite name mismatch: expected '%s', got '%s'", suite_name, tostring(suite.name)))
    assert(type(suite.description) == "string" and suite.description ~= "", "Missing description in suite: " .. suite_name)
    assert(type(suite.cases) == "table" and #suite.cases > 0, "Suite has no cases: " .. suite_name)

    local seen_cases = {}
    for idx, c in ipairs(suite.cases) do
      assert(type(c.name) == "string" and c.name ~= "", string.format("Case #%d missing name in suite '%s'", idx, suite_name))
      assert(not seen_cases[c.name], string.format("Duplicate case '%s' in suite '%s'", c.name, suite_name))
      seen_cases[c.name] = true
      assert(type(c.description) == "string" and c.description ~= "", string.format("Case '%s/%s' missing description", suite_name, c.name))
      assert(type(c.run) == "function", string.format("Case '%s/%s' missing run function", suite_name, c.name))
    end

    table.insert(suites, suite)
  end
  return suites
end

-- Factorio only allows require() during control.lua parsing, so load all suites eagerly here.
local cached_suites = load_suites()

local function get_suites()
  return cached_suites
end

local function trim(s)
  if type(s) ~= "string" then return nil end
  local out = s:match("^%s*(.-)%s*$")
  if out == "" then return nil end
  return out
end

---@return { name: string, description: string, cases: { name: string, description: string }[] }[]
function M.list()
  local out = {}
  for _, suite in ipairs(get_suites()) do
    local cases = {}
    for _, c in ipairs(suite.cases) do
      table.insert(cases, { name = c.name, description = c.description })
    end
    table.insert(out, {
      name = suite.name,
      description = suite.description,
      cases = cases,
    })
  end
  return out
end

---@return string
function M.format_list()
  local lines = {}
  local suite_cnt = 0
  local case_cnt = 0
  for _, suite in ipairs(get_suites()) do
    suite_cnt = suite_cnt + 1
    table.insert(lines, string.format("[CFH-TEST] %s (%d): %s", suite.name, #suite.cases, suite.description))
    for _, c in ipairs(suite.cases) do
      case_cnt = case_cnt + 1
      table.insert(lines, string.format("  - %s/%s: %s", suite.name, c.name, c.description))
    end
  end
  table.insert(lines, string.format("[CFH-TEST] Total: %d suites, %d cases", suite_cnt, case_cnt))
  return table.concat(lines, "\n")
end

---@param filter? string
---@return boolean, CFH.TestResult[]
function M.run(filter)
  local norm_filter = trim(filter)
  local suites = get_suites()

  local selected = {}
  for _, suite in ipairs(suites) do
    for _, c in ipairs(suite.cases) do
      local full_name = suite.name .. "/" .. c.name
      if (not norm_filter) or string.find(full_name, norm_filter, 1, true) then
        table.insert(selected, { suite = suite, case = c, full_name = full_name })
      end
    end
  end

  local results = {}
  if #selected == 0 then
    local msg = string.format("[CFH-TEST][SUMMARY] all_ok=false passed=0 total=0 filter=%s (no matching cases)", tostring(norm_filter))
    print(msg)
    log(msg)
    return false, results
  end

  local ctx = harness.create_context()
  local total = 0
  local passed = 0

  local function execute_selected()
    for _, entry in ipairs(selected) do
      ctx.reset_case()
      total = total + 1
      local call_ok, res_ok, detail = pcall(entry.case.run, ctx)
      local ok = call_ok and (res_ok == true)
      if not call_ok then
        detail = "runtime error: " .. tostring(res_ok)
      end
      if ok then
        passed = passed + 1
      end
      local status = ok and "PASS" or "FAIL"
      local line = string.format("[CFH-TEST][%s] %s: %s", status, entry.full_name, tostring(detail or ""))
      print(line)
      log(line)
      table.insert(results, {
        suite = entry.suite.name,
        case = entry.case.name,
        id = entry.full_name,
        ok = ok,
        msg = detail,
      })
    end
  end

  local run_ok, run_err = pcall(execute_selected)
  local td_ok, td_err = pcall(ctx.teardown)
  if not td_ok then
    local err_line = "[CFH-TEST][ERROR] teardown failed: " .. tostring(td_err)
    print(err_line)
    log(err_line)
  end
  if not run_ok then
    error(run_err)
  end

  local all_ok = td_ok and (passed == total)
  local summary = string.format(
    "[CFH-TEST][SUMMARY] all_ok=%s passed=%d total=%d filter=%s pack=%s cv=%s",
    tostring(all_ok), passed, total, tostring(norm_filter or "all"),
    tostring(shared.PACK_ID), tostring(script.active_mods["configurable-valves"] ~= nil)
  )
  print(summary)
  log(summary)
  return all_ok, results
end

function M.run_all()
  return M.run(nil)
end

return M
