# SimuNanju 总体方案

> 一个在 MATLAB/Simulink 内运行的建模效率与模型质量工具。
> 对标范围是 MES MoRe 5.13 用户指南列出的动作；逐项有方案，不等于逐项已实现。
> 目标环境：MATLAB/Simulink **R2023b**；已测环境仅为本机 Windows。

---

## 0. 当前可用范围与验收目标

**已有三个建模动作**：「自动布局预览（副本）」「精修布局预览（保留排布）」和「排列端口块」；另提供针对当前图层的「撤销」「重做」两个菜单入口。自动布局允许重排；精修仅整理线段或移动原本重叠的非端口块，每轴位移最多 50 个模型像素；两者只交付通过检查的副本。下文其余动作与扩展能力为路线图。

**已有实测**：R2023b 中，300 块模型的 148 块处理层交叉 799→123，1,020 块模型的 508 块处理层交叉 4,696→1,228；两者均消除块重叠，定步长输出及两路探针最大绝对差为 0。模型是含延迟反馈与人为走线缺陷的自建验收样本。详见 [实测证据与适用边界](README.md)。

**尚未验证**：没有经授权的 MoRe 同模型基准测量，不能给出相对速度、效率百分比或布局优劣。以下是 SimuNanju 的验收目标，不是实测成绩。

| 维度 | SimuNanju 目标 | 验收方式 |
|---|---|---|
| 冷启动到可用 | <300 ms | 在目标机记录首次菜单可用耗时 |
| 500 块模型自动布局 | 验收 <3 s；优化目标 <1.5 s，挑战目标 <800 ms | 在固定模型、设置和计时范围下取中位数 |
| 批量处理 | 无界面批处理，目标 100 模型/分钟 | 明示样本规模，记录总耗时及失败项 |
| 脚本调用 | 为对标动作规划脚本入口 | 逐项验证参数、输出和前提检查 |
| 撤销与预览 | 多级撤销；修改模型的动作可预览 | 验证复合操作往返一致，取消不改原模型 |
| 失败恢复 | 编辑中途出错时原子回滚 | 在写回中途触发错误，比对前后模型；不据此承诺进程崩溃恢复 |
| 自动化测试 | 每个动作有不变式断言，布局动作另有指标断言 | 报告逐项结果，不以总分掩盖单项退化 |

布局验收以同一输入为基线。交叉和折弯的理论下限为 0，但不能要求所有模型的所有指标同时归零。

---

## 1. 品牌与命名

| 项 | 决定 | 说明 |
|---|---|---|
| 产品名 | **SimuNanju** | 用户指定；Simu = Simulink，Nanju 为团队品牌 |
| 工具箱 ID | `simunanju` | `.mltbx` 包名 `SimuNanju.mltbx` |
| MATLAB 包 | `+simunanju` | 独立命名空间，不占用 `+mes` |
| Tagline | *Model better. Model faster.* | |
| 主色 | `#1F6FEB`（信号蓝）+ 强调 `#E8A33D`（琥珀） | 与 Simulink 深色 UI 共存，不撞 MES 的红 |
| Logo | 一条横向主线穿过三根竖向圆角柱，交叉处以实心圆点标示连接；单色可缩至 16px | 纯 SVG 自制，无第三方素材 |

**Logo 规格**（矢量，源文件 `assets/logo/simunanju.svg`）：
- 画布 64×64，安全区 8px
- 三根竖柱：x=16/32/48，宽 6，圆角 3，色 `#8B949E`
- 横向主线：y=32，粗 6，圆角 3，色 `#1F6FEB`
- 三个交点：r=3 实心圆 `#E8A33D`
- 16px 版本去掉交点，仅保留一横三竖（即字母 N 的抽象形）

---

## 2. 界面方案（全新，不沿用 MoRe）

SimuNanju 拟采用 MATLAB 原生界面。下面是入口和交互方案，不是对 MoRe 窗口技术的判断。

