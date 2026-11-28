"""Web demo adapter — **uses the engine package directly**.

The scoring, ranking and PHFAI numbers shown by this demo come from the
engine in ``src/nutriaccess/`` (the same package the Flutter app's research
layer uses).  This module only:

* loads the engine's data objects and the shared scoring configuration,
* calls the engine (``score_meal`` / ``score_restaurant`` / ``phfai`` /
  ``recommend``) and
* shapes the engine's output into the JSON the front-end renders.

**There is no second scoring implementation in ``web/``.**  The previous
``fallback_to_type_inferred`` adapter was removed when the engine landed; the
switch point is this module's import block:

    from nutriaccess import load_restaurants, load_meals, score_meal, ...

If the engine package cannot be imported the service refuses to start with a
clear message — it never silently degrades to a second set of rules.
"""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Any, Mapping, Sequence

WEB_DIR = Path(__file__).resolve().parent
REPO_ROOT = WEB_DIR.parent
SRC_DIR = REPO_ROOT / "src"

if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))
if str(WEB_DIR) not in sys.path:
    sys.path.insert(0, str(WEB_DIR))

try:  # the engine is the single source of truth for every number we show
    from nutriaccess import (
        DATASET_STATS,
        Meal,
        Patient,
        Restaurant,
        __version__ as ENGINE_VERSION,
        light_level,
        load_meals,
        load_nutrition,
        load_patients,
        load_restaurants,
        load_weights,
        score_meal,
        score_restaurant,
    )
    from nutriaccess.accessibility import (
        START_POINTS,
        distance_meters,
        find_start_point,
        phfai,
    )
    from nutriaccess.recommend import recommend
except ImportError as exc:  # pragma: no cover - engine missing means stop
    raise SystemExit(
        "找不到引擎套件 src/nutriaccess/。請先確認已取得引擎 commit "
        "（本示範版直接使用引擎計算燈號與 PHFAI，不另實作一套評分）。\n"
        f"原始錯誤：{exc}"
    ) from exc


class DataMissing(RuntimeError):
    """Raised when ``data/processed/*.csv`` is not available."""


# --------------------------------------------------------------------------- #
# display tokens (presentation only — never a scoring rule)
# --------------------------------------------------------------------------- #
LIGHT_TOKENS: dict[str, dict[str, str]] = {
    "適合": {"key": "suitable", "label": "適合", "symbol": "✓", "color": "#157347", "shape": "circle"},
    "留意": {"key": "caution", "label": "留意", "symbol": "!", "color": "#b06000", "shape": "triangle"},
    "少吃": {"key": "restrict", "label": "少吃", "symbol": "✕", "color": "#b3261e", "shape": "square"},
    "資料不足": {"key": "insufficient", "label": "資料不足", "symbol": "?", "color": "#5f6672", "shape": "diamond"},
}

DIMENSION_LABELS: dict[str, str] = {
    "carbs": "碳水",
    "sugar": "糖",
    "fiber": "纖維",
    "gi": "GI（升糖指數）",
    "cooking_method": "烹調方式",
}

DIMENSION_ORDER: tuple[str, ...] = ("carbs", "sugar", "fiber", "gi", "cooking_method")

SOURCE_LABELS: dict[str, str] = {
    "TFDA": "TFDA（食藥署）",
    "USDA": "USDA",
    "type-inferred": "型別推論",
    "model-derived": "模型推導",
    "none": "無來源",
}

CONFIDENCE_LABELS: dict[str, str] = {
    "Measured": "實測",
    "Estimated": "推估",
    "Unknown": "未知",
}

#: Verbatim copy of the engine's disclaimer (``nutriaccess.export``).
#: The live value is read from the engine at start-up; this constant only
#: keeps the demo runnable if the private helper changes shape.
DISCLAIMER_FALLBACK = (
    "示範版使用型別推論資料與暫用權重，非臨床核定結果。"
    "權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，"
    "專家適切性評估列為初審後待補）。"
)


