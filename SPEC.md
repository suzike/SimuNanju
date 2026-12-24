# SimuNanju — 功能规格

本文按动作说明功能、适用范围与验收条件。当前版本的实测数据、复测命令和操作说明见 [README.md](README.md)。文中的设计目标与已验证结果分开列出。

**实现范围**：目标为 Windows 下的 MATLAB/Simulink R2023b，其他平台未验收。第 2 节按基础动作列出行为；选区、执行边界和可复制性决定具体图层上能否执行。

**菜单**：`simunanju.actions.registry()` 登记 38 个菜单入口，`simunanju.actions.menuGroups()` 将其分到 7 个子菜单，每个入口只出现一次。按入口 ID 计数，撤销与重做是同一 `HistoryStep` 类的两个入口。注册表与「排布与走线」的前四项依次为 `autoLayout`、`arrangePortBlocks`、`refineLayout`、`completeLayout`。

**已知边界**：

- 「自动布局」「精修布局（保留排布）」「一键综合布局」均在临时副本上求解。菜单将最终通过校验的结果写回当前图层，不保存原图；脚本 `previewLayout` 和 `previewCurrentDiagram` 只生成预览，不写回。
- R2023b、seed 7 的六个冻结模型中，原生 `Mode='complete'` 在保存重开后 6/6 逐项不劣于 MoRe 5.13 且至少一项严格改善，全部硬缺陷为 0；公开结果见 `docs/evidence/pareto_report.json` 与 `native-more-pareto.json`。
- 三组外部留出模型共 19 个非空布局全部 `dominates`；两个无信号线且输入本无缺陷的空壳按 `equal/无需布局`。回归另含 seed 11 五模型、seed 7 七模型及完整 58 项测试，仍不能替代任意新工程输入的单独验收。
- 长边 dummy、联合行求解和 `beamRouteSearch` 都有规模预算。超预算时采用确定性回退或保留输入，`globalRowSolve` 的整数联合求解依赖可选 MATLAB Optimization Toolbox。
- 文字与普通注释目前使用估算净空代理，渲染字形与 OCR 遮挡检查仍属于未测量项，`measurementGate` 会显式标注。
- 最终全量回归 **58/58 通过，0 skipped、0 errors**，独立审查记录见 [regression-summary.json](docs/evidence/regression-summary.json)、[independent-review.json](docs/evidence/independent-review.json) 与发布记录。
- 缺陷成本用于比较同一输入，不是任意模型的可读性保证。

菜单、图标与布局算法为独立实现。

---

## 1. 功能域总览

SimuNanju 支持整理布局、改接口、跨层连线、重新分区、编辑总线和分析数据流，按图层撤销或重做自身的操作。

基础功能共 **34 项**，其中撤销/重做共计一项。菜单将二者分成两个入口，另设清除高亮、布局选项和一键综合布局，共 **38 个入口**。

| 域 | 基础功能项 | 设计关注点 |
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

**L1 Auto Layout** — 菜单「自动布局」处理当前图层或选中块，校验通过后写回。
- 设计输入：当前系统或选中块集合。求解链读取真实端口方向与几何，执行去环分层、冲突供线拆分、长边 dummy 展开、层内排序、联合行坐标求解、列压缩和正交通道选择。小图在 12 节点预算内追加延迟分支、反馈环折叠和异向二元控制环候选；无连线块使用面积/周长双目标二维装箱；端口较密的块只增高匹配更粗节距，并在量化后回收最小对齐高度。块数量或预算较大的图层使用纯 MATLAB 行序与 PAVA 回退。
- 设计输出：在副本上改变几何布局；语义相关参数和连线拓扑须保持
- 验收：在同一层对同一输入与输出逐项报告重叠、交叉、折弯、非正交段及线长；反馈线单列判断，不以随机布局或综合分替代单项结果
- 稳定性复核：对本阶段选用的候选集重新计算，直到一轮未缓存的扫描不再产生通过质量门的改动；随后对阶段副本重验语义、样式、选区外几何与相对阶段输入的累计位移/尺寸约束。达到 `MaxSweeps`（2–16，默认 8）时仍有改动，不采用该阶段结果。
- 质量门：重叠、穿块、非正交、端口序、三向分叉不得增加；交叉不得增加。折弯原则上也不得增加。无块重叠时，穿块严格下降且交叉不增加的正交化交换可以增加受限折弯，折弯上限按 `原折弯+2×减少的斜线+2×减少的穿块` 计算，且 `8×交叉+10×穿块+3×非正交+折弯` 必须严格下降。交叉和穿块同时下降时沿用原有折弯预算。
- 外部上下文：模型回调按正常加载执行；预览副本清空保存/关闭钩子；主 `.sldd` 复制到试算与输出目录，嵌套依赖字典未验证。
- 朝向：统一 left/up/down 的数据流由轴向候选保留原方向；其他允许规范化朝向的布局会连同位置、折点一起校验、写回和撤销。混合方向由候选的前置条件决定是否适用。
- 扇出干线：对一个源连多个目的的浅信号树，把每个分支改成正交路径（优先“竖直干线 + 水平进入端口”），保留原线对象、标签、Tag、Description 与需求链接；不删线重连。高扇出树的竖干位置在块边与既有水平段端点之间枚举，按与其它网络的真实交点数和共线重叠惩罚选择；两个不同信号不允许画在同一条线上。若某分支找不到避开块内部的路径，只保留该分支原样，不改动整棵树的其他分支。该候选从当前最佳布局出发，块几何必须与种子完全一致。
- 端口覆盖：拓扑签名包含 Inport/Outport 以及 Enable、Trigger、Action、State、Reset、Event、LConn/RConn 等控制/物理端口与连线，端口以“种类:序号”标识；这些端口也进入布局专用的分层、行对齐与相对位置视图，而数据写回和 applyRoutes 仍只直接重写普通 Inport/Outport 网络，控制/物理线由写回后验证过的原生路由处理。
- 状态机覆盖：Chart、State Transition Table、Truth Table 的层次、状态类型与动作、转移端点与标签、数据名/作用域/类型/可见性，以及 MATLAB Function 块的函数脚本，以只读指纹进入签名；指纹不依赖内部 ID，保存重开稳定。

