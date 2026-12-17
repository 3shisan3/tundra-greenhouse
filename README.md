# 冰原暖房（tundra-greenhouse）

> 在冰封苔原的温室站里，用有限电力与热量种植作物、照顾四名队员，撑过三十个极夜日并修好通讯。

- **在线试玩**：https://3shisan3.github.io/tundra-greenhouse/
- **仓库**：https://github.com/3shisan3/tundra-greenhouse
- **技术栈**：Godot 4.7.2 + GDScript（2D / `gl_compatibility` / Web nothreads 导出）
- **当前阶段**：M3（深度；M0 骨架与核心循环、M1 生存系统、M2 内容扩展 M2-1..M2-6 已全部交付）

## 操作说明

- **镜头**：`W/A/S/D` 或方向键、鼠标右键/中键拖拽平移；滚轮缩放；点击右侧队员卡片定位镜头
- **建造模块**：`1` 种植架、`2` 暖灯、`3` 加热器、`4` 除湿器、`5` 储能舱、`6` 休息舱、`7` 水循环机、`8` CO2发生器、`9` 地源热泵、`Q` 保温隔墙，左键放置，悬停底栏或格子显示成本、效果与建造受阻原因；右键或 `Esc`/`0` 返回检视
- **水循环/富碳/热泵/保温隔墙**：水循环机每秒回水 +1.35 并降低全站灌溉耗水 25%（多台叠加至 50%）；CO2 发生器将半径 3 格稳定提升至 980ppm 富碳带；地源热泵仅耗 5W 输出 14.5 热量且寒夜温和增热；保温隔墙零耗电阻隔跨格热传导并削减贴窗/气闸门边界热损（故障后失效）
- **拆除**：`X` 键切换拆除模式，悬停显示返还建材或不可拆除原因，左键拆除自建模块（返还 75% 建材；站内固定设施不可拆）
- **收获与换种**：检视模式下左键点击成熟种植架（金色脉冲框）收获生鲜口粮与副产建材；选中种植架按 `V` 或点右侧按钮按格切换 13 种作物（主粮/抗寒根茎/高士气果蔬/药用苔藓，各有温光湿 CO2 偏好与专属收获效果）；`C` 键切换默认作物品种
- **模块检修与启停**：选中自建模块后按 `F`（或点检视面板按钮）消耗建材保养/抢修故障模块，按 `E` 停机节能或重新启用；双击故障模块可直接抢修
- **队员分时排班**：按 `J` 或点顶栏/队员卡「排班」打开 4 队员 × 4 时段排班表（农耕/炊事/维修/通讯/休整），含专长加成（★+35%）与一键预设，队员按网格寻路执行并显示实时作业状态
- **灾害预警与应急处置**：周期预告并触发极地寒潮风暴、电网过载波动与低温静电故障潮；预警/爆发期按 `G` 或点状态条按钮消耗建材提前备防/应急处置
- **生鲜保质、冷储与热餐**：收获生鲜分批计保质期，按 `T` 开关储粮冷柜（+2W 降温 10℃ 显著延缓腐败）；按 `K` 或由炊事班将 2 份生鲜烹制为 1 份热餐（大幅提升饱食/体温/士气，食用热餐不重复扣生鲜）
- **夜间渡峰供暖**：寒夜室外骤降且采光窗/气闸门边界散热加剧，按 `B` 切换加热器与储能协同渡峰模式（智能渡峰/强制增热/节能保温）
- **事件抉择与持续效果**：每局会周期弹出环境/设备/队员抉择事件（共 20 个，含即时资源/队员效果与 1.2~2 天持续修正：生长、耗电、发电、磨损、热损、腐败、士气恢复、通讯/维修效率等）；按 `1`/`2` 或点击弹窗按钮选择分支，有效果飘字与剩余天数显示；URL 支持 `?scenario=<id>` 指定开局场景
- **极地场景切换**：按 `N` 或点状态条「场景」按钮打开场景菜单（`1` 标准站 30 天 22×14 / `2` 寒潮前哨 45 天 20×12 更冷、事件更密 / `3` 深冬科研站 60 天 26×16 极寒长线），可在开局与对局中随时切换并重置进度
- **科技升级树**：按 `Y` 或点状态条「科技」按钮打开 4 分支科技面板（能源：高密储能/反应堆调优/智能电网；农艺：育苗基质/水肥滴灌/丰收优选；环控：隔热涂层/热泵调优/微气候中枢；通讯：信号滤波/队员轮训/深空协议），消耗研究点与工时解锁并立即生效；研究点由通讯值守与基础研究累积、工时由队员作业累积，面板内按 `1/2/3/4` 可解锁对应分支下一项
- **运营统计与趋势**：按 `P` 或点状态条「统计」按钮打开统计面板，实时展示累计发电/耗电、粮食产出/消耗（含腐败）、收获次数与口粮、故障与维修次数、烹餐次数，并以最近 1 秒采样绘制电力净收支/生鲜库存/累计故障趋势图及近 4 天日统计
- **视图、面板与速度**：`Space` 暂停/恢复（显示暂停遮罩）、底栏切换 `停`/`1x`/`2x`、`H` 温度热力层、`L` 光照层、`U` 湿度层、`O` CO2 浓度层、`Tab` 折叠/展开队员详情、`M` 静音、`R` 重置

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

# 6. 本地 HTTP + Playwright 无头 Chromium 全交互冒烟与 60s 稳态验证
python "E:\Dev\Games\tundra-greenhouse\tools\playwright_smoke.py" --docs "E:\Dev\Games\tundra-greenhouse\docs" --screenshot "E:\Dev\Games\ops\evidence\tundra-greenhouse-20261217.png" --soak-sec 60
```

## 目录结构

- `data/`：JSON 配置表（`config.json`、`modules.json`、`crops.json`、`crew.json`、`events.json` 23 个灾害/抉择事件、`scenarios.json` 3 个极地场景、`tech.json` 4 分支 12 项科技树）
- `scripts/`：扁平数组网格、电热与作物模拟、批量渲染与 `MultiMeshInstance2D` 雪花粒子、HUD 与自检脚本
- `assets/`：复用于共享库的 CC0 美术/图标/音效与 OFL 字体子集（逐文件许可见 [LICENSES.md](LICENSES.md)）
- `docs/`：Web nothreads 导出产物（含空 `.gdignore` 防止回扫）
- `tools/`：素材复制与字体子集化脚本

## 许可

本项目原创代码采用 MIT 许可；所有第三方美术、图标、音效与字体来源及许可详见 [LICENSES.md](LICENSES.md)。
