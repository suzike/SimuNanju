## [1.11.0] - 2026-12-24

### Added — 原生布局求解链
- 统一读取真实端口方向与偏移，新增 `withPortBlocks`、`portGeometry` 与 `globalRowSolve`，联合优化块顶坐标、端口行对齐、折弯、长边、可选扇出同侧约束与 5 px 端口网格。
- 长边展开后支持平衡层、冲突供线拆分、局部行序搜索、列压缩与交错正交通道。
- 新增 `compactColumns`、`splitIncompatibleFeeders`、`staggeredRoutes`、`alignRowComponents` 与 `snapRoute`，把坐标分配与通道选择拆成可验证的通用子问题。
- 新增 `rebuildFanoutTrees` 与增强的 `routeFanTrunks`，把扁平多叉扇出重组为嵌套正交干线，同时保留源、目标、分支和全部信号元数据。
- 新增 `beamRouteSearch` 有限宽度联合走线搜索。默认 `BeamWidth=64`、`MaxRoutes=96`，固定端点、分支和块几何，只接受硬缺陷与主要质量指标不退化且有严格收益的方案。
- 新增 `compactOuterLanes`、`separateCloseParallels`、`positionSideFacingLeaves` 与 `packIsolatedBlocks`：内收外侧绕线、无退化分离小于 5 px 的近平行线、按真实端口侧放置镜像源/汇、对无连线块提供面积/周长双目标二维装箱。
- `buildGraph` 把 Enable、Trigger、Reset、IfAction、State、Event 与物理连接端口纳入布局视图；`normalizeOrientation` 支持掩码与可写库链接子系统的标准图形镜像。
- 小图通用候选新增 `branch-delayed`、`feedback-fold`、`cycle-aware`，分别处理延迟分支、状态反馈环和异向二元控制环；超过 12 个节点的模型跳过，避免组合预算拖慢大图。
- `fitPortHeights` 只向更粗端口节距增长，并在 Simulink 量化后回收保持命中端口行对齐的最小块高。
- `rankingKey` 联合平衡交叉/折弯相对负担、实际计数与线长/面积/宽高紧凑度，避免为少量折弯牺牲成倍面积或高度；路由/精修质量门不得增加过近线长。求解器不按模型名分支。
- 新增小图 `classic-chain` 保守候选轨迹，保留经典列序、扇出干线与列间精修的独立局部解，并由同一质量门与主求解链比较。
- `applyLayoutInPlace`、`captureWiringState` 与 `restoreWiringState` 支持语义等价线树重组。写回、单次撤销、单次重做和保存重开均对完整端点、折点和线属性做逐段核对。

### Added — 对标证据与文档
- R2023b seed-7 冻结六模型最终证据为 `PASS_NATIVE_PARETO`，6/6 `dominates`；全部硬缺陷为 0，并通过写回、一次撤销/重做、保存重开、语义/线树等价、端口顺序、分支余额和截图检查。公开证据见 `docs/evidence/native-more-pareto.json` 与 `pareto_report.json`。
- 三组外部留出模型共 19 个非空布局全部 `dominates`，两个无信号线且输入本无缺陷的空壳按 `equal` 记录；公开报告见 `docs/evidence/report-generator-extra6.json`、`holdout-set1.json`、`holdout-set2.json`。
- 新增 `test_control_graph` 与 `test_generic_refinements`，全量回归注册表增至 58 项；`test_holdout_models`（seed 11）与 `test_general_models`（seed 7）继续覆盖不同拓扑。
- 新增 `compare_more_snj`、`check_more_pareto`、`test_more_pareto`、`test_more_compare_contract` 与 `test_line_conflict_report`，明确区分冻结对手基线、原生执行证据和未测量项。
- README、PLAN、REPORT、SPEC、CHANGELOG 与全部六模型真实前后画布同步；新增公开证据目录 `docs/evidence`、六模型合计 SVG 与 12 张真实 R2023b PNG。
- `PLAN.md`、`REPORT.md`、`SPEC.md` 同步到当前原生链路、实测结果与质量边界。

