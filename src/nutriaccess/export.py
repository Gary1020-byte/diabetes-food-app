"""App data export: the offline data package shipped inside the Flutter app.

V1 has **no server**: the Flutter app computes the traffic light on the device
from this package.  The export format is JSON (stdlib only, no server, no
database engine required at runtime); the column names follow
``docs/architecture/02_app_contracts.md`` where that document defines them.

Nothing in this module may write photos, run image processing or add
photo-recognition / vision-model data: V1 has none of it (the visual model is
planned for V2).
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any, Sequence

from .accessibility import START_POINTS
from .data import (
    Meal,
    NutritionReference,
    Restaurant,
    load_meals,
    load_nutrition,
    load_restaurants,
)
from .scoring import get_nutrition_context, score_meal
from .weights import Weights, default_weights

#: Schema version of the export; bump when a field changes meaning.
EXPORT_SCHEMA_VERSION = "app-data-v1"

#: The start point count is an invariant (the spec allows 5-10, we ship 8).
EXPECTED_START_POINTS = 8

#: Rough Taipei bounds used to sanity-check the derived start point coordinates.
TAIPEI_LAT_RANGE = (25.0, 25.1)
TAIPEI_LNG_RANGE = (121.4, 121.7)


def _meal_to_payload(meal: Meal, score: Any) -> dict[str, Any]:
    """One dish template with the five-dimension fields and their provenance."""
    return {
        "mealId": meal.meal_id,
        "restaurantId": meal.restaurant_id,
        "restaurantNameZh": meal.restaurant_name_zh,
        "genre": meal.genre,
        "genreZh": meal.genre_zh,
        "mealNameZh": meal.meal_name_zh,
        "portionGrams": {
            "staple": meal.staple_g,
            "protein": meal.protein_g,
            "veg": meal.veg_g,
            "sauce": meal.sauce_g,
            "unit": "g",
            "note": "主食／蛋白質／蔬菜水果／醬料油脂四類成分總重；個別成分克數見 scripts/build_processed.py 的 MEAL_RECIPES。",
        },
        "nutrition": {
            "kcal": meal.est_kcal,
            "carbsG": meal.est_carbs_g,
            "proteinG": meal.est_protein_g,
            "fatG": meal.est_fat_g,
            "fiberG": meal.est_fiber_g,
            "sodiumMg": meal.est_sodium_mg,
            "basis": meal.nutrition_basis,
            "source": "TFDA",
            "confidence": meal.confidence,
        },
        "dimensions": {
            "carbsG": score.dimensions.carbs_g,
            "sugarG": score.dimensions.sugar_g,
            "fiberG": score.dimensions.fiber_g,
            "gi": score.dimensions.gi,
            "cookingMethod": score.dimensions.cooking_method,
        },
        "dimensionProvenance": {
            key: {
                "source": value.source,
                "confidence": value.confidence,
                "note": value.note,
                "modelRef": value.model_ref,
            }
            for key, value in score.dimension_provenance.items()
        },
        "dimensionScores": dict(score.dimension_scores),
        "compositeScore": score.composite_score,
        "light": score.light,
        "degraded": score.degraded,
        "missingDimensions": list(score.missing_dimensions),
        "coverageTier": score.coverage_tier,
        "coverageLabel": score.coverage_label,
        "templateScope": "restaurant" if meal.restaurant_id else "genre_only",
        "templateSource": meal.template_source,
        "templateConfidence": meal.template_confidence,
        "confidence": meal.confidence,
        "priceTier": meal.price_tier,
        "provenanceNote": meal.provenance_note,
        "source": meal.source,
    }


def _restaurant_to_payload(restaurant: Restaurant) -> dict[str, Any]:
    return {
        "restaurantId": restaurant.restaurant_id,
        "nameZh": restaurant.name_zh,
        "area": restaurant.area,
        "genre": restaurant.genre,
        "genreZh": restaurant.genre_zh,
        "priceTier": restaurant.price_tier,
        "position": {"lat": restaurant.lat, "lng": restaurant.lng},
        "tags": {
            "onePerson": restaurant.one_person,
            "dating": restaurant.dating,
            "gathering": restaurant.gathering,
            "fastServe": restaurant.fast_serve,
            "slowEat": restaurant.slow_eat,
        },
        "templateScope": "restaurant",
        "source": restaurant.source,
        "sourceUrl": restaurant.source_url,
        "fetchedAt": restaurant.source_fetched_at,
        "confidence": "Measured",
    }


def _nutrition_to_payload(row: NutritionReference) -> dict[str, Any]:
    return {
        "ingredientKey": row.ingredient_key,
        "nameZh": row.name_zh,
        "category": row.category,
        "per100g": {
            "kcal": row.per100g_kcal,
            "carbsG": row.per100g_carbs_g,
            "proteinG": row.per100g_protein_g,
            "fatG": row.per100g_fat_g,
            "fiberG": row.per100g_fiber_g,
            "sodiumMg": row.per100g_sodium_mg,
        },
        "fdaSampleName": row.fda_sample_name,
        "source": row.value_source,
        "confidence": row.value_confidence,
        "approximate": row.approximate,
        "sourceUrl": row.source_url,
        "fetchedAt": row.fetched_at,
    }


def _condition_presets(config: Weights) -> dict[str, Any]:
    """Default user conditions offered by the app's side drawer (V1)."""
    return {
        "schemaVersion": EXPORT_SCHEMA_VERSION,
        "presets": [
            {
                "id": "v1_diabetes_default",
                "labelZh": "糖尿病（V1 預設，僅此一種）",
                "enabled": True,
                "carbsLimitGPerMeal": None,
                "carbsLimitStatus": "待確認：醫療團隊尚未設定每餐醣類上限，App 不得自行假設數值。",
                "sodiumLimitMg": None,
                "sodiumLimitStatus": "待確認：醫療團隊尚未設定每餐鈉上限。",
                "note": "V1 只有糖尿病一種條件，預設勾選；其他五種病延後，不在 V1。",
            },
            {
                "id": "v1_walk_default",
                "labelZh": "步行距離（預設 800 m）",
                "maxWalkM": int(float(config.phfai["radius_m"])),
                "note": "與生活圈半徑一致；使用者可於篩選選單調整（500 m / 1 km / 2 km / 5 km）。",
            },
            {
                "id": "v1_budget_default",
                "labelZh": "預算（以價位級距計）",
                "budgetTwdOptions": sorted(
                    int(float(key)) for key in config.sorting["budget_twd_to_max_price_tier"]
                ),
                "note": str(config.sorting["budget_note"]),
            },
        ],
        "filterDefaults": {
            "distanceM": [500, 1000, 2000, 5000],
            "priceTiers": sorted(
                int(key)
                for key in config.sorting["price_tier_to_p"]
                if key.isdigit()
            ),
            "genres": "all",
            "lightLevels": ["適合", "留意", "少吃"],
        },
        "disclaimer": (
            "示範版使用型別推論資料與暫用權重，非臨床核定結果。"
            "權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，"
            "專家適切性評估列為初審後待補）。"
        ),
    }


