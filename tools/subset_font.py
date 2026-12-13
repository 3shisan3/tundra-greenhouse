#!/usr/bin/env python3
"""Subset NotoSansSC-Medium.otf from E:\\Dev\\Assets\\noto-sans-sc-medium
to include only characters used in tundra-greenhouse scripts/data/project + ASCII.

Run using project .venv:
  .\\.venv\\Scripts\\python.exe tools\\subset_font.py
"""

from __future__ import annotations

import glob
import string
from pathlib import Path
from fontTools.subset import Subsetter, Options, load_font, save_font

PROJECT_ROOT = Path(__file__).resolve().parent.parent
SRC_FONT = Path(r"E:\Dev\Assets\noto-sans-sc-medium\NotoSansSC-Medium.otf")
OUT_FONT = PROJECT_ROOT / "assets" / "fonts" / "NotoSansSC-Subset.otf"

EXTRA_CHARS = (
    "冰原暖房极地苔原温室站有限电力热量种植作物照顾四名队员撑过三十个寒夜日修好通讯"
    "种植架暖灯电加热器除湿器储能电池休息舱热电核心通讯塔储粮炊事舱保温壁地板雪原"
    "建材合金零件食物口粮水份湿度光照温度均温室外室内蓄电功率发电耗电净功率瓦度"
    "清晨白昼黄昏寒夜时段天数进度修复维修建造拆除检视暂停继续重开倍速热力视图静音"
    "极寒芽菜冻原马铃薯霜莓苔藓生长中成熟可收获空槽播种施肥浇水低温休眠冻伤过冷"
    "左键右键中键滚轮平移缩放快捷键操作提示无法超出边界占用固定建筑材料不足返还"
    "林寒苏暖陈默叶晴机电农艺后勤饱食体温士气精力状态正常寒冷饥饿待命巡检"
    "胜利失败结束重新开始确定取消关闭提示说明概览详情面板"
    "℃°％·—：，。！？（）【】《》、×＋－／｜→←↑↓★▲▼"
)


def collect_chars() -> set[str]:
    chars: set[str] = set(string.printable)
    chars.update(EXTRA_CHARS)
    patterns = [
        str(PROJECT_ROOT / "scripts" / "*.gd"),
        str(PROJECT_ROOT / "data" / "*.json"),
        str(PROJECT_ROOT / "project.godot"),
    ]
    for pat in patterns:
        for path in glob.glob(pat):
            text = Path(path).read_text(encoding="utf-8", errors="ignore")
            for ch in text:
                if ord(ch) >= 32:
                    chars.add(ch)
    return chars


def main() -> int:
    if not SRC_FONT.is_file():
        raise FileNotFoundError(f"Source font missing: {SRC_FONT}")
    OUT_FONT.parent.mkdir(parents=True, exist_ok=True)
    chars = collect_chars()
    unicodes = sorted(ord(c) for c in chars)
    print(f"Collected {len(unicodes)} unique characters ({sum(1 for u in unicodes if u > 127)} non-ASCII)")

    font = load_font(str(SRC_FONT), Options())
    opts = Options()
    opts.layout_features = ["*"]
    opts.hinting = False
    opts.desubroutinize = True
    subsetter = Subsetter(options=opts)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)
    save_font(font, str(OUT_FONT), opts)
    font.close()

    sz = OUT_FONT.stat().st_size
    print(f"Saved subset font: {OUT_FONT} ({sz} bytes, {sz / 1024:.1f} KB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
