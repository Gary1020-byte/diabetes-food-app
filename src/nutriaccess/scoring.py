"""Five-dimension scoring (碳水／糖／纖維／GI／烹調方式).

Rules that are **not** negotiable:

* ``gi`` is always ``None`` / ``Unknown``: the project has no legitimate GI
  source, so a GI value is never invented and never back-derived from
  carbohydrates or fibre.
* When a dimension is missing the remaining weights are re-normalised and the
  result is flagged ``degraded``; a missing dimension is never substituted by
  0 or 1.
* Every number carries a ``source`` and a ``confidence``.
* The cooking-method rules are a **category-level estimate**（分類層級估計，
  待確認覆蓋範圍）: they are inferred from the ingredient list, they are not
  the restaurant's disclosed cooking method.
"""

from __future__ import annotations

from dataclasses import dataclass
from functools import lru_cache
from typing import Any, Mapping, Sequence

from .data import (
    Meal,
    NutritionReference,
    coverage_tier,
    load_meal_ingredients,
    load_nutrition,
)
from .weights import (
    CONFIDENCE_ESTIMATED,
    CONFIDENCE_UNKNOWN,
    SOURCE_MODEL_DERIVED,
    SOURCE_NONE,
    SOURCE_TFDA,
    SOURCE_TYPE_INFERRED,
    Weights,
    default_weights,
    load_weights,
)

#: Dimensions that can be evaluated in V1 (GI is deliberately absent).
SCORABLE_DIMENSIONS: tuple[str, ...] = ("carbs", "sugar", "fiber", "cooking_method")

LIGHT_SUITABLE = "適合"
LIGHT_CAUTION = "留意"
LIGHT_EAT_LESS = "少吃"
LIGHT_INSUFFICIENT = "資料不足"

DIMENSION_LABELS: Mapping[str, str] = {
    "carbs": "碳水",
    "sugar": "糖",
    "fiber": "纖維",
    "gi": "GI",
    "cooking_method": "烹調方式",
}


class ScoringError(RuntimeError):
    """Raised when a dish cannot be scored at all."""


@dataclass(frozen=True)
class DimensionProvenance:
    """Where one dimension's number comes from and how trustworthy it is."""

    dimension: str
    source: str
    confidence: str
    note: str
    model_ref: str | None = None


@dataclass(frozen=True)
class Dimensions:
    """The five dimension values of a dish.

    ``gi`` is always ``None`` in V1 (no source → Unknown).
    ``cooking_method`` is a category label (e.g. 「油炸」), not a number.
    """

    carbs_g: float | None
    sugar_g: float | None
    fiber_g: float | None
    gi: float | None
    cooking_method: str | None

    def as_dict(self) -> dict[str, Any]:
        return {
            "carbs_g": self.carbs_g,
            "sugar_g": self.sugar_g,
            "fiber_g": self.fiber_g,
            "gi": self.gi,
            "cooking_method": self.cooking_method,
        }


@dataclass(frozen=True)
class DishScore:
    """The result of scoring one dish."""

    meal_id: str
    meal_name_zh: str
    restaurant_id: str | None
    restaurant_name_zh: str | None
    genre: str
    genre_zh: str
    dimensions: Dimensions
    dimension_scores: Mapping[str, float | None]
    composite_score: float | None
    light: str
    reasons: tuple[str, ...]
    dimension_provenance: Mapping[str, DimensionProvenance]
    degraded: bool
    missing_dimensions: tuple[str, ...]
    degradation_reason: str
    data_sufficiency: str
    coverage_tier: str
    coverage_label: str
    confidence: str
    weights_version: str
    weights_source: str
    weights_updated_at: str

    @property
    def light_score(self) -> float | None:
        """H for the ranking model: the traffic-light score, normalised to 0..1."""
        if self.composite_score is None:
            return None
        return self.composite_score / 100.0

    def to_dict(self) -> dict[str, Any]:
        return {
            "meal_id": self.meal_id,
            "meal_name_zh": self.meal_name_zh,
            "restaurant_id": self.restaurant_id,
            "restaurant_name_zh": self.restaurant_name_zh,
            "genre": self.genre,
            "genre_zh": self.genre_zh,
            "dimensions": self.dimensions.as_dict(),
            "dimension_scores": dict(self.dimension_scores),
            "composite_score": self.composite_score,
            "light": self.light,
            "reasons": list(self.reasons),
            "dimension_provenance": {
                key: {
                    "source": value.source,
                    "confidence": value.confidence,
                    "note": value.note,
                    "model_ref": value.model_ref,
                }
                for key, value in self.dimension_provenance.items()
            },
            "degraded": self.degraded,
            "missing_dimensions": list(self.missing_dimensions),
            "degradation_reason": self.degradation_reason,
            "data_sufficiency": self.data_sufficiency,
            "coverage_tier": self.coverage_tier,
            "coverage_label": self.coverage_label,
            "confidence": self.confidence,
            "weights_version": self.weights_version,
            "weights_source": self.weights_source,
            "weights_updated_at": self.weights_updated_at,
        }