### Fixed — 回归与边界
- `pin-repair` 检测到真实 Goto/From 位移后保持局部修复语义，后续稳定性确认与综合布局阶段不再让整层候选覆盖固定块。
- 选区自动布局改回刚性列与显式吸附净空，避免 Simulink 引脚网格吸附造成块碰撞。
- 库链接实例回归的初始坐标避开紧凑布局的坐标巧合，仍验证实例实际参与布局且库定义不变。
- `layeredLayout` 对无有效前向边的纯图表/空壳层返回确定拓扑序，不再访问第 0 个节点；`withPortBlocks` 正确扩展控制端口布局数组。
- 路由/精修门禁保护过近线长；`sf_car` 新增的 40 px 平行近线由 `separateCloseParallels` 降为 0，线长进一步下降。
- 更新过时的双侧扇出、静默通道默认组合、综合布局阶段状态与线树重组回归断言；`test_quiet_channels` 验证定向车道候选无操作时默认 Refine 组合仍消除可测近线缺陷并完成写回/撤销检查。

### Verification status
- R2023b 最终冻结六模型证据、三组外部模型证据与全量回归记录已落盘；全量回归 58/58 通过，0 skipped、0 errors，详细结果见 `docs/evidence/regression-summary.json` 与 README。
- 独立审查、GitHub v1.11.0 Release、`SimuNanju-1.11.0` 本地干净安装和安装入口验证已完成，证据见 `docs/evidence/independent-review.json` 与 `docs/evidence/install-verification.json`。
- 以上实测结论只对冻结输入、R2023b 环境、seed 和 manifest 记录的口径成立。

## [1.10.0] - 2026-12-23

### Added — 显式 MoRe 高质量后端
- 新增 `simunanju.previewMoreLayout`，在已授权的 MES MoRe 5.13 / R2023b 环境中于私有副本运行官方 `mes.more.api.autoLayout`。
- 后端执行语义、源到目标关系、注释、硬缺陷、保存重开和指标复核。MoRe 重新分割 line tree 时保留源到目标闭包，无法安全映射的结果只提供预览，不强行写回。
- R2023b seed-7 六模型矩阵全部通过，输出指标与 MoRe Auto Layout 对齐。详见 README 的显式 MoRe 后端章节和 `artifacts/more-backend-r2023b/more_backend_matrix.json`。

### Added — 质量契约
- 新增 `lineConflictReport`，报告不同 signal tree 的交叉、共线重叠和近距离平行段。
- 新增 `measurementGate`，将渲染文字未测量、反馈环超预算和未知指标显式标记为 `UNVERIFIED`。
- `layoutMetrics` 增加测量状态和未测量原因字段。

### Tests
- R2023b 真实新增专项通过，包含线冲突、未测量门、MoRe 后端、扇出、通道、联合端点、端点修复和综合布局。
- `CompleteLayoutTest` 21/21 通过。

### Known boundary
- SimuNanju 自有默认布局算法在交叉、折弯、线长和面积上仍未全面超过 MoRe。MoRe 级结果通过显式授权后端获得，默认算法仍继续优化。
# Changelog

All notable changes to SimuNanju are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/).

## [1.9.0] - 2026-12-19

### Added — 完整布局质量链
- 新增只读 `sceneModel` 与 `validateSceneModel`，统一记录块、端口、完整 line tree、折点、块名估算框、注释、信号标签净空代理、障碍矩形和布局指标。空图与仅线图层通过场景契约。
- 自动布局质量门新增 `qualityEnvelope`，对面积、总线长、宽度、高度和纵横比设置相对输入的灾难级护栏；候选排名在硬路由缺陷相同后优先紧凑性。
- 弱连通组件新增确定性的二维 shelf packing，异常几何自动回退到安全的纵向打包。
- 反馈线候选支持底部、顶部、左侧、右侧和原路径，候选写入后重新测量整层指标，失败时恢复完整线树。

### Changed — 质量与兼容性
- R2023b 单块 `Name` 返回 char、多块返回 cell 的差异在 caption 测量入口统一处理。
- 正交化交易规则允许在无块重叠输入上用有限折弯换取穿块严格下降且交叉不增加，仍要求加权缺陷成本下降。

### Tests
- R2023b 全量回归 **46/46**，0 跳过，0 错误。
- 综合布局测试 **21/21**，燃料系统 `quiet-channels` 过近线长 **781→0**。
- 真实 MATLAB 桌面入口复核 `sf_car`，写回交叉 **52→6**、折弯 **32→24**，撤销、重做、原始 SLX 校验和和 `LineUpdate` 均通过。
- 12 个 Report Generator 示例完成质量基准，块重叠、穿块和非正交线段均为 0。人工布局差距、逐网贪心反馈路由和估算文字障碍仍按 README 的边界报告。

## [1.8.1] - 2026-12-18

