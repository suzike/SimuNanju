# SimuNanju — 功能规格（对标 MoRe 5.13）

**对标依据**：[MoRe 5.13 动作目录](../mes_more_5_13_0/MoRe/help/html/availableActions.html)及其链接的用户指南页。英文动作名和基本用途是指南事实；以下实现方式、扩展与验收条件是 SimuNanju 设计，不是对 MoRe 源码算法的推断。公开来源及实测边界见 [REPORT.md](REPORT.md)。

**实现范围**：目标 MATLAB/Simulink R2023b，仅本机 Windows 已测。MoRe 5.13 的 34 个动作条目均已有可执行实现，注册表共 37 项（含「清除高亮」「布局选项」和撤销/重做两个入口）。跨层新增/删除/移动会补齐或删除 Inport/Outport 并重接外部信号；S5/S6 还会按标签可见性清理 Goto/From；S7 支持跨系统与链式轻量解析；P5 产出父层并行子系统；P6 合并内容与注释。

**已知边界**（不再声称"无已知功能边界"）：

- 布局在副本上求解并发布，没有"直接改当前模型"的动作；用户需自行打开副本对照。
- 布局质量尚未达到 MathWorks 手工排版：11 个示例模型上缺陷成本中位数为人工的 **1.91 倍**（1.0.0 时 3.87 倍；1.2.0 时 1.82 倍；1.3.0 的 1.94 倍是用 0.12 中位换 −63% 耗时，1.4.0 的端口行抛光把两项都改回去），最差 `slrgex_vdp` 6.90 倍、`slrgex_fuelsys` 6.52 倍。
- 折弯数常高于人工排版：正交化会引入拐角，质量门只在其他缺陷严格下降时放行。
- 长边水平槽由 dummy 节点预留；`applyRoutes` 写入后逐网校验，不合格的网回退到自动路由。
- 反馈线走底部通道，只在简单拓扑上验证；密集反馈网会回滚。
- 没有经授权的 MoRe 同模型基准测量，因此不作跨产品倍数声明。

命名、图标、UI 文案、内部结构均为独立设计，不沿用对方商标与资源。

---

## 1. 功能域总览

MoRe 的动作覆盖整理布局、改接口、跨层连线、重新分区、编辑总线和分析数据流，并提供对自身操作的撤销/重做。本规格对标这些用户可见行为。

5.13 指南的对标范围共 **34 项**。Auto Layout、Refine Layout 虽在目录中单列，均计入布局 7 项；Undo/Redo 合并计 1 项，若分开计则共 **35 项**。

| 域 | 指南条目数 | SimuNanju 设计关注点 |
|---|---:|---|
| Layout（布局） | 7 | 块排列、走线与量化评分 |
| Interface（接口） | 3 | 端口序、信号重命名沿下游传播 |
| Signal Routing（信号路由） | 7 | 跨层级信号的增删、连线重建 |
| Partition（分区重构） | 6 | 块在层级间移动且保持全部连接 |
| Bus（总线） | 4 | 总线结构分析、选择器拆分合并 |
| Analyze（分析） | 6 | 上下游遍历、名称查找、接口与依赖报告 |
| Undo/Redo（撤销/重做） | 1 | 多级、按系统分栈、复合操作 |

---

## 2. 逐项行为规格

### 2.1 Layout