@dataclass(frozen=True)
class RestaurantScore:
    """The overall score of a restaurant (average of its dish templates).

    The averaging rule is the one flagged as **待確認** in
    ``docs/MVP-範圍與UI設計.md``.
    """

    restaurant_id: str | None
    restaurant_name_zh: str | None
    composite_score: float | None
    light: str
    summary_text: str
    suitable_count: int
    caution_count: int
    eat_less_count: int
    insufficient_count: int
    dish_count: int
    degraded: bool
    degraded_ratio: float
    light_capped: bool
    weights_version: str
    weights_source: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "restaurant_id": self.restaurant_id,
            "restaurant_name_zh": self.restaurant_name_zh,
            "composite_score": self.composite_score,
            "light": self.light,
            "summary_text": self.summary_text,
            "suitable_count": self.suitable_count,
            "caution_count": self.caution_count,
            "eat_less_count": self.eat_less_count,
            "insufficient_count": self.insufficient_count,
            "dish_count": self.dish_count,
            "degraded": self.degraded,
            "degraded_ratio": self.degraded_ratio,
            "light_capped": self.light_capped,
            "weights_version": self.weights_version,
            "weights_source": self.weights_source,
        }


# --------------------------------------------------------------------------- #
# nutrition context (per-ingredient portions + per-100 g reference values)
# --------------------------------------------------------------------------- #
@dataclass(frozen=True)
class NutritionContext:
    nutrition_by_key: Mapping[str, NutritionReference]
    ingredients_by_meal: Mapping[str, tuple[tuple[str, float], ...]]


@lru_cache(maxsize=1)
def get_nutrition_context() -> NutritionContext:
    """Load the nutrition reference and the per-ingredient portions (cached)."""
    nutrition = {row.ingredient_key: row for row in load_nutrition()}
    ingredients = load_meal_ingredients()
    return NutritionContext(nutrition_by_key=nutrition, ingredients_by_meal=ingredients)


# --------------------------------------------------------------------------- #
# band tables
# --------------------------------------------------------------------------- #
def band_score(value: float, band: Mapping[str, Any]) -> float:
    """Piecewise-linear sub-score for *value* using a band table from the config."""
    points = band["points"]
    if not points:
        raise ScoringError("band table has no points")
    pairs = [(float(x), float(score)) for x, score in points]
    if len(pairs) == 1:
        return pairs[0][1]
    if value <= pairs[0][0]:
        return pairs[0][1]
    if value >= pairs[-1][0]:
        return pairs[-1][1]
    for (x0, s0), (x1, s1) in zip(pairs, pairs[1:]):
        if x0 <= value <= x1:
            if x1 == x0:
                return s1
            ratio = (value - x0) / (x1 - x0)
            return s0 + ratio * (s1 - s0)
    return pairs[-1][1]


# --------------------------------------------------------------------------- #
# dimension helpers
# --------------------------------------------------------------------------- #
def estimate_added_sugar(
    meal: Meal,
    context: NutritionContext | None = None,
    config: Mapping[str, Any] | None = None,
) -> float | None:
    """Sugar-load proxy in grams (not a clinical added-sugar label).

    Only the components listed in ``nutrition.added_sugar_sources`` contribute
    their per-100 g carbohydrate.  The result is a **lower bound** for
    seasonings (soy sauce / miso / braising sauce are excluded) and an
    **over-estimate** for fruit (mango).
    """
    context = context or get_nutrition_context()
    if config is None:
        config = default_weights().nutrition
    sources = set(config["added_sugar_sources"])
    ingredients = context.ingredients_by_meal.get(meal.meal_id)
    if ingredients is None:
        return None
    total = 0.0
    for key, grams in ingredients:
        if key not in sources:
            continue
        reference = context.nutrition_by_key.get(key)
        if reference is None:
            continue
        total += reference.per100g_carbs_g * grams / 100.0
    return round(total, 2)


