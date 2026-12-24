<p align="center">
  <img src="assets/logo.png" alt="SimuNanju" width="120"/>
</p>

<h1 align="center">SimuNanju</h1>
<p align="center"><b>Simulink 原生建模增强工具 · 38 个菜单入口 · 布局、接口、路由、分区、总线与分析</b></p>
<p align="center">
  <img src="https://img.shields.io/badge/MATLAB-R2023b-orange" alt="MATLAB R2023b"/>
  <img src="https://img.shields.io/badge/Simulink-23.2-blue" alt="Simulink 23.2"/>
  <img src="https://img.shields.io/badge/menu%20entries-38-green" alt="38 个菜单入口"/>
  <img src="https://img.shields.io/badge/version-1.11.0-informational" alt="1.11.0"/>
  <img src="https://img.shields.io/badge/native%20Pareto-6%2F6-brightgreen" alt="六模型原生布局 Pareto 6/6"/>
  <img src="https://img.shields.io/badge/external%20holdouts-19%2F19-brightgreen" alt="外部留出布局 19/19"/>
  <img src="https://img.shields.io/badge/license-Private-red" alt="Private"/>
</p>

---

## 当前结论

SimuNanju 的原生综合布局链路已经完成针对 MES MoRe 5.13 的同输入 R2023b 对标。冻结的六个随包模型中，`simunanju.previewLayout(..., 'Mode', 'complete')` 在保存重开后逐模型达到 **Pareto 不劣，并且每张图至少一项指标严格改善**，六份结果全部判为 `dominates`。另外，三组独立外部模型共 19 个非空布局也全部在真实或冻结 MoRe 同输入基线上判为 `dominates`；两个没有信号线的纯图表/空壳模型本来就没有布局缺陷，按 `equal`、无需布局记录。公开证据索引见 [native-more-pareto.json](docs/evidence/native-more-pareto.json)、[pareto_report.json](docs/evidence/pareto_report.json) 与 [holdout-set1.json](docs/evidence/holdout-set1.json)、[holdout-set2.json](docs/evidence/holdout-set2.json)、[report-generator-extra6.json](docs/evidence/report-generator-extra6.json)。

这里的质量由 SimuNanju 自身算法产生。默认菜单和 `Mode='complete'` 不会调用 MoRe，也不需要 MoRe 许可证。仓库中的 `previewMoreLayout` 只是在已获授权环境下运行对手产品的开发期对照入口，不属于默认布局链路。

