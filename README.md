# 冰原暖房（tundra-greenhouse）

> 在冰封苔原的温室站里，用有限电力与热量种植作物、照顾四名队员，撑过三十个极夜日并修好通讯。

- **在线试玩**：https://3shisan3.github.io/tundra-greenhouse/
- **仓库**：https://github.com/3shisan3/tundra-greenhouse
- **技术栈**：Godot 4.7.2 + GDScript（2D / `gl_compatibility` / Web nothreads 导出）
- **当前阶段**：M0（骨架与核心循环）

## 操作说明

- **镜头**：`W/A/S/D` 或方向键、鼠标右键/中键拖拽平移；滚轮缩放
- **建造模块**：`1` 种植架、`2` 暖灯、`3` 加热器、`4` 除湿器、`5` 储能舱、`6` 休息舱，左键放置，右键或 `Esc`/`0` 返回检视
- **拆除**：`X` 键切换拆除模式，左键拆除自建模块（返还 75% 建材；站内固定设施不可拆）
- **收获与换种**：检视模式下左键点击成熟种植架（金色脉冲框）收获口粮与副产建材；`C` 键切换默认作物品种
- **视图与速度**：`Space` 暂停/恢复、顶栏切换 `1x`/`2x`、`H` 切换温度热力图、`M` 静音、`R` 重置

## 本地构建与验收命令（PowerShell）

```powershell
# 1. 生成中文字体子集（使用项目局部 .venv）
E:\Dev\Games\tundra-greenhouse\.venv\Scripts\python.exe tools\subset_font.py

# 2. Headless 导入资产
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\tundra-greenhouse" --import

# 3. Headless 自动化自检
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\tundra-greenhouse" --script "res://scripts/headless_self_check.gd"

# 4. Headless 启动运行验证
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\tundra-greenhouse" --quit-after 300

# 5. 导出 Web（nothreads，输出至 docs/）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\tundra-greenhouse" --export-release "Web"

# 6. 本地 HTTP + Playwright 无头 Chromium 冒烟与截图
python "E:\Dev\Games\ops\smoke\godot-hello\smoke_check.py" --docs "E:\Dev\Games\tundra-greenhouse\docs" --screenshot "E:\Dev\Games\ops\evidence\tundra-greenhouse-smoke.png"
```

## 目录结构

- `data/`：JSON 配置表（`config.json`、`modules.json`、`crops.json`、`crew.json`）
- `scripts/`：扁平数组网格、电热与作物模拟、批量渲染与 `MultiMeshInstance2D` 雪花粒子、HUD 与自检脚本
- `assets/`：复用于共享库的 CC0 美术/图标/音效与 OFL 字体子集（逐文件许可见 [LICENSES.md](LICENSES.md)）
- `docs/`：Web nothreads 导出产物（含空 `.gdignore` 防止回扫）
- `tools/`：素材复制与字体子集化脚本

## 许可

本项目原创代码采用 MIT 许可；所有第三方美术、图标、音效与字体来源及许可详见 [LICENSES.md](LICENSES.md)。
