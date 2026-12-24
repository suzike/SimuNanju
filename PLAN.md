# SimuNanju 1.11.0 总体方案与放行计划

> 目标是在 Windows MATLAB/Simulink R2023b 内提供可独立运行、可审查、可复测的建模增强工具。
> 原生布局质量必须在不依赖 MoRe 许可证的前提下，达到并超过 MoRe 5.13 的实测水平。

## 1. 不可妥协的边界

- 默认 Auto、Refine、Complete 和 `previewLayout` 只执行 SimuNanju 自身代码，不调用 MoRe、不读取冻结参考坐标。
- 算法由通用图、真实端口几何、层序、行位置、列压缩、正交走线、扇出、反馈环和质量门组成；求解器没有模型名分支或固定模型目标几何。
- 布局必须保留端点、端口种类与顺序、信号元数据、块行为参数和可执行边界。方向翻转只改变标准 Simulink 图形方向。
- 写回失败、取消、输入变化、校验和不一致或质量门失败时不得发布或覆盖当前图。
- 全量回归、真实保存重开、撤销与重做、外部留出集、独立审查、文档配图、GitHub Release 和本地干净安装分别验收。

## 2. 统一原生求解链

```text
真实图层、数据端口与控制/物理端口
  → SCC 反馈边、分层、冲突供线拆分、长边 dummy 展开
  → 层内排序、延迟分支、小图联合层序
  → globalRowSolve 联合行坐标、端口行与 5 px 网格求解
  → compactColumns + 双目标无端口块二维装箱
  → 扇出树重建、正交通道、联合走线与近距平行线分离
  → sceneModel、qualityGate、qualityEnvelope、rankingKey、measurementGate
  → previewLayout 多轮稳定性复核
  → applyLayoutInPlace 语义等价写回、一次撤销/重做、保存重开复核
```

### 2.1 图、端口与方向

- `buildGraph` 读取真实 `PortHandles`、端口偏移与连接；除普通 Inport/Outport 外，`Enable`、`Trigger`、`Reset`、`IfAction`、`State`、`Event`、`LConn`/`RConn` 也进入布局视图，数据线路由数组保持原语义。
- `withPortBlocks` 把接口块纳入整体分层；`portGeometry` 识别四侧端口。
- `normalizeOrientation` 对普通、掩码及可写库链接子系统执行标准图形镜像；受保护拒绝写入的块保留原方向。
- `mirrorFeedbackSources`、`FoldFeedback` 与 `cycle-aware` 处理状态反馈环和异向二元控制环；小图专用候选只处理不超过 12 个节点。
- `positionSideFacingLeaves` 按真实端口侧重新放置纯镜像源/汇块，使左右朝向端口与相邻输入输出保持短直线或单折弯。

### 2.2 行、列与装箱

- `globalRowSolve` 在 `intlinprog` 可用且规模在预算内时联合优化块顶坐标、折弯、端口偏差、长边折弯上限、可选扇出同侧约束与 5 px 网格；否则回退到确定性保序回归、行抛光、行序搜索和端口对齐。
- `fitPortHeights` 在布局轮只向更粗端口节距增长，不先压小提供粗节距的邻居；Simulink 量化后回收保持全部命中端口行对齐的最小高度。
- `compactColumns` 分配左坐标并保持列间通道路由；`packIsolatedBlocks` 为无连线文档/控制块提供“周长优先”和“面积优先”两种二维装箱目标，由统一候选排序选择。
- 长边 dummy 默认预算 2,048，联合精确行求解限定展开节点不超过 80、展开边不超过 160；超预算时显式回退。

### 2.3 正交走线与局部优化

- `staggeredRoutes` 为跨列网络分配不同竖直通道；`beamRouteSearch` 以有限宽度搜索联合评价交叉、折弯、近线长和线长，默认 `BeamWidth=64`、`MaxRoutes=96`。
- `routeFanTrunks` 与 `rebuildFanoutTrees` 把高扇出重组为嵌套正交干线，保留源/目标、信号名、Tag、Description 与分支端点。
- `jointTerminals`、`quietChannels`、`routeTwoSidedFans`、`routeFeedbackLanes`、`compactOuterLanes` 与 `straightenDetours` 分别处理端点、重合通道、双侧扇出、反馈线、外侧绕线和残余台阶。
- `separateCloseParallels` 对不同网络小于 5 px 的共线与近平行段，仅在硬缺陷、交叉、折弯、线长和包围盒均不增加且近线长严格下降时接受小幅垂线展开。

