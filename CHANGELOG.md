# Changelog

All notable changes to SimuNanju are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/).

## [1.7.0] - 2026-12-11

### Changed — 自动布局/精修布局直接改当前模型
菜单里不再有"预览副本"：`自动布局`、`精修布局（保留排布）` 先在一份临时副本上求解并通过质量门，然后把通过校验的几何**写回你正在看的图层**，整次写回登记为**一次撤销**。求解失败或没有候选过门禁时，当前模型一个像素都不会动。

- 已保存模型：写回前校验文件 checksum，预览之后文件被改过就拒绝。
- 未保存图纸：走图形副本路径，写回前校验语义签名，预览之后图变过就拒绝。
- 写回按块（相对路径）和按网络（源端口 + 全部目的端口）匹配；网络几何逐网校验，校验不过就退回 Simulink 路由器并在结果里报告条数，绝不留下脱离模块的干线折点。

### Fixed — 库链接模块不再被拒绝
真实模型里"从库里拉进来的模块"是常态。之前对库链接/掩码模块有一条"必须是原厂、已锁定、未修改"的检查，任何用户库（或没锁的库）都会让整个布局弹窗失败。现在：

- 库链接模块一律按普通模块参与排布，**可以移动、可以改尺寸**；
- **库定义与模块内部一律不动**：不进入、不重排、不改参数；
- 走向排布、端口对齐微调、块高适配、端口间距适配这些候选不再跳过库链接/掩码块（只是不进入其内部）；
- 唯一仍会拒绝的是：把库链接模块**本身**当作作用域（站在它内部排版），因为那会改到库。

### Added — 只修端口折线的候选 `align-ports`
- 保留你已有的排布，只按端口间距调整块高（例如 3 个输出的节距 35px，而对面是 45px），然后**只重走受影响的网络**；其它几何不动。
- Stateflow 状态机现在允许调高：状态在 chart 自己的坐标空间里，改块高只重排端口。之前它被当作"有内部内容"跳过，正是状态机旁折线的来源。
- 增长块如果吞掉了别的线，那些线也会被重走；任何一条重走不干净的网都会让候选被质量门拒绝，不会带着穿块发布。

### Fixed — 真实模型上的结构编辑缺陷
在随包 demo 模型上逐动作验证时发现，程序化删除块不会像编辑器那样修整分叉网络：删掉一条分支后，共享干线段会失去源或目的，变成悬空线，保存后写进模型。`移动块（上/下）`、`合并子系统` 及其撤销都会踩到。

- 新增 `removeOrphanLines` / `orphanLines`：只删除**本次编辑新产生**的悬空线段（编辑前的孤儿线段传入 `keep` 保留），移动块、边界重建、合并撤销四条路径都已接入。
- `拆分子系统（并行）` 在模型根层不再报 "no parent"：根层没有"旁边"，此时语义就是"在本层创建子系统"，直接委托创建子系统并保留撤销。

### Tests
- 新增 `tests/test_actions_on_demos.m`：把每个改动类/分析类动作在随包 demo 模型上真跑一遍（每个动作独立撤销并比对语义签名），输出 `ok / n/a / fail` 矩阵。最近一次全量：12 个 demo × 23 项能力 = 276 个探针，**176 ok / 86 n/a / 14 fail**；14 个失败已逐条记入 README 的已知未达标项。
- 新增 `tests/test_linked_block_layout.m`：用户库（未锁定、带掩码）+ 乱序模型 → 预览 → 写回 → 校验库文件 checksum 与库内位置不变 → 一次撤销精确还原 → 重做 → 脏图路径同样写回且不保存 → 过期结果与未通过结果被拒绝。
- 全量回归 30 项。

## [1.6.2] - 2026-12-10