**L1 Auto Layout** — 指南支持当前子系统或选中子区域。SimuNanju 已有菜单「自动布局副本预览」；不等于已支持指南的全部模式。
- 设计输入：当前系统（或选中块集合）；按数据流方向排布块与端口块，规划走线路径
- 设计输出：在副本上改变几何布局；语义相关参数和连线拓扑须保持
- 验收：在同一层对同一输入与输出逐项报告重叠、交叉、折弯、非正交段及线长；反馈线单列判断，不以随机布局或综合分替代单项结果
- 稳定发布：发布前反复执行**未命中缓存的完整候选扫描**，直到一整轮不再产生通过质量门的改动；随后对最终副本重验语义、样式、选区外几何与相对原始输入的累计位移/尺寸约束。`MaxSweeps`（2–16，默认 8）超限仍可改动时拒绝发布。
- 质量门：重叠、穿块、非正交、端口序、三向分叉不得增加；交叉不得增加。折弯原则上也不得增加，唯一例外是正交化交换：穿块与交叉都严格下降、非正交不增加、折弯不超过 `原折弯+2×减少的斜线+减少的穿块+减少的交叉`，且 `8×交叉+10×穿块+3×非正交+折弯` 严格下降。
- 外部上下文：模型回调按正常加载执行；预览副本清空保存/关闭钩子；主 `.sldd` 复制到试算与输出目录，嵌套依赖字典未验证。
- 朝向：统一 left/up/down 的数据流进入轴向候选；指标在 (流向, 横向) 坐标中检查端口序，且从不写 `Orientation` 属性。混合朝向、掩码、库链接等无法确认的情形拒绝或退回通用候选。
- 扇出干线：对一个源连多个目的的浅信号树，把每个分支改成正交路径（优先“竖直干线 + 水平进入端口”），保留原线对象、标签、Tag、Description 与需求链接；不删线重连。高扇出树的竖干位置在块边与既有水平段端点之间枚举，按与其它网络的真实交点数和共线重叠惩罚选择；两个不同信号不允许画在同一条线上。若某分支找不到避开块内部的路径，只保留该分支原样，不改动整棵树的其他分支。该候选从当前最佳布局出发，块几何必须与种子完全一致。
- 端口覆盖：拓扑签名包含 Inport/Outport 以及 Enable、Trigger、Action、State 等控制端口与物理端口连线，端口以“种类:序号”标识；分层与扇出求解仍只沿信号 Inport/Outport 建图，控制线只随所属块移动。
- 状态机覆盖：Chart、State Transition Table、Truth Table 的层次、状态类型与动作、转移端点与标签、数据名/作用域/类型/可见性，以及 MATLAB Function 块的函数脚本，以只读指纹进入签名；指纹不依赖内部 ID，保存重开稳定。

**L2 Refine Layout** — 以既有布局为起点，支持手调后精修。
- 已实现：只在副本上修整冗余走线或局部重叠。不改变块尺寸或端口块位置；只允许原先重叠的非端口块移动，单轴最多 50 个模型像素；其余移动块只允许 y 方向、默认最多 12 像素。保存重开后重新检查这些约束，并同样做收敛复核。

**L3 Straighten Lines from Block** — 从选中块出发向前或向后拉直信号线。
- 已实现：直接信号邻居沿 Y 移动，使对应端口同高；双向/递归/位移上限/碰撞检查/可选重新布线；一次撤销登记，撤销与重做恢复块矩形和线点。
- 指南还支持调整所选块高度；该部分为规划。

**L4 Adjust Blocks to Destinations** — 按目标端口的位置与高度调整块。
**L5 Adjust Blocks to Sources** — 按源端口的位置与高度调整块。
- 行为：块的 y 中心与目标端口的 y 区间对齐；块高可伸缩以覆盖多端口
- 已实现：`alignBlocksToPorts` 按目的/源端口行的中心对齐块，可选增高覆盖端口区间；碰撞检查；一次撤销登记恢复全部块矩形。

**L6 Arrange Port Blocks** — 自动排列当前系统的 Inport/Outport 块。SimuNanju 已有菜单「排列端口块」。
- 指南支持全部或选中端口块，适用于左进右出；SimuNanju 的对齐规格为按端口号排列、同侧统一 x 位置、等间距。其他方向及排序规则为规划。

**L7 Match Block Size to Icon Text** — 按图标文本调整块尺寸（如 Constant）。
- 行为：测量块显示的文本，重设 Position 使文本不被截断，保留锚点
- 已实现：支持 Constant、Enumerated Constant、Compare To Constant/Zero、Goto/From、DataStoreRead/Write/Memory、DataTypeConversion、From/ToFile、From/ToWorkspace、GotoTagVisibility、Trigonometry；按块字体与 Java FontMetrics 估算文本范围，保留块中心，可选同类型统一尺寸；连接线重布线为尽力而为；一次撤销登记恢复块矩形与线点。`test_match_block_size` 覆盖长短文本、统一尺寸、跳过不支持类型与撤销/重做。

### 2.2 Interface

**I1 Move Interface** — 对话框方式重排子系统端口顺序。
- 行为：修改 Ports 块顺序并同步重连信号；保持信号-端口绑定关系
- 已实现：模态列表对话框上移/下移输入或输出端口；按 R2023b 的 Port 插入语义重排 Inport/Outport 块，外部信号线随端口索引重接，内部连接保持不变；一次撤销登记恢复原顺序与外部连线。`test_move_interface` 覆盖输入/输出两侧与撤销/重做。

