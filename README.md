<p align="center">
  <img src="assets/logo.png" alt="SimuNanju" width="120"/>
</p>

<h1 align="center">SimuNanju</h1>
<p align="center"><b>Simulink 建模增强工具 — 34 项动作，覆盖布局·接口·路由·分区·总线·分析</b></p>
<p align="center">
  <img src="https://img.shields.io/badge/MATLAB-R2023b-orange" alt="MATLAB R2023b"/>
  <img src="https://img.shields.io/badge/Simulink-23.2-blue" alt="Simulink 23.2"/>
  <img src="https://img.shields.io/badge/actions-34-green" alt="34 Actions"/>
  <img src="https://img.shields.io/badge/tests-29%2F29-brightgreen" alt="Tests"/>
  <img src="https://img.shields.io/badge/license-Private-red" alt="Private"/>
</p>

---

## 概览

SimuNanju 是一款运行在 MATLAB/Simulink 内部的建模增强工具，以 clean-room 方式对标 MoRe 5.13 的 34 项动作，提供**自动布局、信号路由、子系统分区、总线操作、接口管理和数据流分析**六大类能力。所有修改操作均支持**一键撤销/重做**。

![工具菜单总览](docs/images/01_menu_overview.png)
*SimuNanju 注册在 Simulink「工具」菜单和画布右键菜单中，共 37 个入口（含撤销/重做/设置）。*

---

## 功能展示

### 1. 自动布局（Auto Layout）

对当前层或选中区域进行智能排布，消除重叠、穿块、交叉和非正交线段。

| 布局前 | 布局后 |
|:---:|:---:|
| ![before](docs/images/02_before_layout.png) | ![after](docs/images/03_after_layout.png) |

- **多策略候选**：port-layers / anchored-columns / lane-refine / route-only / best-local / fan-trunks
- **质量门保护**：只有严格改善的候选才发布，不会把图改得更差
- **收敛复核**：多轮未缓存扫描直到不再产生可接受改动
- **副本预览**：原图不动，输出独立 SLX 供对比

![真实模型 F-14](docs/images/05_f14_model.png)
*在 MathWorks 随包 F-14 模型上验证：链接/掩码块作为不透明叶块保留，不解除链接。*

![工具菜单](docs/images/04_tools_menu.png)
*工具菜单中的 SimuNanju 子菜单。*

### 2. 精修布局（Refine Layout）

保留既有排布风格，只修整冗余走线和局部重叠。端口块和块尺寸不变。

### 3. 信号路由（Signal Routing）

| 动作 | 说明 |
|---|---|
| 按端口名自动连线 | 精确匹配子系统端口名，唯一匹配才连 |
| Goto/From 转真实连线 | 支持跨系统、链式 Goto→From→Goto 递归解析 |
| 跨层添加信号 | 自动补齐沿途 Inport/Outport |
| 从上层引入输入 / 向上层引出输出 | 在上级系统新建端口并连线 |
| 向前/向后删除信号 | 跨层清理端口、Goto/From、总线元素 |

### 4. 子系统分区（Partition）

| 动作 | 说明 |
|---|---|
| 创建子系统 | 包住所选块，自动命名端口，搬运注释 |
| 打散子系统 | 展开到上一层，恢复端口顺序/名称/注释 |
| 拆分子系统 | 提升为父层并行兄弟，边界自动补端口 |
| 合并子系统 | 内容+注释并入目标，名称冲突自动重命名 |
| 向上/向下移动块 | 支持端口块与普通块混合选择 |

### 5. 总线操作（Bus）

| 动作 | 说明 |
|---|---|
| 创建总线 | Bus Creator + Bus Selector 自动重接目的地 |
| 拆分选择器（按信号/按目的地） | 迁移输出与目的地到新选择器 |
| 合并选择器 | 同源并集，保留全部目的地 |
| 创建 InMap | 递归分析实际使用元素，收缩总线接口 |

### 6. 接口管理（Interface）