def infer_cooking_method(
    meal: Meal,
    context: NutritionContext | None = None,
    config: Mapping[str, Any] | None = None,
) -> tuple[str, str, float, float, float]:
    """Infer the cooking method from the ingredient list.

    Returns ``(label, rule_id, oil_g, penalty, bonus)``.  The rule table is a
    **category-level estimate（分類層級估計，待確認覆蓋範圍）**: it is derived
    from the template ingredients, not from what the restaurant discloses.
    """
    context = context or get_nutrition_context()
    if config is None:
        config = default_weights().cooking_rules
    ingredients = context.ingredients_by_meal.get(meal.meal_id, ())
    keys = {key for key, _ in ingredients}
    oil_ingredients = set(default_weights().nutrition["oil_ingredients"])
    oil_g = sum(grams for key, grams in ingredients if key in oil_ingredients)

    label = "其他"
    rule_id = "default"
    for rule in config["rules"]:
        excluded = set(rule.get("exclude_ingredients", []))
        if excluded & keys:
            continue
        by_ingredient = bool(set(rule.get("ingredients", [])) & keys)
        by_name = any(keyword in meal.meal_name_zh for keyword in rule.get("name_keywords", []))
        if by_ingredient or by_name:
            label = str(rule.get("label", "其他"))
            rule_id = str(rule.get("id", "default"))
            break

    penalties = config["method_penalties"]
    bonuses = config["method_bonuses"]
    penalty = float(penalties.get(label, 0.0))
    bonus = float(bonuses.get(label, 0.0))
    return label, rule_id, oil_g, penalty, bonus


def _cooking_score(
    oil_g: float,
    penalty: float,
    bonus: float,
    config: Mapping[str, Any],
) -> float:
    threshold = float(config["oil_free_threshold_g"])
    per_gram = float(config["oil_penalty_per_g"])
    maximum = float(config["oil_penalty_max"])
    effective = max(0.0, oil_g - threshold)
    oil_penalty = min(maximum, per_gram * effective)
    score = 1.0 - oil_penalty - penalty + bonus
    return max(0.0, min(1.0, round(score, 4)))


# --------------------------------------------------------------------------- #
# traffic light
# --------------------------------------------------------------------------- #
def light_level(score: float | None, weights: Weights | None = None) -> str:
    """Map a 0-100 score to 適合／留意／少吃 (always with text, never colour only).

    ``None`` means the score could not be computed → 「資料不足」.
    """
    if score is None:
        return LIGHT_INSUFFICIENT
    config = (weights or load_weights()).light_thresholds
    suitable_at = float(config["suitable_at"])
    caution_at = float(config["caution_at"])
    if score >= suitable_at:
        return LIGHT_SUITABLE
    if score >= caution_at:
        return LIGHT_CAUTION
    return LIGHT_EAT_LESS


def light_level_detail(score: float | None, weights: Weights | None = None) -> dict[str, str]:
    """The traffic light with its icon/colour tokens (accessibility friendly)."""
    label = light_level(score, weights)
    detail = {
        LIGHT_SUITABLE: {"color_token": "success", "icon_token": "check"},
        LIGHT_CAUTION: {"color_token": "warning", "icon_token": "alert"},
        LIGHT_EAT_LESS: {"color_token": "danger", "icon_token": "cross"},
        LIGHT_INSUFFICIENT: {"color_token": "neutral", "icon_token": "help"},
    }[label]
    return {"label": label, **detail}


