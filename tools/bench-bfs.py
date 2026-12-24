#!/usr/bin/env python3
"""Benchmark dry-network BFS depth/node distributions and guide calculation latency.

Runs against a disposable copy of compact-fluid-handling so the working tree is untouched.

Examples:
  python3 mods/compact-fluid-handling/tools/bench-bfs.py --synthetic
  python3 mods/compact-fluid-handling/tools/bench-bfs.py --runtime-profile nillus --save profile:nillus:nillus_3
  python3 mods/compact-fluid-handling/tools/bench-bfs.py --with-dlc --save profile:sa-bench:_sa_aftersr
"""

from __future__ import annotations

import argparse
import runpy
import shutil
import sys
import tempfile
from pathlib import Path

WORKSPACE_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(WORKSPACE_ROOT / "tools"))
import factorio_env  # noqa: E402

BENCH_LUA = r"""
local shared = require("shared")
local core = require("scripts.core")
local guides = require("scripts.guides")

local D = defines.direction
local cases = {}

local function pct(sorted_arr, p)
  local n = #sorted_arr
  if n == 0 then return 0 end
  local idx = math.max(1, math.min(n, math.ceil(n * p)))
  return sorted_arr[idx]
end

local function fmt_dist(arr)
  if #arr == 0 then return "n=0" end
  table.sort(arr)
  return string.format("n=%d p50=%d p90=%d p95=%d p99=%d max=%d",
    #arr, pct(arr, 0.50), pct(arr, 0.90), pct(arr, 0.95), pct(arr, 0.99), arr[#arr])
end

local function direct_fluid_for_bench(ent, idx)
  if not (ent and ent.valid) then return nil end
  local f = ent.get_fluid(idx)
  if f and f.name then return f.name end
  if ent.has_fluid_segment(idx) then
    local sf = ent.get_fluid_segment_fluid(idx)
    if sf and sf.name then return sf.name end
    local sflt = ent.get_fluid_segment_filter(idx)
    if sflt and sflt.name then return sflt.name end
  end
  local flt = ent.get_fluid_filter(idx)
  if flt and flt.name then return flt.name end
  local etype = ent.type
  if etype == "assembling-machine" or etype == "furnace" then
    local rec = ent.get_recipe()
    if rec and rec.valid then
      local found = nil
      for _, p in ipairs(rec.products or {}) do
        if p.type == "fluid" and p.name then found = p.name; break end
      end
      if not found then
        for _, ing in ipairs(rec.ingredients or {}) do
          if ing.type == "fluid" and ing.name then found = ing.name; break end
        end
      end
      if found then return found end
    end
  elseif etype == "offshore-pump" then
    local sf = ent.get_fluid_source_fluid and ent.get_fluid_source_fluid() or nil
    if sf then return sf end
  elseif etype == "infinity-pipe" then
    local ipf = ent.get_infinity_pipe_filter and ent.get_infinity_pipe_filter() or nil
    if ipf and ipf.name then return ipf.name end
  elseif etype == "mining-drill" then
    local res = ent.mining_target
    if res and res.valid and res.prototype and res.prototype.mineable_properties then
      for _, p in ipairs(res.prototype.mineable_properties.products or {}) do
        if p.type == "fluid" and p.name then return p.name end
      end
    end
  end
  local fbp = ent.get_fluid_box_prototype(idx)
  if fbp and type(fbp) ~= "table" and fbp.filter and fbp.filter.name then
    return fbp.filter.name
  end
  return nil
end

local function node_key(e, idx)
  local id = e.unit_number
  if id then return id * 32 + idx end
  return math.floor(e.position.x * 2) .. ":" .. math.floor(e.position.y * 2) .. ":" .. e.name .. "#" .. tostring(idx)
end

local function bench_bfs_from(start_ent, start_seg, max_nodes)
  local visited = { [node_key(start_ent, 1)] = true }
  local queue = { { ent = start_ent, idx = 1, depth = 0 } }
  local head = 1
  local found_fluid = nil
  local found_depth = nil
  local found_nodes = nil
  local exhausted = false
  while head <= #queue do
    local cur = queue[head]
    head = head + 1
    local ce = cur.ent
    if ce and ce.valid then
      local nbrs = ce.get_fluid_box_neighbours(cur.idx)
      if nbrs then
        for i = 1, #nbrs do
          local nb = nbrs[i]
          local ne = nb.entity
          local nidx = nb.index
          if ne and ne.valid and nidx then
            local k = node_key(ne, nidx)
            if not visited[k] then
              visited[k] = true
              local nt = ne.type
              local same_seg = start_seg and (nt == "pipe" or nt == "pipe-to-ground" or nt == "storage-tank")
                and ne.has_fluid_segment(nidx) and (ne.get_fluid_segment_id(nidx) == start_seg)
              if not same_seg then
                local fn = direct_fluid_for_bench(ne, nidx)
                if fn then
                  found_fluid = fn
                  found_depth = cur.depth + 1
                  found_nodes = head - 1
                  return found_fluid, found_depth, found_nodes, false, #queue
                end
              end
              if #queue < max_nodes then
                queue[#queue + 1] = { ent = ne, idx = nidx, depth = cur.depth + 1 }
              else
                exhausted = true
              end
            end
          end
        end
      end
    end
  end
  return nil, nil, head - 1, exhausted, #queue
end

local function bench_guides(surface, pos, held, active_fluid, tag)
  local function once()
    return guides.build_dummy_specs(surface, pos, held, 36, nil, nil, active_fluid)
  end
  local specs = once()
  local prof = helpers.create_profiler()
  for _ = 1, 5 do once() end
  prof.stop()
  prof.divide(5)
  log({ "", "BENCH guide " .. tag .. " specs=" .. #specs .. " mean=", prof })
end

if __BENCH_MODE__ == "synthetic" then
  table.insert(cases, {
    name = "synthetic_grids",
    description = "Benchmark 121/144/400 dry and wet UTU grids",
    run = function(ctx)
      local tier = ctx.t1_id
      local item = shared.user_item_name(tier, "utu")
      local held = {
        tier = tier,
        guide_tier = tier,
        kind = "utu",
        reach = shared.tier_distance(tier, "utu"),
        category = shared.tier_connection_category(tier),
        ug_collision_layers = core.get_tier_ug_collision_layers(tier, "utu"),
      }
      for _, n in ipairs({ 11, 12, 20 }) do
        local count = 0
        local last = nil
        local name = shared.entity_name(tier, "utu", 15)
        for x = -30, -30 + (n - 1) * 3, 3 do
          for y = -30, -30 + (n - 1) * 3, 3 do
            last = ctx.surface.create_entity({ name = name, position = { x + 0.5, y + 0.5 }, direction = D.north, force = "player" })
            count = count + 1
          end
        end
        bench_guides(ctx.surface, { x = 0, y = 0 }, held, nil, "dry_" .. count)
        -- Single axis
        local function once_ax()
          return guides.build_dummy_specs(ctx.surface, { x = 0, y = 0 }, held, 36, nil, nil, nil, { tx = 0, ty = 0 })
        end
        local ax_specs = once_ax()
        local prof = helpers.create_profiler()
        for _ = 1, 5 do once_ax() end
        prof.stop()
        prof.divide(5)
        log({ "", "BENCH guide dryAxis_" .. count .. " specs=" .. #ax_specs .. " mean=", prof })
        last.add_fluid_segment_fluid(1, { name = ctx.FLUID_A, amount = 10000 })
        bench_guides(ctx.surface, { x = 0, y = 0 }, held, nil, "wet_" .. count)
        for _, e in ipairs(ctx.surface.find_entities()) do
          if e.valid then e.destroy() end
        end
      end
      return true, "synthetic done"
    end,
  })
else
  table.insert(cases, {
    name = "real_save_bfs_and_guides",
    description = "Analyze real-save dry segments, BFS depth/node distributions, and hotspot guide latency",
    run = function(ctx)
      local tier = ctx.t1_id
      local held = {
        tier = tier,
        guide_tier = tier,
        kind = "utu",
        reach = shared.tier_distance(tier, "utu"),
        category = shared.tier_connection_category(tier),
        ug_collision_layers = core.get_tier_ug_collision_layers(tier, "utu"),
      }
      for _, surf in pairs(game.surfaces) do
        if surf and surf.valid and not surf.name:match("^cfh%-verify") then
          local ents = surf.find_entities_filtered({ type = { "pipe", "pipe-to-ground", "storage-tank" } })
          if #ents >= 10 then
            local dry_ents = 0
            local dry_by_seg = {}
            local wet_fluids = {}
            local chunk_counts = {}
            for i = 1, #ents do
              local e = ents[i]
              if e.valid and (e.fluids_count or 0) >= 1 then
                local cx = math.floor(e.position.x / 32)
                local cy = math.floor(e.position.y / 32)
                local ck = cx .. ":" .. cy
                chunk_counts[ck] = (chunk_counts[ck] or 0) + 1
                local f = e.get_fluid(1)
                local sf = e.has_fluid_segment(1) and e.get_fluid_segment_fluid(1) or nil
                local sflt = e.has_fluid_segment(1) and e.get_fluid_segment_filter(1) or nil
                if f and f.name then
                  wet_fluids[f.name] = (wet_fluids[f.name] or 0) + 1
                elseif sf and sf.name then
                  wet_fluids[sf.name] = (wet_fluids[sf.name] or 0) + 1
                elseif sflt and sflt.name then
                  wet_fluids[sflt.name] = (wet_fluids[sflt.name] or 0) + 1
                else
                  dry_ents = dry_ents + 1
                  if e.has_fluid_segment(1) then
                    local sid = e.get_fluid_segment_id(1)
                    if sid then
                      local rec = dry_by_seg[sid]
                      if not rec then
                        dry_by_seg[sid] = { ent = e, count = 1 }
                      else
                        rec.count = rec.count + 1
                      end
                    end
                  end
                end
              end
            end

            local seg_sizes = {}
            local dry_segs = {}
            for sid, rec in pairs(dry_by_seg) do
              seg_sizes[#seg_sizes + 1] = rec.count
              dry_segs[#dry_segs + 1] = { sid = sid, ent = rec.ent, count = rec.count }
            end
            table.sort(dry_segs, function(a, b) return a.count > b.count end)

            local found_depths = {}
            local found_nodes = {}
            local dead_nodes = {}
            local found_cnt = 0
            local dead_cnt = 0
            local exhausted_cnt = 0
            local sample_n = math.min(#dry_segs, 400)
            local miss_node = { [16] = 0, [32] = 0, [64] = 0, [128] = 0, [256] = 0, [512] = 0 }
            local miss_depth = { [4] = 0, [8] = 0, [16] = 0, [32] = 0, [64] = 0 }
            for i = 1, sample_n do
              local ds = dry_segs[i]
              local fn, fd, fnodes, ex = bench_bfs_from(ds.ent, ds.sid, 2048)
              if fn then
                found_cnt = found_cnt + 1
                found_depths[#found_depths + 1] = fd
                found_nodes[#found_nodes + 1] = fnodes
                for cap in pairs(miss_node) do
                  if fnodes > cap then miss_node[cap] = miss_node[cap] + 1 end
                end
                for cap in pairs(miss_depth) do
                  if fd > cap then miss_depth[cap] = miss_depth[cap] + 1 end
                end
              else
                dead_cnt = dead_cnt + 1
                dead_nodes[#dead_nodes + 1] = fnodes
                if ex then exhausted_cnt = exhausted_cnt + 1 end
              end
            end

            local top_fluid = nil
            local top_fluid_cnt = 0
            for fn, cnt in pairs(wet_fluids) do
              if cnt > top_fluid_cnt then top_fluid = fn; top_fluid_cnt = cnt end
            end

            log(string.format(
              "BENCH surf=%s total=%d dry_ents=%d dry_segs=%d seg_sizes=[%s] sample=%d found=%d dead=%d exhausted=%d",
              surf.name, #ents, dry_ents, #dry_segs, fmt_dist(seg_sizes), sample_n, found_cnt, dead_cnt, exhausted_cnt
            ))
            if found_cnt > 0 then
              log(string.format(
                "BENCH surf=%s found_depth=[%s] found_nodes=[%s]",
                surf.name, fmt_dist(found_depths), fmt_dist(found_nodes)
              ))
              log(string.format(
                "BENCH surf=%s missed_by_node_cap: >16:%d >32:%d >64:%d >128:%d >256:%d >512:%d",
                surf.name, miss_node[16], miss_node[32], miss_node[64], miss_node[128], miss_node[256], miss_node[512]
              ))
              log(string.format(
                "BENCH surf=%s missed_by_depth_cap: >4:%d >8:%d >16:%d >32:%d >64:%d",
                surf.name, miss_depth[4], miss_depth[8], miss_depth[16], miss_depth[32], miss_depth[64]
              ))
            end
            if dead_cnt > 0 then
              log(string.format("BENCH surf=%s dead_nodes=[%s]", surf.name, fmt_dist(dead_nodes)))
            end

            -- Top 3 densest chunks for guide benchmark
            local chunks = {}
            for ck, cnt in pairs(chunk_counts) do
              local xs, ys = ck:match("^(-?%d+):(-?%d+)$")
              chunks[#chunks + 1] = { cx = tonumber(xs), cy = tonumber(ys), cnt = cnt }
            end
            table.sort(chunks, function(a, b) return a.cnt > b.cnt end)
            for ci = 1, math.min(3, #chunks) do
              local ch = chunks[ci]
              local pos = { x = ch.cx * 32 + 16.5, y = ch.cy * 32 + 16.5 }
              bench_guides(surf, pos, held, nil, string.format("%s_hot%d_cnt%d_nil", surf.name, ci, ch.cnt))
              if top_fluid then
                bench_guides(surf, pos, held, top_fluid, string.format("%s_hot%d_cnt%d_pref", surf.name, ci, ch.cnt))
              end
            end
          end
        end
      end
      return true, "real save done"
    end,
  })
end

return { name = "bench_bfs", description = "BFS and guide benchmark", cases = cases }
"""


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--synthetic", action="store_true")
    parser.add_argument("--save", type=str)
    parser.add_argument("--runtime-profile", type=str)
    parser.add_argument("--with-dlc", action="store_true")
    parser.add_argument("--with-mod", action="append", default=[])
    args = parser.parse_args()

    mode = "synthetic" if args.synthetic else "save"
    source = WORKSPACE_ROOT / "mods" / "compact-fluid-handling"
    with tempfile.TemporaryDirectory(prefix="cfh-bench-") as tmp:
        target = Path(tmp) / "compact-fluid-handling"
        shutil.copytree(source, target, ignore=shutil.ignore_patterns(".git", "dev"))
        (target / "tests/manifest.lua").write_text('return { "bench_bfs" }\n')
        (target / "tests/suites/bench_bfs.lua").write_text(
            BENCH_LUA.replace("__BENCH_MODE__", f'"{mode}"')
        )
        paths = factorio_env.load_paths()
        paths["MODS_WORKSPACE_DIR"] = tmp
        factorio_env.load_paths = lambda: paths

        argv = [str(WORKSPACE_ROOT / "tools/test-mod.py"), "compact-fluid-handling", "--no-config-change", "--keep", "-v"]
        if args.runtime_profile:
            argv.extend(["--runtime-profile", args.runtime_profile])
        else:
            argv.extend(["--profile", "base"])
        if args.save:
            argv.extend(["--save", args.save])
        if args.with_dlc:
            argv.append("--with-dlc")
        for m in args.with_mod:
            argv.extend(["--with-mod", m])

        runs_dir = WORKSPACE_ROOT / "runtime" / "runs"
        before_runs = set(runs_dir.iterdir()) if runs_dir.is_dir() else set()

        import io
        from contextlib import redirect_stdout
        buf = io.StringIO()
        sys.argv = argv
        rc = 0
        try:
            with redirect_stdout(buf):
                runpy.run_path(sys.argv[0], run_name="__main__")
        except SystemExit as exc:
            rc = exc.code if isinstance(exc.code, int) else 0
        out = buf.getvalue()
        print(out, end="")
        after_runs = set(runs_dir.iterdir()) if runs_dir.is_dir() else set()
        new_runs = sorted(after_runs - before_runs, key=lambda p: p.stat().st_mtime, reverse=True)
        for run_dir in new_runs[:1]:
            log_file = run_dir / "factorio-current.log"
            if log_file.is_file():
                for ll in log_file.read_text(errors="replace").splitlines():
                    if "BENCH " in ll:
                        print(ll)
        if rc:
            sys.exit(rc)


if __name__ == "__main__":
    main()