**L2 Refine Layout** — 菜单「精修布局（保留排布）」以既有布局为起点，支持手调后精修。
- 在副本上修整走线或局部重叠，复核通过后写回。保留排布不等于只改线：Inport/Outport 块固定，启用块高优化时可调整符合条件的块高。未改变尺寸的非端口块原先有重叠时，单轴最多移动 50 个模型像素；其余未改变尺寸的块只允许沿 y 方向微调，默认最多 12 像素。保存重开副本后重新检查这些约束。
- 精修组合包含 `align-ports`、`refine-routing`、`refine-align`、`refine-overlaps`、`fan-trunks`、`fan-trees`、`beam-route`、`compact-outer` 与 `spread-parallels`，不超过 200 块时追加 `fan-two-sided` 与 `quiet-channels`。`spread-parallels` 只小幅分开距离小于 5 px 的异树共线/近平行段，要求硬缺陷、交叉、折弯、线长和包围盒不增且过近线长严格下降；路由/精修门禁均不得以增加近线长换取交叉收益。
- 标签局部修复（`pin-repair`）在自动布局、精修和综合布局的默认候选列表开头：单选、框选或整层遇到被拖乱的 From/Goto 时，只移动标签块回其真实连线端点的自由位置；Switch、选区外块、接口、其它网络、分支树与外部端点固定；精修模式每轴位移不超过 50 像素。检测到真实标签位移后，稳定性复核和综合布局后续阶段不再运行会移动固定块的整层候选。

**L3 Straighten Lines from Block** — 从选中块出发向前或向后拉直信号线。
- 已实现：直接信号邻居沿 Y 移动，使对应端口同高；双向/递归/位移上限/碰撞检查/可选重新布线；一次撤销登记，撤销与重做恢复块矩形和线点。
- 拉直线不主动调整所选块高度。需要调整可伸缩块的尺寸时，使用按源或目标端口对齐。

**L4 Adjust Blocks to Destinations** — 按目标端口的位置与高度调整块。
**L5 Adjust Blocks to Sources** — 按源端口的位置与高度调整块。
- 行为：块的 y 中心与目标端口的 y 区间对齐；块高可伸缩以覆盖多端口
- 已实现：`alignBlocksToPorts` 按目的/源端口行的中心对齐块，可选增高覆盖端口区间；碰撞检查；一次撤销登记恢复块矩形和分支折点。

**L6 Arrange Port Blocks** — 自动排列当前系统的 Inport/Outport 块。SimuNanju 已有菜单「排列端口块」。
- 适用于左进右出的普通端口块。全部或选中端口按端口号排列、同侧统一 x 位置；检查每棵关联线树的分支、折点和静止端。

