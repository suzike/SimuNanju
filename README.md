<p align="center">
  <img src="assets/logo.png" alt="SimuNanju" width="120"/>
</p>

<h1 align="center">SimuNanju</h1>
<p align="center"><b>Simulink 建模增强工具 — 37 个菜单入口，覆盖布局·接口·路由·分区·总线·分析</b></p>
<p align="center">
  <img src="https://img.shields.io/badge/MATLAB-R2023b-orange" alt="MATLAB R2023b"/>
  <img src="https://img.shields.io/badge/Simulink-23.2-blue" alt="Simulink 23.2"/>
  <img src="https://img.shields.io/badge/menu%20entries-37-green" alt="37 entries"/>
  <img src="https://img.shields.io/badge/version-1.7.0-informational" alt="1.7.0"/>
  <img src="https://img.shields.io/badge/tests-28%2F28-brightgreen" alt="28/28"/>
  <img src="https://img.shields.io/badge/license-Private-red" alt="Private"/>
</p>

---

## 概览

SimuNanju 运行在 MATLAB/Simulink 内部，以 clean-room 方式对标 MoRe 5.13 的 34 项动作，提供自动布局、信号路由、子系统分区、总线操作、接口管理和数据流分析六类能力。原地修改类动作登记为一次撤销单位，按系统隔离历史。布局在临时副本上求解并通过质量门，随后**直接写回当前模型**（同样是一次撤销单位）；没通过门禁的候选永远碰不到你的模型。库链接模块按普通模块处理：只改位置和尺寸，库定义与块内内容一律不动。

## 菜单结构

![菜单结构](docs/images/menu-structure.svg)
*由 `simunanju.actions.registry()` 的 37 个条目生成的结构示意图，不是界面截图。前 3 项顺序固定（自动布局 / 排列端口块 / 精修布局）。*

菜单项是否可用取决于当前选择；不可用时置灰，脚本调用直接给出前提错误。

### 库链接模块

库（`.slx` 库文件）里的模块通过库链接出现在模型中时，本工具把它当成普通模块：参与排布、可以被移动和改变尺寸，**库定义与模块内部一律不动**（不进入、不重排、不改参数）。只有一种情况会拒绝：库链接模块*本身*作为作用域（你正站在它内部），因为那会改到库。

## 功能分组

| 子菜单 | 动作 |
|---|---|
| 排布与走线 | 自动布局、排列端口块、精修布局（保留排布）、从块拉直线、按目标端口对齐、按源端口对齐、按图标文本匹配块尺寸 |
| 信号连接 | 按端口名自动连线、跨层添加信号、从上层引入输入、向上层引出输出、向前/向后删除信号、Goto/From 转真实连线 |
| 总线 | 创建总线、按信号或按目的地拆分总线选择器、合并总线选择器 |
| 子系统与层次 | 创建/打散/拆分/合并子系统、向上/向下移动块 |
| 接口与命名 | 移动接口端口、创建 InMap、信号/端口前向改名 |
| 分析与报告 | 高亮所有来源、跳到使用点、跳到源、按名称查找信号、生成子系统签名 PDF、生成有效关系 PDF、清除高亮 |
| 撤销与设置 | 撤销/重做 SimuNanju 编辑、布局选项 |

菜单按"你要做什么"分成 7 个子菜单，不再是一列 37 项。分组表在 `+simunanju/+actions/menuGroups.m`，是菜单、文档与测试共用的唯一事实来源；新增动作必须且只能出现在一个子菜单里，测试会检查。

## 与 MoRe 5.13 的对照

对照依据是 MoRe 随包的 34 篇公开帮助（`help/helptoc.xml` + `html/`）与发行说明，**不是它的实现代码**。

**动作层：27 个文档化动作 + 6 个分析动作，全部有对应实现。**

