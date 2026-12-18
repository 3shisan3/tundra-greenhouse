#!/usr/bin/env python3
"""Copy selected CC0 assets from E:\\Dev\\Assets into project assets/ and generate LICENSES.md."""

from __future__ import annotations

import shutil
from pathlib import Path

ASSETS_LIB = Path(r"E:\Dev\Assets")
PROJECT_ROOT = Path(__file__).resolve().parent.parent

PACKS = {
    "kenney-sci-fi-rts": (
        "Kenney Sci-Fi RTS",
        "Kenney",
        "https://kenney.nl/assets/sci-fi-rts",
        "CC0 1.0",
    ),
    "kenney-sokoban": (
        "Kenney Sokoban",
        "Kenney",
        "https://kenney.nl/assets/sokoban",
        "CC0 1.0",
    ),
    "kenney-game-icons": (
        "Kenney Game Icons",
        "Kenney",
        "https://kenney.nl/assets/game-icons",
        "CC0 1.0",
    ),
    "kenney-interface-sounds": (
        "Kenney Interface Sounds",
        "Kenney",
        "https://kenney.nl/assets/interface-sounds",
        "CC0 1.0",
    ),
    "oga-8bit-sfx-512": (
        "512 Sound Effects (8-bit style)",
        "SubspaceAudio",
        "https://opengameart.org/content/512-sound-effects-8-bit-style",
        "CC0 1.0",
    ),
}