**L7 Match Block Size to Icon Text** — 按图标文本调整块尺寸（如 Constant）。
- 行为：测量块显示的文本，重设 Position 使文本不被截断，保留锚点
- 已实现：支持 Constant、Enumerated Constant、Compare To Constant/Zero、Goto/From、DataStoreRead/Write/Memory、DataTypeConversion、From/ToFile、From/ToWorkspace、GotoTagVisibility、Trigonometry；按块字体与 Java FontMetrics 估算文本范围，保留块中心，可选同类型统一尺寸；连接线重布线为尽力而为；一次撤销登记恢复块矩形与线点。`test_match_block_size` 覆盖长短文本、统一尺寸、跳过不支持类型与撤销/重做。

**扩展：一键综合布局（Complete Layout）** — 「排布与走线」第 4 项 `completeLayout`，对应 `Mode='complete'`。

- **调用与范围**：模型须已停止仿真且未锁定。菜单读取当前层选择；选中线或注释时禁用，即使同时选了块也不例外。空选区处理当前层，不进入子系统内部。显式选块（包括全选）或排除部分块时，自动布局与精修均限于可处理的块，不扩大范围，不运行 `joint-terminals`。逐阶段核对选区外块、注释、独立网络及受保护的分支。
- **阶段顺序**：从保存后未改动的原图开始，依次运行默认自动布局 → 符合条件时运行 `joint-terminals` → 精修布局。不能同时指定 `Strategies`。端点阶段只在仍有交叉、无重叠和穿块、全正交、反馈自交可测的完整图层尝试，限 3–120 个块、240 条物理线句柄和 800 个非零线段；需要保留信号轴向时跳过。
- **验收**：各阶段在私有副本上单独做质量检查和稳定性复核，重开副本核对语义、样式、线树等价关系和选区边界，并相对原图检查累计质量。后两阶段相对上一步不得增加折弯、过近线长和可测的反馈自交。跳过或没有合格候选时沿用前一步结果，第一步未采用候选时沿用原图。复核只针对各阶段自己的候选集，不循环执行整套流程。
- **未保存图纸**：普通图层通过 `previewCurrentDiagram` 在图形副本上计算，并相对当前画布复核。脏图中含 Chart、Truth Table、MATLAB Function 等不可复制内容时停止，不能借用单独精修的接续路径。
- **文字避让**：仅当整层确实改变块的几何且并非纯样式或仅走线时尝试。2–200 个块、最多 64 条文字标注和 2,000 个线段；图层含区域等非普通标注时不处理。只平移宽至少 120、高不超过 96 个模型像素、有可见文字且尺寸未锁定的唯一标注，排除图片和带执行回调的标注。文字避让不参与策略评分，不能使未通过门禁的结果获准发布。保存重开后要求文字、目标框、块和逐段走线一致，否则保留调整前的文件。
- **可见编辑器**：打开画布可能改变原图分支而不置脏。对已打开图层，综合布局先检查同一文件的副本，必要时只打开和保存私有副本以复现画布，重载后仍不一致则拒绝。打开获胜预览若改变已验收画布，关闭本次打开的副本，改用实际导出的静态图。`OpenPreview=false` 不要求显示最终结果。
- **发布与写回**：只发布最终验收结果；取消、输入已变或所有阶段都未采用候选时不发布、不写回。预览接口不改原图。菜单写回前校验来源和副本，核对端点、信号元数据与线树等价关系，允许经质量门验证的线树重分组；写回后在当前图层复核几何、语义和指标，失败则回滚。打开的编辑器仅在写入、撤销、重做和回滚期间临时暂停自动线更新，并恢复原设置。实际改动只登记一次 SimuNanju 撤销，不保存原图。

### 2.2 Interface

**I1 Move Interface** — 对话框方式重排子系统端口顺序。
- 行为：按编号调整端口块顺序，并保持原有信号与物理引脚的绑定。
- 模态列表上移/下移输入或输出端口；用 `Port` 属性重排，不删线重接。要求每个外部引脚对应一个普通端口块，逐个核对重排后的引脚身份。`test_move_interface` 覆盖两侧端口与撤销/重做。

**I2 Rename Signal and Ports Forward** — 沿信号的下游路径传播改名。
- 边界：不进入库、模型引用或变体子系统。Bus Selector 派生输出名在写入前拒绝改名。
- 设计：在改名对话框中展示受影响的路径和层级范围，再更新确认范围内的端口名与信号名。
- 已实现：从所选块的输出网络出发，跨子系统 Inport（向下）与 Outport（向上）传播；同一物理信号的所有分支线段、以及与旧名相同的 Inport/Outport 名字同步改名。普通功能块、Model Reference、库引用、变体子系统与 Goto/From 作为传播边界；模型引用/库/变体/Goto/From 记入中断点清单。执行前展示旧名、受影响线段与端口，确认后一次撤销登记；块改名失败或目标名冲突时原子回滚。`test_rename_forward` 覆盖跨层、分支、撤销/重做、冲突与歧义。