| MoRe 文档动作 | SimuNanju |
|---|---|
| Auto Layout / Refine Layout | 自动布局 / 精修布局（直接写回，一次撤销） |
| Straighten Lines from Block | 从块拉直线（可递归、可限深度/位移） |
| Adjust Blocks to Destinations / Sources | 按目标端口对齐 / 按源端口对齐 |
| Arrange Port Blocks | 排列端口块 |
| Match Block Size to Icon Text | 按图标文本匹配块尺寸 |
| Move Interface | 移动接口端口（可拖排序的列表） |
| Rename Signal and Ports Forward | 信号/端口前向改名 |
| Create InMap | 创建 InMap |
| Auto Connect | 按端口名自动连线 |
| Add Cross-Hierarchy Signal | 跨层添加信号 |
| Add Input from Higher Level / Add Output up to Higher Level | 从上层引入输入 / 向上层引出输出 |
| Remove Cross-Hierarchy Signal Forward / Backward | 向前删除信号 / 向后删除信号 |
| Convert Goto/Froms to Lines | Goto/From 转真实连线 |
| Move Blocks Up / Down | 向上移动块 / 向下移动块 |
| Create / Break / Split / Merge Subsystems | 创建 / 打散 / 拆分 / 合并子系统 |
| Create Bus | 创建总线 |
| Split Bus Selector Below / by Destination | 在所选信号下方拆分 / 按目的地块拆分 |
| Merge Bus Selectors | 合并总线选择器 |
| Analyze: Highlight to all Sources / Jump to Usage / Jump to Source / Search Signal by Name | 高亮所有来源 / 跳到使用点 / 跳到源 / 按名称查找信号 |
| Generate Subsystem Signature / Show Effective Relationship | 生成子系统签名 PDF / 生成有效关系 PDF |

**我们额外有的**：清除高亮（MoRe 只提示你先清）、布局质量门与 30 项回归、布局写回可撤销、`simunanju.diagnose()` 的失败报告。

**MoRe 有、我们没有的**（都在交互/配置层，不影响排布结果）：最近使用动作列表（默认 5 项）、可配置键盘快捷键、`MoRe.ini` 的 `[line]`/`[block]` 任意参数注入、`mes.more.api.*` 四个脚本入口（我们用 `Action` 对象 + `Context` 等价调用，见“脚本用法”）。

**没法在这里做的对比**：本机没有 MoRe 的 FlexNet 许可，跑不了它，因此不给任何“强 N 倍”的数字。质量数据只与本机人工原始排版比，见下一节。

## 布局质量（本机实测，不是与 MoRe 的对比）

下图是 `slrgex_stt_boiler` 的真实 Simulink 渲染：先用固定随机种子把顶层块位置打乱，再让工具自动布局。左侧为打乱后的输入，右侧为工具输出。

| 打乱输入 | 工具输出 |
|:---:|:---:|
| ![打乱输入](docs/images/boiler-before.png) | ![工具输出](docs/images/boiler-after.png) |

| 指标 | MathWorks 原始排版 | 打乱输入 | 工具输出 |
|---|---:|---:|---:|
| 块重叠对 | 0 | 1 | **0** |
| 穿块线段 | 0 | 6 | **0** |
| 非正交线段 | 0 | 0 | **0** |
| 交叉 | 0 | 8 | **0** |
| 折弯 | 6 | 12 | **7** |

图与数字可由 `scripts/export_readme_figures.m` 复现（固定种子 7，R2023b）；`docs/images/figures.json` 记录了每个模型的输入校验值与三组指标。

### 对 11 个报告的示例模型的实测

对每个模型：取随包原始排版测一次（人工基线），用固定种子打乱后跑自动布局，再与人工基线比较。缺陷成本 = `8×交叉 + 10×穿块 + 3×斜线 + 折弯 + 20×重叠`。