### Added — 失败回报命令
```matlab
simunanju.diagnose()          % 当前系统
simunanju.diagnose(gcs, out)  % 指定输出目录
```
一次运行并打印可整段复制的报告：版本、作用域、块/线数、图边数、**被虚拟块（Bus/From/Goto）喂的核心输入数**、运行前指标、每个候选的判决与原因、最终发布结果或"未发布"的原因。用于把真实模型的失败变成可定位的证据，而不是"排得不好"。

不给模型写入：诊断沿用工具原有的副本机制。

## [1.6.1] - 2026-12-10

### Measured — 泛化与性能的真实情况
**泛化（8 个 held-out 模型，与调优族无结构共性）**

| 模型 | 块 | 人工 交叉/折弯 | 恢复后 | 缺陷成本/人工 |
|---|---:|---|---:|---:|
| `whdlOFDMRx` / `whdlOFDMTx` | 8 | 0 / 0 | 0 / 0 | 无变化 |
| `soc_histogram_equalization_frame` | 15 | 0 / 0 | 0 / 0 | 无变化 |
| `ltehdlCellSearch` | 24 | 18 / 17 | **15** / 35 | **0.96×** |
| `dvbs2hdlReceiver` | 20 | 1 / 6 | 3 / 40 | 4.57× |
| `soc_image_rotation` | 11 | 0 / 3 | 12 / 32 | 42.67× |
| `nrhdlSSBDetection` | 23 | 0 / 0 | 1 / 40 | 48.00× |

**"恢复差"不等于"会破坏好图"**：对未打乱的原图，`soc_image_rotation` 由 3 折弯改善到 1，`ltehdlCellSearch` 被拒绝发布（无候选通过门禁）。基准里的 42× / 48× 衡量的是从打乱状态恢复的能力。

**性能根因（不是算法慢）**：`soc_image_rotation` 上实测 `load_system` **56.1s**、`save_system` **14.0s**，而 `layoutMetrics` 0.17s、`layeredLayout` 0.23s、`rerouteAll` 0.64s——11 个块的求解不到 1 秒，348 秒几乎全是模型加载/保存（HDL 示例带昂贵初始化回调）。修法是复用已加载副本并在候选间还原几何，尚未实现。

### Fixed
- 基准台的数据字典复制：HDL 示例按裸文件名引用 `<Model>Data.sldd`，不遵循 `<model>.sldd` 约定，四个模型因此报"字典不可读"（是测试台错误，不是工具失败）。改为复制模型同目录全部 `.sldd`。
- `tests/diag_pristine.m`：区分"从打乱恢复"与"是否会破坏已排好的图"。
- `tests/diag_push.m` / `tests/probe_phases.m`：逐策略与逐环节计时，以及图边数 vs 实际线数、被虚拟块喂的核心输入端计数。

## [1.6.0] - 2026-12-10

### Added — 一条命令的门禁
- `tests/run_gate.m`：跑基准 + 全量回归，任一不合格即失败，可直接作为 CI 入口。
- `tests/layout_baseline.json`：冻结 1.5.0 的逐模型指标。门禁要求
  1. 每个模型的重叠/穿块/非正交仍为 **0**；
  2. **任何模型**的缺陷成本不得比基线差超过 2%；
  3. 已达到"交叉不高于人工"的模型不得退回。
- **它立刻证明了自己**：首次运行 FAIL，报出我在写行搜索时引入的索引 bug——`~back(:).'`（行）与 `cellfun`（列）做 `&` 被广播成 m×m 矩阵，`find` 返回超过边数的线性索引。此前这类 bug 只能靠人工比对日志发现。

### Added — 行约束独立成模块
- `+layout/feasibleRows.m`：长边的合法行 = 窗口减去"块占用区间"与"短边竖段区间"的补集，返回按代价排序的候选。纯计算、无模型访问。
- `tests/test_row_feasibility.m`：7 组断言（空约束、块带、竖段带、叠加、全遮挡、反向区间、最优性用细网格暴力对照）。
- `+layout/refineRows`（`layeredLayout` 的 `RowSearch` 选项）：对每条长边做**单调**行搜索——按精确线段相交数评估，只接受严格减少。