### 2.1 三个入口
1. **Simulink 菜单**：`工具 > SimuNanju` 和右键菜单均提供自动布局预览、排列端口块、精修预览。后续再按功能域分组。
2. **工具条（规划）**：常用 6 个动作的图标按钮。
3. **命令面板（规划）** `Ctrl+Shift+K`：模糊搜索动作，显示当前选择是否满足执行前提。

### 2.2 停靠面板（规划）
以 `uifigure` 为候选；停靠方式待在 R2023b 验证。面板分四块，数值仅为示意：
```
┌─ SimuNanju ────────────────────┐
│ 搜索动作…    Ctrl+Shift+K │
├───────────────────────────┤
│ 最近使用                  │
│  · 自动布局               │
│  · 跨层信号…              │
├───────────────────────────┤
│ 当前子系统布局评分  ███▁▁ │
│ 交叉 3 · 折弯 7 · 重叠 0  │
├───────────────────────────┤
│ 预设: [MAB DB-0141 ▾]     │
└───────────────────────────┘
```
- **实时评分（规划）**：选中子系统后计算，改动后刷新；交叉、折弯、重叠分别展示。

### 2.3 对话框（规划）
- 拟用非模态 `uifigure`，可边看模型边改。
- 改动模型的操作拟带 **Preview 按钮**：先应用到临时副本或可回滚事务，用户看效果再确认。现有副本预览仅指自动布局动作。

---

## 3. 架构

### 3.1 MoRe：公开组件不等于调用流程
[5.13 软件致谢](../mes_more_5_13_0/MoRe/help/html/acknowledgement.html)列有 ELK、OR-Tools、JGraphT、matlabcontrol、Diff Match and Patch。各库由哪个动作调用、是否使用外部 JVM、发生故障后如何恢复，均不能由组件名单确定。

### 3.2 SimuNanju 的架构（设计分工，非实现清单）
```
MATLAB 进程内方案（不强制额外运行时）
├─ +simunanju/+actions      动作薄层：前提校验 → 组 Operation → 记入撤销栈
├─ +simunanju/+ops          原子操作（AddBlock/AddLine/MoveBlock/SetParam…）
├─ +simunanju/+graph        信号图、层级树、总线结构
├─ +simunanju/+layout       分层布局：ranking → ordering → coordinate assignment
├─ +simunanju/+metrics      布局度量、汇总评分和前后对比
├─ +simunanju/+undo         按系统分栈 + 事务回滚
├─ +simunanju/+ui           uifigure 面板/对话框/命令面板
├─ +simunanju/+api          按动作提供公开脚本入口
└─ +simunanju/+test         不变式测试 + 差分测试 + 黄金模型
```

### 3.3 布局引擎（SimuNanju 候选方案）
拟采用 **Sugiyama 分层布局**四阶段，随后正交走线：
1. **去环**：DFS 找反馈边，反向标记（对应"反馈环顺时针"规则）
2. **分层**：最长路径 / 网络单纯形，可选"最小化跨层边"
3. **层内排序**：重心法（barycenter）+ 相邻交换，最小化交叉
4. **坐标分配**：**保序回归（PAVA）**求最小二乘对齐，得到块 y 坐标；
   x 坐标按层宽累加
5. **走线**：正交路由，优先直连；需要折弯时选最少折弯的通道

**候选筛选**：先检查连线拓扑、端口映射等不变式，再用 `simunanju.metrics` 的单项指标和加权分比较可行布局。无可接受的改进时保留输入，不用加权分抵消语义改变。

**可选加速（待评估）**：以 >800 块样本评估 MEX 或 OR-Tools 后端；是否切换由规模基准决定，脚本接口保持一致。

---

## 4. 功能矩阵：5.13 指南条目与 SimuNanju 方案

[5.13 动作目录](../mes_more_5_13_0/MoRe/help/html/availableActions.html)的计数为：布局 7（含 Auto/Refine）、接口 3、信号路由 7、分区 6、总线 4、分析 6、Undo/Redo 合并 1，共 **34 项**；将撤销、重做分开计则为 **35 项**。