| 模型 | 块 | 交叉（人工→输出） | 穿块（人工→输出） | 折弯（人工→输出） | 缺陷成本 / 人工 |
|---|---:|---:|---:|---:|---:|
| slrgex_cfunction | 3 | 0 → 0 | 0 → 0 | 1 → 1 | **1.00×** |
| slrgex_stt_boiler | 7 | 0 → 0 | 0 → 0 | 6 → 7 | **1.17×** |
| slrgex_slexLawOfLargeNumbersExample | 9 | 0 → 0 | 0 → 0 | 9 → 12 | **1.33×** |
| slrgex_fuelsys_fuel_rate_control | 7 | 0 → 0 | 0 → 0 | 6 → 8 | **1.33×** |
| slrgex_ccaller | 4 | 0 → 0 | 0 → 0 | 2 → 3 | **1.50×** |
| slrgex_sf_climate_control | 20 | 4 → 9 | 0 → 0 | 33 → 52 | **1.91×** |
| slrgex_sf_car | 8 | 3 → 10 | 0 → 0 | 22 → 22 | 2.22× |
| slrgex_f14 | 18 | 2 → 5 | 0 → 0 | 19 → 39 | 2.26× |
| slrgex_radar_eml | 12 | 0 → 0 | 0 → 0 | 2 → 8 | 4.00× |
| slrgex_fuelsys | 20 | 0 → 13 | 0 → 0 | 23 → 46 | 6.52× |
| **slrgex_vdp** | 13 | 0 → 6 | 0 → 0 | 10 → 21 | **6.90×（最差）** |
| 中位数 | | | | | **1.91×** |

**怎么读这张表**：11/11 个模型的**块重叠、穿块线段、非正交线段全部降到 0**（这是硬约束）；**6/11 的交叉数不高于人工排版**。剩下的差距主要在折弯和部分模型的交叉：中位数约为人工布局的 **1.9 倍**缺陷成本，最差 `slrgex_vdp` 为 6.9 倍（6 vs 0 交叉）。

本工具能可靠地把"被打乱的图"修成无重叠、无穿块、全正交，**但还没有达到人工精修水平**，更不构成对 MoRe 的优势。

### 已知未达标项

| 问题 | 证据 | 影响 |
|---|---|---|
| 交叉仍高于人工的部分模型 | `slrgex_fuelsys` 13 vs 0、`slrgex_vdp` 6 vs 0、`slrgex_sf_car` 10 vs 3 | 宽扇入/反馈混合的模型排布不理想 |
| 折弯普遍偏高 | 正交化会引入拐角；中位折弯 1.5× 人工，`radar_eml` 为 5×（10 vs 2） | 图上拐角比人工多 |
| 偏好设置只覆盖布局子集 | 仅 Inport/Outport 颜色与 ShowPropagatedSignals；MoRe 允许在 `[line]`/`[block]` 注入任意 `set` 参数 | 需要按工程统一改线宽/颜色时要手改 |
| 长边水平槽可能回退 | `applyRoutes` 写入后逐网校验，不合格的网退回自动路由 | 部分长边折弯偏多 |
| 反馈通道只在简单拓扑上验证 | `routeFeedbackLanes` 走底部通道；复杂反馈网会回滚 | 密集反馈模型收益有限 |
| 车道族"保留走线"一档仍不达标 | 24 通道夹具上 `PreserveRouting=true` 交叉 799→948，被质量门拒绝（`PreserveRouting=false` 为 799→165，通过） | 保留原走线时不要用车道族 |
| 性能仍未达标 | 300 块/148 块作用层约 28 s（目标 3 s）；小模型已从 120 s 降到 44 s 合计 | 复杂模型仍需等待 |
| 端口间距候选有额外开销 | `port-layers-pitch` 让 `slrgex_vdp` 6.90×→5.30×、无模型退步，但每轮多一次模型复制；单独把它当默认会撑坏 f14/climate | 它只作为候选存在，由质量门按模型选 |
| 小模型可能无输出 | `slrgex_sltestTestSequenceDebouncerExample`（4 块）：穿块 3→0、交叉 2→1 的候选要加 8 个折弯，超过门禁允许的 4 个，因此不发布 | 宁可不出图也不发布折弯膨胀的结果；需要时可放宽 `Strategies` 自行取舍 |
| 结构动作的撤销不够精确 | 12 个 demo 的动作矩阵 14 个 fail 中 12 个是撤销后语义签名不一致：合并（f14、climate、fuelsys）、打散（f14、fuelsys、stt_boiler、sf_car）、创建/拆分（vdp）、移动与接口重排（sf_car） | 真实分叉网络上重建连线会丢一条分支；移动块的悬空线段已修，其余待修 |
| 状态机端口折线 | `slrgex_fuelsys_fuel_rate_control`：pitch 候选能把端口节距对齐（\|dy\| 195→2），但整体重排后折弯 6→12 被门禁拒绝；`align-ports` 保留排布时被状态机上方那条 speed 线挡住 | 需要"端口对齐 + 障碍感知的单网重走" |