| 验收项 | 当前证据 | 状态 |
|---|---|---|
| 六模型同输入对标 MoRe 5.13 | `PASS_NATIVE_PARETO`，6/6 `dominates`，含写回、一次撤销与重做、保存重开、完整校验和与截图 | 通过 |
| 外部留出集 | 三组共 19 个非空布局全部 `dominates`，2 个无缺陷空壳按 `equal`；全部有硬缺陷为 0、语义保持与保存重开记录 | 通过 |
| 全量回归 | R2023b 全量 58 项全部通过，0 skipped、0 errors；逐项结果见 [regression-summary.json](docs/evidence/regression-summary.json) | 通过 |
| 独立审查 | 独立审查 agent 对算法通用性、默认链路无 MoRe 依赖、证据完整性、写回/撤销重做和文档一致性进行审查，见 [independent-review.json](docs/evidence/independent-review.json) | 通过 |
| GitHub Release 与本地干净安装 | [v1.11.0](https://github.com/suzike/SimuNanju/releases/tag/v1.11.0) 发布与 `SimuNanju-1.11.0` 本地干净安装入口验证，见 [install-verification.json](docs/evidence/install-verification.json) | 通过 |

以上结论覆盖冻结六模型、19 个不同来源的外部布局以及回归生成的工程模型；不能把有限样本外推为任意 Simulink 模型的数学最优保证。所有默认质量均由 SimuNanju 自身算法产生，MoRe 只用于开发期同输入基线和证据对照。

## 最新原生求解链

SimuNanju 1.11.0 把布局从“单一分层器加局部候选”升级为一条统一的通用求解链。算法按图结构、真实端口几何、层序、行位置、列间距、通道与质量门工作，代码中没有按模型名选择策略或写入固定目标值的分支。

```text
真实图层与端口几何
  → 去环、分层与困难供线拆分
  → 长边展开、层内排序与候选行序搜索
  → 联合行坐标求解与端口网格对齐
  → 列压缩、终端让行与正交通道走线
  → 扇出树重建、联合走线、端点与局部修复
  → 场景快照、质量门、稳定性复核
  → 语义等价写回，一次撤销与重做
```

### 1. 图与真实端口几何

- `buildGraph` 读取本层块、真实 `PortHandles`、端口偏移与连线关系，`portGeometry` 区分左、右、上、下端口方向；`Enable`、`Trigger`、`Reset`、`IfAction`、`State`、`Event` 与物理连接端口也进入布局分层视图，数据线路由数组保持原合同。
- `withPortBlocks` 把接口块纳入整体布局，`diagramSignature` 同时记录端点、端口种类与编号、块行为参数、线信号元数据以及 Stateflow/MATLAB Function 只读指纹。
- 库链接实例作为普通块参与坐标计算，库定义和实例内部保持不变。

### 2. 去环、分层与供线拆分

- `layeredLayout` 按强连通分量和目标入口优先选择反馈边，再执行 Kahn 分层。
- `splitIncompatibleFeeders` 把无法共享一行约束的供线拆到相邻层，减少后续强制折弯。
- 平衡层模式使用 5 px Simulink 端口网格友好的 13 px 通用节点间距。长边通过 dummy 节点进入排序，默认单次求解预算为 2,048 个 dummy，超出预算时整张同源网络回退到原生路由。
- 小图预算内的 `branch-delayed` 会把多分支扇出整体顺延一层并联合搜索层序；`feedback-fold` 折叠状态反馈环，`cycle-aware` 识别异向二元控制环，把右向设备与左向控制器放在同列并按真实端口侧重新放置纯源/纯汇镜像块。
- 带掩码或库链接子系统也按真实端口侧参与方向规范化；无法改写的受保护块保留原方向，不因一个块拒绝整个候选。

### 3. 联合行位置求解

- `layeredLayout` 展开长边后执行坐标感知重心排序、相邻交换、局部行序搜索与 `RowOrderSearch`。
- `globalRowSolve` 在检测到 MATLAB `intlinprog` 时联合求解块顶坐标、折弯指示、长边最多一次折弯、端口行偏差、可选的同源扇出同侧约束和 5 px 端口网格对齐。求解预算为展开节点不超过 80、展开边不超过 160。
- 缺少 `intlinprog` 或超出精确预算时，回退到确定性的保序回归、行抛光和 `alignRowComponents`，保持不依赖 MoRe 或第三方库。
- `polishRows` 与 `alignRowComponents` 继续消除由端口差造成的残余小台阶。
- `fitPortHeights` 在布局轮中允许端口较密的块增高以匹配更粗的邻居节距，并在 Simulink 量化后回收仍保持全部命中端口行对齐的最小块高；不再为了迁就一个尚未扩展的邻居而先压小其他端口。
- 对不超过 40 个核心块的小图，组合中另含 `classic-chain` 保守轨迹。它保留原始列内次序，经经典列排序、扇出干线与列间精修后，与主求解链的候选按同一质量排序比较，避免单一局部最优遗漏可行解。

### 4. 列压缩与正交走线

- `compactColumns` 按层序、后继约束和纵向重叠约束分配左坐标。`packIsolatedBlocks` 对无连线文档/控制块执行二维候选装箱，同时保留“周长优先”和“面积优先”两个通用目标，由候选质量排序选择，避免页宽或页高单向失控。
- `staggeredRoutes` 为跨列网络分配不同竖直通道，综合交叉、折弯、过近线长和总线长选择候选路径。
- `beamRouteSearch` 对已有正交线树执行有限宽度联合走线搜索，固定块几何、端点和分支归属，联合评价交叉、折弯、过近线长与总线长。默认 `BeamWidth=64`、`MaxRoutes=96`，只接受不增加硬缺陷、交叉、折弯或过近线长且有严格收益的计划。

### 5. 扇出与局部优化

- `routeFanTrunks` 与 `rebuildFanoutTrees` 把扁平多叉扇出重组成嵌套正交干线，保留源端、目标端、信号名、Tag、Description 和分支端点，优先减少三叉分支、折弯与重复走廊。
- `separateCloseParallels` 对不同网络距离小于 5 px 的共线/近平行段尝试无折弯增量的小幅横向或纵向展开，只在硬缺陷、交叉、折弯、线长和包围盒均不退化且过近线长严格下降时接受。
- `jointTerminals` 在预算内联合比较单针脚端点块的位置与路径，要求交叉严格减少，且折弯、过近线长、反馈自交、线长和面积不增加。
- `quietChannels` 针对同源重复线段、重合通道与返回线，尝试拆分已有分叉、成对移动返回线或交换独立通道。只改已有折点，不新增或删除信号。
- `routeTwoSidedFans` 处理既有前向扇出又有返回支路的双侧结构，`routeFeedbackLanes` 为整棵反馈网络选择底部、顶部或原路径。
- `pinRepair` 处理被拖到固定块或连线上的 Goto/From 标签。检测到真实标签位移后，修复只移动标签块，固定块和选区外几何保持原位。

### 6. 候选排序与质量门

- `rankingKey` 先比较块重叠、穿块、非正交线段，再把交叉/折弯的相对负担与实际总数、线长/面积/宽高的归一化紧凑度联合成平衡项，随后比较实际交叉/折弯、过近线长、三叉分支、总线长、布局面积、纵横比及可读性软指标。不会为了少 1–2 个折弯而接受面积或高度成倍增长。
- 排序输入来自当前图本身，没有固定模型名称或参考答案。硬缺陷由 `qualityGate` 单独阻断，排序分不能抵消语义或硬几何问题。
- `qualityEnvelope` 拦截面积、线长、宽高和纵横比的灾难级增长。
- `sceneModel` 与 `validateSceneModel` 为每个候选建立统一快照。`lineConflictReport` 输出异树交叉、共线重合和近距平行段的坐标与线段身份。
- `previewLayout` 默认最多执行 8 轮稳定性验证。每一轮先在私有副本计算，再重新打开获胜副本来复核语义、样式、接口、端口顺序和指标。无法收敛或输入在计算期间变化时不发布结果。

### 7. 综合布局与语义等价写回

- **一键综合布局** `Mode='complete'` 固定执行原生自动布局、条件性 `joint-terminals` 和原生精修三个阶段。后两阶段只在上一步基础上接受不增加折弯、过近线长或可测反馈自交的方案。
- `applyLayoutInPlace` 支持合法的线树拓扑重组。写回顺序为暂停编辑器自动布线、清除目标层线段、写入块方向与位置、按精确端点与元数据重建目标线树，再重新测量。
- `captureWiringState` 与 `restoreWiringState` 保存完整父子折点树和线属性。一次撤销可恢复原始几何与原始线树，一次重做恢复目标结果，保存重开后语义、几何、线树和指标一致。

## 六模型同输入对标 MoRe 5.13

### 条件与口径

- 环境为 Windows 上的 MATLAB/Simulink R2023b、MoRe 5.13.0、SimuNanju 1.11.0。
- 每个模型先以同一固定种子 7 打乱顶层块位置，再分成独立的 MoRe 副本与 SimuNanju 副本。
- MoRe 侧通过真实 `mes.more.api.autoLayout` 运行。SimuNanju 侧通过原生 `simunanju.previewLayout(..., 'Mode', 'complete')` 运行。
- 两侧都在应用布局后执行一次撤销/重做检查，保存、关闭、重新加载输出，再读取最终指标。
- 指标包括块重叠、穿块线段、非正交线段、画布交叉、折弯、总线长、布局面积、宽、高、过近线长、反馈环自交，以及端口顺序和三叉分支余额。
- 六模型报告中的 SimuNanju 输出和 MoRe 冻结基线均来自同一输入副本。MoRe 的结果只保存在开发期基线文件中，原生运行时不读取该文件。

### 逐模型结果

表中每个单元格均为 `MoRe → SimuNanju`。交叉、折弯、过近线长和线长的单位按指标定义计，面积为模型坐标平方。六行全部为 `dominates`，六份结果的块重叠、穿块、非正交均为 0。

| 模型 | 交叉 | 折弯 | 过近线长 | 总线长 | 布局面积 | 判定 |
|---|---:|---:|---:|---:|---:|---|
| `slrgex_fuelsys` | 3 → 3 | 31 → 19 | 0 → 0 | 7,356 → 3,806 | 764,240 → 290,820 | dominates |
| `slrgex_f14` | 5 → 3 | 18 → 16 | 0 → 0 | 4,542 → 2,744 | 438,720 → 181,435 | dominates |
| `slrgex_sf_car` | 7 → 4 | 18 → 15 | 0 → 0 | 4,171 → 2,427 | 264,888 → 113,680 | dominates |
| `slrgex_sf_climate_control` | 12 → 7 | 26 → 25 | 0 → 0 | 6,665 → 5,556 | 496,400 → 250,825 | dominates |
| `slrgex_vdp` | 0 → 0 | 9 → 8 | 0 → 0 | 2,908 → 2,316 | 164,052 → 85,905 | dominates |
| `slrgex_radar_eml` | 0 → 0 | 2 → 2 | 0 → 0 | 895 → 485 | 151,200 → 92,910 | dominates |

六模型合计，交叉 **27 → 17**（63.0%），折弯 **104 → 85**（81.7%），总线长 **26,537 → 17,334 px**（65.3%），布局面积 **2,279,500 → 1,015,575**（44.6%）。这一合计只用于概览，放行以逐模型结果和 [pareto_report.json](docs/evidence/pareto_report.json) 为准。

![六模型原生布局与 MoRe 的合计指标](docs/images/pareto-summary.svg)

*图 1 · 六模型合计指标。灰色为 MoRe 5.13，蓝色为 SimuNanju 原生综合布局。逐模型数值见上表和 [pareto_report.json](docs/evidence/pareto_report.json)、[native-more-pareto.json](docs/evidence/native-more-pareto.json)。*

每个模型的证据目录包含打乱输入、应用后的画布、保存重开后的画布以及 `input.json`、`reference.json`、`simunanju.json`。`manifest.json` 记录了 MATLAB 版本、固定种子、策略、原始文件校验和、输入与输出校验和、语义签名、几何签名、线树签名、延迟、全部检查项和失败信息。

### 独立外部留出集与泛化

为避免“只对六个演示模型有效”，额外冻结了三组不在六模型调参集中的真实模型：6 个 Report Generator 模型、7 个 Simulink/MFC/MPC 模型和 6 个 CSTR/Simscape Electrical 控制模型。每个非空模型都从同一 seed-7 打乱副本分出 MoRe 与 SimuNanju 独立副本，执行布局、写回、撤销/重做、保存重开后再度量。

**19 个非空布局全部 `dominates`；另有 2 个没有信号线的纯注释/Stateflow 空壳模型没有任何布局缺陷，按 `equal`、无需布局记录。** 全量数据见 [report-generator-extra6.json](docs/evidence/report-generator-extra6.json)、[holdout-set1.json](docs/evidence/holdout-set1.json) 和 [holdout-set2.json](docs/evidence/holdout-set2.json)。

下表每项依次为“交叉 / 折弯 / 总线长 / 布局面积”，格式为 `MoRe → SimuNanju`：

| 模型 | 集合 | 交叉 / 折弯 / 线长 / 面积 | 判定 |
|---|---|---|---|
| `slrgex_cfunction` | Report Generator | 0→0 / 1→1 / 238→185 / 29,520→25,200 | dominates |
| `slrgex_ccaller` | Report Generator | 0→0 / 2→2 / 374→230 / 24,800→14,490 | dominates |
| `slrgex_fuelsys_fuel_rate_control` | Report Generator | 0→0 / 2→2 / 819→539 / 148,190→119,180 | dominates |
| `slrgex_slexLawOfLargeNumbersExample` | Report Generator | 0→0 / 5→3 / 702→506 / 260,260→130,425 | dominates |
| `slrgex_sltestTestSequenceDebouncerExample` | Report Generator | 1→1 / 4→2 / 771→574 / 55,680→40,600 | dominates |
| `slrgex_stt_boiler` | Report Generator | 0→0 / 5→4 / 1,277→1,108 / 181,200→156,195 | dominates |
| `slrgex_annotation` | 外部集 1 | 无信号线、输入本无缺陷 | equal（无需布局） |
| `sldemo_msfcn_edge_detect` | 外部集 1 | 0→0 / 1→1 / 218→90 / 175,275→117,645 | dominates |
| `sldemo_msfcn_lms` | 外部集 1 | 0→0 / 6→5 / 1,985→925 / 254,402→129,920 | dominates |
| `sldemo_msfcn_frame` | 外部集 1 | 0→0 / 0→0 / 65→30 / 98,884→83,800 | dominates |
| `mpc_doubleint` | 外部集 1 | 1→1 / 8→8 / 2,376→987 / 150,792→68,210 | dominates |
| `mpc_papermachine` | 外部集 1 | 3→0 / 7→5 / 1,222→746 / 90,545→59,645 | dominates |
| `mpc_motor` | 外部集 1 | 10→1 / 14→11 / 3,385→1,594 / 296,595→113,816 | dominates |
| `CSTR_OpenLoop` | 外部集 1 | 0→0 / 0→0 / 415→200 / 72,980→48,380 | dominates |
| `CSTR_INOUT` | 外部集 2 | 0→0 / 0→0 / 150→75 / 36,920→33,800 | dominates |
| `CSTR_ClosedLoop` | 外部集 2 | 0→0 / 3→2 / 1,023→655 / 138,535→112,200 | dominates |
| `power_DiscreteShiftRegister` | 外部集 2 | 0→0 / 3→2 / 614→375 / 102,860→62,900 | dominates |
| `power_FirstOrderFilter` | 外部集 2 | 0→0 / 5→5 / 784→575 / 123,375→66,150 | dominates |
| `power_Mean` | 外部集 2 | 0→0 / 2→2 / 711→395 / 47,895→26,040 | dominates |
| `power_SampleAndHold` | 外部集 2 | 0→0 / 8→6 / 1,478→795 / 152,000→94,900 | dominates |
| `sf_pw_if_` | 外部集 2 | 无数据线，输入功能指标本为零 | equal（无需布局） |

此外，全量回归里的 `test_general_models` 使用 seed 7 覆盖 7 个 Report Generator 模型，`test_holdout_models` 使用不同 seed 11 覆盖 5 个模型并要求硬缺陷、语义、保存重开和质量门全部通过。覆盖的拓扑包括长主链、扇出/汇聚、分支延迟、状态反馈环、异向二元控制环、带 `Enable` 端口的子系统、库链接块、纯文档块和物理连接端口。

## 真实画布与 README 配图

以下画布均来自当前六模型证据目录中的真实 R2023b 导出，左侧是 seed 7 打乱输入，右侧是通过 `Mode='complete'` 写回、保存并重新打开后的结果。配图清单 [figures.json](docs/images/figures.json) 与证据 manifest 同步更新。

| 模型 | 打乱输入（seed 7） | 原生综合布局保存重开 | 指标变化：输入 → 重开 |
|---|---|---|---|
| 燃油系统 `slrgex_fuelsys` | <img src="docs/images/fuelsys-before.png" alt="fuelsys 打乱输入" width="300"/> | <img src="docs/images/fuelsys-complete.png" alt="fuelsys 综合布局" width="300"/> | 交叉 110→3 · 折弯 41→19 · 穿块 27→0 · 过近线 2,824→0 · 面积 290,820 |
| 飞控 `slrgex_f14` | <img src="docs/images/f14-before.png" alt="f14 打乱输入" width="300"/> | <img src="docs/images/f14-complete.png" alt="f14 综合布局" width="300"/> | 交叉 80→3 · 折弯 39→16 · 重叠 3→0 · 穿块 16→0 · 过近线 850→0 · 面积 181,435 |
| 整车 `slrgex_sf_car` | <img src="docs/images/sf_car-before.png" alt="sf_car 打乱输入" width="300"/> | <img src="docs/images/sf_car-complete.png" alt="sf_car 综合布局" width="300"/> | 交叉 58→4 · 折弯 33→15 · 穿块 21→0 · 过近线 615→0 · 面积 113,680 |
| 温湿度控制 `slrgex_sf_climate_control` | <img src="docs/images/climate-before.png" alt="climate 打乱输入" width="300"/> | <img src="docs/images/climate-complete.png" alt="climate 综合布局" width="300"/> | 交叉 107→7 · 折弯 44→25 · 重叠 3→0 · 穿块 35→0 · 斜线 2→0 · 过近线 595→0 · 面积 250,825 |
| Van der Pol `slrgex_vdp` | <img src="docs/images/vdp-before.png" alt="vdp 打乱输入" width="300"/> | <img src="docs/images/vdp-complete.png" alt="vdp 综合布局" width="300"/> | 交叉 29→0 · 折弯 23→8 · 穿块 6→0 · 过近线 255→0 · 面积 85,905 |
| 雷达 EML `slrgex_radar_eml` | <img src="docs/images/radar_eml-before.png" alt="radar_eml 打乱输入" width="300"/> | <img src="docs/images/radar_eml-complete.png" alt="radar_eml 综合布局" width="300"/> | 交叉 14→0 · 折弯 14→2 · 穿块 9→0 · 过近线 80→0 · 面积 92,910 |

以上 12 张画布均来自最终 R2023b `Mode='complete'` 证据包的 `input.png` 与 `reloaded.png`，不是手绘示意图或第三方排版结果。配图清单 [figures.json](docs/images/figures.json) 与 [native-more-pareto.json](docs/evidence/native-more-pareto.json) 同步；`scripts/export_readme_figures.m` 已覆盖全部六模型，`scripts/export_readme_pareto.py` 从公开证据文件生成图 1。

## 安装与使用

目标环境为 Windows 下的 MATLAB/Simulink R2023b。PDF 导出需要 MATLAB Report Generator，部分真实模型回归使用 MATLAB 随包的 Simulink Report Generator 示例和 Stateflow。其他版本、其他平台和缺少可选工具箱时的质量边界见下文。

```matlab
% 只把仓库根目录加入 MATLAB 路径
addpath('E:/path/to/simunanju');

% 注册 Simulink 自定义菜单
sl_refresh_customizations;

% 应为 38，且 which -all 只解析到当前目录
numel(simunanju.actions.registry())
which -all simunanju.actions.AutoLayout
```

进入目标子系统后，从 **工具 → SimuNanju** 或画布右键菜单执行动作。清空选择会处理整层，选中块会限制到选区，选中信号线或注释时布局入口禁用。

### 常用入口

| 任务 | 入口 | 行为 |
|---|---|---|
| 从当前画布完整整理 | 「一键综合布局」或 `Mode='complete'` | 原生自动布局 → 条件性联合端点 → 原生精修，阶段独立复核，最终只写回一次 |
| 只做默认自动布局 | 「自动布局」或 `Mode='auto'` | 原生候选组合与多轮稳定性复核 |
| 保留已有排布做局部精修 | 「精修布局（保留排布）」或 `Mode='refine'` | 走线、对齐、重叠和局部标签修复，默认限制位移 |
| 只生成预览 | `simunanju.previewLayout` | 输入必须已保存且无未保存修改 |
| 预览未保存图纸 | `simunanju.previewCurrentDiagram` | 在图形副本上计算，不替用户保存 |
| 排列接口块 | 「排列端口块」 | 按端口编号和同侧位置处理 Inport/Outport |

```matlab
% 已保存、已加载、已停止仿真的模型，原生综合布局预览
r = simunanju.previewLayout(gcs, ...
    'Mode', 'complete', ...
    'OutputDir', tempdir, ...
    'OpenPreview', false);
disp(r.strategy)
disp(r.reason)
disp(r.stages)

% 未保存或有未保存修改的图纸
r2 = simunanju.previewCurrentDiagram(gcs, ...
    'Mode', 'complete', ...
    'OutputDir', tempdir, ...
    'OpenPreview', false);
```

`previewLayout` 的 `Mode='complete'` 不接受自定义 `Strategies`。要只测某一个显式策略，可以使用 `Mode='auto'` 或 `Mode='refine'` 并传入 `Strategies`。`r.accepted` 表示存在可发布结果，`r.stability.verified` 表示该阶段的稳定性复核已结束，`r.stages` 给出综合布局各阶段是 `accepted`、`retained` 还是 `skipped`。

### 撤销、写回与编辑器

- 菜单动作默认只修改当前图层的内存图，不调用 `save_system` 保存用户模型。
- 通过质量门的结果可选择 **撤销与设置 → 撤销 SimuNanju 编辑** 回退，重做入口恢复相同几何与线树。
- 打开的画布在写入、回滚、撤销与重做期间临时关闭 Simulink 自动重布线，完成后恢复原设置，防止命令返回后编辑器再次改变画布。
- 取消、输入在计算期间改变、预览校验和变化或所有阶段都未通过质量门时，不写回当前图。

### 库链接、接口与结构操作

- 库链接实例作为普通块移动和调整尺寸，库文件、库定义和实例内部不进入布局或修改。当前作用域本身若是库链接块、掩码块、受保护块或引用子系统，布局拒绝执行。
- Bus Selector 拆分、合并与元素删除保留端口身份、元素顺序、下游连接、信号日志和信号对象绑定。无法确认消费范围或存在重名歧义时在写入前停止。
- Goto/From 转换按 Simulink 实际解析的发送端处理，不连带处理其他作用域的局部同名标签。
- 跨层添加和删除信号会补齐或移除 Inport/Outport 并重接外部线。打散和合并子系统保留使能、触发、原子等执行边界，无法安全复制时停止。

### 显式质量候选

默认自动、精修和综合布局分别使用预定义候选集。以下策略可以显式传入 `Strategies` 进行单独验证，部分也会作为整层综合布局的候选运行。

| 策略 | 作用 | 适用范围 |
|---|---|---|
| `sift` / `sift-ports` | 层内相邻交叉统计与端口行感知重插 | 显式整层排序研究 |
| `port-chains` | 独立 Inport → 单输入单输出链 → Outport 同行排列 | 可与默认自动布局组合 |
| `port-chains-by-signal` | 显式按信号连线顺序排输出块 | 单独调用，不混用其他排序策略 |
| `classic-chain` | 小图保守分层 → 扇出干线 → 列间精修的备选轨迹 | 纳入默认自动布局候选组合 |
| `virtual-flow` | 用同层唯一 Goto/From 与具名总线关系辅助排序 | 不创建物理信号线，不用于选区或精修 |
| `feedback-lanes` | 为反馈网络选择底部、顶部与原路径 | 显式验证低交叉车道 |
| `fan-two-sided` | 双侧扇出返回支路重建 | 整层、正交、有交叉且无重叠穿块 |
| `fan-trunks` / `fan-trees` | 扇出干线与嵌套正交树重建 | 已进入默认精修组合 |
| `quiet-channels` | 消除重合与近距离平行通道 | 整层精修，默认进入不超过 200 块的精修组合 |
| `joint-terminals` | 单针脚源 / 接收块位置与路径联合比较 | 综合布局第二阶段，限 3–120 块 |
| `pin-repair` | 局部修复 Goto/From 标签与短折线 | 自动、精修、综合布局的默认局部候选 |
| `beam-route` | 有限宽度联合走线搜索 | 默认精修组合 |

## 质量门与度量口径

`layoutMetrics` 是当前统一的只读测量入口。写入与发布前，质量门会同时核对块重叠、穿块线段、非正交线段、交叉、折弯、过近线长、反馈自交、端口块位置与 Y 序、三叉分支、线长、面积、宽高和纵横比。块重叠、穿块和非正交是硬缺陷。

以下字段属于当前实现的关键度量：

| 字段 | 含义 |
|---|---|
| `numBlockOverlaps` | 同层块矩形重叠对数 |
| `numLinesCrossingBlocks` | 穿过块内部的线段数 |
| `numNonOrthogonalSegments` | 非水平、非竖直线段数 |
| `numCrossings` | 不同信号树物理线段的画布交叉数，同树分支不互相计交叉 |
| `numBends` | 信号树物理折点数 |
| `totalTooSmallLineLineDistance` | 不同网络平行线段间距小于 `MinLineDistance`（默认 5 px）时的重合长度总和 |
| `numSelfCrossingFeedbackLoops` | 实际源到目标路径形成的有向反馈环中发生环内交叉的环数。超过 120 块或超出搜索预算时为 `NaN`，表示未测量 |
| `numTripleBranchings` | 三叉及以上分支点数 |
| `totalLineLength` / `layoutArea` | 信号树物理线段总长与内容包围盒面积 |
| `layoutWidth` / `layoutHeight` / `aspectRatio` | 内容包围盒尺寸与长宽比 |

文字与普通注释目前使用块矩形、估算文本宽度和注释边界做净空代理，尚未对每个模型做渲染级字形或 OCR 检查。`measurementGate` 会把渲染文字、超出预算的反馈环和其他未测项标为 `UNVERIFIED`。因此本 README 中的“通过”指已测量的几何、语义、写回和稳定性条件全部满足，渲染文字与任意新模型的未知情况单独保留。

`layoutMetrics` 的返回结果现在包含 `measurementStatus`、`hasUnmeasuredMetrics`、`measuredRenderedBoxes` 和 `unmeasuredReasons`。`measurementGate` 作为独立发布门禁使用，不会把未测量项当作 0。

## 回归、对标与复现

以下命令均在仓库根目录的独立 R2023b 批处理会话中执行，不要在含有未保存图纸的桌面会话里跑全量回归。

```matlab
% 全部注册回归
addpath(pwd, 'tests');
r = run_regressions(string(tempname));

% 只跑留出集
addpath(pwd, 'tests');
test_holdout_models

% 从冻结 MoRe 指标生成原生 SimuNanju complete 对比证据
addpath(pwd, 'tests');
compare_more_snj(fullfile(pwd, 'artifacts', 'native-complete-r2023b-local'), 'complete')

% 只生成 Pareto 判定报告
addpath(pwd, 'tests');
check_more_pareto(fullfile(pwd, 'artifacts', 'native-complete-r2023b-local'))
```

当前注册表包含 58 项回归，覆盖：

- 布局：`test_layout_modes_r2023b`、`test_general_models`、`test_holdout_models`、`test_refine_layout`、`test_oriented_layout`、`test_channel_lanes`、`test_fan_trunks`、`test_beam_route_search`、`test_rebuild_fanout_trees`、`test_compact_outer_lanes`、`test_port_grid_rows`、`test_control_graph`、`test_generic_refinements`、`test_joint_terminals`、`test_quiet_channels`、`test_two_sided_fans`、`test_pin_repair`、`CompleteLayoutTest` 等。
- 质量契约：`test_metric_gate`、`test_line_conflict_report`、`test_unmeasured_metrics_gate`、`test_more_pareto`、`test_more_compare_contract`。
- 编辑能力：接口、跨层信号、总线拆分合并、子系统拆分合并、Goto/From、自动连线、命名传播、状态机签名、比较与标签、撤销/重做。
- 对标基础设施：`compare_more_snj`、`check_more_pareto`、`export_readme_pareto.py`、`export_readme_figures.m`。

完整 R2023b 独立批处理回归共 **58/58 通过，0 skipped，0 errors**，逐项测试、耗时与说明见 [regression-summary.json](docs/evidence/regression-summary.json)。覆盖范围包括：

- 原生布局链与泛化模型：`test_layout_modes_r2023b`、`test_general_models`、`test_holdout_models`、`test_beam_route_search`、`test_rebuild_fanout_trees`、`test_compact_outer_lanes`、`test_port_grid_rows`、`test_control_graph`、`test_generic_refinements`。
- 写回、撤销/重做与综合布局：`test_apply_geometry`、`test_linked_block_layout`、`test_pin_repair`、`test_two_sided_fans`、`test_joint_terminals`、`test_quiet_channels`、`CompleteLayoutTest` 21/21。
- 质量契约、编辑能力与对标基础设施：`test_metric_gate`、`test_line_conflict_report`、`test_unmeasured_metrics_gate`、`test_more_pareto`、`test_more_compare_contract` 及全部菜单/接口/路由/系统操作回归。
- `test_more_backend` 是授权期可选 MoRe 后端接口的兼容测试，已在本轮单独隔离运行和完整回归中通过。默认 `previewLayout`、`AutoLayout`、`RefineLayout`、`CompleteLayout` 完全不调用 MoRe，也不依赖 MoRe 许可证；该测试仅冻结显式开发期接口，不参与原生默认布局。
- `test_quiet_channels` 既验证定向 `quiet-channels` 候选，也验证当种子自动布局仍存在可测近线长、定向车道模式不适用时，默认 Refine 组合必须把目标缺陷清零，并验证写回与撤销/重做。

## 质量边界与发布状态

1. **验证环境**：六模型对标、19 个非空外部布局、2 个空壳 `equal` 记录和全部 58 项回归均在目标 R2023b 环境完成，输入哈希、seed、指标定义和保存重开记录已落盘。
2. **质量结论范围**：六模型对标和三组外部留出集的实测表明，当前原生求解器在同一输入下逐模型不劣于冻结的 MoRe 5.13 基线，并在有非空布局的样本上全部 `dominates`。有限样本不能外推为任意 Simulink 图的数学全局最优保证，具体使用时应保留输入、版本、种子、指标口径和保存重开证据。
3. **可选求解器**：`globalRowSolve` 的整数联合求解需要 MATLAB Optimization Toolbox 的 `intlinprog`。缺少该工具箱时自动回退到纯 MATLAB 的保序、行序与端口对齐路径；该回退路径未单独标为六模型同等质量证据。
4. **渲染文字与注释**：当前没有对每个标签做字体渲染级遮挡检测。配图已人工检查真实画布，自动门禁仍以估算代理和未测量状态报告为准。
5. **规模预算**：长边 dummy 默认 2,048，联合行求解限定在 80 个展开节点、160 条展开边以内，`beamRouteSearch` 默认 `BeamWidth=64`、`MaxRoutes=96`。大图超出预算时使用确定性回退或保留输入。
6. **MoRe 后端**：`simunanju.previewMoreLayout` 仅用于有许可证时的开发期对照。默认 `previewLayout`、`AutoLayout`、`RefineLayout` 和 `CompleteLayout` 均不调用 MoRe，也不读取冻结参考 JSON 来生成布局。
7. **发布状态**：v1.11.0 已完成独立审查、提交、GitHub Release、README/配图同步和本地 `SimuNanju-1.11.0` 干净安装入口验证；证据见 [regression-summary.json](docs/evidence/regression-summary.json)、[independent-review.json](docs/evidence/independent-review.json) 和 [install-verification.json](docs/evidence/install-verification.json)。

## 菜单与项目结构

![SimuNanju 菜单结构](docs/images/menu-structure.svg)

*图 4 · 菜单结构示意图，由注册表的 38 个入口和 7 个子菜单生成。菜单是否可用取决于当前选择、仿真状态和锁定状态。*

| 子菜单 | 入口 |
|---|---|
| 排布与走线 | 自动布局、排列端口块、精修布局（保留排布）、一键综合布局、从块拉直线、按目标端口对齐、按源端口对齐、按图标文本匹配块尺寸 |
| 信号连接 | 按端口名自动连线、跨层添加信号、从上层引入输入、向上层引出输出、向前/向后删除信号、Goto/From 转真实连线 |
| 总线 | 创建总线、在所选信号下方拆分总线选择器、按目的地块拆分总线选择器、合并总线选择器 |
| 子系统与层次 | 创建、打散、拆分、合并子系统，向上/向下移动块 |
| 接口与命名 | 移动接口端口、创建 InMap、信号/端口前向改名 |
| 分析与报告 | 高亮所有来源、跳到使用点、跳到源、按名称查找信号、生成子系统签名 PDF、生成有效关系 PDF、清除高亮 |
| 撤销与设置 | 撤销 SimuNanju 编辑、重做 SimuNanju 编辑、布局选项 |

```text
simunanju/
├── +simunanju/
│   ├── +actions/         # 38 个菜单入口与菜单分组
│   ├── +layout/          # 层序、联合行求解、列压缩、走线、扇出、选区和修复
│   ├── +metrics/         # 布局指标、质量门、qualityEnvelope、measurementGate
│   ├── +ops/             # 可逆结构编辑、线树捕获与恢复
│   ├── +analysis/        # 只读分析、PDF 报告
│   ├── +undo/            # 按图层隔离的撤销/重做栈
│   ├── previewLayout.m
│   ├── previewCurrentDiagram.m
│   └── previewMoreLayout.m
├── tests/                # 回归、专项、留出集、MoRe 证据合同
├── scripts/              # 配图、菜单图、发布与验收入口
├── artifacts/            # 本地运行证据（.gitignore 忽略，不随发布包分发）
├── docs/evidence/        # 公开的基准、回归摘要、独立审查与安装验证
├── docs/images/          # README 配图与 figures.json
├── +simunanju/+layout/globalRowSolve.m
├── +simunanju/+layout/rebuildFanoutTrees.m
├── +simunanju/+layout/beamRouteSearch.m
├── SPEC.md
├── CHANGELOG.md
├── PLAN.md
├── REPORT.md
└── README.md
```

## 变更日志与许可

当前版本与变更记录见 [CHANGELOG.md](CHANGELOG.md)。总体方案与当前质量路线见 [PLAN.md](PLAN.md)，MoRe 公开行为与实测边界见 [REPORT.md](REPORT.md)，逐动作功能和前提见 [SPEC.md](SPEC.md)。

私有仓库，内部使用。示例模型及其图中的标识归各自权利人所有。