| 动作 | 说明 |
|---|---|
| 信号/端口前向改名 | 跨子系统传播，同步改名分支线段和端口 |
| 移动接口端口 | 列表对话框上移/下移，外部信号跟随 |
| 按图标文本匹配块尺寸 | Constant/Goto/From 等按字体自适应 |

### 7. 数据流分析（Analyze）

- 高亮所有来源 / 跳到使用点 / 跳到源
- 按名称查找信号
- 生成子系统签名 PDF / 有效关系 PDF

### 8. 撤销/重做

所有修改动作登记为一次撤销单位，按系统隔离历史。副本预览不占用原模型撤销栈。

---

## 安装与使用

```matlab
% 添加到路径（不要把 +simunanju 子目录逐个加）
addpath('E:/path/to/simunanju');
sl_refresh_customizations;
```

进入要处理的子系统，在 **工具 → SimuNanju** 或画布右键菜单选择动作。

### 脚本用法

```matlab
% 自动布局预览（已保存模型）
r = simunanju.previewLayout(gcs, 'OutputDir', tempdir, 'OpenPreview', true);

% 未保存图纸
r = simunanju.previewCurrentDiagram(gcs, 'OutputDir', tempdir);

% 按端口名自动连线
ctx = simunanju.Context(gcs, {});
simunanju.ops.autoConnect(ctx);

% 创建子系统
ctx = simunanju.Context(gcs, {get_param(gcb,'Handle')});
simunanju.ops.createSubsystemFromBlocks(ctx, ctx.Selection, struct('Name','MySub'));
```

---

## 验证

- **29 个定向 R2023b 回归**全部通过
- **7 个真实 Report Generator 模型**布局回归通过（F-14、气候、燃料系统、锅炉、整车、vdp、大数定律）
- **300 / 1,020 / 2,028 块**自建复杂模型：0 重叠 / 0 穿块 / 0 非正交 / 0 交叉
- 仿真采样误差 **0**（3,354 / 11,094 / 21,930 个标量值）

```matlab
addpath(fullfile(root,'tests'));
test_menu_stack; test_auto_connect; test_rename_forward;
test_goto_chain; test_move_blocks; test_bus_line_element;
% ... 共 29 个
```

---

## 项目结构

```
simunanju/
├── +simunanju/           # MATLAB 包（核心代码）
│   ├── +actions/         # 34 个 Action 子类 + registry
│   ├── +layout/          # 布局引擎（Sugiyama、通道、扇出干线）
│   ├── +metrics/         # 质量指标与门禁
│   ├── +ops/             # 操作层（可逆编辑）
│   ├── +analysis/        # 只读分析（遍历、PDF）
│   ├── +undo/            # 撤销栈
│   ├── Context.m         # 动作上下文
│   ├── dispatch.m        # 菜单分发
│   ├── previewLayout.m   # 布局预览入口
│   └── ...
├── tests/                # 29 个回归测试
├── assets/               # LOGO、TargetLink 说明
├── docs/images/          # README 配图
├── sl_customization.m    # Simulink 菜单注册
├── SPEC.md               # 功能规格（对标 MoRe 5.13）
├── REPORT.md             # 公开资料与证据
├── CHANGELOG.md          # 变更日志
└── README.md             # 本文件
```

---

## 技术要点

- **Clean-room 设计**：不参考 MoRe 源码，仅对标公开指南的用户可见行为
- **语义签名**：块/端口/线/Stateflow/MATLAB Function 指纹，保证布局不改拓扑
- **质量门**：有约束折弯交换规则，保护指标严格下降才允许发布
- **整图快照撤销**：S5/S6/S7 等破坏性操作用端口+线+Goto/From+Bus 参数快照恢复
- **跨层连接器**：自动求共同祖先，向上补 Outport、向下补 Inport

---

## 许可

私有仓库，内部使用。不沿用 MoRe 商标与资源。

---

## 变更日志

见 [CHANGELOG.md](CHANGELOG.md)。