## 通用性验收

`tests/bench_layout_quality.m` 是当前的质量基准台：它同时记录**人工原始排版**、打乱输入和工具输出三组指标，并报告"缺陷成本 / 人工"的比值。之前只有"比打乱输入好"的断言，这是不够的——本版把它补上了。

`tests/test_general_models.m` 仍保留"不劣于打乱输入且至少一项严格改善"的断言，作为最低门槛。

## 安装与使用

要求：MATLAB/Simulink **R2023b**（其他版本未验证）。无额外运行时依赖，不需要编译。

```matlab
% 1. 添加到路径（只加仓库根目录；不要把 +simunanju 子目录逐个加）
addpath('E:/path/to/simunanju');

% 2. 注册菜单
sl_refresh_customizations;

% 3. 自检：应当打印 37 个条目
numel(simunanju.actions.registry())
```

装好后先跑一次干净环境验证（不依赖任何工程文件）：

```matlab
simunanju.actions.AutoLayout().metadata()      % 元数据可读
dbtype simunanju.previewLayout                  % 包解析正确（能显示源码）
```

进入要处理的子系统，在 **工具 → SimuNanju** 或画布右键菜单选择动作。

> 自动布局/精修布局直接改当前模型：先在一份临时副本上求解并通过质量门，再把通过校验的几何写回你正在看的图层，登记为一次撤销。没有"预览副本"这一步——求解失败时当前模型一个像素都不会动。

### 脚本用法

```matlab
% 脚本里排布并写回当前模型（与菜单点击等价）
ctx = simunanju.Context(gcs);
simunanju.actions.AutoLayout().run(ctx);

% 只要结果、不写回
r = simunanju.previewLayout(gcs, 'OutputDir', tempdir, 'OpenPreview', false);

% 未保存图纸
r = simunanju.previewCurrentDiagram(gcs, 'OutputDir', tempdir);

% 按端口名自动连线（选中单个块时只连与该块相关的线）
ctx = simunanju.Context(gcs, {});
simunanju.ops.autoConnect(ctx, struct('Scope', gcb));

% 创建子系统
ctx = simunanju.Context(gcs, {get_param(gcb,'Handle')});
simunanju.ops.createSubsystemFromBlocks(ctx, ctx.Selection, struct('Name','MySub'));
```

## 排得不好时怎么报

```matlab
simunanju.diagnose()      % 对当前系统跑一次，打印可整段复制的报告
```

报告包含：块/线数、**图里有多少核心输入是被 Bus/From/Goto 这类虚拟块喂的**、运行前指标、每个候选的判决与被拒原因、最终结果或"未发布"的原因。把这些贴出来就能定位是"图建断了"还是"算法不适配"。

## 回归与门禁

一条命令同时跑基准与全量回归，任一项不合格就失败（CI 入口）：