**I2 Rename Signal and Ports Forward** — 沿信号的下游路径传播改名。
- 指南行为：遇 Model Reference 询问是否继续，不进入库引用；结束后列出中断点。
- 设计：在改名对话框中展示受影响的路径和层级范围，再更新确认范围内的端口名与信号名。
- 已实现：从所选块的输出网络出发，跨子系统 Inport（向下）与 Outport（向上）传播；同一物理信号的所有分支线段、以及与旧名相同的 Inport/Outport 名字同步改名。普通功能块、Model Reference、库引用、变体子系统与 Goto/From 作为传播边界；模型引用/库/变体/Goto/From 记入中断点清单。执行前展示旧名、受影响线段与端口，确认后一次撤销登记；块改名失败或目标名冲突时原子回滚。`test_rename_forward` 覆盖跨层、分支、撤销/重做、冲突与歧义。

**I3 Create InMap** — 为输入总线生成 InMap 子系统。
- 行为：分析子系统内实际使用的信号；构造新总线只含被用信号；用 InMap 子系统映射
- 附带 `notesOnTargetLink.html` 说明与 TargetLink 的注意事项（生成代码兼容性）
- 已实现：沿嵌套普通子系统递归收集 Bus Selector 实际使用的元素，生成只含这些元素的 Bus Selector+Bus Creator InMap 子系统并串入原总线；非选择器消费者、库/变体子系统或总线原样传出时跳过。撤销删除 InMap 并恢复原线。`test_create_inmap` 覆盖。附带 [TargetLink 注意事项](assets/notesOnTargetLink.html)。

### 2.3 Signal Routing

**S1 Auto Connect** — 按端口名匹配自动连线（MoRe 5.13 新增）。
- 指南行为：处理子系统块或端口块的命名端口；无名或默认名不连，不唯一则告警、不连线。
- SimuNanju 设计：默认精确匹配，可选去前缀、忽略大小写或正则；预演结果须区分唯一匹配与歧义。
- 已实现：`autoConnect` 按子系统输出端口/Inport 块与子系统输入端口/Outport 块的端口名精确匹配，仅连接未连接且唯一匹配的目的端口；歧义名称进入报告而不连接。一次撤销登记按端点规格删除/恢复连线；`test_auto_connect` 覆盖跨层、歧义、撤销/重做。

**S2 Add Cross-Hierarchy Signal** — 跨所有子系统边界给某目的端口加一条信号。
- 行为：自动创建沿途各层的 Inport/Outport 块、连线、命名
- 已实现：`connectAcrossHierarchy` 求源/目的系统的共同祖先，向上为源侧每层创建 Outport，向下为目的侧每层创建 Inport，最后接目的输入端口；支持同层、祖先/后代与兄弟子系统；端口名可配置并保证同系统内唯一。失败时删除本次创建的全部线/块。`test_cross_hierarchy` 覆盖兄弟、祖先/后代、同层与回滚。

**S3 Add Input Signal from Higher Level** — 从上层引入一条新的输入信号。
**S4 Add Output Signal up to Higher Level** — 把当前系统的信号向上引出。
- 行为：创建端口块、跨越层级连线、自动命名（可修改）
- 已实现：S3 在当前子系统新建 Inport，并在所选上级系统新建 Inport，经 `connectAcrossHierarchy` 补齐中间层端口与连线；S4 在当前子系统新建 Outport，并在所选上级系统新建 Outport，向上补齐路径；若当前系统有选中且带空余输出端口的源块，S4 会把它接到新 Outport。两者均可撤销/重做，`test_higher_level_signals` 覆盖。总线元素与信号名继承未实现。

**S5 Remove Cross-Hierarchy Signal Forward** — 沿全部分支向前删除信号（可选总线元素），止于非虚拟使用块；列出因失去输入而需适配的目标块。
**S6 Remove Cross-Hierarchy Signal Backward** — 回溯到选定的安全停点；不得让未选分支失去信号源。
- 验收：只清理所选路径上不再使用的端口及连线；分支情况下不能简单视为 S2 的逆操作。
- 已实现：S5 沿分支穿过子系统 Inport/Outport，删除信号线、端口块和 Goto/From（按标签可见性），正常块处报告失去输入，模型引用处停止；选择 Bus Selector 时可删除指定输出元素。S6 沿上游安全回溯，叶分支有兄弟时只删除选中叶，单路径时穿过边界端口、Goto/From 或 Bus Selector 输出继续。撤销基于整图快照，恢复端口顺序、名称、虚拟块、selector OutputSignals 和线形。`test_remove_signal`、`test_cross_hierarchy_remove`、`test_remove_goto_from`、`test_bus_element_remove` 覆盖；直接选原始总线线段再选元素仍未提供。

