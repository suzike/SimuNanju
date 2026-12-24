#!/usr/bin/env python3
"""Render the README aggregate figure from the verified native Pareto manifest."""

from __future__ import annotations

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter, MaxNLocator


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "docs" / "evidence" / "native-more-pareto.json"
DEST = ROOT / "docs" / "images" / "pareto-summary.svg"

METRICS = [
    ("numCrossings", "Crossings", "{:.0f}"),
    ("numBends", "Bends", "{:.0f}"),
    ("totalLineLength", "Total line length (px)", "{:,.0f}"),
    ("layoutArea", "Layout area (px²)", "{:,.0f}"),
]


def metric_value(metrics: dict, name: str) -> float:
    value = metrics[name]
    return float(value["value"] if isinstance(value, dict) else value)


def main() -> None:
    data = json.loads(MANIFEST.read_text(encoding="utf-8-sig"))
    cases = data["cases"]
    more_color = "#9aa7b4"
    native_color = "#1f6feb"
    text_color = "#183047"

    fig, axes = plt.subplots(1, 4, figsize=(12.2, 3.35), dpi=160)
    fig.patch.set_facecolor("white")
    for ax, (key, title, fmt) in zip(axes, METRICS):
        more_total = sum(metric_value(case["reference"]["metrics"], key) for case in cases)
        native_total = sum(metric_value(case["native"]["reloadedMetrics"], key) for case in cases)
        ratio = 100.0 * native_total / more_total if more_total else 0.0
        values = [more_total, native_total]
        labels = ["MoRe", "SimuNanju"]
        colors = [more_color, native_color]
        y = [1, 0]
        bars = ax.barh(y, values, color=colors, height=0.58)
        ax.set_yticks(y, labels, color=text_color, fontsize=9)
        ax.set_title(
            f"{title}\nSimuNanju = {ratio:.0f}% of MoRe",
            loc="left",
            color=text_color,
            fontsize=10,
            fontweight="bold",
            pad=8,
        )
        ax.set_xlim(0, more_total * 1.30 if more_total else 1)
        ax.tick_params(axis="x", labelsize=8, colors="#52677a")
        ax.xaxis.set_major_locator(MaxNLocator(nbins=3))
        ax.xaxis.set_major_formatter(FuncFormatter(compact_tick))
        ax.grid(axis="x", color="#e4eaf0", linewidth=0.7)
        ax.set_axisbelow(True)
        for spine in ("top", "right", "left"):
            ax.spines[spine].set_visible(False)
        ax.spines["bottom"].set_color("#c9d6de")
        for bar, value in zip(bars, values):
            ax.text(
                value + more_total * 0.025,
                bar.get_y() + bar.get_height() / 2,
                fmt.format(value),
                va="center",
                ha="left",
                fontsize=8.5,
                color=text_color,
            )
    fig.tight_layout(pad=1.1, w_pad=1.7)
    DEST.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(DEST, format="svg", bbox_inches="tight", facecolor="white")
    plt.close(fig)
    svg = DEST.read_text(encoding="utf-8")
    DEST.write_text(
        "\n".join(line.rstrip() for line in svg.splitlines()) + "\n",
        encoding="utf-8",
    )
    print(DEST)


def compact_tick(value: float, _position: int) -> str:
    if value >= 1_000_000:
        return f"{value / 1_000_000:g}M"
    if value >= 1_000:
        return f"{value / 1_000:g}k"
    return f"{value:g}"


if __name__ == "__main__":
    main()
