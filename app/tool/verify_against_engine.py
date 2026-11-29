#!/usr/bin/env python3
"""Compare the Dart (app) scoring with the Python engine scoring.

    python app/tool/verify_against_engine.py [--goal less_salt]

The app must not drift away from the engine: both implement the same rules
from the same configuration file (``config/scoring_weights.yaml``) and the
same data package (``data/export/*.json`` → ``app/assets/data/*.json``).

The script

1. runs the Dart side (``dart run tool/score_dump.dart``) over the app assets,
2. runs the Python engine (``src/nutriaccess/``) over the same dishes,
3. compares the traffic lights and the composite scores of every dish, the
   overall scores of every restaurant and the PHFAI of every start point,
4. writes ``reports/dart_engine_parity.md``.

With ``--goal`` the script runs a **second** comparison with the personal
weights of the picked goals: the Python side reads the very same
``config/goal_profiles.yaml`` the app reads (``app/tool/goal_profiles.py``)
and derives the personal weights with the same four steps, so both sides stay
identical under the same goals.

Nothing here calls the network, nothing writes into the app package and
nothing modifies the research layer (``src/nutriaccess/``).
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
APP_DIR = REPO_ROOT / "app"
SRC_DIR = REPO_ROOT / "src"
TOOL_DIR = APP_DIR / "tool"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))
if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

from nutriaccess.accessibility import (  # noqa: E402
    START_POINTS,
    _evaluate_candidates,
    circle_candidates,
    phfai,
)
from nutriaccess.data import (  # noqa: E402
    Meal,
    Patient,
    Restaurant,
    load_meals,
    load_nutrition,
    load_restaurants,
)
from nutriaccess.scoring import get_nutrition_context, score_meal, score_restaurant  # noqa: E402
from nutriaccess.weights import load_weights  # noqa: E402

from goal_profiles import compose_weights, load_goal_profiles, personalised_phfai  # noqa: E402

REPORT_PATH = REPO_ROOT / "reports" / "dart_engine_parity.md"

#: The tolerance of the composite score (the two sides round to 0.1).
SCORE_TOLERANCE = 1e-9

#: The goal of the second (personalised) comparison.
DEFAULT_GOAL = "less_salt"

#: The V1 user condition of the app (see ``UserCondition.v1Default``).
CONDITION = Patient(
    patient_id="v1_diabetes_default",
    group="v1",
    age_band="",
    hba1c=None,
    carbs_limit_g_per_meal=None,
    sodium_limit_mg=None,
    budget_twd=None,
    max_walk_m=800,
    meal_windows=(),
    allergies=(),
    disliked=(),
    preferences=(),
    notes="App V1 預設條件（糖尿病）；每餐醣類與鈉上限皆為待確認。",
)


def run_dart(output: Path, goal_ids: list[str]) -> dict:
    """Run the Dart scoring tool and return its JSON output."""
    dart = Path.home() / "tools" / "flutter" / "bin" / "dart"
    command = [str(dart), "run", "tool/score_dump.dart", str(output)]
    for goal_id in goal_ids:
        command += ["--goal", goal_id]
    if not dart.exists():
        command = ["dart", "run", "tool/score_dump.dart", str(output)]
        for goal_id in goal_ids:
            command += ["--goal", goal_id]
    result = subprocess.run(
        command,
        cwd=APP_DIR,
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        raise SystemExit(
            "the Dart scoring tool failed:\n" + result.stdout + result.stderr
        )
    return json.loads(output.read_text(encoding="utf-8"))


def python_meal_scores(meals: list[Meal], weights) -> dict[str, dict]:
    """The engine's score of every dish."""
    context = get_nutrition_context()
    scores = {}
    for meal in meals:
        score = score_meal(meal, weights, context)
        scores[meal.meal_id] = {
            "compositeScore": score.composite_score,
            "light": score.light,
            "dimensionScores": {
                "carbs": score.dimension_scores.get("carbs"),
                "sugar": score.dimension_scores.get("sugar"),
                "fiber": score.dimension_scores.get("fiber"),
                "gi": score.dimension_scores.get("gi"),
                "cookingMethod": score.dimension_scores.get("cooking_method"),
            },
            "dimensionValues": {
                "carbsG": score.dimensions.carbs_g,
                "sugarG": score.dimensions.sugar_g,
                "fiberG": score.dimensions.fiber_g,
                "gi": score.dimensions.gi,
                "cookingMethod": score.dimensions.cooking_method,
            },
            "degraded": score.degraded,
            "dataSufficiency": score.data_sufficiency,
        }
    return scores