def _start_points_payload() -> dict[str, Any]:
    """The start points (the single source for the app and the research layer)."""
    items = []
    for point in START_POINTS:
        if not point.name.strip():
            raise ValueError(f"start point {point.id} has an empty name")
        if not point.derivation_note.strip():
            raise ValueError(f"start point {point.id} has an empty derivation_note")
        if not (TAIPEI_LAT_RANGE[0] <= point.lat <= TAIPEI_LAT_RANGE[1]):
            raise ValueError(f"start point {point.id} latitude {point.lat} is outside Taipei")
        if not (TAIPEI_LNG_RANGE[0] <= point.lng <= TAIPEI_LNG_RANGE[1]):
            raise ValueError(f"start point {point.id} longitude {point.lng} is outside Taipei")
        items.append(
            {
                "id": point.id,
                "name": point.name,
                "nameZh": point.name,
                "lat": point.lat,
                "lng": point.lng,
                "derivation_note": point.derivation_note,
                "derivationNote": point.derivation_note,
                "nRestaurants": point.n_restaurants,
            }
        )
    if len(items) != EXPECTED_START_POINTS:
        raise ValueError(
            f"expected {EXPECTED_START_POINTS} start points, got {len(items)}"
        )
    return {
        "schemaVersion": EXPORT_SCHEMA_VERSION,
        "count": len(items),
        "source": "由 NTUFOOD 176 筆餐廳座標按區域取重心推導（先去重）；App 端只消費不計算。",
        "items": items,
    }