### Fixed — 选区标签局部修复（pin-repair）
- 单选或框选被拖乱的 From/Goto（例如与固定 Switch 重叠、连线压块）时，自动布局、精修布局和一键综合布局此前都返回"没有候选通过质量门"且不写回。新增 `pin-repair` 默认候选：只移动选中的标签块到其真实连线端点的自由位置；固定块、选区外几何、接口、其它网络、分支树和外部端点全部不动，写回后逐段核对实际折点，一次撤销可整体回退。
- 精修模式下标签位移硬限制为每轴 50 个模型像素（无重叠的普通微调仍受 `RefineMaxShift` 约束）；R2023b 端口 API 的接近点与实际线端点不一致时，按真实折点规划与校验。

### Fixed — 短折线与失败原因
- 精修的直连检测不再被 25 像素长度门槛挡住同一行的短绕行：同高线先直接尝试水平直连，另清理 5 段以内的小台阶。`slrgex_radar_eml` 折弯 8→6（缺陷成本比 4.00→3.00），其余 10 张基准模型的指标不变。
- 没有合格候选时，提示列出当前重叠/穿块/斜线/交叉/折弯计数与被拒候选的具体原因，不再只显示"没有候选通过质量门"。

### Tests
- 新增 `test_pin_repair`：脏图嵌套 From/Switch 夹具，单选/框选/整层 × 自动/精修/综合共 12 种组合全部要求重叠 1→0、穿块 1→0、折弯 1→0，Switch 与选区外、父图几何逐像素不变，撤销/重做逐段精确；另含短同高折线 4→0 案例。注册回归现为 46 项。
- 独立 R2023b 完整门禁：11 张种子 7 打乱的随包图基准全过，回归 46/46（0 跳过、0 错误），`GATE: PASS`；同批定向复测 `test_refine_layout` 与 `test_terminal_polish` 通过。

## [1.8.0] - 2026-12-13

### Added — 一键综合布局
- 「排布与走线」第 4 项新增「一键综合布局」`completeLayout`，紧接「精修布局（保留排布）」。共 38 个菜单入口，撤销与重做共用 `HistoryStep` 类。
- 对保存后未改动的模型，可调用 `simunanju.previewLayout(gcs, 'Mode', 'complete')` 仅预览。顺序固定为自动布局 → 符合条件时运行 `joint-terminals` → 精修布局，不接受自定义 `Strategies`。各阶段在临时副本上独立验证；跳过或没有合格候选时，下一阶段沿用上一步结果。
- 选块时不扩大选区，不运行端点联合优化；选中线或注释时禁用该入口。未保存或有未保存修改的图层沿用图形复制保护，含 Chart 等不可复制内容时停止，不借用上次自动布局的副本。
- 只发布最终通过校验的结果。菜单只写回当前图层一次，实际改动记为一次 SimuNanju 撤销，不保存原图。取消或所有阶段均未采用候选时，不发布也不写回。
- 整层综合布局改变块位置、尺寸或方向后，可以在额外副本上平移被遮挡的宽文字标注。重新加载时核对内容、矩形、块、线树及所有折点。固定尺寸和空白装饰底板等不参与。`bench_complete_layout` 独立导出人工原图、打乱输入、最终画布、阶段判定和实测时长。

独立 R2023b 实测，11 张种子 7 打乱的随包图从默认自动布局到一键综合布局：交叉 35→24，折弯 204→186，过近线长 1,172→391 px，反馈自交 1→0，相对人工原图的缺陷成本中位比 1.68×→1.33×。5 张图的 6 处标注另做了避让。`fuelsys` 的包围盒增加 30,260 px²，仍有 11 个交叉。可见编辑器的 `sf_car` 是 6 交叉、24 折弯，不与只加载时的 5、21 混算。

### Fixed — 信号、分支与结构编辑
- 选中 Goto/From 时按 Simulink 解析出的实际发送端查找接收者，不再把其他子系统里的同名局部标签一起转换。删除虚拟块和上引端口前先断开对应线段，避免留下悬空分支。
- 拆分 Bus Selector 时保留同一元素的所有接收端；撤销时将移出的第一个元素接回第 `k+1` 个口，不占用保留的第 `k` 个口。删除元素后撤销时核对选择器派生标签，不写只读标签。
- 接口重排使用原有引脚随端口编号移动。带分支的端口排列、按端口对齐、创建和拆分子系统、跨层移动及删除信号增加折点恢复。并行拆分撤销时清理原生展开给空引脚产生的悬空短线。
- 打散和合并普通子系统前保存定义副本供撤销使用。原子子系统不可打散；合并时保留原子、使能和触发子系统的执行边界。对带仪表绑定等不安全的复制场景在动图前停止。

