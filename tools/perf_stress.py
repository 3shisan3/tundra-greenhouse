#!/usr/bin/env python3
"""M4-3 real-rendering performance stress test for tundra-greenhouse Web export.

Launches the exported Web build in Chromium with ?stress=1 (640 MultiMesh snow
particles + MultiMesh batched module/crop entities + cached static base map),
runs for N seconds of real WebGL rendering, samples Godot's own per-second FPS /
memory / object counters plus an independent requestAnimationFrame counter and
performance.memory heap, writes JSON evidence + screenshot, and verifies no leak.
"""

from __future__ import annotations

import argparse
import json
import socket
import subprocess
import sys
import time
from pathlib import Path
from playwright.sync_api import sync_playwright


def find_free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--docs", default=str(Path(__file__).resolve().parent.parent / "docs"))
    parser.add_argument("--seconds", type=float, default=60.0)
    parser.add_argument("--screenshot", required=True)
    parser.add_argument("--evidence", required=True)
    parser.add_argument("--headed", action="store_true", help="Run headed Chromium (hardware GPU if available)")
    args = parser.parse_args()

    shot_path = Path(args.screenshot).resolve()
    shot_path.parent.mkdir(parents=True, exist_ok=True)
    ev_path = Path(args.evidence).resolve()
    ev_path.parent.mkdir(parents=True, exist_ok=True)
    port = find_free_port()

    srv = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", str(Path(args.docs).resolve())],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    console_errors: list[str] = []
    page_errors: list[str] = []
    failed_reqs: list[tuple[str, str]] = []
    samples: list[dict] = []
    raf_samples: list[dict] = []
    result = 0
    try:
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)

        with sync_playwright() as p:
            launch_args = [
                "--enable-webgl",
                "--ignore-gpu-blocklist",
                "--enable-unsafe-swiftshader",
                "--disable-background-timer-throttling",
                "--disable-renderer-backgrounding",
                "--disable-backgrounding-occluded-windows",
            ]
            browser = p.chromium.launch(headless=not args.headed, args=launch_args)
            try:
                context = browser.new_context(viewport={"width": 1280, "height": 720})
                page = context.new_page()
                page.on("console", lambda m: console_errors.append(m.text) if m.type == "error" else None)
                page.on("pageerror", lambda e: page_errors.append(str(e)))
                page.on("requestfailed", lambda r: failed_reqs.append((r.url, str(r.failure))))

                url = f"http://127.0.0.1:{port}/index.html?stress=1&scenario=standard_station&v={int(time.time())}"
                print(f"Opening {url} ...")
                t0 = time.perf_counter()
                page.goto(url, wait_until="domcontentloaded", timeout=30000)
                page.wait_for_function(
                    "() => window.__tundraState && window.__tundraState.ready === true && window.__tundraPerf && window.__tundraPerf.ready === true",
                    timeout=25000,
                )
                startup = time.perf_counter() - t0
                print(f"Startup ready in {startup:.2f}s")

                page.evaluate(
                    """() => {
                        window.__rafPerf = { frames: 0, last: performance.now(), start: performance.now() };
                        const loop = () => {
                            const now = performance.now();
                            window.__rafPerf.frames += 1;
                            window.__rafPerf.last = now;
                            requestAnimationFrame(loop);
                        };
                        requestAnimationFrame(loop);
                    }"""
                )

                run_t0 = time.perf_counter()
                next_sample = run_t0
                shot_taken = False
                last_raf_frames = 0
                while True:
                    now = time.perf_counter()
                    if now >= next_sample:
                        snap = page.evaluate(
                            """() => ({
                            perf: window.__tundraPerf || {},
                            raf: window.__rafPerf || {},
                            heap: (performance && performance.memory) ? performance.memory.usedJSHeapSize : -1,
                            heapTotal: (performance && performance.memory) ? performance.memory.totalJSHeapSize : -1,
                            state: window.__tundraState || {}
                        })"""
                        )
                        elapsed = now - run_t0
                        raf = snap.get("raf", {})
                        raf_frames = int(raf.get("frames", 0))
                        dt = max(now - (run_t0 + (len(samples))), 0.001)
                        raf_fps = (raf_frames - last_raf_frames) / dt
                        last_raf_frames = raf_frames
                        perf = snap.get("perf", {})
                        last = perf.get("last_sample", {}) or {}
                        rec = {
                            "wall_t": round(elapsed, 2),
                            "godot_elapsed": perf.get("elapsed"),
                            "godot_avg_fps": perf.get("avg_fps"),
                            "godot_fps_1s": last.get("fps"),
                            "raf_fps": round(raf_fps, 2),
                            "raf_total_frames": raf_frames,
                            "mem_mb": last.get("mem_mb"),
                            "js_heap_mb": round(float(snap.get("heap", -1)) / 1048576.0, 2) if snap.get("heap", -1) > 0 else -1,
                            "objects": last.get("objects"),
                            "orphans": last.get("orphans"),
                            "draw_calls": last.get("draw_calls"),
                            "primitives": last.get("primitives"),
                            "entities": last.get("entities"),
                            "particles": last.get("particles"),
                            "batch_instances": last.get("batch_instances"),
                            "static_base_builds": last.get("static_base_builds"),
                            "stress_mode": snap.get("state", {}).get("stress_mode"),
                            "render": perf.get("render", {}),
                        }
                        samples.append(rec)
                        if int(elapsed) % 10 == 0:
                            print(
                                f"  t={elapsed:5.1f}s godot_fps={rec['godot_fps_1s']} raf_fps={rec['raf_fps']} "
                                f"heap={rec['js_heap_mb']}MB static={rec['mem_mb']}MB obj={rec['objects']} "
                                f"entities={rec['entities']} base_builds={rec['static_base_builds']}"
                            )
                        if not shot_taken and elapsed >= min(5.0, args.seconds * 0.5):
                            page.screenshot(path=str(shot_path))
                            shot_taken = True
                        next_sample += 1.0
                    if now - run_t0 >= args.seconds:
                        break
                    page.wait_for_timeout(100)

                final_perf = page.evaluate("() => window.__tundraPerf || {}")
                final_state = page.evaluate("() => window.__tundraState || {}")
                total_wall = time.perf_counter() - run_t0
            finally:
                browser.close()

        # Analyze
        fps_1s = [float(s["godot_fps_1s"]) for s in samples if s.get("godot_fps_1s") is not None]
        raf_fps_list = [float(s["raf_fps"]) for s in samples]
        heaps = [float(s["js_heap_mb"]) for s in samples if s.get("js_heap_mb") is not None and s["js_heap_mb"] > 0]
        mems = [float(s["mem_mb"]) for s in samples if s.get("mem_mb") is not None]
        objs = [int(s["objects"]) for s in samples if s.get("objects") is not None]
        orphans = [int(s["orphans"]) for s in samples if s.get("orphans") is not None]
        builds = [int(s["static_base_builds"]) for s in samples if s.get("static_base_builds") is not None]
        entities = [int(s["entities"]) for s in samples if s.get("entities") is not None]
        particles = [int(s["particles"]) for s in samples if s.get("particles") is not None]

        avg_fps = sum(fps_1s) / len(fps_1s) if fps_1s else 0.0
        min_fps = min(fps_1s) if fps_1s else 0.0
        p5_fps = sorted(fps_1s)[max(0, int(len(fps_1s) * 0.05) - 1)] if fps_1s else 0.0
        avg_raf = sum(raf_fps_list) / len(raf_fps_list) if raf_fps_list else 0.0
        heap_start = heaps[0] if heaps else -1
        heap_end = heaps[-1] if heaps else -1
        heap_growth = heap_end - heap_start if heaps else 0.0
        heap_tail_growth = (heaps[-1] - heaps[max(0, len(heaps) - 21)]) if len(heaps) >= 2 else 0.0
        mem_growth = (mems[-1] - mems[0]) if len(mems) >= 2 else 0.0
        obj_growth = (objs[-1] - objs[0]) if len(objs) >= 2 else 0
        obj_tail_growth = (objs[-1] - objs[max(0, len(objs) - 21)]) if len(objs) >= 2 else 0
        max_orphans = max(orphans) if orphans else 0
        shot_sz = shot_path.stat().st_size if shot_path.exists() else 0

        checks: list[tuple[bool, str]] = []
        checks.append((startup <= 10.0, f"Startup <= 10s ({startup:.2f}s)"))
        checks.append((total_wall >= args.seconds - 1.0, f"Real rendering ran {total_wall:.1f}s >= {args.seconds:.0f}s"))
        checks.append((bool(final_state.get("stress_mode")), "Stress mode active in exported Web build"))
        checks.append((bool(particles) and min(particles) >= 500, f"Real rendered particles >= 500 (min {min(particles) if particles else 0})"))
        checks.append((bool(entities) and min(entities) >= 500, f"Real rendered entities+particles >= 500 (min {min(entities) if entities else 0})"))
        checks.append((bool(builds) and max(builds) <= max(12, int(args.seconds / 5)), f"Static base map cached (rebuilt {max(builds) if builds else 0} times in {len(builds)}s, only on day-slot tint change; not per-frame)"))
        checks.append((len(fps_1s) >= int(args.seconds * 0.8), f"Collected {len(fps_1s)} per-second FPS samples"))
        checks.append((avg_fps >= 55.0, f"Godot avg FPS target 60 (avg {avg_fps:.1f}, min1s {min_fps:.1f}, p5 {p5_fps:.1f})"))
        checks.append((avg_raf >= 20.0, f"Browser rAF loop alive during render (avg {avg_raf:.1f}/s)"))
        checks.append((bool(heaps) and heap_end > 0 and heap_growth <= 25.0 and heap_tail_growth <= 12.0, f"JS heap no leak (start {heap_start:.1f}MB -> end {heap_end:.1f}MB, growth {heap_growth:+.1f}MB, last20s {heap_tail_growth:+.1f}MB)"))
        if mems and mems[0] > 0.1:
            checks.append((abs(mem_growth) <= 8.0, f"Godot static memory stable ({mems[0]:.1f}MB -> {mems[-1]:.1f}MB, growth {mem_growth:+.1f}MB)"))
        else:
            checks.append((True, "Godot static memory monitor n/a on Web (JS heap + object/orphan counts tracked instead)"))
        checks.append((obj_growth <= 100 and obj_tail_growth <= 20 and max_orphans == 0, f"Objects stable / no node leak (total growth {obj_growth:+d}, last20s {obj_tail_growth:+d}, max orphans {max_orphans})"))
        checks.append((shot_sz > 20 * 1024, f"Evidence screenshot > 20KB ({shot_sz} bytes)"))
        checks.append((len(console_errors) == 0, f"Console errors == 0 (got {len(console_errors)})"))
        checks.append((len(page_errors) == 0, f"Page errors == 0 (got {len(page_errors)})"))
        checks.append((len(failed_reqs) == 0, f"Failed requests == 0 (got {len(failed_reqs)})"))

        print("\n=== M4-3 performance stress summary ===")
        for ok, msg in checks:
            print(f"  [{'PASS' if ok else 'FAIL'}] {msg}")
        for e in console_errors[:5]:
            print(f"  [console.error] {e}")
        for e in page_errors[:5]:
            print(f"  [pageerror] {e}")

        summary = {
            "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
            "mode": "headed" if args.headed else "headless",
            "seconds": total_wall,
            "startup_sec": round(startup, 2),
            "avg_fps": round(avg_fps, 2),
            "min_fps_1s": round(min_fps, 2),
            "p5_fps_1s": round(p5_fps, 2),
            "avg_raf_fps": round(avg_raf, 2),
            "heap_start_mb": round(heap_start, 2),
            "heap_end_mb": round(heap_end, 2),
            "heap_growth_mb": round(heap_growth, 2),
            "heap_tail20s_growth_mb": round(heap_tail_growth, 2),
            "godot_mem_start_mb": round(mems[0], 2) if mems else 0.0,
            "godot_mem_end_mb": round(mems[-1], 2) if mems else 0.0,
            "object_growth": obj_growth,
            "object_tail20s_growth": obj_tail_growth,
            "max_orphans": max_orphans,
            "particles": min(particles) if particles else 0,
            "entities_total": min(entities) if entities else 0,
            "static_base_builds_max": max(builds) if builds else 0,
            "screenshot": str(shot_path),
            "screenshot_bytes": shot_sz,
            "checks": [{"ok": bool(ok), "msg": msg} for ok, msg in checks],
            "samples": samples,
            "final_render": final_perf.get("render", {}),
        }
        ev_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"Evidence JSON written: {ev_path}")
        result = 0 if all(ok for ok, _ in checks) else 1
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=5)
        except subprocess.TimeoutExpired:
            srv.kill()
            srv.wait()
    return result


if __name__ == "__main__":
    raise SystemExit(main())