```matlab
addpath(fullfile(root,'tests'));
run_gate()                    % 基准 11 个模型 + 回归 30 项；失败时抛出 gate:failed
run_gate([], "benchmark")      % 只跑质量基准（发版前的快速检查）
```

门禁对基准的判定（`tests/layout_baseline.json` 冻结了 1.5.0 的逐模型指标）：

- 每个模型的重叠、穿块、非正交必须仍为 **0**；
- 任何模型的缺陷成本不得比基线差超过 **2%**（防止用一个模型的收益换另一个模型的退步）；
- 已达到"交叉不高于人工"的模型不得退回。

这条门禁在本轮开发里**立刻抓到了一个索引 bug**（行列向量混用导致线性索引越界），此前只能靠人工对比日志发现。

全量回归 30/30（隔离 R2023b）。旧的单跑入口仍可用：

```matlab
run('scripts/run_all_regressions.m')
```

其中 4 项需要 300 块冻结夹具（`artifacts/` 不入库），缺少时报告为 `skip` 而不是伪装通过。

### 真实模型动作矩阵（报告型，不是门禁）

`tests/test_actions_on_demos.m` 把每个改动类/分析类能力放到随包的 Report Generator demo 模型上逐项执行：写操作执行后单独撤销并比对语义签名，输出 `ok / n/a / fail` 矩阵（`actions_on_demos.json`）。`n/a` 表示该模型没有这个动作所需的结构（例如没有子系统可合并），`fail` 是要修的缺陷。

```matlab
addpath('tests');
rows = test_actions_on_demos();        % 前 10 个 demo
rows = test_actions_on_demos([], 12);  % 全部 12 个 demo
```

它不是 CI 门禁：demo 模型的形状差异很大，先把失败暴露出来，再逐项修成 `ok` 或明确记为 `n/a`。

最近一次全量（12 个 demo，23 项能力）：**276 个探针，176 ok / 86 n/a / 14 fail**。14 个 fail 里 12 个是结构动作的撤销语义不一致（见下一节的已知未达标项），另外 2 个是合并子系统在 Enabled Subsystem 与带命名端口的子系统上的前置/实现问题。

## 本版修复的真实缺陷

下面每一条都有对应的 R2023b 回归或测量证据：

| 缺陷 | 现象 | 修复 |
|---|---|---|
| 分支子线不重路由 | 只对根线调 `routeLine`，子线停在旧几何上，9 块模型出现 10 处穿块 | `+layout/rerouteAll.m`：先根线再全部线；实测穿块 10→0 |
| 长边对排序不可见 | 跨层边没有 dummy 节点，排序看不到它们 | `layeredLayout` 插入 dummy、坐标感知重心、最优保留 + 相邻交换 |
| 层间交叉计数错 | 按全局源位置排序，不同层对的边混排 | 改为按源层分组后数逆序对 |
| AutoConnect 误连默认名 | 两个无关端口都叫 `In1` 会被静默连上 | 默认名/空名不参与匹配；歧义名给出警告 |
| AutoConnect 忽略菜单选择 | 选中单个块时仍处理整层 | 选择作用域生效；实测只连该块相关的线 |
| 删总线元素误改无关总线 | 按元素名匹配全模型的 Bus Selector | 只改本总线实际馈送的 Selector；无法证明归属时在写入前中止 |
| README 配图错误 | 5 张图是无关聊天窗口截图，其中 1 张是 MoRe 菜单；`assets/` 另有整屏截图含个人与客户信息 | 已删除；改为真实 Simulink 渲染 + 明确标注的结构示意图 |

## 项目结构