**S7 Convert Goto/Froms to Lines** — 把 Goto/From 连接转成真实信号线。
- 行为：解析 Goto 标签 → 找到对应 From → 建立物理连线 → 删除 Goto/From；支持全部或选中
- 已实现：按 local/scoped/global 可见性在整个模型配对 Goto/From；递归解析链式 Goto→From→Goto，直到真实源与真实目的地，删除整条虚拟链并用跨层连接器补端口/连线。撤销使用整图端口/线/Goto/From 快照恢复。`test_goto_from_conversion`、`test_goto_cross_system`、`test_goto_chain` 覆盖同系统、跨系统、链式与撤销/重做；作用域歧义或环路只报告不修改。

### 2.4 Partition

**P1 Move Blocks Up** — 把选中块与注释上移到父系统，保持连接。
**P2 Move Blocks Down** — 下移进子系统，保持连接。
- 行为：跨越边界时自动补 Inport/Outport，并在两侧重连；注释一起搬
- 验收：每个受影响的目的端口在移动前后仍收到同一逻辑源信号；保留扇出分支，不能假设端口与信号一一对应。
- 已实现：P1/P2 通过临时模型复制与展开移动块组，保留参数、子系统内容和组内连线；边界连接先解析到源系统的外部父信号/目的地，移动后用跨层连接器补端口并重接，撤销恢复原端口链与外部线。Inport/Outport 块可单独或与普通块混合成组移动（上/下移、端口顺序与外部线恢复）；创建子系统时搬运重叠注释。`test_move_blocks` 覆盖上下移动、内部/外部边界、撤销/重做。

**P3 Create Subsystem** — 由选中块与注释创建新子系统，自动命名端口。
**P4 Break Subsystem** — 解构子系统到当前层。
- 已实现：P3 使用 `Simulink.BlockDiagram.createSubsystem` 包住所选块，按外部信号名/连接端口块名命名新端口；撤销用 `expandSubsystem` 恢复原块位置与连线。P4 用 `expandSubsystem` 展开，撤销重新 `createSubsystem` 并恢复子系统位置、内部块位置、端口顺序与名称；掩码子系统拒绝打散。P3/P4 不搬注释，注释内部内容未纳入恢复。`test_create_subsystem`/`test_break_subsystem` 覆盖。
**P5 Split Subsystem** — 把选中块与注释移到新的并行子系统，保持连接。
**P6 Merge Subsystems** — 把第一个子系统并入第二个，保持连接。
- 已实现：P5 先在当前系统创建子系统，再用边界感知移动把它提升为父层并行兄弟；边界信号自动补端口，撤销移回并展开。P6 通过临时模型快照把源内容展开进目标，重建源端口并改接外部线；注释随内容复制，撤销删除副本并恢复源注释、端口和线。端口/块名冲突时自动重命名源侧块，撤销恢复原名。

> P1–P6 共六项。[TargetLink 说明](../mes_more_5_13_0/MoRe/help/html/notesOnTargetLink.html)按动作限定适用范围，例如 Move Blocks Down 排除仿真框架子系统作为目标，而非一律禁用分区动作。

### 2.5 Bus

**B1 Create Bus** — 把选中信号（连通或未连通）合成总线，保持连接。
**B2 Split Bus Selector Below** — 在选中输出信号下方把总线选择器一分为二。
**B3 Split Bus Selector by Destination Blocks** — 按目的块拆分，每个目的块一个选择器。
**B4 Merge Bus Selectors** — 将来自同一源端口的多个总线选择器合并为一个，保持连接。
- 设计验收：保留总线元素顺序、信号名、下游连接；不同源时给出差异报告，不误合并。
- 已实现：B1 从所选源块输出建立 Bus Creator，并按原目的地插入 Bus Selector 后重接；B2 保留上方输出、把下方输出与目的地迁到新选择器；B3 按目的地块分组，每组一个选择器（无目的地的信号进备用选择器）；B4 仅合并同一源端口的选择器，输出取并集并保留全部目的地。四者均一次撤销登记，撤销重建原选择器/线形。`test_create_bus`、`test_split_bus_selector`、`test_split_bus_by_destinations`、`test_merge_bus_selectors` 覆盖。

