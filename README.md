# 冰原暖房（tundra-greenhouse）

> 在冰封苔原的温室站里，用有限电力与热量种植作物、照顾四名队员，撑过三十个极夜日并修好通讯。

- **在线试玩**：https://3shisan3.github.io/tundra-greenhouse/
- **仓库**：https://github.com/3shisan3/tundra-greenhouse
- **技术栈**：Godot 4.7.2 + GDScript（2D / `gl_compatibility` / Web nothreads 导出）
- **当前阶段**：M4 打磨与发布已完成（M0 骨架与核心循环、M1 生存系统、M2 内容扩展、M3 深度、M4-1 音效混音、M4-2 五步引导、M4-3 性能缓存与 MultiMesh 压测、M4-4 Windows 桌面端导出、M4-5 文档与许可定稿、M4-6 发布前全量复核全部交付）

## 操作说明

- **镜头**：`W/A/S/D` 或方向键、鼠标右键/中键拖拽平移；滚轮缩放；点击右侧队员卡片定位镜头
- **建造模块**：`1` 种植架、`2` 暖灯、`3` 加热器、`4` 除湿器、`5` 储能舱、`6` 休息舱、`7` 水循环机、`8` CO2发生器、`9` 地源热泵、`Q` 保温隔墙，左键放置，悬停底栏或格子显示成本、效果与建造受阻原因；右键或 `Esc`/`0` 返回检视
- **水循环/富碳/热泵/保温隔墙**：水循环机每秒回水 +1.35 并降低全站灌溉耗水 25%（多台叠加至 50%）；CO2 发生器将半径 3 格稳定提升至 980ppm 富碳带；地源热泵仅耗 5W 即可持续输出大量热量（半径 3 格）且寒夜温和增热；保温隔墙零耗电阻隔跨格热传导并削减贴窗/气闸门边界热损（故障后失效）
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
- **运营统计与趋势**：按 `P` 或点状态条「统计」按钮打开统计面板，实时展示累计发电/耗电、粮食产出/消耗（含腐败）、收获次数与口粮、故障与维修次数、烹餐次数、成就与事件链进度，并以最近 1 秒采样绘制电力净收支/生鲜库存/累计故障趋势图及近 4 天日统计
- **队员特质与士气（M3-1）**：4 名队员各有 1 条正面特质与 1 条负面特质（林寒「铁腕工匠/沉默寡言」、苏暖「绿手指/体寒」、陈默「暖胃大厨/易焦虑」、叶晴「乐观播音员/夜猫子」），作用于对应作业效率、体温/饥饿消耗、士气恢复与鼓舞阈值；队员卡显示实时效率百分比与士气状态（稳定/鼓舞/崩溃），士气 `<18`（陈默 `<22`）触发崩溃（效率 ×0.55），达到阈值（默认 85，林寒 93）触发鼓舞（×1.15）并弹出提示
- **多阶段事件链（M3-2）**：4 条跨日因果事件链（轨道信标链 第2天 / 霜霉蔓延链 第3天 / 南极家书链 第4天 / 反应堆余热链 第5天）各含 2 个阶段，间隔 2 天；第一阶段抉择会改变第二阶段实际生效的资源/士气/通讯/体温效果，并导向 4 种不同结局（深空回声、侥幸抢通等），共用事件抉择弹窗，进度可在统计面板查看
- **成就系统（M3-3）**：`data/achievements.json` 共 15 项成就（初雪收获、仓廪初实、电力自主、暖胃热餐、妙手回春、零故障运行、科技萌芽/先驱、抉择老手、风暴克星、士气如虹、信号破冰、极夜十日、凯旋信号、全员归航），达成后底部弹出成就横幅并播放音效，进度写入 `user://tundra_achievements.json` 跨刷新持久化
- **存档与读档（M3-4）**：`Z` 手动存档、`F9` 读档，顶部「存/读」按钮；每进入新的一天日末自动存档到 `user://tundra_save.json`（格式 v2、SHA-256 校验和、时间戳与摘要）；版本不符或文件损坏/校验失败会被拒绝而不覆盖当前对局；刷新页面（或桌面重启）自动读取存档完整恢复网格、资源、科技、事件链、特质士气与统计；重置/切换场景或难度会清除旧档；URL 支持 `?scenario=<id>&mode=<id>`
- **挑战模式与压力曲线（M3-5）**：场景菜单 `N` 内按 `1/2/3` 选场景，`4/5/6` 选挑战模式——标准（标准压力）、严寒（室外 -6℃、磨损 ×1.3、事件更密、腐败 ×1.15）、无尽（无期限、压力持续递增）；随天数推进寒潮降温/夜间骤降/设备磨损压力曲线逐日增强，状态条显示「寒潮压力%」
- **音效与混音（M4-1）**：建造、拆除、收获、做饭、模块故障、极地寒潮风暴、胜利、失败等真实 CC0 音效接入实际事件；状态条提供主音量滑块（0–100%），`-` / `=` 微调音量，`M` 或顶栏「音效」按钮静音；主音量与静音状态持久化到 `user://audio_settings.json`，刷新后保持
- **新手引导（M4-2）**：5 步交互引导「建热源 → 种作物 → 调速观察 → 收获 → 修通讯」，按实际操作自动检测并推进；左下引导面板可按「跳过」或「重看」，`I` 键 / 左上「引导[I]」按钮可收起或从第 1 步重看；进度持久化到 `user://tundra_tutorial.json`
- **性能压测与监测（M4-3）**：静态底图（雪地/岩块/墙体/地板）缓存到独立 `StaticBaseLayer`，只在场景切换或时段色调变化时重建；模块与作物精灵通过 `EntityBatchLayer` 按贴图合并为 11 层 MultiMesh 批量绘制（13 个实例），雪花粒子为 640 实例 MultiMesh（压测模式）；按 `F3` 开关性能浮层（实时 FPS、粒子/实体/批次数、静态底图重建次数、内存、节点/孤儿数），URL 追加 `?stress=1` 进入 640 粒子压测场景
- **视图、面板与速度**：`Space` 暂停/恢复（显示暂停遮罩）、底栏切换 `停`/`1x`/`2x`、`H` 温度热力层、`L` 光照层、`U` 湿度层、`O` CO2 浓度层、`Tab` 折叠/展开队员详情、`M` 静音、`F3` 性能浮层、`R` 重置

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
python "E:\Dev\Games\tundra-greenhouse\tools\playwright_smoke.py" --docs "E:\Dev\Games\tundra-greenhouse\docs" --screenshot "E:\Dev\Games\ops\evidence\tundra-greenhouse-20261219.png" --soak-sec 60