### Measured — 单边搜索是空操作
在 11 个基准模型上，`RowSearch` 打开与关闭的结果**逐项完全相同**（门禁 11/11 通过且与基线一致）：贪心行选择已经是一步局部最优。因此**默认关闭**，代码与单测保留，作为将来"多边联合优化"的已验证基础。

### 结论
要再降交叉，需要一次能同时移动**多条边**的联合优化（或改变列内顺序），单边移动已经到顶。

## [1.5.0] - 2026-12-10

### Added — 块高作为端口间距的自由度
- Simulink 把一侧的 n 个端口布在 `y0 + h·k/(n+1)`，所以**间距 = h/(n+1)**。30px 高的 Sum 有 3 个输入时间距只有 7.5px，任何线都无法落在端口行上，只能折两次，而那条竖折又会切穿同通道里别的网。
- 新增 `+layout/fitPortPitch.m`：对每个块的 `(y0, h)` 按**最小绝对偏差**拟合（h 取候选间距 8–40px 的倍数），只有当该块所有相连端口的 `|dy|` 总和**严格下降**、宽度不变、与邻居保持 8px 净空、块高 ≤160px 时才写入。
- 新增 `+layout/resizableTypes.m` 作为"允许改高度"的单一清单，`validatePlacement` 改用它（此前是一份硬编码白名单，只允许 6 种类型）。
- 新增 `+layout/crampedPorts.m`：只读预检，"是否存在间距 <12px 且端口数 ≥3 的块"。

### 为什么放在候选里而不是改默认
直接让 `port-layers` 无条件放大块会撑坏好布局：`f14` 2.26×→3.66×、`climate` 1.91×→3.51×——放大一个块会改变列宽与行距，影响全图。做成独立候选后**无任何模型退步**：`slrgex_vdp` 6.90×→5.30×（交叉 6→4，由 pitch 候选赢下），其余 10 个逐项不变。代价是每轮多一次模型复制，实测总耗时 78.7s→112.2s（运行间波动本身就有 78–110s，差值仅供参考）。

**规律**：会全局互相影响的自由度（块高、层分配）一律做成候选交给门禁，绝不改默认。

### 一个被否掉的预检
曾加过"只有存在端口数 ≥3 且间距 <12px 的块才跑该候选"的只读预检，结果把 vdp 的收益也挡掉了——vdp 的收益来自 **2 输入**的 Sum/Product（间距 h/3）。预检已删除。

### 本轮另修
- `previewPass` 的循环变量曾命名为 `round`，**遮蔽了内置 `round` 函数**，使 `round(xy)` 变成索引变量并报"数组索引必须为正整数"。已改名。
- 候选失败的诊断信息从 1 层栈帧扩展到 3 层。

## [1.4.0] - 2026-12-10

### Added — 端口行微调（分层求解内部）
- PAVA 能把端口对齐做得"尽量好"，但不保证相连端口落在同一行。残留几像素的偏移会强迫该线多两个折弯，并让它穿过同列通道里其它网的竖线。在 y 分配之后、落位之前新增一次**受约束的微调**：层内顺序与最小间距在此处是显式的，可精确判定一次 ≤12px 的位移是否合法，并要求该块的 `|dy|` 总和**严格下降**才接受。
- 该步只对 `port-layers` 生效；`anchored-columns` 保持不抛光，作为质量门的对照候选。

### Result
- 中位缺陷成本 **1.94× → 1.91×**；`slrgex_radar_eml` **5.00× → 4.00×**（折弯 10→8）、`slrgex_sf_climate_control` 1.94×→1.91×（折弯 54→52）。
- **没有任何模型变差**（fuelsys 6.52×、vdp 6.90×、f14 2.26× 等逐项不变）。
- 同条件 A/B：关闭抛光 109.7s / 开启 78.7s——开启同时更快也更好；此前跨会话比较的 44.3s 不可作为基线。

