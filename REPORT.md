# SimuNanju 1.11.0 与 MoRe 5.13 对标与质量报告

## 1. 结论

SimuNanju 原生默认 `Mode='complete'` 在 MATLAB/Simulink R2023b 的真实同输入实测中，冻结六模型 6/6 判为 `PASS_NATIVE_PARETO`：逐模型 `dominates`，写回、一次撤销/重做、保存重开、语义、端口顺序、三叉分支和截图检查全部通过。

另有三组外部模型：Report Generator 额外 6 个、Simulink/MFC/MPC 外部集 7 个、CSTR/Simscape Electrical 外部集 6 个，共 **19 个非空布局全部 `dominates`**。两个本来没有任何布局缺陷的纯注释/Stateflow 空壳模型按 `equal/无需布局` 记录。默认算法不调用 MoRe、不读取冻结参考坐标，也不依赖 MoRe 许可证。

完整 R2023b 独立批处理回归 **58/58 通过，0 skipped、0 errors**，逐项记录见 [regression-summary.json](docs/evidence/regression-summary.json)。

本报告区分三类证据：

| 类型 | 用途 | 公开入口 |
|---|---|---|
| 冻结六模型同输入实测 | 六模型逐项 Pareto、写回/撤销/重开与截图 | [pareto_report.json](docs/evidence/pareto_report.json)、[native-more-pareto.json](docs/evidence/native-more-pareto.json) |
| 外部留出与通用模型 | 防止只对六个演示模型有效 | `docs/evidence/report-generator-extra6.json`、`holdout-set1.json`、`holdout-set2.json` |
| 全量回归 | 布局、写回、接口、路由、分析、撤销和边界行为 | [regression-summary.json](docs/evidence/regression-summary.json) |

MoRe 5.13 软件致谢列出 Eclipse Layout Kernel、Google OR-Tools、JGraphT、Diff Match and Patch、matlabcontrol。这只能说明其包内组件，不能证明具体调用顺序、目标权重或私有实现。SimuNanju 没有反编译对手代码，算法由图布局、正交路由、端口几何和质量门的第一性原理实现。

## 2. 功能范围

SimuNanju 提供 38 个菜单入口，覆盖 MoRe 公开动作目录中的布局、接口、信号路由、分区、总线、分析与撤销类别，并增加一键综合布局、布局选项、清除高亮及更多可逆结构操作。

| 域 | 已实现 |
|---|---|
| 布局与走线 | 自动布局、端口块排列、精修布局、一键综合布局、直连、源/目标端口对齐、按图标文字调整尺寸 |
| 信号与接口 | 自动连线、跨层增删/上下引信号、移动接口端口、InMap、信号和端口前向改名、Goto/From 转真实连线 |
| 子系统与层次 | 创建、打散、拆分、合并子系统、跨层移动块 |
| 总线 | 创建、按所选信号或目的地拆分、合并、删除元素并撤销恢复 |
| 分析与报告 | 来源高亮、跳到源/使用点、按名称查找、子系统签名 PDF、有效关系 PDF |
| 撤销与设置 | 按图层隔离的 SimuNanju 撤销/重做与布局选项 |

## 3. 原生求解器

统一链路由真实图层和端口开始：

1. `buildGraph`、`withPortBlocks`、`portGeometry` 读取块矩形、数据端口与控制/物理端口、接口块和连接关系。
2. `layeredLayout` 选择反馈边、分层、拆分冲突供线、展开长边并执行层内排序；小图在预算内运行分支延迟、小反馈环折叠、异向二元控制环和联合层序候选。
3. `globalRowSolve` 可用时联合求解行坐标、折弯、端口偏差、长边折弯上限、可选扇出同侧与 5 px 网格；否则纯 MATLAB 回退。
4. `fitPortHeights` 在布局轮只向更粗节距增长并在量化后收缩到保持端口对齐的最小高度。
5. `compactColumns` 与双目标 `packIsolatedBlocks` 处理列坐标和无端口块二维装箱；`staggeredRoutes` 与 `beamRouteSearch` 处理正交通道和联合走线。
6. `rebuildFanoutTrees`、`routeFanTrunks`、`jointTerminals`、`quietChannels`、`routeTwoSidedFans`、`routeFeedbackLanes`、`compactOuterLanes`、`straightenDetours` 与 `separateCloseParallels` 处理局部结构与过近线。
7. `rankingKey` 同时平衡交叉/折弯相对负担、实际总数与线长/面积/宽高紧凑度；`qualityGate` 与 `qualityEnvelope` 阻断硬缺陷和主要指标退化，路由类策略不得增加近线长。
8. `previewLayout` 做多轮稳定性复核；`applyLayoutInPlace`、`captureWiringState`、`restoreWiringState` 完成语义等价写回和精确撤销/重做。