# 7. 导出 Windows Desktop（产物 exe/pck 只留本地 artifacts/，.gitignore 已排除，不进仓库）
New-Item -ItemType Directory -Force artifacts | Out-Null
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\tundra-greenhouse" --export-release "Windows Desktop" "E:\Dev\Games\tundra-greenhouse\artifacts\tundra-greenhouse.exe"
# 实测运行桌面端（600 帧后自动退出，退出码 0；OpenGL 3.3 NVIDIA RTX 5080）
.\artifacts\tundra-greenhouse.exe --quit-after 600

# 8. M4-3 真实渲染 60s 性能压测（640 MultiMesh 雪粒 + 13 批量实体 = 653 实体/粒子）
python "E:\Dev\Games\tundra-greenhouse\tools\perf_stress.py" --headed --seconds 60 --screenshot "E:\Dev\Games\ops\evidence\tundra-greenhouse-perf-20261219.png" --evidence "E:\Dev\Games\ops\evidence\tundra-greenhouse-perf-20261219.json"

# 9. M3-6 数值平衡自动化回归（30/45/60 天场景，约 3 分钟，22 项断言）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\tundra-greenhouse" --script "res://tools/balance_regression.gd"
```

## 性能预算与桌面端实测（M4-3 / M4-4）

- **静态底图缓存**：`scripts/static_base_layer.gd` 将 22×14=308 格雪地/岩块/墙体/地板烘焙到独立 CanvasItem 保留绘制列表，`scripts/greenhouse_view.gd` 每帧只做签名比对；60.1s 压测中仅因时段色调切换重建 4 次（非逐帧重绘）。
- **MultiMesh 批量绘制**：`scripts/entity_batch_layer.gd` 把模块与作物精灵按贴图合并为 11 个 MultiMeshInstance2D 批次（13 实例），仅在建造/拆除/故障/生长阶段变化时重建（60s 内重建 4 次）；雪花为 140 实例（默认）/ 640 实例（`?stress=1`）MultiMesh，逐帧更新变换与颜色。
- **真实渲染 60s 压测**（Web 导出 + Playwright Chromium 有头窗口，OpenGL 硬件渲染，`ops/evidence/tundra-greenhouse-perf-20261219.json`）：640 粒子 + 13 批量实体 = **653 实体/粒子**，连续 60.1s，Godot 平均 **171.1 FPS**、1s 最低 127.3 FPS、P5 160.9 FPS（目标 60 FPS）；JS 堆 50.0MB → 33.2MB（GC 波动，末 20s +9.7MB）、对象数 +36（末 20s +11）、孤儿节点 0、0 console error / 0 pageerror / 0 failed request，截图 482,120B。
- **Windows 桌面端**：`export_presets.cfg` 新增 `Windows Desktop` preset（x86_64、独立 pck、console wrapper），导出 `artifacts/tundra-greenhouse.exe`（109,170,176B）+ `artifacts/tundra-greenhouse.pck`（920,064B），仅本地保留不进 git；实测启动 1.8s 时窗口标题为「冰原暖房」、OpenGL API 3.3.0 NVIDIA GeForce RTX 5080，`--quit-after 600` 正常退出码 0，无 GDScript 报错（仅沙箱环境禁止写 `user://` 日志/着色器缓存与读取系统证书库的引擎环境提示）。

## 目录结构

- `data/`：JSON 配置表（`config.json`、`modules.json`、`crops.json`、`crew.json`（含 8 条正负特质）、`events.json` 23 个灾害/抉择事件、`scenarios.json` 3 个极地场景、`tech.json` 4 分支 12 项科技树、`achievements.json` 15 项成就、`difficulty.json` 3 种挑战模式、`chains.json` 4 条跨日事件链）
- `scripts/`：扁平数组网格、电热与作物模拟、存档管理 `save_manager.gd`、成就管理 `achievement_manager.gd`、静态底图缓存 `static_base_layer.gd`、MultiMesh 实体批处理 `entity_batch_layer.gd`、雪花 MultiMesh 粒子、HUD 与自检脚本
- `assets/`：复用于共享库的 CC0 美术/图标/音效与 OFL 字体子集（逐文件许可见 [LICENSES.md](LICENSES.md)，82 个第三方文件全覆盖）
- `docs/`：Web nothreads 导出产物（含空 `.gdignore` 防止回扫）
- `tools/`：素材复制、字体子集化、Playwright 冒烟、M4-3 性能压测与 M3-6 数值平衡回归脚本
- `artifacts/`：Windows 桌面端本地导出目录（`tundra-greenhouse.exe` / `.pck`，已 gitignore，不进仓库）

## 许可

本项目原创代码采用 MIT 许可；所有第三方美术、图标、音效与字体来源及许可详见 [LICENSES.md](LICENSES.md)。