### 被否掉的方案
把端口对齐做成**独立候选**无效：候选从打乱后的输入起跑，在乱布局上对齐端口没有任何意义，11 个模型折弯一个都没变。对齐必须发生在分层求解内部。

## [1.3.0] - 2026-12-10

### Changed — 性能
- **跳过重复路由**：通道化路由会完整覆盖的线树不再先交给 `routeLine`。先由 `coveredRoots` 算出覆盖集（只有**全部叶线**都有路由的树才入选），`rerouteAll` 跳过它们；若某棵树的路由自检不通过，立即对它单独补路由，不会有树停留在块移动前的旧几何。
- **逐网校验改为绝对判据**：`applyRoutes` 不再与"自动路由结果"比较（跳过后基准会失真），改为"穿块或斜线 >0 即回滚"。这正是上一轮同类改动失败（f14 交叉 5→12、fuelsys 13→64）的原因，本次避开。
- 实测单候选构成：copy 0.004s、load 0.13–0.42s、metric 0.03–0.10s，而一次策略执行 0.5–1.2s——**路由才是大头**，不是文件 I/O。

### Result
- 11 个示例模型自动布局合计 **120.0s → 44.3s（−63%）**；F-14 23.8→4.2s、fuelsys 17.2→6.1s、climate 16.1→7.2s。
- 10/11 模型指标**逐项相同**；climate 交叉 **8→9**（缺陷成本 1.82×→1.94×），中位缺陷成本由 1.82× 变为 **1.94×**。这是用 0.12 的中位质量代价换 63% 提速，已如实记录。
- 回归 **28/28**。

### Added — 诊断
- `tests/profile_layout.m`：单模型总耗时、候选数、候选耗时合计、收敛轮数、最慢的三个策略。
- `tests/microbench_io.m`：copy / load / metric / save 的分项耗时。
- `tests/diag_no_output.m`：某模型为何完全不发布（块类型、方向、打乱后指标、逐候选判决）。
- `scripts/run_bench.m` 改为参数化输出目录（此前写死路径，一次运行覆盖了基准 JSON）。

### Docs
- 新增已知边界：`slrgex_sltestTestSequenceDebouncerExample`（4 块）会**不发布**——清穿块要加 8 个折弯，超过门禁允许的 4 个。宁可不出图也不放宽门禁。

## [1.2.0] - 2026-12-09

### Changed — 折弯与长边
- **长边公共 y 路由**：跨层边不再在每一列换道（2 折弯/层），改为在所有中间列共用同一水平槽，折弯固定 4 个且与跨度无关；该 y 若压到某中间列的块则退回逐列换道。实测 `slrgex_fuelsys` 折弯 88→54、单线最大 12→4；`slrgex_sf_climate_control` 折弯 74→54；中位折弯比 2.36×→**1.50×**。
- **层平衡作为独立候选**：按入/出度在松弛范围内推后节点以减少 dummy。它对 `fuelsys` 有效（交叉 17→13、缺陷成本 8.26×→6.52×），但会让 `climate` 交叉 8→18、`f14` 5→16，因此**默认关闭**，作为 `port-layers-balanced` 候选交由质量门按模型选择。
- **交叉归因**：新增 `tests/diag_crossings.m`。47 个剩余交叉中 **44 个在核心块之间的内部网**（通道路由负责），只有 3 个涉及 Inport/Outport。

### Result
- 11 个异构模型：中位缺陷成本 **2.12× → 1.82×**；重叠/穿块/斜线仍 **11/11 归零**；6/11 交叉数不高于人工。
- 最差由 `fuelsys` 9.04× 变为 `vdp` 6.90×。

## [1.1.0] - 2026-12-09