### 2.4 排序、门禁与写回

- 硬缺陷优先；`rankingKey` 将交叉/折弯的相对负担、实际总数与线长/面积/宽高归一化紧凑度联合排序，不允许为少 1–2 个折弯而让面积或高度成倍增长。
- `qualityGate` 禁止硬缺陷与主要路由指标回归；路由/精修阶段不得以增加过近线长或反馈自交换取交叉收益。
- `previewLayout` 默认最多 8 轮稳定性验证；每轮在私有副本计算并重新打开获胜副本核对语义、样式、接口、端口顺序和指标。
- `applyLayoutInPlace`、`captureWiringState`、`restoreWiringState` 支持语义等价线树重组；一次撤销恢复原几何和原线树，一次重做恢复输出，保存重开后逐段一致。

## 3. 最终实测结果

### 3.1 冻结六模型同输入 Pareto

R2023b、MoRe 5.13.0、seed 7、独立副本、写回、一次撤销/重做、保存重开。最终公开证据见
[pareto_report.json](docs/evidence/pareto_report.json) 与 [native-more-pareto.json](docs/evidence/native-more-pareto.json)。

| 模型 | 交叉 MoRe→原生 | 折弯 | 近线长 | 总线长 | 面积 |
|---|---:|---:|---:|---:|---:|
| `slrgex_fuelsys` | 3→3 | 31→19 | 0→0 | 7,356→3,806 | 764,240→290,820 |
| `slrgex_f14` | 5→3 | 18→16 | 0→0 | 4,542→2,744 | 438,720→181,435 |
| `slrgex_sf_car` | 7→4 | 18→15 | 0→0 | 4,171→2,427 | 264,888→113,680 |
| `slrgex_sf_climate_control` | 12→7 | 26→25 | 0→0 | 6,665→5,556 | 496,400→250,825 |
| `slrgex_vdp` | 0→0 | 9→8 | 0→0 | 2,908→2,316 | 164,052→85,905 |
| `slrgex_radar_eml` | 0→0 | 2→2 | 0→0 | 895→485 | 151,200→92,910 |

六模型全部 `dominates`，硬缺陷全部为 0，宽高与反馈自交逐项不劣或领先。

### 3.2 外部泛化与回归矩阵

- Report Generator 额外 6 模型：6/6 `dominates`，见 [报告](docs/evidence/report-generator-extra6.json)。
- 外部集 1（Simulink S-Function、MPC、CSTR）：7 个有布局缺陷的模型全部 `dominates`，1 个无信号线纯注释模型 `equal/无需布局`，见 [报告](docs/evidence/holdout-set1.json)。
- 外部集 2（CSTR、Simscape Electrical 控制）：6/6 `dominates`，1 个无数据线 Stateflow 空壳 `equal/无需布局`，见 [报告](docs/evidence/holdout-set2.json)。
- 回归内 `test_general_models`（7 个 Report Generator 模型）和 `test_holdout_models`（seed 11、5 个模型）覆盖长链、扇出/汇聚、反馈环、控制端口、掩码库块、无端口块和物理连接端口。
- 最终全量 R2023b 回归 **58/58 通过，0 skipped、0 errors**，逐项记录见 [regression-summary.json](docs/evidence/regression-summary.json)；独立审查、Git 提交、GitHub Release 与本地安装记录见 [independent-review.json](docs/evidence/independent-review.json) 与 [install-verification.json](docs/evidence/install-verification.json)。

## 4. 质量边界

- `globalRowSolve` 的整数联合求解依赖 MATLAB Optimization Toolbox；缺少工具箱时使用确定性纯 MATLAB 回退，但未单独宣称回退路径达到相同六模型指标。
- 文字与普通注释使用矩形和估算文本宽度，尚无逐标签字形渲染或 OCR 遮挡检测；`measurementGate` 持续标记为未测量。
- 超过 120 块或超过环枚举预算时反馈自交可能为 `NaN`，按未测量处理，不能按 0 发布。
- dummy、精确行求解、beam 和小图联合搜索均有显式规模预算，超限时回退或保持原图。
- 实测结论只对固定输入校验和、R2023b、seed、指标口径和记录版本成立，不声称证明任意 Simulink 图的全局最优。
- MoRe 仅作为开发期对照；1.11.0 默认算法和最终安装均不依赖 MoRe 后端或许可证。
