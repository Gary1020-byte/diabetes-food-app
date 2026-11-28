"""Ranking model ``S(u, m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C``.

* **H** is taken **directly** from :func:`nutriaccess.scoring.score_meal`
  (the traffic-light score).  There is no second nutrition score in this
  module.
* **P** is derived from the NTUFOOD ``price_tier`` (1-5).  The tier is *not* a
  TWD amount — the conversion table lives in the configuration file and is a
  documented provisional assumption.
* **D** uses a fixed reference radius so that a score does not change when the
  user changes the map filter.
* **F** is the preference match, **C** the data confidence (all V1 dishes are
  ``Estimated``).

Hard clinical constraints are applied **before** the ranking and can never be
offset by a high score.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Mapping, Sequence

from .accessibility import DEFAULT_START_POINT, StartPoint, distance_meters
from .clinical import HardCheck, evaluate_hard_constraints
from .data import Meal, Patient, Restaurant, load_meals, load_nutrition, load_restaurants
from .scoring import DishScore, get_nutrition_context, score_meal
from .weights import Weights, default_weights


@dataclass(frozen=True)
class Recommendation:
    """One ranked dish."""

    meal_id: str
    meal_name_zh: str
    restaurant_id: str | None
    restaurant_name_zh: str | None
    genre: str
    genre_zh: str
    distance_m: float
    price_tier: int | None
    composite_score: float | None
    light: str
    sort_score: float
    terms: Mapping[str, float]
    reasons: tuple[str, ...]
    hard_check: HardCheck
    degraded: bool
    missing_dimensions: tuple[str, ...]
    confidence: str
    coverage_tier: str
    coverage_label: str
    template_scope: str
    weights_version: str
    weights_source: str

    @property
    def reason_text(self) -> str:
        return "；".join(self.reasons)

    def to_dict(self) -> dict[str, Any]:
        return {
            "meal_id": self.meal_id,
            "meal_name_zh": self.meal_name_zh,
            "restaurant_id": self.restaurant_id,
            "restaurant_name_zh": self.restaurant_name_zh,
            "genre": self.genre,
            "genre_zh": self.genre_zh,
            "distance_m": round(self.distance_m, 1),
            "price_tier": self.price_tier,
            "composite_score": self.composite_score,
            "light": self.light,
            "sort_score": round(self.sort_score, 4),
            "terms": {key: round(value, 4) for key, value in self.terms.items()},
            "reasons": list(self.reasons),
            "hard_check": self.hard_check.to_dict(),
            "degraded": self.degraded,
            "missing_dimensions": list(self.missing_dimensions),
            "confidence": self.confidence,
            "coverage_tier": self.coverage_tier,
            "coverage_label": self.coverage_label,
            "template_scope": self.template_scope,
            "weights_version": self.weights_version,
            "weights_source": self.weights_source,
        }


@dataclass(frozen=True)
class RecommendationResult:
    """The full ranking output (recommendations + exclusion statistics).

    The object behaves like the list of recommendations
    (``for item in result`` / ``result[0]`` / ``len(result)``) and additionally
    carries the exclusion statistics and the weights metadata.
    """

    patient_id: str
    origin_id: str
    origin_name_zh: str
    recommendations: tuple[Recommendation, ...]
    candidate_count: int
    excluded_count: int
    excluded_reasons: Mapping[str, int]
    weights_version: str
    weights_source: str

    def __iter__(self):
        return iter(self.recommendations)

    def __len__(self) -> int:
        return len(self.recommendations)

    def __getitem__(self, index):
        return self.recommendations[index]

    def to_dict(self) -> dict[str, Any]:
        return {
            "patient_id": self.patient_id,
            "origin_id": self.origin_id,
            "origin_name_zh": self.origin_name_zh,
            "recommendations": [item.to_dict() for item in self.recommendations],
            "candidate_count": self.candidate_count,
            "excluded_count": self.excluded_count,
            "excluded_reasons": dict(self.excluded_reasons),
            "weights_version": self.weights_version,
            "weights_source": self.weights_source,
        }


def _ingredient_names() -> dict[str, str]:
    try:
        return {row.ingredient_key: row.name_zh for row in load_nutrition()}
    except FileNotFoundError:  # pragma: no cover - defensive
        return {}


def _max_price_tier(patient: Patient, config: Weights) -> int | None:
    if patient.budget_twd is None:
        return None
    mapping = config.sorting["budget_twd_to_max_price_tier"]
    best: int | None = None
    for budget, tier in mapping.items():
        try:
            budget_value = float(budget)
        except (TypeError, ValueError):
            continue
        if patient.budget_twd <= budget_value:
            tier_value = int(tier)
            best = tier_value if best is None else max(best, tier_value)
    if best is None and mapping:
        best = max(int(tier) for tier in mapping.values())
    return best


def _preference_score(
    meal: Meal,
    patient: Patient,
    config: Weights,
    ingredient_names: Mapping[str, str],
) -> float:
    sorting = config.sorting
    score = float(sorting["preference_default_score"])
    if patient.preferences and meal.genre in patient.preferences:
        score = float(sorting["preference_match_score"])
    if patient.disliked:
        haystack = meal.meal_name_zh + "".join(
            ingredient_names.get(key, "") for key in meal.ingredient_keys
        )
        for keyword in patient.disliked:
            if keyword and keyword in haystack:
                score -= float(sorting["dislike_penalty"])
                break
    return max(0.0, min(1.0, score))


def _build_reasons(
    patient: Patient,
    meal: Meal,
    score: DishScore,
    distance_m: float,
    price_tier: int | None,
    hard_check: HardCheck,
) -> tuple[str, ...]:
    reasons: list[str] = []

    def _add(text: str) -> None:
        cleaned = text.rstrip("。")
        if cleaned and cleaned not in reasons:
            reasons.append(cleaned)

    carb_check = next((c for c in hard_check.checks if c.code == "carb_cap"), None)
    if carb_check is None:
        _add("每餐醣類上限未設定（待確認）")
    else:
        _add(carb_check.reason)
    if patient.max_walk_m is not None:
        _add(f"步行 {distance_m:.0f} m 在 {patient.max_walk_m} m 內")
    else:
        _add(f"步行距離約 {distance_m:.0f} m（未設定步行上限，待確認）")
    if price_tier is not None:
        _add(f"價位級距 {price_tier}（NTUFOOD 級距，非金額）")
    else:
        _add("價位資料不足（上游無價位），可負擔性未納入排序")
    _add(f"營養為推估值（{meal.confidence}）")
    if score.degraded:
        _add("GI 資料不足，此評分以可評估維度計算")
    for pending in hard_check.pending_reasons:
        _add(pending)
    return tuple(reasons)


def recommend(
    patient: Patient,
    top_k: int = 10,
    origin: StartPoint | str | None = None,
    restaurants: Sequence[Restaurant] | None = None,
    meals: Sequence[Meal] | None = None,
    config: Weights | None = None,
    meal_window: str | None = None,
    weights: Weights | None = None,
) -> RecommendationResult:
    """Rank the dish templates for *patient*.

    ``origin`` defaults to :data:`nutriaccess.accessibility.DEFAULT_START_POINT`
    (公館, the densest area of the dataset).
    """
    config = config or weights or default_weights()
    if isinstance(origin, str):
        from .accessibility import find_start_point

        origin = find_start_point(origin)
    if origin is None:
        origin = DEFAULT_START_POINT
    restaurants = restaurants if restaurants is not None else load_restaurants()
    meals = meals if meals is not None else load_meals()
    context = get_nutrition_context()
    names = _ingredient_names()

    excluded: dict[str, int] = {
        "allergen": 0,
        "carb_cap": 0,
        "sodium_cap": 0,
        "price_tier": 0,
        "distance": 0,
        "meal_window": 0,
        "insufficient": 0,
    }
    excluded_dishes = 0
    max_tier = _max_price_tier(patient, config)
    reference_radius = float(config.sorting["distance_reference_m"])
    sorting_w = config.sorting["w"]
    price_table = config.sorting["price_tier_to_p"]
    confidence_table = config.sorting["confidence_to_c"]

    scored_items: list[tuple[float, Recommendation]] = []
    candidate_count = 0

    for meal in meals:
        candidate_count += 1
        reference = _reference_restaurant(meal, restaurants, origin)
        if reference is None:
            excluded["insufficient"] += 1
            excluded_dishes += 1
            continue
        restaurant, distance_m = reference

        if patient.max_walk_m is not None and distance_m > patient.max_walk_m:
            excluded["distance"] += 1
            excluded_dishes += 1
            continue
        price_tier = meal.price_tier if meal.price_tier is not None else restaurant.price_tier
        if max_tier is not None and price_tier is not None and price_tier > max_tier:
            excluded["price_tier"] += 1
            excluded_dishes += 1
            continue
        if meal_window and patient.meal_windows and meal_window not in patient.meal_windows:
            excluded["meal_window"] += 1
            excluded_dishes += 1
            continue

        hard_check = evaluate_hard_constraints(patient, meal, config, names)
        if hard_check.violated:
            for item in hard_check.checks:
                if item.violated:
                    excluded[item.code] = excluded.get(item.code, 0) + 1
            excluded_dishes += 1
            continue

        score = score_meal(meal, config, context)
        if score.composite_score is None:
            excluded["insufficient"] += 1
            excluded_dishes += 1
            continue

        terms: dict[str, float] = {}
        health = score.light_score
        if health is not None:
            terms["H"] = float(health)
        price_value = price_table.get(str(price_tier)) if price_tier is not None else None
        if price_value is not None:
            terms["P"] = float(price_value)
        terms["D"] = max(0.0, min(1.0, 1.0 - distance_m / reference_radius)) if reference_radius else 0.0
        terms["F"] = _preference_score(meal, patient, config, names)
        confidence_value = confidence_table.get(score.confidence)
        if confidence_value is not None:
            terms["C"] = float(confidence_value)

        available = {name for name, value in terms.items() if value is not None and name in sorting_w}
        weight_total = sum(float(sorting_w[name]) for name in available)
        if weight_total <= 0:
            excluded["insufficient"] += 1
            excluded_dishes += 1
            continue
        sort_score = sum(
            float(sorting_w[name]) * float(terms[name]) for name in available
        ) / weight_total

        template_scope = "restaurant" if meal.restaurant_id else "genre_only"
        recommendation = Recommendation(
            meal_id=meal.meal_id,
            meal_name_zh=meal.meal_name_zh,
            restaurant_id=restaurant.restaurant_id,
            restaurant_name_zh=restaurant.name_zh,
            genre=meal.genre,
            genre_zh=meal.genre_zh,
            distance_m=distance_m,
            price_tier=price_tier,
            composite_score=score.composite_score,
            light=score.light,
            sort_score=sort_score,
            terms=terms,
            reasons=_build_reasons(patient, meal, score, distance_m, price_tier, hard_check),
            hard_check=hard_check,
            degraded=score.degraded,
            missing_dimensions=score.missing_dimensions,
            confidence=score.confidence,
            coverage_tier=score.coverage_tier,
            coverage_label=score.coverage_label,
            template_scope=template_scope,
            weights_version=config.version,
            weights_source=config.source,
        )
        scored_items.append((sort_score, recommendation))

    scored_items.sort(key=lambda item: (-item[0], item[1].distance_m, item[1].meal_id))
    top = tuple(item[1] for item in scored_items[: max(0, top_k)])

    return RecommendationResult(
        patient_id=patient.patient_id,
        origin_id=origin.id,
        origin_name_zh=origin.name_zh,
        recommendations=top,
        candidate_count=candidate_count,
        excluded_count=excluded_dishes,
        excluded_reasons=excluded,
        weights_version=config.version,
        weights_source=config.source,
    )


def _reference_restaurant(
    meal: Meal,
    restaurants: Sequence[Restaurant],
    origin: StartPoint,
) -> tuple[Restaurant, float] | None:
    """The restaurant used for the distance reference of a dish.

    Linked dishes use their own restaurant.  Genre-level templates use the
    nearest restaurant of the same genre — they are **not** that restaurant's
    menu, which is stated in the template scope of every result.
    """
    if meal.restaurant_id:
        for restaurant in restaurants:
            if restaurant.restaurant_id == meal.restaurant_id:
                return restaurant, distance_meters(
                    origin.lat, origin.lng, restaurant.lat, restaurant.lng
                )
    best: tuple[Restaurant, float] | None = None
    for restaurant in restaurants:
        if restaurant.genre != meal.genre:
            continue
        distance = distance_meters(origin.lat, origin.lng, restaurant.lat, restaurant.lng)
        if best is None or distance < best[1]:
            best = (restaurant, distance)
    return best


def explain(recommendation: Recommendation) -> str:
    """The user-facing explanation of a recommendation."""
    return recommendation.reason_text