def export_app_data(
    out_dir: str | Path,
    restaurants: Sequence[Restaurant] | None = None,
    meals: Sequence[Meal] | None = None,
    nutrition: Sequence[NutritionReference] | None = None,
    config: Weights | None = None,
) -> dict[str, Path]:
    """Write the offline app data package and return the written files."""
    config = config or default_weights()
    restaurants = list(restaurants if restaurants is not None else load_restaurants())
    meals = list(meals if meals is not None else load_meals())
    nutrition = list(nutrition if nutrition is not None else load_nutrition())
    context = get_nutrition_context()

    target = Path(out_dir)
    target.mkdir(parents=True, exist_ok=True)

    files: dict[str, Path] = {}

    def _write(name: str, payload: Any) -> None:
        path = target / name
        path.write_text(
            json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=False) + "\n",
            encoding="utf-8",
        )
        files[name] = path

    _write(
        "restaurants.json",
        {
            "schemaVersion": EXPORT_SCHEMA_VERSION,
            "count": len(restaurants),
            "source": "NTUFOOD（作者 Po-Chun Wu 2026-11-25 書面同意使用，須標來源；不得再散布）",
            "items": [_restaurant_to_payload(item) for item in restaurants],
        },
    )

    scores = {meal.meal_id: score_meal(meal, config, context) for meal in meals}
    _write(
        "meal_templates.json",
        {
            "schemaVersion": EXPORT_SCHEMA_VERSION,
            "count": len(meals),
            "source": "NTUFOOD 型別推論 + TFDA 每100g 縮放（非店家實際菜單）",
            "items": [_meal_to_payload(meal, scores[meal.meal_id]) for meal in meals],
        },
    )

    _write(
        "nutrition_reference.json",
        {
            "schemaVersion": EXPORT_SCHEMA_VERSION,
            "count": len(nutrition),
            "source": "食藥署食品營養成分資料集（TFDA）",
            "items": [_nutrition_to_payload(row) for row in nutrition],
        },
    )

    _write("condition_presets.json", _condition_presets(config))

    _write(
        "scoring_weights.json",
        {
            "schemaVersion": EXPORT_SCHEMA_VERSION,
            "version": config.version,
            "source": config.source,
            "updatedAt": config.updated_at,
            "isProvisional": True,
            "weights": dict(config.weights),
            "lightThresholds": dict(config.light_thresholds),
            "dimensionBands": config.dimension_bands,
            "sorting": config.sorting,
            "phfai": config.phfai,
            "coverage": config.coverage,
            "disclaimer": (
                "示範版使用型別推論資料與暫用權重，非臨床核定結果。"
                "權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，"
                "專家適切性評估列為初審後待補）。"
            ),
        },
    )

    _write("start_points.json", _start_points_payload())

    manifest = {
        "schemaVersion": EXPORT_SCHEMA_VERSION,
        "generatedBy": "scripts/export_app_data.py",
        "weightsVersion": config.version,
        "weightsSource": config.source,
        "weightsUpdatedAt": config.updated_at,
        "counts": {
            "restaurants": len(restaurants),
            "mealTemplates": len(meals),
            "nutritionReference": len(nutrition),
            "startPoints": len(START_POINTS),
        },
        "dataSources": [
            "NTUFOOD（176 筆餐廳；作者書面同意使用；須標來源、不得再散布）",
            "食藥署食品營養成分資料集（TFDA，開放資料）",
        ],
        "notIncluded": [
            "照片、影像處理結果與任何照片辨識／視覺模型資料（視覺模型為 V2 規劃）",
            "第三方地圖服務的評論或照片",
            "真實病歷（V1 只使用合成模擬病歷）",
        ],
        "disclaimer": (
            "示範版使用型別推論資料與暫用權重，非臨床核定結果。"
            "權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，"
            "專家適切性評估列為初審後待補）。"
        ),
    }
    manifest["files"] = {
        name: {
            "bytes": path.stat().st_size,
            "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        }
        for name, path in sorted(files.items())
    }
    _write("meta.json", manifest)

    return files