# --------------------------------------------------------------------------- #
# main entry point
# --------------------------------------------------------------------------- #
def score_meal(
    meal: Meal,
    weights: Weights | None = None,
    context: NutritionContext | None = None,
) -> DishScore:
    """Score one dish with the five-dimension weighted model.

    Returns a :class:`DishScore` carrying the per-dimension values and their
    provenance, the 0-100 total, the traffic light, Chinese reasons and the
    weights metadata.
    """
    config = weights or load_weights()
    context = context or get_nutrition_context()
    bands = config.dimension_bands

    sugar_g = estimate_added_sugar(meal, context, config.nutrition)
    cooking_label, cooking_rule, oil_g, cooking_penalty, cooking_bonus = infer_cooking_method(
        meal, context, config.cooking_rules
    )

    dimension_values: dict[str, float | None] = {
        "carbs": meal.est_carbs_g,
        "sugar": sugar_g,
        "fiber": meal.est_fiber_g,
        "gi": None,
        "cooking_method": cooking_label,
    }
    dimension_scores: dict[str, float | None] = {
        "carbs": band_score(meal.est_carbs_g, bands["carbs"]),
        "sugar": None if sugar_g is None else band_score(sugar_g, bands["sugar"]),
        "fiber": band_score(meal.est_fiber_g, bands["fiber"]),
        "gi": None,
        "cooking_method": _cooking_score(oil_g, cooking_penalty, cooking_bonus, config.cooking_rules),
    }

    provenance: dict[str, DimensionProvenance] = {
        "carbs": DimensionProvenance(
            dimension="carbs",
            source=SOURCE_TFDA,
            confidence=CONFIDENCE_ESTIMATED,
            note="每100g 值取自 TFDA 食品營養成分資料集；份量為型別推論，非店家實際份量。",
        ),
        "sugar": DimensionProvenance(
            dimension="sugar",
            source=SOURCE_MODEL_DERIVED,
            confidence=CONFIDENCE_ESTIMATED,
            note=str(config.nutrition["added_sugar_note"]),
        ),
        "fiber": DimensionProvenance(
            dimension="fiber",
            source=SOURCE_TFDA,
            confidence=CONFIDENCE_ESTIMATED,
            note="每100g 值取自 TFDA 食品營養成分資料集（部分食材來源未列 → 記 0，偏保守）；份量為型別推論。",
        ),
        "gi": DimensionProvenance(
            dimension="gi",
            source=SOURCE_NONE,
            confidence=CONFIDENCE_UNKNOWN,
            note="本專案沒有任何合法可引用的 GI 來源，GI 恆為未知，不得編造或由其他維度反推。",
        ),
        "cooking_method": DimensionProvenance(
            dimension="cooking_method",
            source=SOURCE_TYPE_INFERRED,
            confidence=CONFIDENCE_ESTIMATED,
            note=f"由成分清單推得（規則 {cooking_rule}），屬分類層級估計（待確認覆蓋範圍），非店家揭露的工法。",
        ),
    }

    available = {name for name in SCORABLE_DIMENSIONS if dimension_scores.get(name) is not None}
    missing = [name for name in ("carbs", "sugar", "fiber", "gi", "cooking_method") if name not in available]

    composite: float | None = None
    degraded = bool(missing)
    degradation_reason = ""
    if len(available) < 2:
        data_sufficiency = "insufficient"
        light = LIGHT_INSUFFICIENT
        degradation_reason = "可評估維度不足 2 個，無法計分。"
    else:
        data_sufficiency = "partial" if degraded else "sufficient"
        normalised = config.renormalized(available)
        composite = round(
            100.0 * sum(normalised[name] * float(dimension_scores[name]) for name in available), 1
        )
        light = light_level(composite, config)
        if degraded:
            degradation_reason = (
                "缺少維度：" + "、".join(DIMENSION_LABELS.get(name, name) for name in missing)
                + "；已以可評估維度重新正規化計分。"
            )

    reasons = _build_reasons(
        meal=meal,
        dimension_values=dimension_values,
        dimension_scores=dimension_scores,
        cooking_rule=cooking_rule,
        oil_g=oil_g,
        missing=missing,
        degraded=degraded,
    )

    coverage_tier, coverage_label = _coverage_for(meal.genre, config)

    return DishScore(
        meal_id=meal.meal_id,
        meal_name_zh=meal.meal_name_zh,
        restaurant_id=meal.restaurant_id,
        restaurant_name_zh=meal.restaurant_name_zh,
        genre=meal.genre,
        genre_zh=meal.genre_zh,
        dimensions=Dimensions(
            carbs_g=dimension_values["carbs"],
            sugar_g=dimension_values["sugar"],
            fiber_g=dimension_values["fiber"],
            gi=None,
            cooking_method=cooking_label,
        ),
        dimension_scores=dimension_scores,
        composite_score=composite,
        light=light,
        reasons=reasons,
        dimension_provenance=provenance,
        degraded=degraded,
        missing_dimensions=tuple(missing),
        degradation_reason=degradation_reason,
        data_sufficiency=data_sufficiency,
        coverage_tier=coverage_tier,
        coverage_label=coverage_label,
        confidence=meal.confidence,
        weights_version=config.version,
        weights_source=config.source,
        weights_updated_at=config.updated_at,
    )


def _coverage_for(genre: str, config: Weights) -> tuple[str, str]:
    return coverage_tier(genre, config.coverage)