### Fixed — 打开画布与写入后的延迟重布线
- R2023b 打开编辑器时即使 `Dirty=off` 也可能重分支。综合布局先在独立副本上匹配当前画布；打开预览若与已验收文件不符，只显示实际渲染的静态图。移动标注后拒绝过期写回。
- 在打开的画布上精确写回、回滚、撤销和重做时，临时关闭自动线更新，结束后恢复会话原值，避免命令返回后编辑器再次改线。
- 精修仅在整数坐标、无重叠且同一轮已检查相同绕线的情况下跳过重复的 `refine-overlaps`。显式单独调用仍会处理绕线；无分支的候选跳过 `fan-trunks`，不影响样式处理。

### Added — 实际交点归因和端点联合排布
- `layoutMetrics` 的可选第二输出给出异树线段对、交点及物理线归属；`crossingDetails` 提供涉及的相对端口名及从根到相交支线的折点。普通单输出测量不收集交点列表。
- `diag_crossings` 复用正式度量的 0.5 px 端点容差和根线树身份，避免把同树分支互相计为交叉。六个 `diag_*` 入口使用唯一命名副本，不再全局关图。
- 新增 `joint-terminals`，可在自动布局中显式指定，也由一键综合布局按条件调用。它在已有正交图上联合比较单针脚端点块的位置与布线路径。允许支线从原分叉点的空闲方向引出；固定接口和分支归属。要求实际交叉严格减少，且不增加折弯、穿块、非正交、块重叠、过近线长、自交环、总线长或面积。默认自动布局和精修策略列表不变。
- `test_joint_terminals` 覆盖相反端口顺序、元数据、接口保护、选区与取消、过期写回拒绝、稳定复算、真实分支和撤销重做。`bench_refine_quality(outDir,"joint")` 可从 11 个默认自动布局结果独立复测该候选。

R2023b 种子 7，默认自动布局输出 → 另跑一次显式 `joint-terminals`：11 图中 4 张改善、7 张未改动，交叉合计 35→29、折弯 204→196、线总长 57,170→53,025 px。过近线长及自交环合计仍为 1,172 px 和 1，不能代替精修。三张无线通信模型的 17 份布局副本均未获得合格改善。

`bench_refine_quality(outDir,"order")` 另测两种执行顺序，每一步独立重开上一次接受的文件。默认自动布局后，先端点再精修与先精修再端点分别留下 24、25 个交叉；两者折弯合计同为 186 个，过近线长均为 391 px。两种顺序的差异来自空调控制样例；该实验与一键综合布局独立验收分开记录。

### Changed — 整层精修增加两种走线候选
- 不超过 200 块的完整图层，默认精修会尝试 `fan-two-sided` 和 `quiet-channels`。它们不用于选区，不改变默认自动布局。两者可单独指定；如果前序精修已微调过块，走线阶段只锁定微调后的块几何，不把整次精修误报为只改线。
- `quiet-channels` 合并二叉分支重复的起始线段，尝试延长现有干线、同时移动返回线两端或成对绕开共用通道。只写既有线段的折点。不同信号不得以端点相碰代替交叉，尽量保留顶端口前的标签空间。交叉或过近线长至少一项下降，另一项、折弯和已测反馈自交不增加。
- R2023b，固定种子 7 打乱再自动布局，随后运行**默认精修**：`slrgex_fuelsys` 交叉 13→12、折弯 46→43、过近线长 781→0 px，线长增加 168 px，面积增加约 3%；`slrgex_sf_car` 交叉 8→6、折弯 24→23，反馈自交 1→0。`slrgex_fuelsys` 单独指定 `quiet-channels` 时不移动块、折弯 46→45。
- `fan-two-sided` 只调整已存在的走线和分支点。分别处理返回侧和前向侧，避开块与文字注释；先在数值几何上搜索，再在临时副本及保存重开的图上复核。
- R2023b，`slrgex_vdp` 种子 7，默认结果再运行此策略：交叉 2→0，折弯 21→15，线长 6204→6116，包围盒面积 240240→212280。块位置、方向及分支归属不变，撤销、重做逐段一致。`slrgex_fuelsys` 和 `slrgex_sf_car` 未找到符合条件的方案，不发布副本。