### 2.6 Analyze

**A1 Highlight to all Sources** — 递归标记所有上游信号源。
- 已实现：跨子系统 Inport/Outport 与 Goto/From 的只读遍历；find 高亮；不改模型。

**A2 Jump to Usage Destinations** — 标记所选信号各分支的首个非虚拟目标块。
- 已实现为递归下游遍历 + 高亮；不打开新窗口，避免打断编辑。

**A3 Jump to Source** — 标记所选信号的非虚拟源块。
- 已实现为递归上游遍历 + 高亮。

**A4 Search Signal by Name** — 在当前模型中按名称查找信号。
- 已实现：不区分大小写子串，返回标签/线/源/目标并高亮；输入为空时弹对话框。

**A5 Generate Subsystem Signature** — 为所选子系统生成列出所有输入和输出信号的 PDF。
- 已实现：`subsystemSignatureReport` 用 mlreportgen 输出 PDF，列出接口与信号；只读，不修改模型。

**A6 Show Effective Relationship** — 将子系统实际信号依赖关系生成为 PDF 图。
- 已实现：`effectiveRelationshipReport` 生成实际依赖关系 PDF；只读。`test_adjust_and_reports` 断言 PDF 非空且签名未变。

### 2.7 Undo/Redo

**U1 Undo/Redo** — 指南列为一个条目，用于撤销/重做 MoRe 自身的操作。
- SimuNanju 设计：按系统隔离历史，复合操作作为单次撤销单位。
- 验收：验证执行、撤销、重做往返，明确原生撤销或外部修改发生后如何校验；不推断 MoRe 的内部栈机制。

---

## 3. 布局质量指标（SimuNanju 验收设计）

下表保留 21 项候选度量和 1 项比较工具。它们是本项目的指标口径，不是已提取的 MoRe 内部定义；「期望方向」不表示每次布局都达到。实测值仅以 [REPORT.md 第 5 节](REPORT.md) 列明的项目和样本为准。

| # | 指标 | 含义 | 期望方向 |
|---|---|---|---|
| 1 | nonOrthogonalLines | 非正交（斜线）线段数 | ↓ 0 |
| 2 | lineBends | 折弯数 | ↓ |
| 3 | lineCrossings | 信号线交叉数 | ↓ |
| 4 | labelsNotBelowNextToSource | 标签不在源块下方紧邻 | ↓ 0 |
| 5 | overlaps | 同层块重叠对数；穿块线段另计 | ↓ 0 |
| 6 | incorrectlyPositionedPortBlocks | 端口块位置错误 | ↓ 0 |
| 7 | portBlockPairsWithIncorrectYOrder | 端口块 Y 序与端口号不一致 | ↓ 0 |
| 8 | tripleBranchings | 三向分支点数 | ↓ |
| 9 | linesNotLeftToRight | 非左→右走向的信号线 | ↓ 0 |
| 10 | uniqueLeftBlockBoundaries | 左边界 x 种类数 | ↓（对齐度） |
| 11 | uniqueRightBlockBoundaries | 右边界 x 种类数 | ↓ |
| 12 | uniqueLeftRightBoundaries | 左右边界合并种类数 | ↓ |
| 13 | uniqueXOfVerticalSegments | 竖直段 x 种类数 | ↓ |
| 14 | unusedSpaceRatio | 空白面积占比 | ↓ |
| 15 | absSumDirectedVerticalLength | 逐线求竖段 Δy 的和，取绝对值后累加 | ↓ |
| 16 | totalLineLength | 信号线总长 | ↓ |
| 17 | totalTooSmallLineLineDistance | 线间距过小的总长度 | ↓ 0 |
| 18 | variationOfLineLengths | 线长变异系数 | ↓ |
| 19 | longestLine | 最长线长度 | ↓ |
| 20 | aspectRatioFactor | 包围盒长宽比偏离 | ↓ |
| 21 | size | 布局包围盒尺寸 | ↓ |
| 22 | compareLayout | 两布局差异度 | 用于 A/B |

**设计用法**：先检查拓扑和语义不变式，再用单项指标及加权分筛选候选布局；不得把该加权分写成 MoRe 的目标函数。

