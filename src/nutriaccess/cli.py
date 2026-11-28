"""Command line interface of the NutriAccess AI engine.

    python -m nutriaccess.cli recommend --patient P001
    python -m nutriaccess.cli phfai --origin 公館 --patient P001
    python -m nutriaccess.cli evaluate --cases 200 --out reports/
    python -m nutriaccess.cli export --out data/export/
    python -m nutriaccess.cli weights --show

The engine is offline and deterministic: it never calls a network service and
never uses a paid model API.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Sequence

from .accessibility import DEFAULT_START_POINT, find_start_point, phfai
from .data import DATASET_STATS, DataMissingError, load_patients
from .evaluate import run_evaluation
from .export import export_app_data
from .recommend import recommend
from .weights import ConfigError, load_weights


def _print_weights(weights) -> None:
    print(f"版本 (version)      : {weights.version}")
    print(f"來源 (source)       : {weights.source}")
    print(f"更新日期 (updated_at): {weights.updated_at}")
    print(f"設定檔              : {weights.path}")
    print("權重 (weights):")
    for name, value in weights.weights.items():
        print(f"  - {name:<15} {value}")
    print("燈號門檻 (light_thresholds):")
    for key, value in weights.light_thresholds.items():
        print(f"  - {key:<15} {value}")


def _cmd_weights(args: argparse.Namespace) -> int:
    weights = load_weights(args.config)
    if args.show:
        _print_weights(weights)
    if args.json:
        print(json.dumps(weights.raw, ensure_ascii=False, indent=2))
    return 0


def _cmd_recommend(args: argparse.Namespace) -> int:
    weights = load_weights(args.config)
    patients = load_patients()
    patient = next((p for p in patients if p.patient_id == args.patient), None)
    if patient is None:
        print(f"找不到病患 {args.patient}；可用：{', '.join(p.patient_id for p in patients)}", file=sys.stderr)
        return 2
    origin = find_start_point(args.origin) if args.origin else DEFAULT_START_POINT
    result = recommend(
        patient,
        top_k=args.top_k,
        origin=origin,
        config=weights,
        meal_window=args.window,
    )
    if args.json:
        print(json.dumps(result.to_dict(), ensure_ascii=False, indent=2))
        return 0
    print(f"病患 {patient.patient_id}（{patient.group}）｜起點 {result.origin_name_zh}｜權重 {weights.version}（{weights.source}）")
    print(f"候選 {result.candidate_count} 筆，排除 {result.excluded_count} 筆：{result.excluded_reasons}")
    for index, item in enumerate(result.recommendations, start=1):
        print(
            f"{index:>2}. {item.meal_name_zh}（{item.genre_zh}）｜燈號 {item.light}｜"
            f"分數 {item.composite_score}｜排序分 {item.sort_score:.3f}｜{item.distance_m:.0f} m"
            + (f"｜價位級距 {item.price_tier}" if item.price_tier else "｜價位未知")
        )
        print(f"    理由：{item.reason_text}")
        if item.degraded:
            print(f"    降級：缺少維度 {', '.join(item.missing_dimensions)}（GI 資料不足，以可評估維度計算）")
        print(f"    覆蓋層級：{item.coverage_label}")
    return 0


def _cmd_phfai(args: argparse.Namespace) -> int:
    weights = load_weights(args.config)
    patients = load_patients()
    patient = next((p for p in patients if p.patient_id == args.patient), None)
    if patient is None:
        print(f"找不到病患 {args.patient}；可用：{', '.join(p.patient_id for p in patients)}", file=sys.stderr)
        return 2
    origin = find_start_point(args.origin) if args.origin else DEFAULT_START_POINT
    result = phfai(patient, origin, config=weights, meal_window=args.window)
    if args.json:
        print(json.dumps(result.to_dict(), ensure_ascii=False, indent=2))
        return 0
    print(f"PHFAI｜病患 {result.patient_id}｜起點 {result.origin_name_zh}（{result.origin_id}）")
    print(f"  狀態       : {result.status}")
    print(f"  分子 |A|   : {result.numerator}")
    print(f"  分母 |M|   : {result.denominator}")
    print(f"  PHFAI      : {result.phfai if result.phfai is not None else '資料不足'}")
    print(f"  資料覆蓋率 : {result.coverage}")
    print(f"  說明       : {result.status_note}")
    print(f"  權重       : {result.weights_version}（{result.weights_source}）")
    print("  五項取得缺口：")
    for gap in result.gaps:
        value = gap.value if gap.value is not None else "資料不足"
        print(f"    - {gap.label_zh:<16} {value} {gap.unit}｜{gap.note}")
    return 0


def _cmd_evaluate(args: argparse.Namespace) -> int:
    weights = load_weights(args.config)
    report = run_evaluation(args.cases, config=weights, top_k=args.top_k)
    out_dir = Path(args.out) if args.out else None
    if out_dir:
        out_dir.mkdir(parents=True, exist_ok=True)
        path = out_dir / "evaluation.json"
        path.write_text(
            json.dumps(report.to_dict(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        print(f"已寫出 {path}")
    print(f"案例數：{report.cases}｜權重版本：{report.weights_version}（{report.weights_source}）")
    for key, value in report.metrics.items():
        print(f"  {key} = {value}")
    return 0


def _cmd_export(args: argparse.Namespace) -> int:
    weights = load_weights(args.config)
    files = export_app_data(args.out, config=weights)
    print(f"匯出完成（權重 {weights.version}）：")
    for name, path in files.items():
        print(f"  - {path}（{path.stat().st_size} bytes）")
    return 0


def _cmd_stats(args: argparse.Namespace) -> int:
    stats = DATASET_STATS
    if args.json:
        print(json.dumps(stats, ensure_ascii=False, indent=2))
        return 0
    for name, block in stats.items():
        print(f"[{name}] rows={block['rows']}")
        for key, value in block.get("missing_rate", {}).items():
            print(f"    missing {key:<28} {value:.1%}")
        for key, value in block.get("coverage", {}).items():
            print(f"    coverage {key:<27} {value:.1%}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="python -m nutriaccess.cli",
        description="NutriAccess AI 引擎 CLI（離線、確定性、無網路呼叫）",
    )
    parser.add_argument("--config", default=None, help="權重設定檔路徑（預設 config/scoring_weights.yaml）")
    sub = parser.add_subparsers(dest="command", required=True)

    recommend_parser = sub.add_parser("recommend", help="產生病患的推薦清單")
    recommend_parser.add_argument("--patient", required=True, help="病患代號，例如 P001")
    recommend_parser.add_argument("--origin", default=None, help="起點名稱或代號（預設：公館）")
    recommend_parser.add_argument("--top-k", type=int, default=10, help="回傳筆數（預設 10）")
    recommend_parser.add_argument("--window", default=None, help="用餐時段 lunch / dinner / night")
    recommend_parser.add_argument("--json", action="store_true", help="輸出 JSON")
    recommend_parser.set_defaults(func=_cmd_recommend)

    phfai_parser = sub.add_parser("phfai", help="計算 PHFAI 與五項取得缺口")
    phfai_parser.add_argument("--origin", default=None, help="起點名稱或代號（預設：公館）")
    phfai_parser.add_argument("--patient", default=None, help="病患代號（預設：第一位合成病患）")
    phfai_parser.add_argument("--window", default=None, help="用餐時段 lunch / dinner / night")
    phfai_parser.add_argument("--json", action="store_true", help="輸出 JSON")
    phfai_parser.set_defaults(func=_cmd_phfai)

    evaluate_parser = sub.add_parser("evaluate", help="執行研究層評估")
    evaluate_parser.add_argument("--cases", type=int, default=200, help="案例數（預設 200）")
    evaluate_parser.add_argument("--out", default=None, help="輸出目錄（會寫 evaluation.json）")
    evaluate_parser.add_argument("--top-k", type=int, default=10, help="Top-K（預設 10）")
    evaluate_parser.set_defaults(func=_cmd_evaluate)

    export_parser = sub.add_parser("export", help="匯出 App 離線資料包")
    export_parser.add_argument("--out", default="data/export", help="輸出目錄（預設 data/export）")
    export_parser.set_defaults(func=_cmd_export)

    weights_parser = sub.add_parser("weights", help="顯示權重設定檔")
    weights_parser.add_argument("--show", action="store_true", help="顯示權重內容")
    weights_parser.add_argument("--json", action="store_true", help="輸出完整設定檔 JSON")
    weights_parser.set_defaults(func=_cmd_weights)

    stats_parser = sub.add_parser("stats", help="顯示資料集統計（列數／缺失率／覆蓋率）")
    stats_parser.add_argument("--json", action="store_true", help="輸出 JSON")
    stats_parser.set_defaults(func=_cmd_stats)

    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.func(args))
    except (ConfigError, DataMissingError) as exc:
        print(f"錯誤：{exc}", file=sys.stderr)
        return 1
    except KeyError as exc:
        print(f"錯誤：{exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