### Fixed — 执行质量（每条都有 R2023b 证据）
- **分支子线不重路由**：`Simulink.BlockDiagram.routeLine` 只处理根线，子线停在块移动前的几何上。新增 `+layout/rerouteAll.m` 先路由根线再路由全部线；`slrgex_slexLawOfLargeNumbersExample` 穿块 10→0。
- **长边对排序不可见**：`layeredLayout` 为跨层边插入 dummy 节点，重心排序改用坐标而非序号，保留最优顺序并增加相邻交换。
- **层间交叉计数错误**：展开图按全局源位置排序会混排不同层对；改为按源层分组后数逆序对。
- **混合端口方向未处理**：`Orientation='left'` 的块输入脚朝右，两个朝右端口在任何 x 排序下都无法直连。新增 `+layout/normalizeOrientation.m`，在列式布局前镜像这类块（仅图形属性，端口号/参数/连接不变）；`diagramSignature` 把 Orientation 归入几何而非语义。`slrgex_sf_climate_control` 交叉 82→8（人工 4），缺陷成本 11.32×→2.12×。
- **通道化路由**：`layeredLayout` 输出每条前向边的正交路径（列间通道 + dummy 水平槽），`+layout/applyRoutes.m` 写入线树；逐网校验，不合格的网回滚。端点吸附到真实端口位置并修正 1px 舍入错位。
- **反馈线走底部通道**：`+layout/routeFeedbackLanes.m` 把右→左的网移到图下方专道；`slrgex_stt_boiler` 交叉 8→0。
- **单块模型 `cell2mat` 崩溃**：`get_param(blocks,'Position')` 在只有一个块时返回数值行而非 cell。`routeFeedbackLanes`/`applyRoutes` 已按 `iscell` 分支。
- **候选失败信息无定位**：`previewPass` 的 catch 现在附带最内层 `函数:行`，一行 bug 不再需要单步排查。
- **`axis-flow` 未被允许**：`previewPolicy` 内部会产生这个模式，但显式传入时被判"未知候选"；已加入允许列表。

### Tried and reverted — 通道族不能整体重路由
在 `channelLanes` 的 `PreserveRouting=false` 分支试过对全部线调 `rerouteAll`：24 通道夹具上交叉 165→**1249**，反而毁掉车道几何。车道族自己设计竖缝与水平段，只重路由根线是对的；`rerouteAll` 只用于任意移动块的通用分层路径。已回退并保留实测对比。

### Fixed — 正确性
- **AutoConnect 误连默认名**：两个无关端口都叫 `In1` 时会被静默连上。默认名/空名不再参与匹配，歧义名给出警告。
- **AutoConnect 忽略菜单选择**：选中单个块时仍处理整层。现在选择即作用域，只连与该块相关的线。
- **删总线元素误改无关总线**：按元素名匹配全模型 Bus Selector。现在只改本总线实际馈送的 Selector；无法证明归属时在写入前中止，并返回 `untouchedSelectors`。

### Added — 验收
- `tests/bench_layout_quality.m`：同时记录人工原始排版、打乱输入和工具输出，报告"缺陷成本 / 人工"比值。此前只有"比打乱输入好"的断言。
- `tests/test_orientation_normalize.m`：镜像块的翻转/还原与语义签名不变。
- `scripts/export_readme_figures.m`：从真实 Simulink 渲染导出前后对照（固定种子，记录输入校验值）。
- `scripts/make_menu_svg.py`：由注册表生成菜单结构示意图（明确标注非界面截图）。

### Changed — 文档诚实性
- README 配图全部替换：删除了 5 张误用截图（其中 4 张是无关聊天窗口、1 张是 MoRe 菜单）与 `assets/` 下 3 张含个人/客户路径的整屏截图；改为真实模型渲染 + 标注清楚的结构示意图。
- README/SPEC/REPORT 删除"无已知功能边界"的不实声明，改为列出已知边界与实测差距。
- SPEC 修正语言项：当前只有中文菜单（`labelZH` 硬编码），没有 locale 分支。
- 测试数量按实际 `tests/test_*.m` 更正。