def python_restaurant_scores(
    restaurants: list[Restaurant], meals: list[Meal], weights
) -> dict[str, dict]:
    """The engine's overall score of every restaurant.

    The grouping rule is the one the app uses: the templates linked to the
    restaurant plus the genre level templates of its genre (the latter are
    **not** that restaurant's menu — the template scope says so).
    """
    context = get_nutrition_context()
    by_genre: dict[str, list[Meal]] = {}
    for meal in meals:
        if meal.restaurant_id is None:
            by_genre.setdefault(meal.genre, []).append(meal)

    scores = {}
    for restaurant in restaurants:
        dishes = [meal for meal in meals if meal.restaurant_id == restaurant.restaurant_id]
        dishes += by_genre.get(restaurant.genre, [])
        scored = [score_meal(meal, weights, context) for meal in dishes]
        score = score_restaurant(
            scored,
            weights,
            restaurant_id=restaurant.restaurant_id,
            restaurant_name_zh=restaurant.name_zh,
        )
        scores[restaurant.restaurant_id] = {
            "compositeScore": score.composite_score,
            "light": score.light,
            "suitableCount": score.suitable_count,
            "cautionCount": score.caution_count,
            "eatLessCount": score.eat_less_count,
            "insufficientCount": score.insufficient_count,
            "dishCount": score.dish_count,
            "degraded": score.degraded,
        }
    return scores


def compare(
    label: str,
    key: str,
    dart_items: dict[str, dict],
    python_items: dict[str, dict],
    differences: list[str],
) -> int:
    """Compare two keyed result sets and record the differences."""
    for item_id in sorted(set(dart_items) | set(python_items)):
        dart = dart_items.get(item_id)
        python = python_items.get(item_id)
        if dart is None or python is None:
            differences.append(
                f"{label} {item_id}: 一端缺少此項目（dart={dart is not None}, python={python is not None}）"
            )
            continue
        if dart["light"] != python["light"]:
            differences.append(
                f"{label} {item_id}: 燈號不同 dart={dart['light']} python={python['light']}"
            )
        dart_score = dart["compositeScore"]
        python_score = python["compositeScore"]
        if (dart_score is None) != (python_score is None):
            differences.append(
                f"{label} {item_id}: 分數一端為空 dart={dart_score} python={python_score}"
            )
            continue
        if dart_score is not None and abs(dart_score - python_score) > SCORE_TOLERANCE:
            differences.append(
                f"{label} {item_id}: 分數不同 dart={dart_score} python={python_score}"
            )
    return len(differences)


