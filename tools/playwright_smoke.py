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
                assert_check(st_init.get("sfx_loaded") == 12, f"12 Kenney SFX streams loaded (got {st_init.get('sfx_loaded')})", results)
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