## [1.0.0] - 2026-12-09

### Added — 布局 (Layout 7/7)
- **Auto Layout**：多策略候选（port-layers / anchored-columns / lane-refine / route-only / best-local / fan-trunks），质量门保护，收敛复核，副本预览
- **Refine Layout**：保留排布风格，只修走线和局部重叠
- **Straighten Lines**：从选中块向前/向后拉直信号邻居
- **Adjust to Destinations / Sources**：按端口行中心对齐块，可选增高
- **Arrange Port Blocks**：按端口号排列 Inport/Outport
- **Match Block Size to Icon Text**：Constant/Goto/From 等按字体自适应尺寸

### Added — 接口 (Interface 3/3)
- **Rename Signal and Ports Forward**：跨子系统传播改名，同步分支线段和端口
- **Move Interface**：列表对话框重排输入/输出端口顺序，外部信号跟随
- **Create InMap**：递归分析 Bus Selector 实际使用元素，生成收缩总线子系统；附 TargetLink 说明

### Added — 信号路由 (Signal Routing 7/7)
- **Auto Connect**：按端口名精确匹配，唯一匹配才连
- **Convert Goto/Froms to Lines**：跨系统 + 链式 Goto→From→Goto 递归解析
- **Add Cross-Hierarchy Signal**：自动补齐沿途 Inport/Outport
- **Add Input from Higher Level / Add Output up to Higher Level**
- **Remove Signal Forward / Backward**：跨层清理端口、Goto/From、总线元素；支持直接选总线线段

### Added — 分区 (Partition 6/6)
- **Create Subsystem**：包住所选块，自动命名端口，搬运注释
- **Break Subsystem**：展开到上一层，恢复端口顺序/名称/注释
- **Split Subsystem**：提升为父层并行兄弟
- **Merge Subsystems**：内容+注释并入目标，名称冲突自动重命名
- **Move Blocks Up / Down**：支持端口块与普通块混合选择

### Added — 总线 (Bus 4/4)
- **Create Bus**：Bus Creator + Bus Selector 自动重接
- **Split Bus Selector Below / By Destinations**
- **Merge Bus Selectors**：同源并集

### Added — 分析 (Analyze 6/6)
- Highlight Sources / Jump Destinations / Jump Source
- Find Signal by Name / Clear Highlights
- Generate Subsystem Signature PDF / Effective Relationship PDF

### Added — 基础设施
- 撤销/重做：按系统隔离历史，整图快照恢复
- 语义签名：块/端口/线/Stateflow/MATLAB Function 指纹
- 质量门：有约束折弯交换规则
- 跨层连接器：自动求共同祖先补端口
- 脏图预览：支持任意干净锁定 MathWorks 库叶块
- 菜单注册：sl_customization + registry 自动发现
- 29 个定向 R2023b 回归测试
- 7 个真实 Report Generator 模型布局回归

### Fixed
- renameForward 从 Inport 出发时误报歧义（源端口自身被计入下游检查）
- previewLayout 中 guard 变量/命令冲突导致脏图预览崩溃
- convertGotoFroms 无 Goto/From 时静默返回无反馈
- 62 项静态分析警告（逗号 try/catch、过期抑制、未使用变量、缩进）

### Performance
- diagramSignature 批量读取 + 端口键缓存 + 行为键掩码缓存
- 小模型精简候选集 + 无写入预检 + 支配剪枝
- 200 块链式模型：metrics 0.195s / upstream 0.065s / downstream 0.089s

---

## [0.1.0] - 2026-11 (开发起点)

### Added
- 项目骨架：Action 框架、Context、dispatch、undo ActionStack
- 布局引擎原型：Sugiyama 分层、通道排布
- 指标模块：重叠/穿块/非正交/交叉/折弯/线长
- 首批 4 个动作：AutoLayout / RefineLayout / StraightenLines / ArrangePortBlocks