**I3 Create InMap** — 为输入总线生成 InMap 子系统。
- 行为：分析子系统内实际使用的信号；构造新总线只含被用信号；用 InMap 子系统映射
- 附带 `notesOnTargetLink.html` 说明与 TargetLink 的注意事项（生成代码兼容性）
- 已实现：沿嵌套普通子系统递归收集 Bus Selector 实际使用的元素，生成只含这些元素的 Bus Selector+Bus Creator InMap 子系统并串入原总线；非选择器消费者、库/变体子系统或总线原样传出时跳过。撤销删除 InMap 并恢复原线。`test_create_inmap` 覆盖。附带 [TargetLink 注意事项](assets/notesOnTargetLink.html)。

### 2.3 Signal Routing

**S1 Auto Connect** — 按端口名匹配自动连线。
- 默认不连无名或自动编号端口，不连接有歧义的名称。
- 选中单块时只考虑与该块有关的匹配。无选择时按层匹配，选线、多块或注释不回退到整层。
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
- 已实现：S5 沿分支穿过子系统 Inport/Outport，删除信号线、端口块和 Goto/From（按标签可见性），正常块处报告失去输入，模型引用处停止；选择 Bus Selector 时可删除指定输出元素。S6 沿上游安全回溯，叶分支有兄弟时只删除选中叶，单路径时穿过边界端口、Goto/From 或 Bus Selector 输出继续。撤销基于整图快照，恢复端口顺序、名称、虚拟块、selector OutputSignals 和线形。`test_remove_signal`、`test_cross_hierarchy_remove`、`test_remove_goto_from`、`test_bus_element_remove` 覆盖；选中 Bus Creator 输出线也可按元素删除。无法确定消费者、存在歧义或需要重连的线有共享分支时拒绝写入。

**S7 Convert Goto/Froms to Lines** — 把 Goto/From 连接转成真实信号线。
- 行为：解析 Goto 标签 → 找到对应 From → 建立物理连线 → 删除 Goto/From；支持全部或选中
- 按 Simulink 实际解析的 local/scoped/global 可见性匹配 Goto/From。选择绑定发送端身份，不连带处理其他地方同名的局部标签。沿可解析的链找到真实源和接收端，跨层时使用连接器补端口。无接收端、歧义或无法完整解析的路径保留原样。`test_goto_from_conversion`、`test_goto_cross_system`、`test_goto_chain` 覆盖同系统、跨系统、链式及撤销/重做。

### 2.4 Partition

**P1 Move Blocks Up** — 将选中块上移到父系统。
**P2 Move Blocks Down** — 下移进子系统，保持连接。
- 跨层时重接信号并补齐必要端口，记录两层的原始和实际写入几何。独立标注不作为移动目标。
- 验收：每个受影响的目的端口在移动前后仍收到同一逻辑源信号；保留扇出分支，不能假设端口与信号一一对应。
- 已实现：P1/P2 通过临时模型复制与展开移动块组，保留参数、子系统内容和组内连线；边界连接先解析到源系统的外部父信号/目的地，移动后用跨层连接器补端口并重接，撤销恢复原端口链与外部线。Inport/Outport 块可单独或与普通块混合成组移动（上/下移、端口顺序与外部线恢复）；创建子系统时搬运重叠注释。`test_move_blocks` 覆盖上下移动、内部/外部边界、撤销/重做。

**P3 Create Subsystem** — 由选中块与注释创建新子系统，自动命名端口。
**P4 Break Subsystem** — 解构子系统到当前层。
- P3 用 `createSubsystem` 分组，按外部信号或端口名命名，撤销展开时清理新增悬空短线并恢复原有线树。P4 用 `expandSubsystem` 展开；事先在独立 SLX 中备份子系统定义，撤销时核对备份校验和，复原定义及父层接线。只允许适用的可写虚拟子系统，不打散掩码、链接或原子子系统。
**P5 Split Subsystem** — 把选中块移到新的并行子系统。
**P6 Merge Subsystems** — 把第一个子系统并入第二个，保持连接。
- P5 先分组再提升到父层，根层则按本层创建处理。P6 使用原生分组，只展开可内联的虚拟子系统；使能、触发、原子等边界在新组内保留，列入 `preserved`。遇到不能安全复制的仪表块，打散与合并均在修改前停止。

> P1–P6 操作后请核对控制端口和模型特有的运行条件；端点签名不替代工程仿真。