```
simunanju/
├── +simunanju/           # MATLAB 包（核心代码）
│   ├── +actions/         # 37 个 Action 子类 + registry
│   ├── +layout/          # 布局引擎（分层、通道、扇出干线、路由）
│   ├── +metrics/         # 质量指标与门禁
│   ├── +ops/             # 操作层（可逆编辑）
│   ├── +analysis/        # 只读分析（遍历、PDF）
│   ├── +undo/            # 撤销栈
│   ├── Context.m         # 动作上下文
│   ├── dispatch.m        # 菜单分发
│   ├── previewLayout.m   # 布局预览入口
│   └── ...
├── tests/                # 50 个回归脚本
├── scripts/              # 配图导出、菜单结构生成、窗口定位
├── assets/               # LOGO、TargetLink 说明
├── docs/images/          # README 配图（真实渲染）
├── sl_customization.m    # Simulink 菜单注册
├── SPEC.md               # 功能规格（对标 MoRe 5.13）
├── REPORT.md             # 公开资料与证据
├── CHANGELOG.md          # 变更日志
└── README.md             # 本文件
```

## 技术要点

- **Clean-room 设计**：不参考 MoRe 源码，只对标公开帮助文档里的用户可见行为
- **语义签名**：块/端口/线/Stateflow/MATLAB Function 指纹，保证布局不改拓扑
- **质量门**：硬计数不得增加；软指标（线长、面积、边界数）在全部硬计数持平时才可放行
- **整图快照撤销**：破坏性操作用端口+线+Goto/From+Bus 参数快照恢复
- **发布前收敛复核**：多轮未缓存扫描直到不再产生可接受改动，再对最终副本复验语义与样式

## 性能

**先看瓶颈在哪。** 在 `soc_image_rotation`（11 块、14 条线）上逐环节实测：

| 环节 | 耗时 |
|---|---:|
| `load_system` | **56.1s** |
| `save_system` | **14.0s** |
| `layoutMetrics` | 0.17s |
| `buildGraph` | 0.04s |
| `layeredLayout` | 0.23s |
| `rerouteAll` | 0.64s |
| `routeFeedbackLanes` | 0.05s |

**求解器本身不到 1 秒；时间几乎全花在 Simulink 加载/保存**——这类 HDL 示例带昂贵的初始化回调（生成激励数据、跑脚本）。布局组合每个候选要复制并加载一次模型，于是被放大成每策略 18 秒。

已知的修法（尚未实现）：**复用同一个已加载副本，在候选之间还原几何**，而不是每个候选重新加载。这会同时改善所有模型，但需要与"每个候选独立副本"的隔离保证重新对账。

小作用层（≤40 块）使用精简候选集，通道族在源图上先做无写入预检。

1.3.0 起，通道化路由覆盖的线树不再先交给 `routeLine` 再被覆盖。

| 11 个示例模型合计 | 1.2.0 | 1.3.0 |
|---|---:|---:|
| 自动布局总耗时 | 120.0s | **44.3s（−63%）** |

单模型：F-14 23.8→4.2s、fuelsys 17.2→6.1s、climate 16.1→7.2s、boiler 14.4→5.6s。

**绝对值只在同一次会话内可比。** 1.4.0 的 A/B 在同一条件下测得：关闭端口行抛光 109.7s、开启 78.7s（指标也更差），因此抛光同时省时也提质；不同日期之间的总耗时差异主要来自机器状态，不要跨会话比较。

代价：climate 交叉 8→9（缺陷成本 1.82×→1.94×）。跳过部分线树后，Simulink 在更少的既有线之间路由，个别网的选择变了。其余 10 个模型指标逐项相同。大模型仍未并行化。

## 基准边界

- 没有取得 MoRe 授权，**没有任何 MoRe 同模型的输出**，因此不作"比 MoRe 快/好 N 倍"的声明。
- 上表的"人工基线"是 MathWorks 随包示例的原始排版，不是 MoRe 的结果。
- 测量都在本机单次运行，未做统计显著性。

## 许可

私有仓库，内部使用。不沿用 MoRe 商标与资源。

---

## 变更日志

见 [CHANGELOG.md](CHANGELOG.md)。