表中接口名是设计映射。第 1、2、6 项有菜单入口，且不代表完整规格已验收；其余编号行及未明确实现的扩展均为规划。「+」是本项目扩展，不计入 34 项。

| # | MoRe action | SimuNanju 对应 | 当前范围或规划要点 |
|---|---|---|---|
| 1 | Auto Layout | `simunanju.actions.autoLayout` | 已有：自动布局副本预览；规划：批量多子系统、评分对照、布局预设 |
| 2 | Refine Layout | `simunanju.dispatch('refineLayout',scope)` | 已有：先修走线，仅移动原先重叠的非端口块；选区锁定为后续扩展 |
| 3 | Straighten Lines from Block | `straightenLines` | 支持斜线→正交修复、可限定方向 |
| 4 | Adjust Blocks to Destinations | `adjustToDestinations` | 支持任意端口块方向（不限左进右出） |
| 5 | Adjust Blocks to Sources | `adjustToSources` | 同上 |
| 6 | Arrange Port Blocks | `arrangePortBlocks` | 已有：排列端口块；规划：四向布局、按信号名排序、可配组间距 |
| 7 | Match Block Size to Icon Text | `fitBlockToText` | 文本测量用 MATLAB 字体度量，支持自定义块类型插件 |
| 8 | Move Interface | `reorderPorts` | 拖拽排序 + 自动重连预览 |
| 9 | Rename Signal and Ports Forward | `renameSignalForward` | 支持正则批量、冲突检测、可撤销的跨模型改名 |
| 10 | Create InMap | `createInMap` | 生成后展示裁剪前后总线差异 |
| 11 | Auto Connect | `autoConnect` | 可配置匹配规则（精确/去前缀/大小写/正则）、dry-run 报告 |
| 12 | Add Cross-Hierarchy Signal | `addCrossHierarchySignal` | 路径预览、命名模板 |
| 13 | Add Input Signal from Higher Level | `addInputFromHigher` | 同上 |
| 14 | Add Output Signal up to Higher Level | `addOutputToHigher` | 同上 |
| 15 | Remove Cross-Hierarchy Signal Forward | `removeCrossHierarchyForward` | 影响分析报告、可保留端口 |
| 16 | Remove Cross-Hierarchy Signal Backward | `removeCrossHierarchyBackward` | 同上 |
| 17 | Convert Goto/Froms to Lines | `convertGotoFroms` | 支持批量选择范围、冲突分组报告 |
| 18 | Move Blocks Up | `moveBlocksUp` | 事务化、自动端口命名模板 |
| 19 | Move Blocks Down | `moveBlocksDown` | 目标子系统搜索、预览 |
| 20 | Create Subsystem | `createSubsystem` | 端口命名规则可配 |
| 21 | Break Subsystem | `breakSubsystem` | 布局自动整理 |
| 22 | Split Subsystem | `splitSubsystem` | 自动建议切分边界（按连接紧密度） |
| 23 | Merge Subsystems | `mergeSubsystems` | 冲突端口自动重命名 |
| 24 | Create Bus | `createBus` | 总线结构树预览 |
| 25 | Split Bus Selector Below | `splitBusSelector` | 按选中输出拆分；可按使用频率建议切分位置 |
| 26 | Split Bus Selector by Destination Blocks | `splitBusSelectorByDestination` | 每个目标块保留一个选择器，并保留下游连接 |
| 27 | Merge Bus Selectors | `mergeBusSelectors` | 非同源时给出差异报告而非直接拒绝 |
| 28 | Highlight to all Sources | `highlightSources` | 高亮上游影响路径，可导出依赖子图 |
| 29 | Jump to Usage Destinations | `jumpToUsage` | 定位各分支的首个非虚拟目标，多目标列表选择 |
| 30 | Jump to Source | `jumpToSource` | 定位非虚拟源块 |
| 31 | Search Signal by Name | `searchSignalByName` | 在当前模型中按名称查找信号并定位 |
| 32 | Generate Subsystem Signature | `generateSubsystemSignature` | 列出所选子系统全部输入/输出，导出 PDF |
| 33 | Show Effective Relationship | `showEffectiveRelationship` | 显示子系统实际信号依赖，导出图形 PDF |
| 34 | Undo/Redo | `simunanju.undo` | 多级撤销/重做，按系统隔离，规划历史面板 |
| + | SimuNanju 扩展（规划） | `layoutReport` | 生成布局质量报告（HTML/PDF） |
| + | SimuNanju 扩展（规划） | `batchRun` | 无界面批量处理整个工程 |
| + | SimuNanju 扩展（规划） | `diffLayout` | 两个版本模型的布局差异对比 |
| + | SimuNanju 扩展（规划） | `plugin` | 用户自定义动作注册 |