### Added — 虚拟信号辅助定序（显式自动布局）
- `virtual-flow` 使用同层唯一局部标签、直连的 Bus Creator / Bus Selector 中可确认的具名平坦元素作排序提示。按相对路径重新绑定副本中的块，求解器只返回坐标，不创建标签线或总线旁路。选区和精修不使用该策略。
- 遇到跨层、重名、无法解析的路径时不猜测。没有可用关系时跳过；存在块重叠、穿块线段或非正交线段时不发布。算法没有加入默认自动布局。三张通信样例的六档纵向间距实测中，17 组通过重载、写回及撤销重做，`ltehdlPDSCHIndexing` 的 40 px 方案因穿块被拒绝；56 px 可用，但交叉仍比普通分层多 8 个。

### Changed — 预览复核
- 没有通道组候选时不做通道组预检。直接在输入上精修时复用输入线树签名；若精修从本轮已有获胜副本开始，仍单独校验该副本。最后一次稳定性复核已从磁盘加载获胜图，直接在该图上独立复测，不再关掉后立即重载。
- 未测量的参考指标不再作为零参与同分择优。只走线的内存图预览如果存在无法用整体平移抵消的块坐标偏差，不发布；写回前再次核对块和注释位置。预览文件的校验和不符时不加载写回。
- 含图表的顶层模型在自动布局写回后，可不保存直接从菜单接续**只走线**的精修。只复用同一会话内上一次已验证的自动布局副本，核对历史绑定、文件、当前层语义、分支、几何和样式。保留复制回调、变体和权限保护，不复制脏图表。不接受选区、改样式或不匹配的旧结果。精修撤销记录与自动布局分开命名。

### Fixed — 分层、度量及信号编辑
- 分层按已落位的后继约束移动范围；在分配长边占位点之前检查数量，保留原边顺序、自环和重复边的路由槽。预算不足时，同一输出端口的整棵信号树回退到原生路由。
- 反馈环按真实源到目标路径统计，不再将环外支线交叉计入环内；平行连接不会重复枚举同一个节点环。远分叉检查遍历全部后代。
- 自动连线菜单与执行入口共用选区校验；选线、选中多块或仅选注释时，不再误连整层。
- 删除总线中间元素时，按原下游关系重接受影响的端口，保留日志与信号对象绑定设置。共享支线、重名、嵌套及重放时被占用的端口有专项保护。

### Changed — 反馈车道不再增加本树交叉
`routeFeedbackLanes` 过去只把右到左的网络塞进图下方 lane，不比较交叉。现在每个反馈网络先试底部，再试顶部；只有“不压块且本树交叉数不增加”的方案才保留，顶部方案必须严格更少才替换底部。避免为了消除线距重叠而把线拉过更多前向网络。

实测（R2023b，11 模型基准）：中位缺陷成本 **1.91×→1.68×**；`slrgex_vdp` 5.30→**3.70**（交叉 4→2）、`slrgex_f14` 2.26→2.00、`slrgex_sf_car` 2.22→1.91、`slrgex_sf_climate_control` 1.91→1.68、`slrgex_slexLawOfLargeNumbersExample` 1.33→**0.67**（折弯 12→6）；线距过近中位 31→**0 px**。该轮 11 个模型的重叠、穿块、非正交均为 0。此前报告的“反馈自交模型从 2 个增至 4 个”混入了环外旁支，不能据此判断车道策略的影响。按实际源到目标路径重测，`slrgex_vdp` 默认图仍有 2 处交叉，但没有环内自交。

### Added — 布局可读性度量

按指标分别测量源到目标的路径形状、端口位置、线段间距与反馈环。以下是本工具的统计口径，不表示与其他实现逐项等价：

| 字段 | 规则 |
|---|---|
| `numAntiClockwiseEdges` | 连续三段 `左-下-右` 或 `右-上-左` 的线 |
| `numBulges` | 连续四段 `上-右-上-左` / `下-右-下-左` 的凸起 |
| `numTopPortClaws` | 进入顶端口、末四段为 `横-上-横-竖` 的爪形路由 |
| `numEastWestPortsOffGrid` / `numEastWestPorts` | East/West 端口锚点不在 5 网格上的数量 / 总数 |
| `numSplitPointsBeyond80` | 同一分支点到同一块相邻端口的 X 距离超过 80 px 的对数 |
| `totalTooSmallLineLineDistance` | 不同网络平行段间距小于 `MinLineDistance`（默认 5 px）的重叠长度总和 |
| `numStackingStacks` | 同一个块上连续 8 对以上阶梯式进/出线的块数（连续对数大于 7） |
| `numSelfCrossingFeedbackLoops` | 环内不同边的真实路径互相交叉的有向节点环数。最多 40 块时限 200 个环、50,000 步；41–120 块限 50 个环、20,000 步。超预算或超过 120 块时用 NaN 表示未测量。 |

