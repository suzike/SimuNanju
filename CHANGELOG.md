# Changelog

All notable changes to SimuNanju are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/).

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
