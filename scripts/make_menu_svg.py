#!/usr/bin/env python3
"""Generate docs/images/menu-structure.svg from a mirror of the menu groups.

This is a STRUCTURAL DIAGRAM of menu entries, not a screenshot. The README says
so explicitly; no UI pixels are fabricated.
"""
import io
import os

ROWS = [
    ("排布与走线", [
        ("自动布局", True),
        ("排列端口块", True),
        ("精修布局（保留排布）", True),
        ("一键综合布局", False),
        ("从块拉直线", False),
        ("按目标端口对齐", False),
        ("按源端口对齐", False),
        ("按图标文本匹配块尺寸", False),
    ]),
    ("信号连接", [
        ("按端口名自动连线", False),
        ("跨层添加信号", False),
        ("从上层引入输入信号", False),
        ("向上层引出输出信号", False),
        ("向前删除信号", False),
        ("向后删除信号", False),
        ("Goto/From 转真实连线", False),
    ]),
    ("总线", [
        ("创建总线", False),
        ("在所选信号下方拆分总线选择器", False),
        ("按目的地块拆分总线选择器", False),
        ("合并总线选择器", False),
    ]),
    ("子系统与层次", [
        ("创建子系统", False),
        ("打散子系统", False),
        ("拆分子系统", False),
        ("合并子系统", False),
        ("向上移动块", False),
        ("向下移动块", False),
    ]),
    ("接口与命名", [
        ("移动接口端口", False),
        ("创建 InMap", False),
        ("信号/端口前向改名", False),
    ]),
    ("分析与报告", [
        ("高亮所有来源", False),
        ("跳到使用点", False),
        ("跳到源", False),
        ("按名称查找信号", False),
        ("生成子系统签名 PDF", False),
        ("生成有效关系 PDF", False),
        ("清除高亮", False),
    ]),
    ("撤销与设置", [
        ("撤销 SimuNanju 编辑", False),
        ("重做 SimuNanju 编辑", False),
        ("布局选项…", False),
    ]),
]

W = 1180
LINE = 21
PAD = 22
HEAD = 26
COLW = (W - 3 * PAD) / 2


def build():
    # Lay groups into two columns, balanced by height.
    cols = [[], []]
    heights = [0.0, 0.0]
    for title, items in ROWS:
        h = HEAD + LINE * len(items) + PAD
        i = 0 if heights[0] <= heights[1] else 1
        cols[i].append((title, items, h))
        heights[i] += h
    body = max(heights) + 40
    total_h = int(110 + body + 46)
    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{total_h}" '
        f'viewBox="0 0 {W} {total_h}" font-family="Segoe UI, Microsoft YaHei, sans-serif">',
        '<rect width="100%" height="100%" fill="#f8fafc"/>',
        f'<text x="{PAD}" y="42" font-size="24" font-weight="600" fill="#183047">SimuNanju 菜单结构</text>',
        f'<text x="{PAD}" y="68" font-size="13" fill="#52677a">'
        f'由 simunanju.actions.registry() 的 {sum(len(items) for _, items in ROWS)} 个条目按任务分为 {len(ROWS)} 个子菜单；这是结构示意图，不是界面截图。</text>',
        f'<text x="{PAD}" y="88" font-size="13" fill="#52677a">'
        '第一个子菜单的前 3 项顺序固定（自动布局 / 排列端口块 / 精修布局）。</text>',
    ]
    for c, groups in enumerate(cols):
        x = PAD + c * (COLW + PAD)
        y = 108
        for title, items, h in groups:
            out.append(f'<rect x="{x}" y="{y}" width="{COLW}" height="{h - 8}" rx="8" '
                       'fill="#ffffff" stroke="#c9d6de"/>')
            out.append(f'<text x="{x + 14}" y="{y + 24}" font-size="14" font-weight="600" '
                       f'fill="#1f6feb">{title}</text>')
            yy = y + 24 + LINE
            for label, locked in items:
                color = "#183047" if not locked else "#b45309"
                mark = "▍ " if locked else "· "
                out.append(f'<text x="{x + 16}" y="{yy}" font-size="13" fill="{color}">'
                           f'{mark}{label}</text>')
                yy += LINE
            y += h
    out.append(f'<text x="{PAD}" y="{total_h - 18}" font-size="12" fill="#52677a">'
               '菜单项是否可用取决于当前选择；不可用时菜单项置灰，脚本调用给出前提错误。</text>')
    out.append('</svg>')
    return "\n".join(out)


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    dest = os.path.join(here, "..", "docs", "images", "menu-structure.svg")
    dest = os.path.normpath(dest)
    with io.open(dest, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(build() + "\n")
    print(dest)