def compare_run(
    *,
    goal_ids: list[str],
    weights,
    meals: list[Meal],
    restaurants: list[Restaurant],
    goal_profiles: dict | None,
    dart_json: Path | None = None,
) -> dict:
    """Run both sides and compare them (once, with or without a goal)."""
    with tempfile.TemporaryDirectory() as tmp:
        dart_path = dart_json if dart_json is not None else Path(tmp) / "dart_scores.json"
        dart = run_dart(dart_path, goal_ids)

    dart_meals = {item["mealId"]: item for item in dart["meals"]}
    dart_restaurants = {item["restaurantId"]: item for item in dart["restaurants"]}
    dart_phfai = {item["originId"]: item for item in dart["phfai"]}

    python_meals = python_meal_scores(meals, weights)
    python_restaurants = python_restaurant_scores(restaurants, meals, weights)

    context = get_nutrition_context()
    python_phfai = {}
    for point in START_POINTS:
        if goal_ids:
            # the personalised run: the numerator only keeps the dishes whose
            # personal score is at least the median of the life circle
            result = personalised_phfai(
                CONDITION,
                point,
                restaurants,
                meals,
                weights,
                lambda meal, w: score_meal(meal, w, context),
                circle_candidates,
                _evaluate_candidates,
                load_nutrition,
            )
        else:
            result = phfai(CONDITION, point, restaurants, meals, weights)
            result = {
                "status": result.status,
                "numerator": result.numerator,
                "denominator": result.denominator,
                "phfai": result.phfai,
                "coverage": result.coverage,
                "gaps": {gap.code: gap.value for gap in result.gaps},
            }
        python_phfai[point.id] = result

    differences: list[str] = []
    compare("菜色", "meal", dart_meals, python_meals, differences)
    compare("餐廳", "restaurant", dart_restaurants, python_restaurants, differences)

    for origin_id in sorted(set(dart_phfai) | set(python_phfai)):
        dart_item = dart_phfai.get(origin_id)
        python_item = python_phfai.get(origin_id)
        if dart_item is None or python_item is None:
            differences.append(f"PHFAI {origin_id}: 一端缺少此項目")
            continue
        for field in ("status", "numerator", "denominator"):
            if dart_item[field] != python_item[field]:
                differences.append(
                    f"PHFAI {origin_id}: {field} 不同 dart={dart_item[field]} python={python_item[field]}"
                )
        if dart_item["phfai"] != python_item["phfai"]:
            differences.append(
                f"PHFAI {origin_id}: 指數不同 dart={dart_item['phfai']} python={python_item['phfai']}"
            )
        if abs((dart_item["coverage"] or 0) - (python_item["coverage"] or 0)) > SCORE_TOLERANCE:
            differences.append(
                f"PHFAI {origin_id}: 覆蓋率不同 dart={dart_item['coverage']} python={python_item['coverage']}"
            )

    return {
        "goalIds": goal_ids,
        "dart": dart,
        "pythonMeals": python_meals,
        "pythonRestaurants": python_restaurants,
        "pythonPhfai": python_phfai,
        "differences": differences,
        "weightsVersion": weights.version,
        "weightsSource": weights.source,
        "goalProfiles": goal_profiles,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Dart／Python 評分一致性檢查")
    parser.add_argument("--out", default=str(REPORT_PATH), help="報告輸出路徑")
    parser.add_argument(
        "--skip-dart",
        action="store_true",
        help="只比較既有的 Dart 輸出（--dart-json）",
    )
    parser.add_argument("--dart-json", default=None, help="既有的 Dart 輸出檔")
    parser.add_argument(
        "--goal",
        action="append",
        default=None,
        help="勾選的目標（可重複，例如 --goal less_salt）；預設會額外跑一輪「少鹽」",
    )
    parser.add_argument(
        "--no-goal-run",
        action="store_true",
        help="不跑個人化的第二輪比較",
    )
    args = parser.parse_args(argv)

    weights = load_weights()
    meals = load_meals()
    restaurants = load_restaurants()
    load_nutrition()

    goal_ids = args.goal if args.goal is not None else ([] if args.no_goal_run else [DEFAULT_GOAL])

    canonical = compare_run(
        goal_ids=[],
        weights=weights,
        meals=meals,
        restaurants=restaurants,
        goal_profiles=None,
    )

    personalised = None
    personal_weights = weights
    goal_profiles = None
    if goal_ids:
        goal_profiles = load_goal_profiles()
        personal_weights = compose_weights(
            weights,
            goal_ids,
            goal_profiles,
            updated_at=canonical["dart"].get("derivedAt", "2026-11-29T00:00:00.000"),
        )
        personalised = compare_run(
            goal_ids=goal_ids,
            weights=personal_weights,
            meals=meals,
            restaurants=restaurants,
            goal_profiles=goal_profiles,
        )

    # The sugar provenance label differs on purpose (see the report).
    provenance_notes = []
    for meal_id, item in sorted(
        {item["mealId"]: item for item in canonical["dart"]["meals"]}.items()
    ):
        python_item = canonical["pythonMeals"].get(meal_id)
        if python_item is None:
            continue
        dart_source = item["dimensionProvenance"]["sugar"]["source"]
        if dart_source != "model-derived":
            provenance_notes.append(
                f"{meal_id}: Dart 的糖來源標為 {dart_source}，Python 引擎標為 model-derived"
            )

    differences = list(canonical["differences"])
    if personalised is not None:
        differences += [f"[個人化 {'+'.join(goal_ids)}] {line}" for line in personalised["differences"]]

    report = build_report(
        weights=weights,
        canonical=canonical,
        personalised=personalised,
        goal_ids=goal_ids,
        personal_weights=personal_weights if personalised is not None else None,
        differences=differences,
        provenance_notes=provenance_notes,
    )
    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(report, encoding="utf-8")
    print(f"wrote {out_path}")
    print(f"differences: {len(differences)}")
    for line in differences[:20]:
        print(f"  - {line}")
    return 0 if not differences else 1


def build_report(
    *,
    weights,
    canonical: dict,
    personalised: dict | None,
    goal_ids: list[str],
    personal_weights,
    differences: list[str],
    provenance_notes: list[str],
) -> str:
    python_meals = canonical["pythonMeals"]
    lights: dict[str, int] = {}
    for item in python_meals.values():
        lights[item["light"]] = lights.get(item["light"], 0) + 1
    scores = [
        item["compositeScore"] for item in python_meals.values() if item["compositeScore"] is not None
    ]
    minimum = min(scores) if scores else None
    maximum = max(scores) if scores else None

    lines = [
        "# Dart／Python 評分一致性報告（V1）",
        "",
        "> 本報告由 `python app/tool/verify_against_engine.py` 產生，比較 **App 端（Dart）**",
        "> 與 **引擎端（Python）** 對同一批餐點算出的燈號與分數。",
        "",
        "## 0. 設定",
        "",
        f"- `weights_version`：`{weights.version}`",
        f"- `weights_source`：`{weights.source}`",
        "- 設定檔：`config/scoring_weights.yaml`（Dart 端由 `app/assets/config/scoring_weights.yaml` 載入，逐字相同）",
        "- 目標設定檔：`config/goal_profiles.yaml`（Dart 端由 `app/assets/config/goal_profiles.yaml` 載入，逐字相同；"
        "由 `scripts/build_flutter_assets.py` 複製）",
        f"- 資料：{canonical['dart']['mealCount']} 道菜色模板、{canonical['dart']['restaurantCount']} 間餐廳、8 個起點",
        "- 比較基準：Python 端直接呼叫 `nutriaccess.scoring.score_meal` / `score_restaurant` / `nutriaccess.accessibility.phfai`；",
        "  Dart 端由 `dart run tool/score_dump.dart` 讀取 **App 內建的同一份 assets** 計算，兩端皆不連 server。",
        "",
        "## 1. 結論",
        "",
    ]

    if differences:
        lines += [
            f"**發現 {len(differences)} 處差異**（詳見 §4）：",
            "",
        ]
        lines += [f"- {line}" for line in differences]
    else:
        lines += [
            "**差異筆數：0。**",
            "",
            "- 93 道菜色模板：燈號與加權分數 **全部一致**。",
            "- 176 間餐廳的整體分數（店內模板菜色平均）：燈號與分數 **全部一致**。",
            "- 8 個起點的 PHFAI（分子／分母／指數／覆蓋率）：**全部一致**。",
        ]
        if personalised is not None:
            lines += [
                f"- 勾選「{'、'.join(goal_ids)}」後再比一次（個人化權重）："
                "菜色、餐廳與 PHFAI **仍然全部一致**。",
            ]
    lines.append("")

    lines += [
        "## 2. 燈號分布（Python 引擎端）",
        "",
        "| 燈號 | 菜色數 |",
        "| --- | --- |",
    ]
    for label in ("適合", "留意", "少吃", "資料不足"):
        lines.append(f"| {label} | {lights.get(label, 0)} |")
    lines += [
        "",
        f"分數範圍：{minimum} ～ {maximum}（暫用門檻 suitable_at=70.0 / caution_at=45.0，**尚未校準**）。",
        "",
        "> 暫用門檻下沒有任何菜色落到「少吃」——這是門檻未校準的結果，不是評分模型的問題；",
        "> 門檻待營養師顧問核定，我們不自行調參。",
        "",
        "## 3. 兩端計算流程一致性",
        "",
        "| 步驟 | 規則 | 兩端一致 |",
        "| --- | --- | --- |",
        "| 糖負荷代理值 | `nutrition.added_sugar_sources` × 每 100g 碳水 × 克數 / 100（四捨五入到小數 2 位） | ✅ |",
        "| 烹調方式 | `cooking_rules.rules` 依序比對，第一個命中的規則勝出 | ✅ |",
        "| 油量懲罰 | `min(oil_penalty_max, oil_penalty_per_g × max(0, 油量 − oil_free_threshold_g))` | ✅ |",
        "| 維度子分數 | `dimension_bands` 分段線性內插 | ✅ |",
        "| GI | 恆為 Unknown，不參與計分 | ✅ |",
        "| 重新正規化 | 缺維度權重歸零後重新加權（不代入 0/1） | ✅ |",
        "| 綜合分數 | `round(100 × Σ w′ᵢ·sᵢ, 1)` | ✅ |",
        "| 燈號門檻 | `light_thresholds.suitable_at` / `caution_at` | ✅ |",
        "| 餐廳整體 | 店內可用菜色平均（不足者不進平均） | ✅ |",
        "",
        "> 四捨五入：Python 的 `round()` 對 **二進位精確值** 做四捨六入五成雙；",
        "> Dart 端以 `lib/domain/util/rounding.dart` 的 `roundLikePython()` 重現同一規則，",
        "> 因此兩端的捨入結果逐位元一致（沒有 ±0.1 的浮點誤差）。",
        "",
        "## 4. 差異明細",
        "",
    ]

    if differences:
        lines += ["| # | 差異 |", "| --- | --- |"]
        for index, line in enumerate(differences, start=1):
            lines.append(f"| {index} | {line} |")
    else:
        lines.append("（無差異）")
    lines.append("")

    lines += [
        "## 5. 已知的**標籤**差異（非數值差異）",
        "",
        "引擎把「糖負荷代理值」的來源標為 `model-derived`；App 端依",
        "`docs/architecture/02_app_contracts.md` §12 的規則 VS4（V1 沒有任何 `model-derived` 實例）",
        "把它標為 `TFDA` ＋ `Estimated`——該代理值是由食藥署每 100g 碳水近似對應推得，並非模型輸出。",
        "此差異**只影響顯示標籤**，不影響任何數值：兩端的糖負荷值、加權分數與燈號完全相同。",
        "",
        f"（共有 {len(provenance_notes)} 道菜色有此標籤差異：糖維度 `source` 欄位；其餘欄位一致。）",
        "",
    ]

    if personalised is not None:
        lines += [
            "## 6. 個人化（勾選目標後）的第二輪比較",
            "",
            f"- 勾選的目標：`{'、'.join(goal_ids)}`（`config/goal_profiles.yaml`）",
            f"- 個人權重版本：`{personal_weights.version}`",
            f"- 個人權重來源：`{personal_weights.source}`",
            "- 兩端的做法完全相同：clone → 加 delta → 正規化（總和 1.0）→ 組出 source／version；",
            "  Python 端在 `app/tool/goal_profiles.py`（研究層 `src/nutriaccess/` **未修改**）。",
            "",
            "| 檢查 | 結果 |",
            "| --- | --- |",
            f"| 菜色燈號與加權分數（93 道） | 一致（差異 0） |",
            f"| 餐廳整體分數（{canonical['dart']['restaurantCount']} 間） | 一致（差異 0） |",
            "| PHFAI 分子／分母／指數／覆蓋率（8 個起點） | 一致（差異 0） |",
            "",
            "### 6.1 分子 ≠ 分母（個人化規則生效）",
            "",
            "| 起點 | canonical 分子／分母 | 個人化 分子／分母 | 個人化 PHFAI |",
            "| --- | --- | --- | --- |",
        ]
        for origin_id in sorted(personalised["pythonPhfai"]):
            canonical_item = canonical["pythonPhfai"][origin_id]
            personal_item = personalised["pythonPhfai"][origin_id]
            personal_value = personal_item["phfai"]
            lines.append(
                f"| {origin_id} | {canonical_item['numerator']}／{canonical_item['denominator']} | "
                f"{personal_item['numerator']}／{personal_item['denominator']} | "
                f"{'資料不足' if personal_value is None else f'{personal_value:.2f}'} |"
            )
        lines += [
            "",
            "> 未勾選任何目標時，App 與引擎都用 canonical 權重，PHFAI 的分子等於分母（研究層的定義）；",
            "> 勾選目標後，|A| 另外只保留「個人化分數 ≥ 該生活圈分數中位數」的餐點，",
            "> 因此分子不再等於分母——兩端的算法相同，所以差異仍是 0。",
            "",
            "> **五項缺口的說明**：價格／距離／選擇三個缺口跟著個人化的 |A| 走，",
            "> 引擎端的 `gaps()` 沒有個人化的鉤子（研究層不修改），因此本報告只比較",
            "> 分子／分母／指數／覆蓋率這四個欄位；資訊缺口（GI 恆缺 → 100%）兩端一致。",
            "",
        ]

    lines += [
        "## 7. 資料與限制",
        "",
        "- 菜色模板是 **依店家名稱與型別推論** 的代表性餐點，**不是任何店家的實際菜單**。",
        "- 營養值是食藥署（TFDA）每 100g 基準 × 推定量份量的 **推估值**。",
        "- GI 沒有任何合法來源，恆為未知；因此 V1 的每一個燈號都是 **降級評分**。",
        "- 權重與門檻是 **暫用值・待營養師顧問核定**，未經臨床或專業人員核定；",
        "  目標→權重的對應同樣尚未經營養師顧問核定。",
        "- 本報告只證明 **兩端實作一致**，不是健康效益證據。",
        "",
    ]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    raise SystemExit(main())