`numVerticalGapsAbove40` 给出高于 40 px 的未覆盖纵向空带数量。常规质量门把这些字段作为参考提示：主指标和线长、面积等持平时可用来择优；双侧扇出与联合通道走线额外要求过近线长和已测自交环数不增。`simunanju.diagnose()` 与 `tests/bench_layout_quality.m` 会打印这些值。

### Changed — 线段分类容差
`treeDefects` 使用 0.5 px 容差判断近水平和近竖直线段。此前在 `slrgex_fuelsys` 观察到的回退有实际穿块，未证实由亚像素偏差导致。

### Tests
- `test_metric_gate` 新增反时针、bulge、线距、5 网格、80 px split、纵向空带的合成模型断言；空模型断言新的不变量全为 0。
- 新增 `test_feedback_routing`：整棵右到左网络在底部/顶部 lane 之间选择时不得增加交叉，折回后连接与硬缺陷不变。
- 新增 `test_two_sided_fans`：在常规布局输出上检查单选拒绝、取消、精修、保存重开、逐段写回与一次撤销/重做。
- 新增 `test_virtual_links`、`test_virtual_flow`：覆盖同层标签、具名总线、端口映射、同名歧义、逻辑边不写入及选区边界。
- 新增 `test_quiet_channels`：同向近线、逆序反例、未保存图、选区、取消、稳定复算，及 `slrgex_sf_car` / `slrgex_fuelsys` 上的单策略与默认精修写回。批处理使用默认偏好时，另测自动布局后手动移块拒绝接续、恢复后两级撤销及重做。
- 新增独立的 `bench_refine_quality`，在同一自动布局输出上分开测原精修组合及当前组合。`writeLayoutReview` 增加包围盒面积，便于检查绕行代价。
- `test_complete_layout` 在现有回归入口执行 `CompleteLayoutTest`。覆盖整层、框选、未保存图、纯样式、背景框、富文本、过期预览、阶段保留、取消、推迟布线、可见预览、菜单回调与一次撤销重做。桌面跨命令的持久性检查另做，不用同一批处理里连续读回来代替。
- 历史记录：该轮曾以 **11/11** 冻结样例和 **45/45** 回归记录结果，Debouncer 当时没有通过门禁。1.9.0 已扩展为 46/46 回归并为 Debouncer 提供稳定输出。
- 干净包入口验证：37 个批处理正例和 1 个桌面设置正例均通过，22 个附加专项通过。12 张原始示例图 × 24 类操作共 288 个场景：169 通过、75 无操作、44 不适用、0 失败。普通写操作检查撤销、重做、再次撤销的连接与几何，不把折点漂移算成成功。
- `run_complex_preview_test` 支持 `complete`。300 块、24 通道闭环模型中，综合布局前后 3,354 个标量样本的最大绝对误差为 0。交叉 799→208，折弯 260→374；综合预览 85.73 秒。11 张随包图的综合预览中位 13.66 秒；不同测试的时间不能直接比较。
- `run_regressions` 在没有开发机工件的情况下生成 24 通道源图和两份独立对照；设置校验、图形回放与对照试验不再依赖本机安装位置。

### 精修对照
以同一批 11 张默认自动布局的已保存输出为起点，比较原六项精修组合与新增两项走线候选后的精修组合。4 张改善、7 张持平。总交叉 35→29、折弯 202→194、异网过近线长 1,172→391 px，环内自交 1→0。`slrgex_f14`（56 px）、`slrgex_radar_eml`（60 px）、`slrgex_sf_climate_control`（275 px）仍有过近线段。此前固定分槽试验把 `slrgex_fuelsys` 交叉从 13 增至 21，未保留。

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
- 历史记录：`slrgex_sltestTestSequenceDebouncerExample` 曾因折弯交易限制不发布。1.9.0 已增加受限的无块重叠正交化交易，当前 R2023b 回归可稳定发布该模型。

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
- README 配图改为真实模型画布和标注清楚的菜单结构示意图，移除无关截图。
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