源码没有按模型名选择策略、读取固定坐标或调用 MoRe 的分支。模型名只出现在说明性注释、测试、基准和证据脚本中，不参与算法决策。

## 4. 冻结六模型 R2023b 同输入结果

条件：Windows R2023b、MoRe 5.13.0、seed 7、同一打乱输入的两份独立副本、两侧保存重开后测量、SimuNanju 侧写回并验证一次撤销/重做。每格为 `MoRe → SimuNanju`。

| 模型 | 交叉 | 折弯 | 过近线长 | 总线长 | 布局面积 | 判定 |
|---|---:|---:|---:|---:|---:|---|
| `slrgex_fuelsys` | 3→3 | 31→19 | 0→0 | 7,356→3,806 | 764,240→290,820 | dominates |
| `slrgex_f14` | 5→3 | 18→16 | 0→0 | 4,542→2,744 | 438,720→181,435 | dominates |
| `slrgex_sf_car` | 7→4 | 18→15 | 0→0 | 4,171→2,427 | 264,888→113,680 | dominates |
| `slrgex_sf_climate_control` | 12→7 | 26→25 | 0→0 | 6,665→5,556 | 496,400→250,825 | dominates |
| `slrgex_vdp` | 0→0 | 9→8 | 0→0 | 2,908→2,316 | 164,052→85,905 | dominates |
| `slrgex_radar_eml` | 0→0 | 2→2 | 0→0 | 895→485 | 151,200→92,910 | dominates |

合计：

| 指标 | MoRe | SimuNanju | 原生 / MoRe |
|---|---:|---:|---:|
| 交叉 | 27 | 17 | 63.0% |
| 折弯 | 104 | 85 | 81.7% |
| 总线长 | 26,537 | 17,334 | 65.3% |
| 布局面积 | 2,279,500 | 1,015,575 | 44.6% |

六张图两侧块重叠、穿块线段、非正交线段均为 0；SimuNanju 的宽、高、过近线长和反馈自交均逐项不劣或领先。六模型 `manifest` 中原始源不变、打乱输入校验和稳定、语义、线树等价、写回、撤销/重做、保存重开、端口顺序、分支余额和截图全部通过。

## 5. 外部泛化证据

### 5.1 Report Generator 额外 6 模型

`ccaller`、`cfunction`、`fuelsys_fuel_rate_control`、`slexLawOfLargeNumbersExample`、`sltestTestSequenceDebouncerExample`、`stt_boiler` 全部 `dominates`。例如 `debouncer` 为交叉 1→1、折弯 4→2、线长 771→574、面积 55,680→40,600；`law` 为折弯 5→3、线长 702→506、面积 260,260→130,425。

### 5.2 外部集 1

`sldemo_msfcn_edge_detect/lms/frame`、`mpc_doubleint/papermachine/motor`、`CSTR_OpenLoop` 共 7 个布局全部 `dominates`；`slrgex_annotation` 无信号线且输入本无缺陷，记 `equal/无需布局`。其中 `mpc_motor` 从 MoRe 的 10 交叉/14 折弯/3,385 线长/296,595 面积提升为原生 1/11/1,594/113,816；`CSTR_OpenLoop` 线长 415→200、面积 72,980→48,380。

### 5.3 外部集 2

`CSTR_INOUT`、`CSTR_ClosedLoop`、`power_DiscreteShiftRegister/FirstOrderFilter/Mean/SampleAndHold` 共 6 个布局全部 `dominates`；`sf_pw_if_` 是无数据线空壳，记 `equal`。其中 `CSTR_ClosedLoop` 从 MoRe 的 0 交叉/3 折弯/1,023 线长/138,535 面积达到原生 0/2/655/112,200；`mpc` 与电源控制模型覆盖左向掩码子系统、异向二元控制环、无端口块、二维装箱和近距平行线分离。

以上 19 个非空外部布局均通过硬缺陷检查、语义保持与保存重开；它们覆盖的拓扑与六模型不同，用于验证算法由通用约束而非模型记忆驱动。

## 6. 质量边界

- 整数联合行求解依赖可选 MATLAB `intlinprog`；缺少时使用纯 MATLAB 回退，未单独宣称回退与六模型同指标。
- 文字和普通注释使用估算净空代理，没有逐标签渲染字形/OCR 遮挡保证；`measurementGate` 明确标为未测量。
- 反馈自交超过 120 块或环枚举预算时可能为 `NaN`，不能按 0 处理。
- dummy、行求解、beam、小图联合候选均有预算；超限时回退或保留输入。
- 19 个外部模型和六模型证明通用性显著增强，但不能替代任意新工程的固定输入哈希、seed、指标口径与保存重开验收。
- MoRe 只作开发期基线；最终工具和默认入口可在许可证失效后独立运行。