# (dest_rel_in_project, pack_id, src_rel_in_pack)
FILE_MAP: list[tuple[str, str, str]] = [
    # Tiles & selection
    ("assets/sprites/tiles/snow_a.png", "kenney-sci-fi-rts", "PNG/Retina/Tile/scifiTile_13.png"),
    ("assets/sprites/tiles/snow_b.png", "kenney-sci-fi-rts", "PNG/Retina/Tile/scifiTile_14.png"),
    ("assets/sprites/tiles/floor_deck_a.png", "kenney-sokoban", "PNG/Default size/Ground/ground_06.png"),
    ("assets/sprites/tiles/floor_deck_b.png", "kenney-sokoban", "PNG/Default size/Ground/ground_03.png"),
    ("assets/sprites/tiles/wall_bulkhead.png", "kenney-sokoban", "PNG/Default size/Blocks/block_02.png"),
    ("assets/sprites/tiles/wall_insulated.png", "kenney-sokoban", "PNG/Default size/Blocks/block_06.png"),
    ("assets/sprites/tiles/select_frame.png", "kenney-sokoban", "PNG/Default size/Environment/environment_03.png"),
    ("assets/sprites/tiles/hover_frame.png", "kenney-sokoban", "PNG/Default size/Environment/environment_16.png"),
    # Environment & crops
    ("assets/sprites/env/ice_rock_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_09.png"),
    ("assets/sprites/env/ice_rock_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_10.png"),
    ("assets/sprites/env/ice_rock_3.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_11.png"),
    ("assets/sprites/env/crop_stage_0.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_20.png"),
    ("assets/sprites/env/crop_stage_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_14.png"),
    ("assets/sprites/env/crop_stage_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_15.png"),
    ("assets/sprites/env/crop_berry_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_18.png"),
    ("assets/sprites/env/crop_berry_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_19.png"),
    ("assets/sprites/env/crop_moss_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_01.png"),
    ("assets/sprites/env/crop_moss_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_12.png"),
    ("assets/sprites/env/crop_gold_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_13.png"),
    ("assets/sprites/env/crop_spire_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_16.png"),
    ("assets/sprites/env/crop_spire_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_17.png"),
    ("assets/sprites/env/crop_root_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_02.png"),
    ("assets/sprites/env/crop_root_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_04.png"),
    ("assets/sprites/env/crop_bulb_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_03.png"),
    ("assets/sprites/env/crop_medic_1.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_06.png"),
    ("assets/sprites/env/crop_medic_2.png", "kenney-sci-fi-rts", "PNG/Retina/Environment/scifiEnvironment_07.png"),
    # Station fixed hubs & buildable modules
    ("assets/sprites/modules/reactor.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_08.png"),
    ("assets/sprites/modules/comm_tower.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_16.png"),
    ("assets/sprites/modules/kitchen_hub.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_06.png"),
    ("assets/sprites/modules/planter_empty.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_14.png"),
    ("assets/sprites/modules/planter_grown.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_15.png"),
    ("assets/sprites/modules/grow_lamp.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_13.png"),
    ("assets/sprites/modules/heater.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_03.png"),
    ("assets/sprites/modules/dehumidifier.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_01.png"),
    ("assets/sprites/modules/battery.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_11.png"),
    ("assets/sprites/modules/rest_pod.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_10.png"),
    ("assets/sprites/modules/water_recycler.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_05.png"),
    ("assets/sprites/modules/co2_generator.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_12.png"),
    ("assets/sprites/modules/heat_pump.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_02.png"),
    ("assets/sprites/modules/thermal_wall.png", "kenney-sci-fi-rts", "PNG/Retina/Structure/scifiStructure_07.png"),
    # Crew sprites
    ("assets/sprites/crew/crew_blue.png", "kenney-sci-fi-rts", "PNG/Retina/Unit/scifiUnit_01.png"),
    ("assets/sprites/crew/crew_orange.png", "kenney-sci-fi-rts", "PNG/Retina/Unit/scifiUnit_13.png"),
    ("assets/sprites/crew/crew_green.png", "kenney-sci-fi-rts", "PNG/Retina/Unit/scifiUnit_25.png"),
    ("assets/sprites/crew/crew_yellow.png", "kenney-sci-fi-rts", "PNG/Retina/Unit/scifiUnit_37.png"),
    # UI icons
    ("assets/icons/ico_power.png", "kenney-game-icons", "PNG/White/1x/power.png"),
    ("assets/icons/ico_pause.png", "kenney-game-icons", "PNG/White/1x/pause.png"),
    ("assets/icons/ico_play.png", "kenney-game-icons", "PNG/White/1x/buttonStart.png"),
    ("assets/icons/ico_fast.png", "kenney-game-icons", "PNG/White/1x/fastForward.png"),
    ("assets/icons/ico_trash.png", "kenney-game-icons", "PNG/White/1x/trashcan.png"),
    ("assets/icons/ico_wrench.png", "kenney-game-icons", "PNG/White/1x/wrench.png"),
    ("assets/icons/ico_crew.png", "kenney-game-icons", "PNG/White/1x/multiplayer.png"),
    ("assets/icons/ico_warning.png", "kenney-game-icons", "PNG/White/1x/warning.png"),
    ("assets/icons/ico_audio_on.png", "kenney-game-icons", "PNG/White/1x/audioOn.png"),
    ("assets/icons/ico_audio_off.png", "kenney-game-icons", "PNG/White/1x/audioOff.png"),
    ("assets/icons/ico_return.png", "kenney-game-icons", "PNG/White/1x/return.png"),
    ("assets/icons/ico_info.png", "kenney-game-icons", "PNG/White/1x/information.png"),
    ("assets/icons/ico_arrow_up.png", "kenney-game-icons", "PNG/White/1x/arrowUp.png"),
    ("assets/icons/ico_arrow_down.png", "kenney-game-icons", "PNG/White/1x/arrowDown.png"),
    ("assets/icons/ico_layer.png", "kenney-game-icons", "PNG/White/1x/contrast.png"),
    ("assets/icons/ico_signal.png", "kenney-game-icons", "PNG/White/1x/signal3.png"),
    ("assets/icons/ico_schedule.png", "kenney-game-icons", "PNG/White/1x/menuList.png"),
    ("assets/icons/ico_gear.png", "kenney-game-icons", "PNG/White/1x/gear.png"),
    ("assets/icons/ico_check.png", "kenney-game-icons", "PNG/White/1x/checkmark.png"),
    ("assets/icons/ico_door.png", "kenney-game-icons", "PNG/White/1x/door.png"),
    ("assets/icons/ico_alert.png", "kenney-game-icons", "PNG/White/1x/exclamation.png"),
    ("assets/icons/ico_grid.png", "kenney-game-icons", "PNG/White/1x/menuGrid.png"),
    # Audio SFX
    ("assets/audio/sfx_click.ogg", "kenney-interface-sounds", "Audio/click_002.ogg"),
    ("assets/audio/sfx_select.ogg", "kenney-interface-sounds", "Audio/select_002.ogg"),
    ("assets/audio/sfx_toggle.ogg", "kenney-interface-sounds", "Audio/toggle_001.ogg"),
    ("assets/audio/sfx_build.ogg", "kenney-interface-sounds", "Audio/confirmation_001.ogg"),
    ("assets/audio/sfx_demolish.ogg", "kenney-interface-sounds", "Audio/drop_002.ogg"),
    ("assets/audio/sfx_harvest.ogg", "kenney-interface-sounds", "Audio/confirmation_003.ogg"),
    ("assets/audio/sfx_error.ogg", "kenney-interface-sounds", "Audio/error_004.ogg"),
    ("assets/audio/sfx_day.ogg", "kenney-interface-sounds", "Audio/bong_001.ogg"),
    ("assets/audio/sfx_fault.ogg", "kenney-interface-sounds", "Audio/glitch_002.ogg"),
    ("assets/audio/sfx_repair.ogg", "kenney-interface-sounds", "Audio/confirmation_002.ogg"),
    ("assets/audio/sfx_alert.ogg", "kenney-interface-sounds", "Audio/error_008.ogg"),
    ("assets/audio/sfx_cook.ogg", "kenney-interface-sounds", "Audio/confirmation_004.ogg"),
    # M4-1 added SFX: storm (CC0 noise), victory/defeat (Kenney Interface)
    ("assets/audio/sfx_storm.wav", "oga-8bit-sfx-512", "General Sounds/Weird Sounds/sfx_sound_noise.wav"),
    ("assets/audio/sfx_victory.ogg", "kenney-interface-sounds", "Audio/maximize_006.ogg"),
    ("assets/audio/sfx_defeat.ogg", "kenney-interface-sounds", "Audio/minimize_006.ogg"),
]