### 2.5 Bus

**B1 Create Bus** — 把选中信号（连通或未连通）合成总线，保持连接。
**B2 Split Bus Selector Below** — 在选中输出信号下方把总线选择器一分为二。
**B3 Split Bus Selector by Destination Blocks** — 按目的块拆分，每个目的块一个选择器。
**B4 Merge Bus Selectors** — 将来自同一源端口的多个总线选择器合并为一个，保持连接。
- 设计验收：保留总线元素顺序、信号名、下游连接；不同源时给出差异报告，不误合并。
- 已实现：B1 从所选源块输出建立 Bus Creator，并按原目的地插入 Bus Selector 后重接；B2 保留上方输出、把下方输出与目的地迁到新选择器；B3 按目的地块分组，每组一个选择器（无目的地的信号进备用选择器）；B4 仅合并同一源端口的选择器，输出取并集并保留全部目的地。四者均一次撤销登记，按原元素与接收端恢复端口，派生名称由选择器生成。`test_create_bus`、`test_split_bus_selector`、`test_split_bus_by_destinations`、`test_merge_bus_selectors` 覆盖。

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

**U1 Undo/Redo** — 只撤销或重做 SimuNanju 自身的操作。
- SimuNanju 设计：按系统隔离历史，复合操作作为单次撤销单位。
- 验收：检查执行、撤销和重做往返，独立核对外部修改与模型重载后的保护。不能与原生历史混用并假定仍可无条件重放。

---

## 3. 布局质量指标（SimuNanju 验收设计）

下表列出 21 项候选度量和 1 项比较工具。期望方向不表示已全部测量，也不表示每次都达到；当前发布的实测值及复现命令见 [README.md](README.md)。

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

**设计用法**：先检查拓扑及语义，再用单项指标和本项目的加权规则筛选候选布局。

**标签净空代理（诊断，不是第 22 项指标）**：`protectSignalLabels` 对每条带名信号的驱动端口报告两个水平量——最宽的无块水平线段，以及根线段中点行上包含锚点的无块走廊——取较大者为 `clearSpan`；文本宽度按 0.6/1.0 em、96 dpi 加 6 px 估算。它**不测量渲染后的标签包围盒**，没有字形、缩放或多行堆叠模型；`possibleShortages=0` 只是必要条件通过，不等于渲染结果一定可读。

**差分协议**：`compareLayoutOutputs` 只读三张已加载图。语义签名必须一致、三者均干净保存、图层后缀相同，且调用方的 `inputChecksum`/`mode`/`selection`/`settings` 完全匹配，才输出 `candidate-lower`/`reference-lower`/`tie`；否则为 `descriptive`。速度倍数只接受调用方提供的、同环境同工况且各至少三个正样本的计时，工具本身不计时，也不运行参考产品。

**闭环复核**：`run_complex_preview_test(string(tempname),24,false,string(''),'complete')` 用于在新生成的 300 块模型上核对 148 块作用层、24 路输出、探针值和布局指标；最终状态见 `docs/evidence/regression-summary.json` 与 README。

---

## 4. 非功能规格（SimuNanju 目标，非已测能力清单）

| 项 | 要求 |
|---|---|
| 平台 | 目标 MATLAB/Simulink R2023b；仅本机 Windows 已测，其他系统和版本未验证 |
| 依赖 | 基础动作要求 MATLAB 与 Simulink。PDF 导出依赖 MATLAB Report Generator，真实模型验收还使用 Stateflow 与 Simulink Report Generator 示例 |
| 菜单 | 通过 `sl_customization.m` 扩展，不修改 Simulink 安装目录 |
| 配置 | 规划 INI 文件、快捷键映射及旧版偏好导入 |
| 性能 | 当前完整求解包含多轮候选隔离、联合走线和稳定性复核，未承诺 500 块 3 秒内完成。大规模图受 dummy、精确行求解和 beam 搜索预算约束，最新全量回归耗时见 [regression-summary.json](docs/evidence/regression-summary.json) |
| 撤销 | 修改类动作失败时应原子回滚，不留半改状态；不等于已验证进程崩溃恢复 |
| 语言 | **当前只有中文菜单。** `Action.m` 无条件使用 `labelZH`，没有 locale 分支；英文 `labelEN` 已登记但未用于菜单 |

---

## 5. SimuNanju 设计取向（规划）

1. **核心可读**：布局求解器、指标模块、动作框架可读、可改、可测。
2. **批处理**：`run_gate`、`run_release_checks`、`verify_release_actions` 和 `test_actions_on_demos` 均在独立 R2023b 进程使用。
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