def light_token(label: str | None) -> dict[str, str]:
    """Map the engine's Chinese light label to the display tokens."""
    return dict(LIGHT_TOKENS.get(label or "", LIGHT_TOKENS["資料不足"]))


def _engine_manifest(config: Any) -> dict[str, Any]:
    """Read the engine's own app-package manifest (verbatim strings).

    ``nutriaccess.export.export_app_data`` is the single place where the
    disclaimer and the "not included" list are written, so the demo shows the
    exact same words as the offline app package.  The files are written into a
    temporary directory that is removed again immediately.
    """
    try:
        import json
        import tempfile

        from nutriaccess import export as engine_export

        with tempfile.TemporaryDirectory() as tmp:
            engine_export.export_app_data(tmp, config=config)
            return json.loads((Path(tmp) / "meta.json").read_text(encoding="utf-8"))
    except Exception:  # pragma: no cover - defensive
        return {}


def _engine_disclaimer(config: Any) -> str:
    """Read the disclaimer verbatim from the engine's export module."""
    manifest = _engine_manifest(config)
    value = manifest.get("disclaimer")
    if isinstance(value, str) and value.strip():
        return value
    try:
        from nutriaccess import export as engine_export

        presets = engine_export._condition_presets(config)  # noqa: SLF001
        value = presets.get("disclaimer")
        if isinstance(value, str) and value.strip():
            return value
    except Exception:  # pragma: no cover - defensive
        pass
    return DISCLAIMER_FALLBACK


def _not_included(config: Any) -> list[str]:
    """The engine's own 'what is not in this product' list, verbatim."""
    manifest = _engine_manifest(config)
    value = manifest.get("notIncluded")
    if isinstance(value, list) and value:
        return [str(item) for item in value]
    return []