def _build_reasons(
    meal: Meal,
    dimension_values: Mapping[str, Any],
    dimension_scores: Mapping[str, float | None],
    cooking_rule: str,
    oil_g: float,
    missing: Sequence[str],
    degraded: bool,
) -> tuple[str, ...]:
    reasons: list[str] = []
    carbs = dimension_values.get("carbs")
    if carbs is not None:
        reasons.append(f"每餐醣類約 {carbs:.0f} g（推估值，非店家實際份量）")
    sugar = dimension_values.get("sugar")
    if sugar is not None:
        reasons.append(f"糖負荷代理值約 {sugar:.0f} g（模型推導，非臨床添加糖標示）")
    fiber = dimension_values.get("fiber")
    if fiber is not None:
        reasons.append(f"膳食纖維約 {fiber:.1f} g（推估值）")
    cooking = dimension_values.get("cooking_method")
    if cooking:
        reasons.append(f"烹調方式推定為「{cooking}」（規則 {cooking_rule}，分類層級估計，待確認覆蓋範圍）")
    if "gi" in missing:
        reasons.append("GI 資料不足，此評分以可評估維度計算。")
    reasons.append("份量與營養為推估值，非店家實際菜單。")
    return tuple(reasons)


# --------------------------------------------------------------------------- #
# restaurant level
# --------------------------------------------------------------------------- #
def score_restaurant(
    meals: Sequence[DishScore] | Sequence[Meal],
    weights: Weights | None = None,
    restaurant_id: str | None = None,
    restaurant_name_zh: str | None = None,
) -> RestaurantScore:
    """Average the dish scores of one restaurant (rule flagged as 待確認).

    Accepts either scored dishes or raw meals.
    """
    config = weights or load_weights()
    scored: list[DishScore] = []
    for item in meals:
        scored.append(item if isinstance(item, DishScore) else score_meal(item, config))

    usable = [score for score in scored if score.composite_score is not None]
    sufficient_count = len(usable)
    insufficient_count = len(scored) - sufficient_count
    degraded_count = sum(1 for score in usable if score.degraded)
    degraded_ratio = round(degraded_count / sufficient_count, 4) if sufficient_count else 0.0

    suitable = sum(1 for score in usable if score.light == LIGHT_SUITABLE)
    caution = sum(1 for score in usable if score.light == LIGHT_CAUTION)
    eat_less = sum(1 for score in usable if score.light == LIGHT_EAT_LESS)

    if usable:
        composite = round(sum(float(score.composite_score) for score in usable) / sufficient_count, 1)
        light = light_level(composite, config)
    else:
        composite = None
        light = LIGHT_INSUFFICIENT

    light_capped = False
    # Optional rule (architecture draft 03 §2 G-5): when more than a configured
    # share of the dishes is degraded, the overall light may be capped at
    # 「留意」.  It is **off unless the configuration enables it** and the
    # threshold itself comes from the configuration file.
    restaurant_config = config.raw.get("restaurant", {})
    cap_enabled = bool(restaurant_config.get("degraded_light_cap_enabled", False))
    if cap_enabled:
        cap_ratio = float(restaurant_config["degraded_dish_ratio_threshold"])
        if degraded_ratio > cap_ratio and light == LIGHT_SUITABLE:
            light = LIGHT_CAUTION
            light_capped = True

    if composite is None:
        summary = "店內無可用菜色資料，資料不足（不得輸出 0 或 100）。"
    else:
        summary = (
            f"店內 {sufficient_count} 道模板菜色平均分 {composite:.1f}，"
            f"其中 {suitable} 道適合、{caution} 道留意、{eat_less} 道少吃"
            f"（店內平均取法待確認）。"
        )
        if light_capped:
            summary += " 多數菜色資料不完整，整體燈號上限為「留意」。"

    if restaurant_id is None and scored:
        restaurant_id = scored[0].restaurant_id
    if restaurant_name_zh is None and scored:
        restaurant_name_zh = scored[0].restaurant_name_zh

    return RestaurantScore(
        restaurant_id=restaurant_id,
        restaurant_name_zh=restaurant_name_zh,
        composite_score=composite,
        light=light,
        summary_text=summary,
        suitable_count=suitable,
        caution_count=caution,
        eat_less_count=eat_less,
        insufficient_count=insufficient_count,
        dish_count=len(scored),
        degraded=degraded_count > 0,
        degraded_ratio=degraded_ratio,
        light_capped=light_capped,
        weights_version=config.version,
        weights_source=config.source,
    )