def main() -> int:
    total_bytes = 0
    rows: list[str] = []
    for dest_rel, pack_id, src_rel in FILE_MAP:
        src = ASSETS_LIB / pack_id / src_rel
        if not src.is_file():
            raise FileNotFoundError(f"Missing asset: {src}")
        dest = PROJECT_ROOT / dest_rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dest)
        total_bytes += dest.stat().st_size
        pack_name, author, url, lic = PACKS[pack_id]
        rows.append(f"| `{dest_rel}` | {pack_name} (`{src_rel}`) | {url} | {author} | {lic} |")

    # Add font subset row (generated by tools/subset_font.py)
    rows.append(
        "| `assets/fonts/NotoSansSC-Subset.otf` | Noto Sans SC Medium (Subset of `NotoSansSC-Medium.otf`) | "
        "https://github.com/notofonts/noto-cjk | Google / Adobe (Noto CJK Project) | SIL OFL 1.1 |"
    )

    lines = [
        "# 第三方素材与字体许可清单（LICENSES）",
        "",
        "本项目（冰原暖房 / `tundra-greenhouse`）原创代码采用 MIT 许可；以下所有第三方美术、图标、音效与字体均来自共享素材库 `E:\\Dev\\Assets\\` 且满足合规白名单（CC0 / OFL）。",
        "",
        f"共登记第三方文件 **{len(rows)}** 个（CC0 素材 {len(FILE_MAP)} 个 + OFL 字体子集 1 个）。",
        "",
        "| 项目内路径 | 素材包与原文件 | 官方来源 URL | 作者 | 许可 |",
        "|---|---|---|---|---|",
        *rows,
        "",
        "## 字体许可声明（SIL Open Font License 1.1）",
        "",
        "- `assets/fonts/NotoSansSC-Subset.otf` 为 `NotoSansSC-Medium.otf`（Google / Adobe Noto CJK Project）使用 `fontTools` 按本项目界面字符集生成的子集文件，遵循 SIL Open Font License 1.1（OFL-1.1），保留原作者版权声明并允许随本项目分发。",
        "",
    ]
    (PROJECT_ROOT / "LICENSES.md").write_text("\n".join(lines), encoding="utf-8")
    print(f"Copied {len(FILE_MAP)} assets ({total_bytes / 1024:.1f} KB) and generated LICENSES.md ({len(rows)} entries).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