# --------------------------------------------------------------------------- #
# service
# --------------------------------------------------------------------------- #
class Service:
    """Loads the engine's data once and exposes the demo payloads."""

    def __init__(self) -> None:
        self.config = load_weights()
        self.disclaimer = _engine_disclaimer(self.config)
        self.not_included = _not_included(self.config)

        try:
            self.restaurants: list[Restaurant] = load_restaurants()
            self.meals: list[Meal] = load_meals()
            self.nutrition = load_nutrition()
            self.patients: list[Patient] = load_patients()
        except FileNotFoundError as exc:
            raise DataMissing(str(exc)) from exc

        # The engine scores every dish once; the web layer never re-computes.
        self.dish_scores = {meal.meal_id: score_meal(meal, self.config) for meal in self.meals}

        self.meals_by_genre: dict[str, list[Meal]] = {}
        for meal in self.meals:
            self.meals_by_genre.setdefault(meal.genre, []).append(meal)

        self.restaurant_scores: dict[str, Any] = {}
        for restaurant in self.restaurants:
            dishes = self.meals_by_genre.get(restaurant.genre, [])
            self.restaurant_scores[restaurant.restaurant_id] = score_restaurant(
                dishes,
                self.config,
                restaurant_id=restaurant.restaurant_id,
                restaurant_name_zh=restaurant.name_zh,
            )

        self.origin = START_POINTS[0]

    # -- helpers ------------------------------------------------------------ #
    @property
    def scoring_backend(self) -> str:
        return "engine"

    def weights_meta(self) -> dict[str, Any]:
        return {
            "version": self.config.version,
            "source": self.config.source,
            "updated_at": self.config.updated_at,
            "values": dict(self.config.weights),
            "light_thresholds": dict(self.config.light_thresholds),
            "is_provisional": True,
        }

    def resolve_origin(self, origin_id: str | None) -> Any:
        if not origin_id:
            return self.origin
        try:
            return find_start_point(origin_id)
        except ValueError:
            return self.origin

    def resolve_patient(self, patient_id: str | None) -> Patient:
        if patient_id:
            for patient in self.patients:
                if patient.patient_id == patient_id:
                    return patient
        for patient in self.patients:
            if patient.group == "糖尿病前期／第二型糖尿病":
                return patient
        return self.patients[0]

    def light_distribution(self) -> dict[str, int]:
        counts = {label: 0 for label in LIGHT_TOKENS}
        for score in self.dish_scores.values():
            counts[score.light] = counts.get(score.light, 0) + 1
        return counts

    def restaurant_light_distribution(self) -> dict[str, int]:
        counts = {label: 0 for label in LIGHT_TOKENS}
        for score in self.restaurant_scores.values():
            counts[score.light] = counts.get(score.light, 0) + 1
        return counts

    def dataset_stats(self) -> dict[str, Any]:
        scores = [score.composite_score for score in self.dish_scores.values() if score.composite_score is not None]
        return {
            "restaurants": len(self.restaurants),
            "dishes": len(self.meals),
            "genres": len(self.meals_by_genre),
            "nutrition_reference": len(self.nutrition),
            "simulated_patients": len(self.patients),
            "dish_light_distribution": self.light_distribution(),
            "restaurant_light_distribution": self.restaurant_light_distribution(),
            "dish_score_min": min(scores) if scores else None,
            "dish_score_max": max(scores) if scores else None,
            "degraded_dishes": sum(1 for s in self.dish_scores.values() if s.degraded),
            "insufficient_dishes": sum(1 for s in self.dish_scores.values() if s.data_sufficiency == "insufficient"),
            "engine_dataset_stats": dict(DATASET_STATS) if isinstance(DATASET_STATS, dict) else {},
        }

    # -- payloads ------------------------------------------------------------ #
    def restaurant_payload(self, restaurant: Restaurant, origin: Any) -> dict[str, Any]:
        score = self.restaurant_scores[restaurant.restaurant_id]
        distance = distance_meters(origin.lat, origin.lng, restaurant.lat, restaurant.lng)
        dishes = self.meals_by_genre.get(restaurant.genre, [])
        ranked = sorted(
            (self.dish_scores[meal.meal_id] for meal in dishes),
            key=lambda item: (-(item.composite_score if item.composite_score is not None else -1), item.meal_name_zh),
        )
        return {
            "restaurant_id": restaurant.restaurant_id,
            "name_zh": restaurant.name_zh,
            "area": restaurant.area,
            "genre": restaurant.genre,
            "genre_zh": restaurant.genre_zh,
            "price_tier": restaurant.price_tier,
            "price_display": (
                f"{'$' * int(restaurant.price_tier)}（{restaurant.price_tier} 級）"
                if restaurant.price_tier
                else "價位未知"
            ),
            "lat": restaurant.lat,
            "lng": restaurant.lng,
            "distance_m": round(distance, 1),
            "distance_display": f"{distance:.0f} m",
            "light": light_token(score.light),
            "composite": score.composite_score,
            "summary_text": score.summary_text,
            "suitable_count": score.suitable_count,
            "caution_count": score.caution_count,
            "eat_less_count": score.eat_less_count,
            "insufficient_count": score.insufficient_count,
            "dish_count": score.dish_count,
            "degraded": score.degraded,
            "degraded_ratio": score.degraded_ratio,
            "top_dishes": [
                {
                    "meal_id": item.meal_id,
                    "meal_name_zh": item.meal_name_zh,
                    "composite": item.composite_score,
                    "light": light_token(item.light),
                    "carbs_display": self._dimension_display(item, "carbs"),
                }
                for item in ranked[:3]
            ],
            "weights_version": score.weights_version,
            "weights_source": score.weights_source,
            "weights_updated_at": self.config.updated_at,
        }

    def _dimension_display(self, score: Any, key: str) -> str:
        values = score.dimensions.as_dict()
        field = {
            "carbs": "carbs_g",
            "sugar": "sugar_g",
            "fiber": "fiber_g",
            "gi": "gi",
            "cooking_method": "cooking_method",
        }[key]
        value = values.get(field)
        if key == "cooking_method":
            return f"{value}（推估）" if value else "資料不足"
        if key == "gi":
            return "未知"
        if value is None:
            return "資料不足"
        if key == "sugar":
            return f"{value:.1f} g（代理值）"
        return f"{value:.1f} g"

    def dish_payload(self, score: Any, meal: Meal | None = None) -> dict[str, Any]:
        values = score.dimensions.as_dict()
        provenance = score.dimension_provenance
        weights = self.config.renormalized(
            {name for name, value in score.dimension_scores.items() if value is not None}
        ) if score.composite_score is not None else {}
        dimensions = []
        for key in DIMENSION_ORDER:
            prov = provenance.get(key)
            sub_score = score.dimension_scores.get(key)
            dimensions.append(
                {
                    "key": key,
                    "label": DIMENSION_LABELS[key],
                    "value": values.get(key),
                    "display": self._dimension_display(score, key),
                    "source": prov.source if prov else None,
                    "source_label": SOURCE_LABELS.get(prov.source if prov else "", "無來源"),
                    "confidence": prov.confidence if prov else "Unknown",
                    "confidence_label": CONFIDENCE_LABELS.get(
                        prov.confidence if prov else "Unknown", "未知"
                    ),
                    "note": prov.note if prov else None,
                    "score": sub_score,
                    "weight": round(weights.get(key), 4) if key in weights else None,
                    "included": sub_score is not None,
                }
            )
        payload = {
            "meal_id": score.meal_id,
            "meal_name_zh": score.meal_name_zh,
            "genre": score.genre,
            "genre_zh": score.genre_zh,
            "restaurant_id": score.restaurant_id,
            "restaurant_name_zh": score.restaurant_name_zh,
            "composite": score.composite_score,
            "light": light_token(score.light),
            "reasons": list(score.reasons),
            "degraded": score.degraded,
            "missing_dimensions": list(score.missing_dimensions),
            "degradation_reason": score.degradation_reason,
            "data_sufficiency": score.data_sufficiency,
            "coverage_tier": score.coverage_tier,
            "coverage_label": score.coverage_label,
            "confidence": score.confidence,
            "confidence_label": CONFIDENCE_LABELS.get(score.confidence, score.confidence),
            "template_source": "type-inferred",
            "template_source_label": SOURCE_LABELS["type-inferred"],
            "dimensions": dimensions,
            "weights_version": score.weights_version,
            "weights_source": score.weights_source,
            "weights_updated_at": score.weights_updated_at,
        }
        if meal is not None:
            payload["nutrition"] = {
                "kcal": {
                    "value": meal.est_kcal,
                    "display": f"{meal.est_kcal:.1f} kcal",
                    "source": "TFDA",
                    "source_label": SOURCE_LABELS["TFDA"],
                    "confidence": "Estimated",
                    "confidence_label": CONFIDENCE_LABELS["Estimated"],
                },
                "sodium_mg": {
                    "value": meal.est_sodium_mg,
                    "display": f"{meal.est_sodium_mg:.0f} mg",
                    "source": "TFDA",
                    "source_label": SOURCE_LABELS["TFDA"],
                    "confidence": "Estimated",
                    "confidence_label": CONFIDENCE_LABELS["Estimated"],
                },
                "price_tier": meal.price_tier,
            }
            payload["template_note"] = meal.provenance_note
            payload["ingredient_keys"] = list(meal.ingredient_keys)
        return payload

    def restaurant_detail(self, restaurant_id: str, origin: Any) -> dict[str, Any] | None:
        restaurant = next(
            (item for item in self.restaurants if item.restaurant_id == restaurant_id), None
        )
        if restaurant is None:
            return None
        payload = self.restaurant_payload(restaurant, origin)
        meals_by_id = {meal.meal_id: meal for meal in self.meals}
        dishes = self.meals_by_genre.get(restaurant.genre, [])
        payload["dishes"] = [
            self.dish_payload(self.dish_scores[meal.meal_id], meals_by_id.get(meal.meal_id))
            for meal in dishes
        ]
        payload["template_note"] = (
            "以下菜色為依店家名稱與型別推論之代表性餐點，非店家實際菜單；"
            "整體分數＝該型別模板菜色分數的平均。"
        )
        payload["restaurant_source"] = {
            "label": "NTUFOOD（作者書面同意使用）",
            "source": restaurant.source,
            "url": restaurant.source_url,
            "fetched_at": restaurant.source_fetched_at,
        }
        payload["disclaimer"] = self.disclaimer
        return payload

    def phfai_payload(self, patient: Patient, origin: Any) -> dict[str, Any]:
        result = phfai(patient, origin, self.restaurants, self.meals, self.config)
        payload = result.to_dict()
        payload["disclaimer"] = self.disclaimer
        payload["patient"] = {
            "patient_id": patient.patient_id,
            "group": patient.group,
            "age_band": patient.age_band,
            "hba1c": patient.hba1c,
            "carbs_limit_g_per_meal": patient.carbs_limit_g_per_meal,
            "sodium_limit_mg": patient.sodium_limit_mg,
            "budget_twd": patient.budget_twd,
            "max_walk_m": patient.max_walk_m,
            "meal_windows": list(patient.meal_windows),
            "allergies": list(patient.allergies),
            "disliked": list(patient.disliked),
            "preferences": list(patient.preferences),
            "notes": patient.notes,
            "synthetic_notice": "合成模擬病歷（模擬情境），非真實病歷；本專案沒有招募或倫理審查流程。",
        }
        payload["origin"] = {
            "id": origin.id,
            "name": origin.name,
            "name_zh": origin.name_zh,
            "lat": origin.lat,
            "lng": origin.lng,
            "derivation": origin.derivation,
            "n_restaurants": origin.n_restaurants,
        }
        payload["radius_m"] = float(self.config.phfai["radius_m"])
        payload["origin_options"] = [
            {"id": point.id, "name": point.name, "lat": point.lat, "lng": point.lng}
            for point in START_POINTS
        ]
        payload["patient_options"] = [
            {
                "patient_id": patient_row.patient_id,
                "group": patient_row.group,
                "allergies": list(patient_row.allergies),
                "carbs_limit_g_per_meal": patient_row.carbs_limit_g_per_meal,
                "budget_twd": patient_row.budget_twd,
            }
            for patient_row in self.patients
        ]
        payload["recommendations"] = self._recommendations(patient, origin)
        payload["scoring_backend"] = self.scoring_backend
        return payload

    def _recommendations(self, patient: Patient, origin: Any) -> list[dict[str, Any]]:
        """The engine's own ranking (hard constraints first, then the score)."""
        result = recommend(
            patient,
            top_k=12,
            origin=origin,
            restaurants=self.restaurants,
            meals=self.meals,
            config=self.config,
        )
        return [
            {
                "meal_id": item.meal_id,
                "meal_name_zh": item.meal_name_zh,
                "restaurant_name_zh": item.restaurant_name_zh,
                "genre_zh": item.genre_zh,
                "distance_m": round(item.distance_m, 1),
                "light": light_token(item.light),
                "composite": item.composite_score,
                "sort_score": item.sort_score,
                "reasons": list(item.reasons),
            }
            for item in result
        ]

    def patients_payload(self) -> list[dict[str, Any]]:
        return [
            {
                "patient_id": patient.patient_id,
                "group": patient.group,
                "age_band": patient.age_band,
                "allergies": list(patient.allergies),
                "carbs_limit_g_per_meal": patient.carbs_limit_g_per_meal,
                "sodium_limit_mg": patient.sodium_limit_mg,
                "budget_twd": patient.budget_twd,
                "max_walk_m": patient.max_walk_m,
                "notes": patient.notes,
            }
            for patient in self.patients
        ]


_service: Service | None = None


def get_service() -> Service:
    """Return the process-wide service instance (built lazily)."""
    global _service
    if _service is None:
        _service = Service()
    return _service
