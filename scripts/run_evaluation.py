#!/usr/bin/env python3
"""Run the research-layer evaluation and write ``reports/sample_results.md``.

    python scripts/run_evaluation.py --cases 200 --out reports/

The report demonstrates that the method is **reproducible**; it is **not**
evidence of health benefit.  The disclaimer in the generated file is mandatory
and must not be removed.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SRC_DIR = REPO_ROOT / "src"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from nutriaccess.data import DATASET_STATS, load_meals  # noqa: E402
from nutriaccess.evaluate import light_distribution, run_evaluation  # noqa: E402
from nutriaccess.weights import load_weights  # noqa: E402

DISCLAIMER = (
    "> **本結果僅示範方法可行性，不是健康效益證據。**\n"
    ">\n"
    "> 本報告只說明「引擎的規則可以被執行、可以被重現、資料不足時會說資料不足」，\n"
    "> **不得推論糖尿病風險下降**，不得推論任何臨床效益，也不得當成使用者研究結果。\n"
    "> 所有病歷皆為**合成模擬**（非真實病歷、無個資、無倫理審查／招募流程）。\n"
    "> 權重為**暫用值・待營養師顧問核定**：目前沒有營養師／醫師顧問在案，未經任何臨床專業人員核定；"
    "專家適切性評估列為**初審後待補**。"
)


def _fmt(value: object) -> str:
    if isinstance(value, float):
        return f"{value:.4f}".rstrip("0").rstrip(".")
    return str(value)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="執行研究層評估並產生報告")
    parser.add_argument("--cases", type=int, default=200, help="案例數（預設 200）")
    parser.add_argument("--out", default="reports", help="輸出目錄（預設 reports）")
    parser.add_argument("--top-k", type=int, default=10, help="Top-K（預設 10）")
    parser.add_argument("--config", default=None, help="權重設定檔")
    args = parser.parse_args(argv)

    weights = load_weights(args.config)
    report = run_evaluation(args.cases, config=weights, top_k=args.top_k)
    metrics = report.metrics
    distribution = light_distribution(load_meals(), weights)

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "evaluation.json").write_text(
        json.dumps(report.to_dict(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    lines: list[str] = []
    lines.append("# NutriAccess AI — 研究層示範結果（sample results）")
    lines.append("")
    lines.append(
        f"- 產生方式：`python scripts/run_evaluation.py --cases {report.cases} --out {out_dir.as_posix()}`"
    )
    lines.append(f"- 案例數：**{report.cases}**（病患 × 起點 × 用餐時段，合成情境）")
    lines.append("- 權重設定檔：`config/scoring_weights.yaml`（本 repo 根目錄下）")
    lines.append(f"- 權重版本（weights_version）：**{report.weights_version}**")
    lines.append(f"- 權重來源（weights_source）：**{report.weights_source}**")
    lines.append(f"- 設定檔更新日期：{report.weights_updated_at}")
    lines.append("")
    lines.append(DISCLAIMER)
    lines.append("")
    lines.append("## 1. 指標表")
    lines.append("")
    lines.append("| 指標 | 值 | 說明 |")
    lines.append("| --- | --- | --- |")
    rows = [
        ("臨床硬限制違反率", metrics["clinical_violation_rate"], "推薦結果中違反過敏／醣類上限／鈉上限的比例；**必須為 0**（硬限制先篩、不可被分數抵銷）。"),
        ("臨床違反筆數", metrics["clinical_violations_count"], "實際違反的推薦筆數。"),
        ("推薦總筆數", metrics["recommendations_total"], "所有案例回傳的推薦總數。"),
        ("預算符合率", metrics["budget_compliance_rate"], "推薦中價位級距符合預算上限的比例（以級距計，非金額）。"),
        ("距離符合率", metrics["distance_compliance_rate"], "推薦中步行距離符合上限的比例。"),
        ("未知資訊辨識率", metrics["unknown_information_detection_rate"], "缺資料的餐點被正確標為降級／待確認的比例（直接驗證「不編造」）。"),
        ("Top-K 命中率", metrics["top_k_hit_rate"], "案例中 Top-K 含至少一道「適合」燈號菜色的比例（目前沒有專家評分：專家適切性評估列為初審後待補，此處為代理指標）。"),
        ("Top-K 有結果率", metrics["top_k_any_rate"], "案例中 Top-K 非空（至少回傳一道菜）的比例。"),
        ("重複輸入一致性", metrics["repeat_consistency"], "同一輸入重跑後 Top-K 的重合率（離線確定性運算應為 1.0）。"),
        ("一致性最小值", metrics["repeat_consistency_min"], "所有案例中最低的一次。"),
        ("反應時間（平均 ms）", metrics["response_time_ms_mean"], "單一案例端到端（推薦 + PHFAI）耗時。"),
        ("反應時間（P95 ms）", metrics["response_time_ms_p95"], "單一案例端到端耗時的 95 百分位。"),
        ("資料覆蓋率", metrics["data_coverage_rate"], "可評估（未被判定資料不足）的餐點比例。"),
        ("資料充足率", metrics["data_sufficiency_rate"], "五維度皆完整（未被降級）的餐點比例；V1 因 GI 缺失而為 0。"),
        ("降級餐點比例", metrics["degraded_dish_rate"], "因缺少維度（GI）而被降級計分的餐點比例。"),
        ("維度來源標註率", metrics["dimension_provenance_rate"], "五維度都有 source/confidence 的餐點比例（應為 100%）。"),
        ("PHFAI 中位數", metrics["phfai_median"], "可計算案例的 PHFAI 中位數（分母 < 最小樣本數者不輸出數值）。"),
        ("PHFAI 最小／最大", f"{metrics['phfai_min']} / {metrics['phfai_max']}", "可計算案例的 PHFAI 範圍。"),
        ("PHFAI 資料不足案例", metrics["phfai_insufficient_reported"], "生活圈內資料不足而回報「資料不足」（非 0／100）的案例數。"),
    ]
    for name, value, note in rows:
        lines.append(f"| {name} | {_fmt(value)} | {note} |")
    lines.append("")
    lines.append("### 推薦結果的燈號分布（200 案例的推薦清單）")
    lines.append("")
    lines.append("| 燈號 | 筆數 |")
    lines.append("| --- | --- |")
    for label, count in metrics["light_distribution"].items():
        lines.append(f"| {label} | {count} |")
    lines.append("")
    lines.append(
        f"推薦菜色的綜合分數範圍：{metrics['composite_min']} – {metrics['composite_max']}"
        f"（燈號門檻取自設定檔：suitable_at / caution_at）。"
    )
    if not metrics["light_distribution"].get("少吃"):
        lines.append("")
        lines.append(
            "> **本次評估的推薦清單中沒有任何一道落到「少吃」區間。** 這是「暫用權重＋暫用門檻」"
            "尚未校準的結果（最低分 "
            f"{metrics['composite_min']}，仍高於 caution_at），"
            "不是引擎失效；門檻與權重待顧問核定後需重跑本報告（權重版本升級後結果才可比較）。"
            "全部 93 道菜色的分布見下一節。"
        )
    lines.append("")
    lines.append(
        f"糖負荷代理值只有 {metrics['sugar_proxy_nonzero']} 道菜非零"
        f"（{metrics['sugar_proxy_zero_rate']:.0%} 的菜色為 0），"
        "因此「糖」維度的區辨力有限，這是資料限制（見 docs/engine_rules.md §1.2）。"
    )
    lines.append("")
    lines.append("### 硬限制／生活條件剔除統計")
    lines.append("")
    lines.append("| 原因 | 筆數 |")
    lines.append("| --- | --- |")
    for reason, count in metrics["excluded_by_reason"].items():
        lines.append(f"| {reason} | {count} |")
    lines.append("")
    lines.append("## 2. 燈號分布與門檻校準說明")
    lines.append("")
    lines.append(
        f"全部 **{distribution['dishes']} 道菜色模板**在暫用門檻"
        f"（suitable_at = {distribution['thresholds']['suitable_at']}、"
        f"caution_at = {distribution['thresholds']['caution_at']}）下的燈號分布："
    )
    lines.append("")
    lines.append("| 燈號 | 筆數 | 占比 |")
    lines.append("| --- | --- | --- |")
    total = max(1, distribution["dishes"])
    for label in ("適合", "留意", "少吃", "資料不足"):
        count = distribution["counts"].get(label, 0)
        lines.append(f"| {label} | {count} | {count / total:.0%} |")
    lines.append("")
    lines.append(
        f"綜合分數（0-100）：最小 {distribution['composite']['min']}、"
        f"中位 {distribution['composite']['median']}、最大 {distribution['composite']['max']}。"
    )
    lines.append("")
    lines.append("分數分布直方圖：")
    lines.append("")
    lines.append("| 分數區間 | 菜色數 |")
    lines.append("| --- | --- |")
    for bucket, count in sorted(
        distribution["histogram"].items(), key=lambda item: int(item[0].split("-")[0])
    ):
        lines.append(f"| {bucket} | {count} |")
    lines.append("")
    if not distribution["counts"].get("少吃"):
        lines.append(
            "> **沒有任何餐點落入「少吃」區間。** 最低分 "
            f"{distribution['composite']['min']} 仍高於 caution_at "
            f"{distribution['thresholds']['caution_at']}。"
            "這是**暫用門檻尚未校準**的結果，**不是資料錯誤**："
            "資料中確實存在高醣（>100 g）、高鈉（>9 000 mg）的菜色，"
            "但它們目前是被**臨床硬限制**（醣類上限、鈉上限）排除，而不是被燈號判成「少吃」；"
            "硬限制先篩、不可被任何分數抵銷，因此這個結果在邏輯上是一致的。"
        )
        lines.append("")
    lines.append(
        "**敏感度說明（僅說明，未套用；設定檔門檻值未被改動，權重版本不變）：** "
        "若要讓三色燈號大致各占三分之一，門檻需要下移到 "
        f"caution_at ≈ {distribution['sensitivity']['caution_at_for_thirds']}、"
        f"suitable_at ≈ {distribution['sensitivity']['suitable_at_for_thirds']} 附近；"
        "但門檻必須由**顧問**依臨床分布核定（目前沒有顧問在案），本專案不自行調整，"
        "也不為了讓 demo 好看而調參（見 docs/engine_rules.md §2 與 §7）。"
    )
    lines.append("")
    lines.append(
        "**V1 不採用架構草案的 G-5 規則**（店內 >50% 菜色降級 → 整體燈號上限「留意」）："
        "GI 恆為 Unknown → 每道菜都是降級評分 → 套用後 176 間店全部只能黃燈，"
        "會讓 MVP 的三色燈號展示失去意義，且門檻尚未經顧問校準。"
        "待顧問核定權重與門檻後，若仍有需要，再以設定檔區塊開啟。"
    )
    lines.append("")
    lines.append("## 3. 資料概況")
    lines.append("")
    lines.append("| 資料集 | 列數 |")
    lines.append("| --- | --- |")
    for name, block in DATASET_STATS.items():
        lines.append(f"| {name} | {block['rows']} |")
    lines.append("")
    lines.append("## 4. 限制與不可說的話")
    lines.append("")
    for item in [
        "權重與燈號門檻為暫用值：目前沒有營養師／醫師顧問在案，未經任何臨床專業人員核定；專家適切性評估列為初審後待補。",
        "GI 沒有合法資料來源，恆為未知；V1 的每一個燈號都是降級評分。",
        "菜色是依店家名稱與型別推論的代表性餐點，不是任何店家的實際菜單。",
        "營養值為每 100g 基準的推估值；高湯為未稀釋濃高湯，鈉是上限估計。",
        "PHFAI 的 Time Gap 無法計算（上游沒有營業時間），只能回報「資料不足」。",
        "預算與價位以 NTUFOOD 的 1–5 級距換算，不是 TWD 金額。",
        "所有病歷皆為合成模擬（模擬情境），不含真實個資，也沒有招募或倫理審查流程。",
        "Baseline B（一般生成式 AI 直接推薦）未執行：禁止呼叫付費模型 API，報告不以猜測數字填補。",
        "不得推論糖尿病風險下降或任何健康效益。",
    ]:
        lines.append(f"- {item}")
    lines.append("")

    path = out_dir / "sample_results.md"
    path.write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {path}")
    print(f"案例數：{report.cases}｜權重版本：{report.weights_version}（{report.weights_source}）")
    for key, value in metrics.items():
        print(f"  {key} = {value}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