---

## 5. 公开边界与待验场景

| 5.13 公开材料能支持的结论 | SimuNanju 设计或验收场景 |
|---|---|
| [脚本指南](../mes_more_5_13_0/MoRe/help/html/useActionsInYourMatlabScripts.html)列出 4 个脚本动作；不是菜单条目数 | 规划脚本入口和工程批处理，分别验收参数、结果与失败项 |
| Arrange Port Blocks 的适用风格为左进右出 | 把竖向、混合布局列为端口块扩展测试，不能算作现有覆盖 |
| 向前改名遇 Model Reference 询问是否继续，不进入库引用 | 预览作用域，报告跳过的引用，按明确策略处理 |
| [发布说明](../mes_more_5_13_0/ReleaseNotes/ReleaseNotes.html)记载 R2026a 右键入口限制，以及 5.12 的密集标签场景耗时改进 | 在目标 R2023b 检查入口，用密集标签样本测自己的耗时；不外推竞品速度 |

实时评分、通用副本预览、布局版本对比、撤销历史和插件注册都是本项目的设计选择。公开材料未说明某项能力，不等于 MoRe 没有该能力。

---

## 6. 质量保证方案

### 6.1 三层测试
| 层 | 内容 | 判定 |
|---|---|---|
| 不变式测试 | 块数、线数、端口映射、连接拓扑须满足该动作声明的不变式；重构允许预期的结构变化 | 逐项通过 |
| 指标测试 | 逐项比较布局前后指标；若使用综合分，同时报告退化项 | 数值，预设容差 |
| 黄金模型测试 | 规划 10 个固定模型，按 34 个对标条目的适用条件比对快照 | 回归，不适用项单列 |

### 6.2 差分测试
当前只比较 SimuNanju 输出与同一输入。若将来有经授权的 MoRe 对照结果，须在相同模型、选择范围和设置下用同一套指标比较；两类基线分开报告。本工程没有此类跨产品测量。

### 6.3 性能基准（规划）
固定 5 个规模档（50/200/500/1000/2000 块），每档至少 3 次取中位数，记录机器、设置和计时起止点；拟以 `bench/results.csv` 做后续版本回归。

---

## 7. 交付节奏（规划）

| 里程碑 | 内容 | 验收目标 |
|---|---|---|
| M0 | 规格、指标模块、撤销/重做基础、菜单骨架、R2023b 冒烟 | 指标可追溯；复合操作可撤销、重做 |
| M1 | 布局 7 项；已有自动布局预览、精修预览和排列端口块 | 拓扑保持、报告相对输入的指标变化；500 块验收 <3 s，优化目标 <1.5 s |
| M2 | Signal Routing 7 + Interface 3 | 跨层往返一致 |
| M3 | Partition 6 + Bus 4 | 拓扑不变式通过 |
| M4 | Analyze 6 + UI 面板 + 命令面板 | 导航、签名、关系图与交互可用 |
| M5 | 打包 .mltbx + 文档 + 批量 API | 可安装交付 |

---

## 8. 边界

- 对标可见行为，不反编译 MoRe 的 `.p`、不解析 `.jar` 内部，不复制其代码、图标、文案或商标。
- 当前依据为公开文档与本机已有结果，不包含 MoRe 黑盒性能测试或视频逐帧核验。
- UI、图标、命名、文档独立设计；公开来源及各自能证明的内容见 [REPORT.md](REPORT.md)。
