#!/usr/bin/env python3
"""Full interactive Playwright smoke & 60s soak test for tundra-greenhouse Web export.

Starts a local Python http.server on an ephemeral port, launches headless Chromium,
verifies startup <= 10s, runs real keyboard & mouse interactions with programmatic
assertions against window.__tundraState, optionally runs a 60s continuous stability
soak, captures screenshot(s) (>20KB, non-blank), and guarantees process cleanup.
"""

from __future__ import annotations

import argparse
import math
import os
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


def cell_to_screen(cx: int, cy: int) -> tuple[float, float]:
    """Match _center_camera() in main.gd at 1280x720 viewport."""
    tile = 64.0
    cam_x = 22.0 * tile * 0.5 + 88.0  # 792.0
    cam_y = 14.0 * tile * 0.5 + 16.0  # 464.0
    zoom = 0.76
    wx = (cx + 0.5) * tile
    wy = (cy + 0.5) * tile
    sx = (wx - cam_x) * zoom + 640.0
    sy = (wy - cam_y) * zoom + 360.0
    return sx, sy


def get_state(page) -> dict:
    return page.evaluate("() => window.__tundraState || {}")


def assert_check(cond: bool, msg: str, results: list[tuple[bool, str]]) -> None:
    results.append((bool(cond), msg))
    tag = "PASS" if cond else "FAIL"
    print(f"  [{tag}] {msg}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--docs",
        default=str(Path(__file__).resolve().parent.parent / "docs"),
        help="Path to exported Web docs/ directory",
    )
    parser.add_argument(
        "--screenshot",
        required=True,
        help="Main evidence screenshot output path",
    )
    parser.add_argument(
        "--soak-sec",
        type=float,
        default=60.0,
        help="Continuous soak duration in seconds (default 60s)",
    )
    parser.add_argument(
        "--max-startup-sec",
        type=float,
        default=10.0,
        help="Maximum allowed startup time in seconds",
    )
    args = parser.parse_args()

    shot_path = Path(args.screenshot).resolve()
    shot_path.parent.mkdir(parents=True, exist_ok=True)
    port = find_free_port()

    srv = subprocess.Popen(
        [
            sys.executable,
            "-m",
            "http.server",
            str(port),
            "--bind",
            "127.0.0.1",
            "--directory",
            str(Path(args.docs).resolve()),
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )

    results: list[tuple[bool, str]] = []
    console_errors: list[str] = []
    page_errors: list[str] = []
    failed_reqs: list[tuple[str, str]] = []

    try:
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)

        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True)
            try:
                context = browser.new_context(viewport={"width": 1280, "height": 720})
                page = context.new_page()
                page.on(
                    "console",
                    lambda m: console_errors.append(m.text) if m.type == "error" else None,
                )
                page.on("pageerror", lambda e: page_errors.append(str(e)))
                page.on("requestfailed", lambda r: failed_reqs.append((r.url, str(r.failure))))

                url = f"http://127.0.0.1:{port}/index.html"
                print(f"Opening {url} ...")
                t0 = time.perf_counter()
                resp = page.goto(url, wait_until="domcontentloaded", timeout=30000)
                assert_check(resp is not None and resp.status == 200, f"HTTP 200 loaded ({resp.status if resp else None})", results)

                page.wait_for_function("() => !document.getElementById('status')", timeout=30000)
                page.wait_for_function("() => window.__tundraState && window.__tundraState.ready === true", timeout=15000)
                startup_sec = time.perf_counter() - t0
                print(f"Startup completed in {startup_sec:.2f}s")
                assert_check(startup_sec <= args.max_startup_sec, f"Startup <= {args.max_startup_sec:.1f}s (actual {startup_sec:.2f}s)", results)

                # Focus canvas cleanly
                page.mouse.click(640, 360)
                page.wait_for_timeout(500)

                st_init = get_state(page)
                assert_check(st_init.get("crew_alive") == 4, f"Initial crew alive == 4 (got {st_init.get('crew_alive')})", results)
                assert_check(st_init.get("sfx_loaded") == 15, f"15 CC0 SFX streams loaded (got {st_init.get('sfx_loaded')})", results)
                assert_check(
                    st_init.get("tutorial_visible") is True
                    and st_init.get("tutorial_status") == "pending"
                    and st_init.get("tutorial_step_index") == 0
                    and st_init.get("tutorial_step_key") == "heat"
                    and st_init.get("tutorial_total") == 5,
                    f"M4-2 tutorial visible at step 1/5 heat on fresh start (step={st_init.get('tutorial_step')}, key={st_init.get('tutorial_step_key')}, status={st_init.get('tutorial_status')})",
                    results,
                )
                assert_check(
                    int(st_init.get("master_volume_pct", 0)) == 80 and st_init.get("muted") is False,
                    f"M4-1 default master volume 80% and unmuted (vol={st_init.get('master_volume_pct')}, muted={st_init.get('muted')})",
                    results,
                )
                assert_check(int(st_init.get("crop_count", 0)) >= 12, f"M2-1 >=12 crops loaded (got {st_init.get('crop_count')})", results)
                crop_ids = st_init.get("crop_ids", [])
                required_crops = ["glacier_wheat", "permafrost_beet", "crystal_tomato", "glacier_kelp_moss"]
                assert_check(all(c in crop_ids for c in required_crops), f"New M2-1 crops available (staple/root/fruit/medicinal: {required_crops})", results)
                assert_check(int(st_init.get("module_count", 0)) >= 10, f"M2-2 >=10 buildable modules loaded (got {st_init.get('module_count')})", results)
                mod_ids = st_init.get("buildable_modules", [])
                required_mods = ["water_recycler", "co2_generator", "heat_pump", "thermal_wall"]
                assert_check(all(m in mod_ids for m in required_mods), f"New M2-2 modules in build dock ({required_mods})", results)
                assert_check(st_init.get("overlay") == "none", f"Initial overlay == none (got {st_init.get('overlay')})", results)
                assert_check(len(st_init.get("crew_schedules", [])) == 4, f"4 crew shift schedules exposed (got {len(st_init.get('crew_schedules', []))})", results)
                assert_check(int(st_init.get("fresh_lots_count", 0)) >= 2, f"Fresh food lots initialized (got {st_init.get('fresh_lots_count')})", results)
                assert_check(int(st_init.get("event_total", 0)) >= 20 and int(st_init.get("decision_event_count", 0)) >= 17, f"M2-3 event library >=20 with >=17 branch decision events (total={st_init.get('event_total')}, decisions={st_init.get('decision_event_count')})", results)
                assert_check(st_init.get("scenario_id") == "standard_station" and int(st_init.get("scenario_count", 0)) == 3 and int(st_init.get("scenario_days", 0)) == 30 and int(st_init.get("grid_width", 0)) == 22 and int(st_init.get("grid_height", 0)) == 14, f"M2-4 default scenario standard_station 30d 22x14 (id={st_init.get('scenario_id')}, count={st_init.get('scenario_count')}, days={st_init.get('scenario_days')}, grid={st_init.get('grid_width')}x{st_init.get('grid_height')})", results)
                cstates_init = st_init.get("crew_states", [])
                assert_check(
                    len(cstates_init) == 4 and all(len(cs.get("traits", [])) == 2 and cs.get("morale_state") in ("normal", "encouraged", "breakdown") and float(cs.get("efficiency", 0.0)) > 0.0 for cs in cstates_init),
                    f"M3-1 all 4 crew expose 2 traits, morale state and efficiency ({[cs.get('traits') for cs in cstates_init]})",
                    results,
                )
                assert_check(
                    int(st_init.get("achievements_total", 0)) >= 12 and int(st_init.get("save_version", 0)) == 2,
                    f"M3-3/M3-4 HUD exposes {st_init.get('achievements_total')} achievements and save format v{st_init.get('save_version')}",
                    results,
                )
                assert_check(
                    int(st_init.get("chain_count", 0)) >= 4 and len(st_init.get("chain_summaries", [])) == int(st_init.get("chain_count", 0)),
                    f"M3-2 {st_init.get('chain_count')} cross-day event chains loaded and exposed",
                    results,
                )

                # Capture clean main evidence screenshot
                page.screenshot(path=str(shot_path))
                shot_sz = shot_path.stat().st_size
                assert_check(shot_sz > 20 * 1024, f"Main screenshot > 20KB ({shot_sz} bytes)", results)

                # 1. Pause mask toggle (Space)
                page.keyboard.press("Space")
                page.wait_for_timeout(300)
                st_pause = get_state(page)
                assert_check(
                    st_pause.get("paused") is True and st_pause.get("pause_overlay_visible") is True,
                    f"Space pauses game and shows pause overlay (paused={st_pause.get('paused')}, mask={st_pause.get('pause_overlay_visible')})",
                    results,
                )
                page.keyboard.press("Space")
                page.wait_for_timeout(300)
                st_resume = get_state(page)
                assert_check(
                    st_resume.get("paused") is False and st_resume.get("pause_overlay_visible") is False,
                    "Space resumes game and hides pause overlay",
                    results,
                )

                # 2. 4D Microclimate overlay layer switcher (H / L / U / O)
                page.keyboard.press("KeyH")
                page.wait_for_timeout(250)
                st_th = get_state(page)
                assert_check(
                    st_th.get("overlay") == "thermal" and st_th.get("legend_visible") is True,
                    f"KeyH activates thermal overlay + legend (overlay={st_th.get('overlay')})",
                    results,
                )
                page.keyboard.press("KeyL")
                page.wait_for_timeout(250)
                st_li = get_state(page)
                assert_check(
                    st_li.get("overlay") == "light" and st_li.get("legend_visible") is True,
                    f"KeyL switches to light overlay + legend (overlay={st_li.get('overlay')})",
                    results,
                )
                page.keyboard.press("KeyU")
                page.wait_for_timeout(250)
                st_hu = get_state(page)
                assert_check(
                    st_hu.get("overlay") == "humidity" and st_hu.get("legend_visible") is True,
                    f"KeyU switches to humidity overlay + legend (overlay={st_hu.get('overlay')})",
                    results,
                )
                page.keyboard.press("KeyO")
                page.wait_for_timeout(250)
                st_co = get_state(page)
                assert_check(
                    st_co.get("overlay") == "co2" and st_co.get("legend_visible") is True,
                    f"KeyO switches to CO2 overlay + legend (overlay={st_co.get('overlay')})",
                    results,
                )
                page.keyboard.press("KeyO")
                page.wait_for_timeout(250)
                st_no = get_state(page)
                assert_check(
                    st_no.get("overlay") == "none" and st_no.get("legend_visible") is False,
                    "KeyO again returns to normal view and hides legend",
                    results,
                )

                # 3. Collapsible crew detail panel (Tab)
                page.keyboard.press("Tab")
                page.wait_for_timeout(250)
                st_cc = get_state(page)
                assert_check(
                    st_cc.get("crew_collapsed") is True and st_cc.get("crew_list_visible") is False,
                    "Tab collapses crew detail panel",
                    results,
                )
                page.keyboard.press("Tab")
                page.wait_for_timeout(250)
                st_ce = get_state(page)
                assert_check(
                    st_ce.get("crew_collapsed") is False and st_ce.get("crew_list_visible") is True,
                    "Tab expands crew detail panel back",
                    results,
                )

                # 4. Build tool + Hover blocked reason on outdoor snow + Valid build + Demolish + Fixed facility block reason
                page.keyboard.press("Digit3")  # heater (cost 35)
                page.wait_for_timeout(250)
                st_tool = get_state(page)
                assert_check(st_tool.get("tool") == "heater", f"Digit3 selects heater (got {st_tool.get('tool')})", results)

                snow_x, snow_y = cell_to_screen(1, 4)
                page.mouse.move(snow_x, snow_y)
                page.wait_for_timeout(300)
                st_snow = get_state(page)
                assert_check(
                    st_snow.get("hover_blocked") is True and "保温舱" in str(st_snow.get("hover_reason", "")),
                    f"Hovering outdoor snow shows build block reason ({st_snow.get('hover_reason')})",
                    results,
                )

                mat_before = int(st_snow.get("materials", 0))
                in_x, in_y = cell_to_screen(12, 8)
                page.mouse.move(in_x, in_y)
                page.wait_for_timeout(300)
                st_in = get_state(page)
                assert_check(
                    st_in.get("hover_blocked") is False,
                    f"Hovering empty indoor cell (12,8) is buildable (cell={st_in.get('hover_cell')})",
                    results,
                )

                page.mouse.click(in_x, in_y)
                page.wait_for_timeout(350)
                st_built = get_state(page)
                assert_check(
                    int(st_built.get("materials", 0)) == mat_before - 35,
                    f"Clicking (12,8) builds heater and deducts 35 materials ({mat_before} -> {st_built.get('materials')})",
                    results,
                )
                assert_check(
                    st_built.get("tutorial_step_index") == 1 and st_built.get("tutorial_step_key") == "plant",
                    f"M4-2 building heater advances tutorial to step 2/5 plant (step={st_built.get('tutorial_step')}, key={st_built.get('tutorial_step_key')})",
                    results,
                )
                assert_check(
                    int((st_built.get("sfx_play_counts") or {}).get("build", 0)) >= 1,
                    f"M4-1 build action triggers real build SFX (counts={st_built.get('sfx_play_counts')})",
                    results,
                )

                # Demolish mode: check fixed reactor block reason, then demolish newly built heater
                page.keyboard.press("KeyX")
                page.wait_for_timeout(250)
                rx, ry = cell_to_screen(4, 6)
                page.mouse.move(rx, ry)
                page.wait_for_timeout(300)
                st_fix = get_state(page)
                assert_check(
                    st_fix.get("hover_blocked") is True and "固定设施" in str(st_fix.get("hover_reason", "")),
                    f"Demolish hover on fixed reactor shows block reason ({st_fix.get('hover_reason')})",
                    results,
                )

                page.mouse.move(in_x, in_y)
                page.wait_for_timeout(250)
                page.mouse.click(in_x, in_y)
                page.wait_for_timeout(350)
                st_demo = get_state(page)
                expected_after = mat_before - 35 + round(35 * 0.75)
                assert_check(
                    int(st_demo.get("materials", 0)) == expected_after,
                    f"Demolishing heater refunds 75% materials ({st_built.get('materials')} -> {st_demo.get('materials')})",
                    results,
                )

                page.keyboard.press("Escape")
                page.wait_for_timeout(200)
                assert_check(get_state(page).get("tool") == "inspect", "Escape returns to inspect mode", results)

                # 4B. M2-2 new module hotkeys (7/8/9/Q), build water recycler via UI and demolish it
                page.keyboard.press("Digit7")
                page.wait_for_timeout(200)
                assert_check(get_state(page).get("tool") == "water_recycler", f"Digit7 selects water_recycler (got {get_state(page).get('tool')})", results)
                mat_w0 = int(get_state(page).get("materials", 0))
                page.mouse.move(in_x, in_y)
                page.wait_for_timeout(200)
                page.mouse.click(in_x, in_y)
                page.wait_for_timeout(300)
                st_wr = get_state(page)
                assert_check(int(st_wr.get("materials", 0)) == mat_w0 - 38, f"Clicking (12,8) builds water_recycler and deducts 38 materials ({mat_w0} -> {st_wr.get('materials')})", results)
                for key_name, tool_id in (("Digit8", "co2_generator"), ("Digit9", "heat_pump"), ("KeyQ", "thermal_wall")):
                    page.keyboard.press(key_name)
                    page.wait_for_timeout(180)
                    assert_check(get_state(page).get("tool") == tool_id, f"{key_name} selects {tool_id} (got {get_state(page).get('tool')})", results)
                page.keyboard.press("KeyX")
                page.wait_for_timeout(200)
                page.mouse.move(in_x, in_y)
                page.wait_for_timeout(200)
                page.mouse.click(in_x, in_y)
                page.wait_for_timeout(300)
                st_wr_demo = get_state(page)
                assert_check(int(st_wr_demo.get("materials", 0)) == mat_w0 - 38 + 29, f"Demolishing water_recycler refunds 75% materials ({st_wr.get('materials')} -> {st_wr_demo.get('materials')})", results)
                page.keyboard.press("Escape")
                page.wait_for_timeout(200)

                # 5. Per-tile planter crop switch (V), default crop cycle (C) & Mute toggle (M)
                px, py = cell_to_screen(9, 5)  # starter planter
                page.mouse.click(px, py)
                page.wait_for_timeout(250)
                pcrop_before = get_state(page).get("selected_planter_crop")
                page.keyboard.press("KeyV")
                page.wait_for_timeout(250)
                pcrop_after = get_state(page).get("selected_planter_crop")
                assert_check(
                    bool(pcrop_before) and pcrop_after != pcrop_before,
                    f"KeyV switches crop on selected planter (9,5) ({pcrop_before} -> {pcrop_after})",
                    results,
                )

                crop_before = get_state(page).get("selected_crop")
                page.keyboard.press("KeyC")
                page.wait_for_timeout(250)
                crop_after = get_state(page).get("selected_crop")
                assert_check(crop_after != crop_before, f"KeyC switches default crop ({crop_before} -> {crop_after})", results)

                page.keyboard.press("KeyM")
                page.wait_for_timeout(200)
                assert_check(get_state(page).get("muted") is True, "KeyM mutes audio", results)
                page.keyboard.press("KeyM")
                page.wait_for_timeout(200)
                assert_check(get_state(page).get("muted") is False, "KeyM unmutes audio", results)

                # M4-1 volume keys adjust master volume live
                page.keyboard.press("Minus")
                page.wait_for_timeout(200)
                st_vol_down = get_state(page)
                assert_check(int(st_vol_down.get("master_volume_pct", 0)) == 70, f"Minus lowers master volume 80% -> 70% (got {st_vol_down.get('master_volume_pct')})", results)
                page.keyboard.press("Equal")
                page.wait_for_timeout(200)
                st_vol_up = get_state(page)
                assert_check(int(st_vol_up.get("master_volume_pct", 0)) == 80, f"Equal raises master volume 70% -> 80% (got {st_vol_up.get('master_volume_pct')})", results)

                # 5B. M1-3 Module Toggle (E) on starter heater (8, 6) & M1-4 Crew Schedule Panel (J)
                hx, hy = cell_to_screen(8, 6)  # starter heater
                page.mouse.click(hx, hy)
                page.wait_for_timeout(250)
                st_h0 = get_state(page)
                pwr_before = float(st_h0.get("power_use", 0.0))
                page.keyboard.press("KeyE")
                page.wait_for_timeout(250)
                st_h1 = get_state(page)
                assert_check(
                    st_h1.get("selected_module_enabled") is False and float(st_h1.get("power_use", 0.0)) < pwr_before - 7.0,
                    f"KeyE toggles heater off and cuts 8W power ({pwr_before}W -> {st_h1.get('power_use')}W)",
                    results,
                )
                page.keyboard.press("KeyE")
                page.wait_for_timeout(250)
                st_h2 = get_state(page)
                assert_check(
                    st_h2.get("selected_module_enabled") is True and abs(float(st_h2.get("power_use", 0.0)) - pwr_before) < 0.5,
                    f"KeyE re-enables heater and restores power ({st_h2.get('power_use')}W)",
                    results,
                )

                # Open schedule panel (J), click first slot cell for crew 0, verify schedule changes, close with J
                sched_before = get_state(page).get("crew_schedules", [[]])[0][0]
                page.keyboard.press("KeyJ")
                page.wait_for_timeout(300)
                st_j1 = get_state(page)
                assert_check(st_j1.get("schedule_open") is True, "KeyJ opens crew shift schedule panel", results)
                # Click first crew slot button (panel spans x=280..880, y=185..530; row 0 col 1 button around x=505, y=282)
                page.mouse.click(505, 282)
                page.wait_for_timeout(250)
                sched_after = get_state(page).get("crew_schedules", [[]])[0][0]
                assert_check(
                    sched_after != sched_before,
                    f"Clicking schedule cell updates crew 0 dawn shift ({sched_before} -> {sched_after})",
                    results,
                )
                # Click balanced preset button to restore default before soak (around x=675, y=496) or cycle back via Escape/J
                page.keyboard.press("KeyJ")
                page.wait_for_timeout(250)
                assert_check(get_state(page).get("schedule_open") is False, "KeyJ closes crew shift schedule panel", results)

                # Verify crew live duty states are active
                cstates = get_state(page).get("crew_states", [])
                assert_check(
                    len(cstates) == 4 and all(bool(cs.get("state")) for cs in cstates),
                    f"All 4 crew report live work status ({[cs.get('state') for cs in cstates]})",
                    results,
                )

                # 5C. M1-6 Cold Storage (T) & Manual Hot-Meal Cooking (K) + M1-7 Peak Heating Synergy (B)
                st_m6_0 = get_state(page)
                spoil_before = float(st_m6_0.get("spoil_rate_mult", 1.0))
                page.keyboard.press("KeyT")
                page.wait_for_timeout(250)
                st_m6_1 = get_state(page)
                assert_check(
                    st_m6_1.get("cold_storage") is True and float(st_m6_1.get("spoil_rate_mult", 1.0)) < spoil_before,
                    f"KeyT enables cold storage and slows spoilage ({spoil_before:.2f}x -> {st_m6_1.get('spoil_rate_mult')}x)",
                    results,
                )

                food_pre_k = int(st_m6_1.get("food", 0))
                meals_pre_k = int(st_m6_1.get("hot_meals", 0))
                page.keyboard.press("KeyK")
                page.wait_for_timeout(250)
                st_m6_2 = get_state(page)
                assert_check(
                    int(st_m6_2.get("hot_meals", 0)) == meals_pre_k + 1 and int(st_m6_2.get("food", 0)) == food_pre_k - 2,
                    f"KeyK cooks hot meal (-2 fresh -> +1 hot meal: food {food_pre_k}->{st_m6_2.get('food')}, meals {meals_pre_k}->{st_m6_2.get('hot_meals')})",
                    results,
                )

                pwr_pre_b = float(st_m6_2.get("power_use", 0.0))
                page.keyboard.press("KeyB")  # auto -> boost
                page.wait_for_timeout(250)
                st_m7_1 = get_state(page)
                assert_check(
                    st_m7_1.get("peak_heating_mode") == "boost" and st_m7_1.get("peak_heating_active") is True and float(st_m7_1.get("power_use", 0.0)) > pwr_pre_b + 2.0,
                    f"KeyB switches to boost peak heating and raises heater draw ({pwr_pre_b:.1f}W -> {st_m7_1.get('power_use')}W)",
                    results,
                )
                page.keyboard.press("KeyB")  # boost -> eco
                page.wait_for_timeout(180)
                page.keyboard.press("KeyB")  # eco -> auto
                page.wait_for_timeout(200)
                assert_check(get_state(page).get("peak_heating_mode") == "auto", "KeyB cycles back to auto peak heating mode", results)

                # 5D. M2-4 Scenario menu (N) keyboard switching across 3 polar scenarios
                page.keyboard.press("KeyN")
                page.wait_for_timeout(250)
                st_sc_open = get_state(page)
                assert_check(st_sc_open.get("scenario_panel_open") is True, "KeyN opens scenario menu", results)
                page.keyboard.press("Digit2")
                page.wait_for_timeout(350)
                st_sc_out = get_state(page)
                assert_check(
                    st_sc_out.get("scenario_id") == "cold_front_outpost" and int(st_sc_out.get("scenario_days", 0)) == 45 and int(st_sc_out.get("grid_width", 0)) == 20 and int(st_sc_out.get("grid_height", 0)) == 12 and st_sc_out.get("scenario_panel_open") is False,
                    f"Digit2 in scenario menu switches to 寒潮前哨 45d 20x12 (id={st_sc_out.get('scenario_id')}, days={st_sc_out.get('scenario_days')}, grid={st_sc_out.get('grid_width')}x{st_sc_out.get('grid_height')}, panel={st_sc_out.get('scenario_panel_open')})",
                    results,
                )
                page.keyboard.press("KeyN")
                page.wait_for_timeout(200)
                page.keyboard.press("Digit3")
                page.wait_for_timeout(350)
                st_sc_lab = get_state(page)
                assert_check(
                    st_sc_lab.get("scenario_id") == "deep_winter_lab" and int(st_sc_lab.get("target_days", 0)) == 60 and int(st_sc_lab.get("grid_width", 0)) == 26 and int(st_sc_lab.get("grid_height", 0)) == 16 and float(st_sc_lab.get("scenario_outdoor_delta", 0.0)) < -6.0,
                    f"Digit3 switches to 深冬科研站 60d 26x16 colder (id={st_sc_lab.get('scenario_id')}, days={st_sc_lab.get('scenario_days')}, grid={st_sc_lab.get('grid_width')}x{st_sc_lab.get('grid_height')}, outdoor_delta={st_sc_lab.get('scenario_outdoor_delta')})",
                    results,
                )
                page.keyboard.press("KeyN")
                page.wait_for_timeout(200)
                page.keyboard.press("Digit1")
                page.wait_for_timeout(350)
                st_sc_back = get_state(page)
                assert_check(
                    st_sc_back.get("scenario_id") == "standard_station" and int(st_sc_back.get("scenario_days", 0)) == 30 and int(st_sc_back.get("grid_width", 0)) == 22 and int(st_sc_back.get("grid_height", 0)) == 14,
                    f"Digit1 switches back to 标准站 30d 22x14 (id={st_sc_back.get('scenario_id')}, days={st_sc_back.get('scenario_days')})",
                    results,
                )

                # 5D2. M3-5 challenge modes (severe / endless / standard) via scenario panel keys 4/5/6
                page.keyboard.press("KeyN")
                page.wait_for_timeout(250)
                page.keyboard.press("Digit5")
                page.wait_for_timeout(350)
                st_dm_sev = get_state(page)
                assert_check(
                    st_dm_sev.get("difficulty_mode") == "severe" and st_dm_sev.get("difficulty_name") == "严寒" and int(st_dm_sev.get("difficulty_count", 0)) == 3 and float(st_dm_sev.get("outdoor_temp", 0.0)) < float(st_sc_back.get("outdoor_temp", 0.0)) - 3.5,
                    f"Digit5 switches challenge mode to 严寒 with colder outdoor temp (mode={st_dm_sev.get('difficulty_mode')}, outdoor {st_sc_back.get('outdoor_temp')} -> {st_dm_sev.get('outdoor_temp')}℃)",
                    results,
                )
                page.keyboard.press("Digit6")
                page.wait_for_timeout(350)
                st_dm_end = get_state(page)
                assert_check(
                    st_dm_end.get("difficulty_mode") == "endless" and st_dm_end.get("is_endless") is True and int(st_dm_end.get("target_days", -1)) == 0,
                    f"Digit6 switches to 无尽 mode with no deadline (mode={st_dm_end.get('difficulty_mode')}, target_days={st_dm_end.get('target_days')})",
                    results,
                )
                page.keyboard.press("Digit4")
                page.wait_for_timeout(350)
                st_dm_std = get_state(page)
                assert_check(
                    st_dm_std.get("difficulty_mode") == "standard" and st_dm_std.get("is_endless") is False and int(st_dm_std.get("target_days", 0)) == 30 and "pressure_factor" in st_dm_std,
                    f"Digit4 switches back to 标准 mode with 30-day deadline and pressure telemetry (mode={st_dm_std.get('difficulty_mode')}, target_days={st_dm_std.get('target_days')})",
                    results,
                )
                page.keyboard.press("Escape")
                page.wait_for_timeout(250)
                assert_check(get_state(page).get("scenario_panel_open") is False, "Escape closes scenario/difficulty menu", results)

                # 5E. M2-5 4-branch tech tree panel (Y) & live unlock via branch hotkeys
                st_tk_init = get_state(page)
                assert_check(
                    int(st_tk_init.get("tech_count", 0)) == 12 and int(st_tk_init.get("tech_branch_count", 0)) == 4 and int(st_tk_init.get("tech_unlocked_count", -1)) == 0,
                    f"M2-5 tech tree exposes 12 techs across 4 branches (techs={st_tk_init.get('tech_count')}, branches={st_tk_init.get('tech_branch_count')})",
                    results,
                )
                cap_pre_tech = float(st_tk_init.get("battery_capacity", 0.0))
                page.keyboard.press("KeyY")
                page.wait_for_timeout(300)
                st_tk_open = get_state(page)
                assert_check(st_tk_open.get("tech_panel_open") is True, "KeyY opens tech tree panel", results)
                page.keyboard.press("Digit1")
                page.wait_for_timeout(300)
                st_tk_e = get_state(page)
                assert_check(
                    int(st_tk_e.get("tech_unlocked_count", 0)) == 1 and "energy_cells" in (st_tk_e.get("tech_unlocked_ids") or []) and float(st_tk_e.get("battery_capacity", 0.0)) > cap_pre_tech * 1.2,
                    f"Digit1 unlocks energy tier-1 高密储能 and boosts battery capacity live ({cap_pre_tech:.0f} -> {st_tk_e.get('battery_capacity'):.0f}, unlocked={st_tk_e.get('tech_unlocked_ids')})",
                    results,
                )
                page.keyboard.press("Digit2")
                page.wait_for_timeout(300)
                st_tk_a = get_state(page)
                assert_check(
                    int(st_tk_a.get("tech_unlocked_count", 0)) == 2 and "seedling_substrate" in (st_tk_a.get("tech_unlocked_ids") or []) and float(st_tk_a.get("tech_growth_mult", 1.0)) > 1.1,
                    f"Digit2 unlocks agronomy tier-1 育苗基质 and raises growth multiplier live (growth={st_tk_a.get('tech_growth_mult')})",
                    results,
                )
                assert_check(
                    float(st_tk_a.get("research_points", 99.0)) < 12.0 and float(st_tk_a.get("work_hours", 99.0)) < 20.0,
                    f"Tech unlocks deduct research & work-hours (research={st_tk_a.get('research_points')}, work={st_tk_a.get('work_hours')})",
                    results,
                )
                page.keyboard.press("KeyY")
                page.wait_for_timeout(250)
                assert_check(get_state(page).get("tech_panel_open") is False, "KeyY closes tech tree panel", results)
                page.wait_for_timeout(800)
                st_ach_tech = get_state(page)
                ach_ids_tech = list(st_ach_tech.get("achievements_unlocked_ids", []))
                assert_check(
                    "tech_seeker" in ach_ids_tech and int(st_ach_tech.get("achievements_unlocked_count", 0)) >= 1,
                    f"M3-3 unlocking 2 techs unlocks tech_seeker achievement (unlocked={ach_ids_tech})",
                    results,
                )
                assert_check(
                    bool(st_ach_tech.get("achievement_popup_visible", False)) and bool(st_ach_tech.get("achievement_popup_name", "")),
                    f"M3-3 achievement unlock popup is visible ({st_ach_tech.get('achievement_popup_name')})",
                    results,
                )

                # 5F. M2-6 operations statistics & trend panel (P) with live sampling
                page.keyboard.press("KeyP")
                page.wait_for_timeout(300)
                st_p_open = get_state(page)
                assert_check(st_p_open.get("stats_panel_open") is True, "KeyP opens operations stats & trend panel", results)
                page.wait_for_timeout(1400)
                st_p_live = get_state(page)
                assert_check(
                    float(st_p_live.get("total_power_generated", 0.0)) > 0.0 and float(st_p_live.get("total_power_used", 0.0)) > 0.0 and int(st_p_live.get("stat_samples_count", 0)) >= 2 and int(st_p_live.get("stat_history_days", 0)) >= 1,
                    f"M2-6 live stats record power gen/use, trend samples and daily history (gen={st_p_live.get('total_power_generated')}, use={st_p_live.get('total_power_used')}, samples={st_p_live.get('stat_samples_count')}, days={st_p_live.get('stat_history_days')})",
                    results,
                )
                page.keyboard.press("KeyP")
                page.wait_for_timeout(250)
                assert_check(get_state(page).get("stats_panel_open") is False, "KeyP closes stats & trend panel", results)

                # 6. Continuous soak stability test (default 60s) + M1-5 live periodic event forecast & emergency response
                if args.soak_sec > 0:
                    st_soak_start = get_state(page)
                    sim_t0 = float(st_soak_start.get("sim_seconds", 0.0))
                    f0 = int(st_soak_start.get("frame", 0))
                    saw_event_alert = False
                    mitigated_live = False
                    saw_decision = False
                    resolved_decision = False
                    print(f"Running continuous {args.soak_sec:.0f}s stability soak...")
                    soak_t0 = time.perf_counter()
                    while time.perf_counter() - soak_t0 < args.soak_sec:
                        page.wait_for_timeout(2000)
                        st_mid = get_state(page)
                        if st_mid.get("decision_pending"):
                            saw_decision = True
                            page.keyboard.press("Digit1")
                            page.wait_for_timeout(300)
                            st_dec = get_state(page)
                            if st_dec.get("decision_pending") is False and int(st_dec.get("decision_choice_count", 0)) >= 1:
                                resolved_decision = True
                                if int(st_dec.get("modifier_count", 0)) >= 1:
                                    resolved_decision = True
                        if st_mid.get("event_state") in ("forecast", "active"):
                            saw_event_alert = True
                            if not st_mid.get("event_mitigated"):
                                page.keyboard.press("KeyG")
                                page.wait_for_timeout(300)
                                if get_state(page).get("event_mitigated") is True:
                                    mitigated_live = True
                        if console_errors or page_errors:
                            break
                    soak_elapsed = time.perf_counter() - soak_t0
                    st_soak_end = get_state(page)
                    sim_t1 = float(st_soak_end.get("sim_seconds", 0.0))
                    f1 = int(st_soak_end.get("frame", 0))
                    assert_check(
                        saw_event_alert and mitigated_live,
                        f"Periodic hazard forecast/alert triggered during soak and KeyG emergency response mitigated it (state={st_soak_end.get('event_state')}, mitigated={st_soak_end.get('events_mitigated')})",
                        results,
                    )
                    assert_check(
                        saw_decision and resolved_decision,
                        f"M2-3 periodic decision event appeared during soak and Digit1 branch choice applied ongoing modifier (choice_count={st_soak_end.get('decision_choice_count')}, modifiers={st_soak_end.get('modifier_count')})",
                        results,
                    )
                    assert_check(
                        sim_t1 > sim_t0 + max(5.0, args.soak_sec * 0.25) and f1 > f0 + 30,
                        f"Continuous {soak_elapsed:.1f}s soak alive (sim {sim_t0:.1f}s -> {sim_t1:.1f}s, frames +{f1 - f0}, day={st_soak_end.get('day')}, comm={st_soak_end.get('comm_pct')}%, crew={st_soak_end.get('crew_alive')}/4)",
                        results,
                    )

                # 7. M3-4 manual save / load / corruption-free reload persistence via Web user://
                print("Running M3-4 save/load + page reload persistence checks...")
                page.keyboard.press("Escape")
                page.wait_for_timeout(200)
                st_pre_zs = get_state(page)
                built_pre = int(st_pre_zs.get("built_module_count", 0))
                page.keyboard.press("Digit3")
                page.wait_for_timeout(200)
                page.mouse.move(in_x, in_y)
                page.wait_for_timeout(200)
                page.mouse.click(in_x, in_y)
                page.wait_for_timeout(350)
                st_built_zs = get_state(page)
                assert_check(
                    int(st_built_zs.get("built_module_count", 0)) == built_pre + 1,
                    f"Building heater at (12,8) for save test increases built modules ({built_pre} -> {st_built_zs.get('built_module_count')})",
                    results,
                )
                page.keyboard.press("Escape")
                page.wait_for_timeout(150)
                page.keyboard.press("KeyZ")
                page.wait_for_timeout(500)
                st_saved = get_state(page)
                assert_check(
                    st_saved.get("save_exists") is True and st_saved.get("save_valid") is True and st_saved.get("save_kind") == "manual" and int(st_saved.get("save_meta_day", 0)) == int(st_saved.get("day", -1)) and bool(st_saved.get("save_last_ok", False)),
                    f"KeyZ manual-saves to Web user:// (day={st_saved.get('day')}, meta_day={st_saved.get('save_meta_day')}, kind={st_saved.get('save_kind')}, built={st_saved.get('built_module_count')})",
                    results,
                )
                saved_day = int(st_saved.get("day", 0))
                saved_built = int(st_saved.get("built_module_count", 0))
                saved_sim_sec = float(st_saved.get("sim_seconds", 0.0))
                # mutate after save: demolish the heater at (12,8)
                page.keyboard.press("KeyX")
                page.wait_for_timeout(200)
                page.mouse.move(in_x, in_y)
                page.wait_for_timeout(200)
                page.mouse.click(in_x, in_y)
                page.wait_for_timeout(350)
                st_demo_zs = get_state(page)
                assert_check(
                    int(st_demo_zs.get("built_module_count", 0)) == saved_built - 1,
                    f"Demolishing after save changes built modules ({saved_built} -> {st_demo_zs.get('built_module_count')})",
                    results,
                )
                page.keyboard.press("Escape")
                page.wait_for_timeout(150)
                page.keyboard.press("F9")
                page.wait_for_timeout(500)
                st_loaded = get_state(page)
                assert_check(
                    bool(st_loaded.get("save_last_ok", False)) and int(st_loaded.get("built_module_count", -1)) == saved_built and int(st_loaded.get("day", -1)) == saved_day,
                    f"F9 loads manual save and restores grid & day (built={st_loaded.get('built_module_count')}/{saved_built}, day={st_loaded.get('day')}/{saved_day})",
                    results,
                )
                st_before_reload = get_state(page)
                ach_before_reload = int(st_before_reload.get("achievements_unlocked_count", 0))
                ach_ids_before = list(st_before_reload.get("achievements_unlocked_ids", []))
                page.keyboard.press("Minus")
                page.wait_for_timeout(150)
                page.keyboard.press("Minus")
                page.wait_for_timeout(150)
                page.keyboard.press("KeyM")
                page.wait_for_timeout(250)
                st_audio_before_reload = get_state(page)
                assert_check(
                    int(st_audio_before_reload.get("master_volume_pct", 0)) == 60 and st_audio_before_reload.get("muted") is True,
                    f"M4-1 pre-reload audio state vol=60% muted=true (got vol={st_audio_before_reload.get('master_volume_pct')}%, muted={st_audio_before_reload.get('muted')})",
                    results,
                )
                page.wait_for_timeout(900)
                page.reload(wait_until="domcontentloaded")
                page.wait_for_function("() => !document.getElementById('status')", timeout=30000)
                page.wait_for_function("() => window.__tundraState && window.__tundraState.ready === true", timeout=15000)
                page.wait_for_timeout(600)
                st_reloaded = get_state(page)
                assert_check(
                    st_reloaded.get("muted") is True and int(st_reloaded.get("master_volume_pct", 0)) == 60,
                    f"M4-1 page reload restores persisted volume=60% & muted=true from user:// (vol={st_reloaded.get('master_volume_pct')}%, muted={st_reloaded.get('muted')})",
                    results,
                )
                page.keyboard.press("KeyM")
                page.wait_for_timeout(200)
                page.keyboard.press("Equal")
                page.wait_for_timeout(150)
                page.keyboard.press("Equal")
                page.wait_for_timeout(200)
                st_audio_restored = get_state(page)
                assert_check(
                    st_audio_restored.get("muted") is False and int(st_audio_restored.get("master_volume_pct", 0)) == 80,
                    f"M4-1 audio controls restore unmuted 80% after reload (vol={st_audio_restored.get('master_volume_pct')}%, muted={st_audio_restored.get('muted')})",
                    results,
                )
                assert_check(
                    st_reloaded.get("save_loaded_on_start") is True and int(st_reloaded.get("built_module_count", 0)) == saved_built and float(st_reloaded.get("sim_seconds", 0.0)) >= saved_sim_sec - 2.0 and int(st_reloaded.get("day", 0)) >= saved_day,
                    f"Page reload auto-restores user:// save (loaded={st_reloaded.get('save_loaded_on_start')}, built={st_reloaded.get('built_module_count')}/{saved_built}, sim={st_reloaded.get('sim_seconds')}/{saved_sim_sec:.1f}s, day={st_reloaded.get('day')}/{saved_day})",
                    results,
                )
                assert_check(
                    int(st_reloaded.get("achievements_unlocked_count", 0)) == ach_before_reload and int(st_reloaded.get("achievements_unlocked_count", 0)) >= 2 and all(aid in list(st_reloaded.get("achievements_unlocked_ids", [])) for aid in ach_ids_before),
                    f"Page reload keeps unlocked achievements persisted in user:// (count={st_reloaded.get('achievements_unlocked_count')}, ids={st_reloaded.get('achievements_unlocked_ids')})",
                    results,
                )

                # 8. M4-2 interactive 5-step tutorial: skip / replay / real actions / persistence
                print("Running M4-2 tutorial skip/replay & 5-step interaction checks...")
                page.keyboard.press("Escape")
                page.wait_for_timeout(200)
                for _ in range(3):
                    if get_state(page).get("decision_pending"):
                        page.keyboard.press("Digit1")
                        page.wait_for_timeout(250)
                st_tut_pre = get_state(page)
                if st_tut_pre.get("tutorial_visible"):
                    page.keyboard.press("KeyI")
                    page.wait_for_timeout(250)
                    st_tut_sk = get_state(page)
                else:
                    st_tut_sk = st_tut_pre
                assert_check(
                    st_tut_sk.get("tutorial_visible") is False and st_tut_sk.get("tutorial_status") == "skipped" and st_tut_sk.get("tutorial_skipped") is True,
                    f"M4-2 KeyI/panel toggle skips guide and hides it (status={st_tut_sk.get('tutorial_status')}, visible={st_tut_sk.get('tutorial_visible')})",
                    results,
                )
                page.keyboard.press("KeyI")
                page.wait_for_timeout(300)
                st_tut0 = get_state(page)
                assert_check(
                    st_tut0.get("tutorial_visible") is True and st_tut0.get("tutorial_status") == "pending" and st_tut0.get("tutorial_step_index") == 0 and st_tut0.get("tutorial_step_key") == "heat",
                    f"M4-2 replay restarts tutorial at step 1/5 heat (step={st_tut0.get('tutorial_step')}, key={st_tut0.get('tutorial_step_key')})",
                    results,
                )
                def dismiss_pending_decision() -> None:
                    for _ in range(3):
                        if get_state(page).get("decision_pending"):
                            page.keyboard.press("Digit1")
                            page.wait_for_timeout(300)

                # Step 1: build heater at a free indoor cell near (13,9)
                st_tut1 = get_state(page)
                for cx, cy in ((13, 9), (12, 9), (11, 9), (13, 8)):
                    if st_tut1.get("tutorial_step_index", 0) >= 1:
                        break
                    dismiss_pending_decision()
                    page.keyboard.press("Digit3")
                    page.wait_for_timeout(200)
                    sx, sy = cell_to_screen(cx, cy)
                    page.mouse.move(sx, sy)
                    page.wait_for_timeout(250)
                    page.mouse.click(sx, sy)
                    page.wait_for_timeout(400)
                    st_tut1 = get_state(page)
                assert_check(
                    st_tut1.get("tutorial_step_index") == 1 and st_tut1.get("tutorial_step_key") == "plant",
                    f"M4-2 step1 build heater advances to step2 plant (step={st_tut1.get('tutorial_step')}, key={st_tut1.get('tutorial_step_key')}, built={st_tut1.get('built_module_count')})",
                    results,
                )
                # Step 2: build planter at a free indoor cell (14,9)
                st_tut2 = get_state(page)
                for cx, cy in ((14, 9), (15, 9), (16, 9), (15, 8), (16, 8), (16, 7)):
                    if st_tut2.get("tutorial_step_index", 0) >= 2:
                        break
                    dismiss_pending_decision()
                    page.keyboard.press("Digit1")
                    page.wait_for_timeout(200)
                    px2, py2 = cell_to_screen(cx, cy)
                    page.mouse.move(px2, py2)
                    page.wait_for_timeout(250)
                    page.mouse.click(px2, py2)
                    page.wait_for_timeout(400)
                    st_tut2 = get_state(page)
                assert_check(
                    st_tut2.get("tutorial_step_index") == 2 and st_tut2.get("tutorial_step_key") == "speed",
                    f"M4-2 step2 build planter advances to step3 speed (step={st_tut2.get('tutorial_step')}, key={st_tut2.get('tutorial_step_key')}, tool={st_tut2.get('tool')}, built={st_tut2.get('built_module_count')}, mats={st_tut2.get('materials')}, hover={st_tut2.get('hover_cell')} blocked={st_tut2.get('hover_blocked')} {st_tut2.get('hover_reason')})",
                    results,
                )
                # Step 3: speed via Space pause/resume
                dismiss_pending_decision()
                page.keyboard.press("Escape")
                page.wait_for_timeout(150)
                page.keyboard.press("Space")
                page.wait_for_timeout(300)
                st_tut3 = get_state(page)
                assert_check(
                    st_tut3.get("tutorial_step_index") == 3 and st_tut3.get("tutorial_step_key") == "harvest",
                    f"M4-2 step3 speed change advances to step4 harvest (step={st_tut3.get('tutorial_step')}, key={st_tut3.get('tutorial_step_key')})",
                    results,
                )
                page.keyboard.press("Space")
                page.wait_for_timeout(250)
                # Step 4: harvest a mature starter planter via inspect click
                dismiss_pending_decision()
                st_tut4 = get_state(page)
                harvested = False
                cand_cells = ((10, 6), (11, 5), (9, 5), (10, 5))
                for _round in range(3):
                    if harvested or st_tut4.get("tutorial_step_index", 0) >= 4:
                        break
                    for cx, cy in cand_cells:
                        if st_tut4.get("tutorial_step_index", 0) >= 4:
                            harvested = True
                            break
                        dismiss_pending_decision()
                        qx, qy = cell_to_screen(cx, cy)
                        page.mouse.click(qx, qy)
                        page.wait_for_timeout(400)
                        st_tut4 = get_state(page)
                        if st_tut4.get("tutorial_step_index", 0) >= 4:
                            harvested = True
                            break
                if not harvested:
                    for _ in range(14):
                        page.wait_for_timeout(1000)
                        st_wait = get_state(page)
                        if st_wait.get("decision_pending"):
                            page.keyboard.press("Digit1")
                            page.wait_for_timeout(250)
                        if float(st_wait.get("speed", 0.0)) <= 0.01:
                            page.keyboard.press("Space")
                        for cx, cy in cand_cells:
                            if get_state(page).get("decision_pending"):
                                page.keyboard.press("Digit1")
                                page.wait_for_timeout(250)
                            qx, qy = cell_to_screen(cx, cy)
                            page.mouse.click(qx, qy)
                            page.wait_for_timeout(300)
                            st_tut4 = get_state(page)
                            if st_tut4.get("tutorial_step_index", 0) >= 4:
                                harvested = True
                                break
                        if harvested:
                            break
                assert_check(
                    harvested and st_tut4.get("tutorial_step_index") == 4 and st_tut4.get("tutorial_step_key") == "comm",
                    f"M4-2 step4 harvest mature planter advances to step5 comm (step={st_tut4.get('tutorial_step')}, key={st_tut4.get('tutorial_step_key')}, counts={st_tut4.get('sfx_play_counts')})",
                    results,
                )
                assert_check(
                    int((st_tut4.get("sfx_play_counts") or {}).get("harvest", 0)) >= 1,
                    f"M4-1 Web harvest triggers harvest SFX (counts={st_tut4.get('sfx_play_counts')})",
                    results,
                )
                # Step 5: comm repair progress ticks to completion
                st_tut5 = st_tut4
                for _ in range(40):
                    if st_tut5.get("tutorial_status") == "completed":
                        break
                    if float(st_tut5.get("speed", 0.0)) <= 0.01:
                        page.keyboard.press("Space")
                    if st_tut5.get("decision_pending"):
                        page.keyboard.press("Digit1")
                        page.wait_for_timeout(250)
                    page.wait_for_timeout(500)
                    st_tut5 = get_state(page)
                assert_check(
                    st_tut5.get("tutorial_status") == "completed" and st_tut5.get("tutorial_visible") is False and st_tut5.get("tutorial_completed") is True,
                    f"M4-2 step5 comm progress completes tutorial & hides guide (status={st_tut5.get('tutorial_status')}, comm={st_tut5.get('comm_pct')}%)",
                    results,
                )
                page.wait_for_timeout(1800)
                page.reload(wait_until="domcontentloaded")
                page.wait_for_function("() => !document.getElementById('status')", timeout=30000)
                page.wait_for_function("() => window.__tundraState && window.__tundraState.ready === true", timeout=15000)
                page.wait_for_timeout(500)
                st_tut_reload = get_state(page)
                assert_check(
                    st_tut_reload.get("tutorial_status") == "completed" and st_tut_reload.get("tutorial_visible") is False and st_tut_reload.get("tutorial_completed") is True,
                    f"M4-2 page reload keeps tutorial completed & hidden (status={st_tut_reload.get('tutorial_status')}, visible={st_tut_reload.get('tutorial_visible')})",
                    results,
                )
                page.keyboard.press("KeyI")
                page.wait_for_timeout(300)
                st_tut_replay = get_state(page)
                assert_check(
                    st_tut_replay.get("tutorial_status") == "pending" and st_tut_replay.get("tutorial_visible") is True and st_tut_replay.get("tutorial_step_index") == 0,
                    f"M4-2 KeyI replays completed tutorial from step 1/5 (status={st_tut_replay.get('tutorial_status')}, step={st_tut_replay.get('tutorial_step')})",
                    results,
                )

                # M4-3 static base-map cache + MultiMesh entity batching + F3 perf overlay
                page.wait_for_timeout(1300)
                st_perf = get_state(page)
                assert_check(
                    int(st_perf.get("render_batch_layers", 0)) >= 2 and int(st_perf.get("render_batch_instances", 0)) > 0,
                    f"M4-3 module/crop sprites batched into MultiMesh layers (layers={st_perf.get('render_batch_layers')}, instances={st_perf.get('render_batch_instances')})",
                    results,
                )
                assert_check(
                    int(st_perf.get("render_particles", 0)) == 140 and int(st_perf.get("render_entities", 0)) == 140 + int(st_perf.get("render_batch_instances", 0)),
                    f"M4-3 default scene renders 140 snow particles + batched entities (entities={st_perf.get('render_entities')})",
                    results,
                )
                assert_check(
                    int(st_perf.get("static_base_builds", 99)) <= 3,
                    f"M4-3 static base map cached across frames (builds={st_perf.get('static_base_builds')})",
                    results,
                )
                page.keyboard.press("F3")
                page.wait_for_timeout(300)
                st_perf_on = get_state(page)
                assert_check(st_perf_on.get("perf_overlay_visible") is True, "M4-3 F3 toggles perf overlay on", results)
                page.keyboard.press("F3")
                page.wait_for_timeout(300)
                st_perf_off = get_state(page)
                assert_check(st_perf_off.get("perf_overlay_visible") is False, "M4-3 F3 toggles perf overlay off", results)

            finally:
                browser.close()

        assert_check(len(console_errors) == 0, f"Console errors == 0 (got {len(console_errors)})", results)
        assert_check(len(page_errors) == 0, f"Page errors == 0 (got {len(page_errors)})", results)
        assert_check(len(failed_reqs) == 0, f"Failed requests == 0 (got {len(failed_reqs)})", results)

        for err in console_errors:
            print(f"  [console.error] {err}")
        for err in page_errors:
            print(f"  [pageerror] {err}")
        for u, f in failed_reqs:
            print(f"  [requestfailed] {u} -> {f}")

        passed = sum(1 for ok, _ in results if ok)
        failed = sum(1 for ok, _ in results if not ok)
        print(f"Playwright smoke summary: {passed} passed, {failed} failed")
        return 0 if failed == 0 else 1
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=5)
        except subprocess.TimeoutExpired:
            srv.kill()
            srv.wait()


if __name__ == "__main__":
    raise SystemExit(main())