**标签净空代理（诊断，不是第 22 项指标）**：`protectSignalLabels` 对每条带名信号的驱动端口报告两个水平量——最宽的无块水平线段，以及根线段中点行上包含锚点的无块走廊——取较大者为 `clearSpan`；文本宽度按 0.6/1.0 em、96 dpi 加 6 px 估算。它**不测量渲染后的标签包围盒**，没有字形、缩放或多行堆叠模型；`possibleShortages=0` 只是必要条件通过，不等于渲染结果一定可读。

**差分协议**：`compareLayoutOutputs` 只读三张已加载图。语义签名必须一致、三者均干净保存、图层后缀相同，且调用方的 `inputChecksum`/`mode`/`selection`/`settings` 完全匹配，才输出 `candidate-lower`/`reference-lower`/`tie`；否则为 `descriptive`。速度倍数只接受调用方提供的、同环境同工况且各至少三个正样本的计时，工具本身不计时，也不运行参考产品。

**已有样本，不是验收门槛**：300 块模型、被评估层 148 块，24 通道 129 时刻共 3,354 个标量值，误差 0。自动模式收敛 2 轮：重叠 6→0、穿块 72→0、非正交 216→0、交叉 799→0、折弯 260→251、线长 125,969→100,043；精修 4 轮：72→58、216→163、799→231、260→142、125,969→80,437。1,020 块 / 84 通道样本自动 2 轮同样清零：重叠 21→0、穿块 252→0、非正交 756→0、交叉 4,696→0、折弯 920→881，11,094 采样误差 0；2,028 块 / 168 通道：重叠 42→0、穿块 504→0、非正交 1,512→0、交叉 14,511→0、折弯 1,844→1,763，21,930 采样误差 0。自动的 0 交叉来自扇出干线的竖缝选择与共线重叠惩罚，不是删线；这是同一冻结输入上的本机记录，没有跨产品比较。

---

## 4. 非功能规格（SimuNanju 目标，非已测能力清单）

| 项 | 要求 |
|---|---|
| 平台 | 目标 MATLAB/Simulink R2023b；仅本机 Windows 已测，其他系统和版本未验证 |
| 依赖 | 不强制额外运行时；首选 MATLAB，OR-Tools 为候选后端 |
| 菜单 | 通过 `sl_customization.m` 扩展，不修改 Simulink 安装目录 |
| 配置 | 规划 INI 文件、快捷键映射及旧版偏好导入 |
| 性能 | **原目标“500 块单次自动布局 <3 s”未达成。** 当前 300 块模型、148 块作用层的自动 28.0 s（2 轮）、精修 38.7 s（4 轮），包含未缓存收敛扫描、候选隔离验证和保存后重验；签名批量优化后签名调用 68→40、签名总时长 18.6→8.3 s（300 块 profile），1,020 块端到端 108.6→96.7 s，结果逐位一致。缩减耗时为待办，不以降低收敛标准换取。 |
| 撤销 | 修改类动作失败时应原子回滚，不留半改状态；不等于已验证进程崩溃恢复 |
| 语言 | **当前只有中文菜单。** `Action.m` 无条件使用 `labelZH`，没有 locale 分支；英文 `labelEN` 已登记但未用于菜单 |

---

## 5. SimuNanju 设计取向（规划）

1. **核心可读**：布局求解器、指标模块、动作框架可读、可改、可测。
2. **CI 批处理**：规划无界面入口，输出逐模型结果与失败原因。
3. **动作注册表**：允许用户注册自己的动作并加入菜单。
4. **检查工具集成**：通过开放接口对接，不要求绑定 MXAM。

---

## 6. 交付阶段（与总体方案的里程碑对应）

| 阶段 | 内容 | 验收目标 |
|---|---|---|
| P0 | 规格、指标模块、撤销/重做基础、菜单骨架 | 在样本上出分；复合操作可往返 |
| P1 | Layout 7 项，从已交付的 4 项继续 | 相对同一输入报告质量变化，检查拓扑保持 |
| P2 | Signal Routing 7 项 + Interface 3 项 | 跨层信号往返一致 |
| P3 | Partition 6 项 + Bus 4 项 | 拓扑不变式通过 |
| P4 | Analyze 6 项 + 面板及命令入口 | 验证导航、信号查找及两类 PDF 输出 |
| P5 | 帮助文档 + 安装包 + 批量 API | 打包为 .mltbx，验证安装与批处理 |
