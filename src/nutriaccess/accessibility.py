"""Geographic access analysis: START_POINTS, PHFAI and the five access gaps.

``START_POINTS`` are **derived from the 176 NTUFOOD restaurants**: each point
is the arithmetic mean of the coordinates of one area, so every start point
can be recomputed from the dataset and no external landmark is invented.

PHFAI (Potential Healthy Food Access Index) is defined as::

    PHFAI(u, x) = 100 × |A(u, x)| / |M(x)|

* ``|M(x)|`` – the dish records collected inside the origin's life circle
  (linked dishes of nearby restaurants + genre-level templates of the genres
  that are present there).  It is **not** the number of restaurants.
* ``|A(u, x)|`` – the dishes that satisfy the clinical hard constraints *and*
  the living conditions (budget tier, walking distance, meal window).

When the data is insufficient the result is 「資料不足」 — never 0 and never
100.
"""

from __future__ import annotations

import math
import statistics
from dataclasses import dataclass
from typing import Any, Mapping, Sequence

from .clinical import evaluate_hard_constraints
from .data import Meal, Patient, Restaurant, load_meals, load_nutrition, load_restaurants
from .scoring import get_nutrition_context, score_meal
from .weights import Weights, default_weights

#: Mean earth radius (metres) used by the haversine formula.
EARTH_RADIUS_M = 6371008.8

INSUFFICIENT_NOTE = "資料不足"


@dataclass(frozen=True)
class StartPoint:
    """A start point (臺大周邊生活圈).

    The coordinates are **derived from the NTUFOOD restaurant coordinates**
    (area centroid, duplicates removed) — they are not official landmarks and
    only carry life-circle level precision.
    """

    id: str
    name: str
    lat: float
    lng: float
    n_restaurants: int
    derivation_note: str

    # aliases for the field names used by the architecture contract
    @property
    def name_zh(self) -> str:
        return self.name

    @property
    def derivation(self) -> str:
        return self.derivation_note


#: Start points derived from the NTUFOOD area centroids (recomputable from the dataset).
START_POINTS: tuple[StartPoint, ...] = (
    StartPoint(
        "gongguan",
        "公館",
        25.014915,
        121.533682,
        75,
        "由 NTUFOOD 176 筆餐廳座標按「公館」區域取重心推導（先去重，75 筆），"
        "非官方地標座標，精度只到生活圈層級；最遠餐廳距重心約 1468 m。",
    ),
    StartPoint(
        "heping118",
        "118 巷",
        25.023124,
        121.542727,
        55,
        "由 NTUFOOD 176 筆餐廳座標按「118 巷」區域取重心推導（先去重，55 筆），"
        "非官方地標座標，精度只到生活圈層級；最遠餐廳距重心約 394 m。",
    ),
    StartPoint(
        "xinsheng",
        "新生南路",
        25.019185,
        121.53288,
        24,
        "由 NTUFOOD 176 筆餐廳座標按「新生南路」區域取重心推導（先去重，24 筆），"
        "非官方地標座標，精度只到生活圈層級；最遠餐廳距重心約 636 m。",
    ),
    StartPoint(
        "campus",
        "臺大校內",
        25.016762,
        121.540602,
        15,
        "由 NTUFOOD 176 筆餐廳座標按「校內」區域取重心推導（先去重，15 筆），"
        "非官方地標座標，精度只到生活圈層級；最遠餐廳距重心約 770 m。",
    ),
    StartPoint(
        "shida",
        "師大",
        25.023261,
        121.530279,
        3,
        "由 NTUFOOD 176 筆餐廳座標按「師大」區域取重心推導（先去重，3 筆），"
        "非官方地標座標，精度只到生活圈層級；最遠餐廳距重心約 299 m。n=3 代表性有限。",
    ),
    StartPoint(
        "liuzhangli",
        "六張犁",
        25.021947,
        121.553706,
        2,
        "由 NTUFOOD 176 筆餐廳座標按「六張犁」區域取重心推導（先去重，2 筆），"
        "非官方地標座標，精度只到生活圈層級；最遠餐廳距重心約 131 m。n=2 代表性有限。",
    ),
    StartPoint(
        "ntust",
        "台科大",
        25.01203,
        121.540868,
        1,
        "由 NTUFOOD 176 筆餐廳座標按「台科大」區域取重心推導（先去重，1 筆），"
        "非官方地標座標，精度只到生活圈層級；n=1 僅代表該區有資料，不代表生活圈重心。",
    ),
    StartPoint(
        "ntumed",
        "醫學院",
        25.04401,
        121.526204,
        1,
        "由 NTUFOOD 176 筆餐廳座標按「醫學院」區域取重心推導（先去重，1 筆），"
        "非官方地標座標，精度只到生活圈層級；n=1 僅代表該區有資料，不代表生活圈重心。",
    ),
)

DEFAULT_START_POINT = START_POINTS[0]


#: Alternative names accepted on the command line (the NTUFOOD area names).
START_POINT_ALIASES: Mapping[str, str] = {
    "校內": "campus",
    "臺大": "campus",
    "台大": "campus",
    "gongguan": "gongguan",
}


def find_start_point(name: str) -> StartPoint:
    """Look a start point up by id, Chinese name or area alias."""
    key = (name or "").strip()
    for point in START_POINTS:
        if key in (point.id, point.name):
            return point
    alias = START_POINT_ALIASES.get(key) or START_POINT_ALIASES.get(key.lower())
    if alias:
        for point in START_POINTS:
            if point.id == alias:
                return point
    raise ValueError(
        f"unknown origin {name!r}; available: "
        + ", ".join(f"{point.id}({point.name})" for point in START_POINTS)
    )


def distance_meters(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Haversine distance in metres."""
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    d_phi = phi2 - phi1
    d_lambda = math.radians(lng2 - lng1)
    a = math.sin(d_phi / 2) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(d_lambda / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(a))


# --------------------------------------------------------------------------- #
# PHFAI
# --------------------------------------------------------------------------- #
@dataclass(frozen=True)
class AccessGap:
    """One of the five access gaps (Price / Distance / Choice / Time / Information)."""

    code: str
    label_zh: str
    value: float | None
    unit: str
    computable: bool
    note: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "code": self.code,
            "label_zh": self.label_zh,
            "value": self.value,
            "unit": self.unit,
            "computable": self.computable,
            "note": self.note,
        }


@dataclass(frozen=True)
class PhfaiResult:
    """The PHFAI of one patient at one origin."""

    patient_id: str
    origin_id: str
    origin_name_zh: str
    status: str  # 'ok' | 'insufficient_data'
    numerator: int
    denominator: int
    phfai: float | None
    coverage: float | None
    low_coverage: bool
    coverage_by_dimension: Mapping[str, float | None]
    gaps: tuple[AccessGap, ...]
    excluded_by_reason: Mapping[str, int | None]
    status_note: str
    weights_version: str
    weights_source: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "patient_id": self.patient_id,
            "origin_id": self.origin_id,
            "origin_name_zh": self.origin_name_zh,
            "status": self.status,
            "numerator": self.numerator,
            "denominator": self.denominator,
            "phfai": self.phfai,
            "coverage": self.coverage,
            "low_coverage": self.low_coverage,
            "coverage_by_dimension": dict(self.coverage_by_dimension),
            "gaps": [gap.to_dict() for gap in self.gaps],
            "excluded_by_reason": dict(self.excluded_by_reason),
            "status_note": self.status_note,
            "weights_version": self.weights_version,
            "weights_source": self.weights_source,
        }


@dataclass(frozen=True)
class CircleCandidate:
    """A dish inside an origin's life circle."""

    meal: Meal
    distance_m: float
    price_tier: int | None
    template_scope: str  # 'restaurant' | 'genre_only'
    reference_restaurant_id: str | None
    reference_restaurant_name_zh: str | None


def circle_candidates(
    origin: StartPoint,
    restaurants: Sequence[Restaurant],
    meals: Sequence[Meal],
    radius_m: float,
) -> list[CircleCandidate]:
    """The dish records inside the origin's life circle (``|M(x)|``)."""
    within: list[tuple[Restaurant, float]] = []
    for restaurant in restaurants:
        distance = distance_meters(origin.lat, origin.lng, restaurant.lat, restaurant.lng)
        if distance <= radius_m:
            within.append((restaurant, distance))
    by_id = {restaurant.restaurant_id: (restaurant, distance) for restaurant, distance in within}
    nearest_by_genre: dict[str, tuple[Restaurant, float]] = {}
    for restaurant, distance in within:
        current = nearest_by_genre.get(restaurant.genre)
        if current is None or distance < current[1]:
            nearest_by_genre[restaurant.genre] = (restaurant, distance)

    candidates: list[CircleCandidate] = []
    for meal in meals:
        if meal.restaurant_id:
            hit = by_id.get(meal.restaurant_id)
            if hit is None:
                continue
            restaurant, distance = hit
            candidates.append(
                CircleCandidate(
                    meal=meal,
                    distance_m=distance,
                    price_tier=meal.price_tier if meal.price_tier is not None else restaurant.price_tier,
                    template_scope="restaurant",
                    reference_restaurant_id=restaurant.restaurant_id,
                    reference_restaurant_name_zh=restaurant.name_zh,
                )
            )
            continue
        hit = nearest_by_genre.get(meal.genre)
        if hit is None:
            continue
        restaurant, distance = hit
        candidates.append(
            CircleCandidate(
                meal=meal,
                distance_m=distance,
                price_tier=meal.price_tier if meal.price_tier is not None else restaurant.price_tier,
                template_scope="genre_only",
                reference_restaurant_id=restaurant.restaurant_id,
                reference_restaurant_name_zh=restaurant.name_zh,
            )
        )
    candidates.sort(key=lambda item: (item.distance_m, item.meal.meal_id))
    return candidates


def _max_price_tier(patient: Patient, config: Weights) -> int | None:
    """The highest price tier the patient's budget allows (provisional mapping)."""
    if patient.budget_twd is None:
        return None
    mapping = config.sorting["budget_twd_to_max_price_tier"]
    for budget, tier in mapping.items():
        try:
            budget_value = float(budget)
        except (TypeError, ValueError):
            continue
        if patient.budget_twd <= budget_value:
            return int(tier)
    return max(int(tier) for tier in mapping.values()) if mapping else None


def _evaluate_candidates(
    patient: Patient,
    candidates: Sequence[CircleCandidate],
    config: Weights,
    ingredient_names: Mapping[str, str],
    meal_window: str | None = None,
) -> tuple[list[CircleCandidate], dict[str, int | None], int]:
    """Split the circle's dishes into the accessible set and the excluded ones."""
    max_tier = _max_price_tier(patient, config)
    max_walk = patient.max_walk_m
    kept: list[CircleCandidate] = []
    excluded_dishes = 0
    excluded: dict[str, int | None] = {
        "allergen": 0,
        "carb_cap": 0,
        "sodium_cap": 0,
        "price_tier": 0,
        "distance": 0,
        "meal_window": 0,
    }

    for candidate in candidates:
        check = evaluate_hard_constraints(patient, candidate.meal, config, ingredient_names)
        if check.violated:
            for item in check.checks:
                if item.violated:
                    excluded[item.code] = (excluded.get(item.code) or 0) + 1
            excluded_dishes += 1
            continue
        if max_tier is not None and candidate.price_tier is not None and candidate.price_tier > max_tier:
            excluded["price_tier"] = (excluded["price_tier"] or 0) + 1
            excluded_dishes += 1
            continue
        if max_walk is not None and candidate.distance_m > max_walk:
            excluded["distance"] = (excluded["distance"] or 0) + 1
            excluded_dishes += 1
            continue
        if meal_window and patient.meal_windows and meal_window not in patient.meal_windows:
            excluded["meal_window"] = (excluded["meal_window"] or 0) + 1
            excluded_dishes += 1
            continue
        kept.append(candidate)
    return kept, excluded, excluded_dishes


def _ingredient_name_map() -> dict[str, str]:
    try:
        return {row.ingredient_key: row.name_zh for row in load_nutrition()}
    except FileNotFoundError:  # pragma: no cover - defensive
        return {}


def gaps(
    patient: Patient,
    origin: StartPoint,
    restaurants: Sequence[Restaurant] | None = None,
    meals: Sequence[Meal] | None = None,
    config: Weights | None = None,
    meal_window: str | None = None,
) -> tuple[AccessGap, ...]:
    """The five access gaps for one patient at one origin."""
    config = config or default_weights()
    restaurants = restaurants if restaurants is not None else load_restaurants()
    meals = meals if meals is not None else load_meals()
    radius = float(config.phfai["radius_m"])
    candidates = circle_candidates(origin, restaurants, meals, radius)
    names = _ingredient_name_map()
    accessible, excluded, _excluded_dishes = _evaluate_candidates(
        patient, candidates, config, names, meal_window
    )

    # --- price gap ------------------------------------------------------- #
    if accessible and candidates:
        price_gap = round(
            statistics.median([float(c.price_tier) for c in accessible if c.price_tier is not None])
            - statistics.median([float(c.price_tier) for c in candidates if c.price_tier is not None]),
            2,
        ) if any(c.price_tier is not None for c in accessible) and any(
            c.price_tier is not None for c in candidates
        ) else None
    else:
        price_gap = None
    price_note = (
        "適切餐點與全部餐點的價位級距中位數差；以價位級距計（NTUFOOD price 為級距、非 TWD 金額）。"
        if price_gap is not None
        else INSUFFICIENT_NOTE + "：樣本不足，無法計算價位缺口。"
    )

    # --- distance gap ---------------------------------------------------- #
    if accessible and candidates:
        distance_gap = round(
            statistics.mean([c.distance_m for c in accessible])
            - statistics.mean([c.distance_m for c in candidates]),
            1,
        )
        nearest_any = min(c.distance_m for c in candidates)
        nearest_ok = min(c.distance_m for c in accessible)
        distance_note = (
            f"適切餐點平均距離 − 全部餐點平均距離；"
            f"最近適切餐點 {nearest_ok:.0f} m − 最近任何餐點 {nearest_any:.0f} m = "
            f"{nearest_ok - nearest_any:.0f} m。"
        )
    else:
        distance_gap = None
        distance_note = INSUFFICIENT_NOTE + "：樣本不足，無法計算距離缺口。"

    # --- choice gap ------------------------------------------------------ #
    denominator = len(candidates)
    numerator = len(accessible)
    if denominator:
        phfai_value = 100.0 * numerator / denominator
        choice_gap = round(100.0 - phfai_value, 2)
        choice_note = (
            f"100 − PHFAI = {choice_gap:.2f}%；"
            f"臨床／生活條件剔除：{json_like_counts(excluded)}（同一菜色可能同時命中多項）。"
        )
    else:
        choice_gap = None
        choice_note = INSUFFICIENT_NOTE + "：生活圈內無餐點資料，無法計算選擇缺口。"

    # --- time gap: no opening-hours data in V1 --------------------------- #
    time_gap = None
    time_note = (
        INSUFFICIENT_NOTE
        + "：NTUFOOD 沒有營業時間欄位，無法計算供應時間落差（coverage time = 0.0）。"
    )

    # --- information gap ------------------------------------------------- #
    context = get_nutrition_context()
    sufficient = 0
    for candidate in candidates:
        score = score_meal(candidate.meal, config, context)
        if not score.degraded and score.data_sufficiency == "sufficient":
            sufficient += 1
    information_gap = round(1.0 - sufficient / denominator, 4) if denominator else None
    information_note = (
        f"1 − 可完整評估餐點比例；V1 因 GI 資料缺失，所有餐點皆為降級評分，"
        f"故此缺口為 {information_gap:.2%}。"
        if information_gap is not None
        else INSUFFICIENT_NOTE + "：生活圈內無餐點資料。"
    )

    return (
        AccessGap(
            code="price",
            label_zh="Price Gap",
            value=price_gap,
            unit="TWD(tier)",
            computable=price_gap is not None,
            note=price_note,
        ),
        AccessGap(
            code="distance",
            label_zh="Distance Gap",
            value=distance_gap,
            unit="m",
            computable=distance_gap is not None,
            note=distance_note,
        ),
        AccessGap(
            code="choice",
            label_zh="Choice Gap",
            value=choice_gap,
            unit="%",
            computable=choice_gap is not None,
            note=choice_note,
        ),
        AccessGap(
            code="time",
            label_zh="Time Gap",
            value=time_gap,
            unit="ratio",
            computable=False,
            note=time_note,
        ),
        AccessGap(
            code="information",
            label_zh="Information Gap",
            value=information_gap,
            unit="ratio",
            computable=information_gap is not None,
            note=information_note,
        ),
    )


def json_like_counts(counts: Mapping[str, int | None]) -> str:
    parts = [f"{key}={value}" for key, value in counts.items() if value]
    return ", ".join(parts) if parts else "無"


def phfai(
    patient: Patient,
    origin: StartPoint | str,
    restaurants: Sequence[Restaurant] | None = None,
    meals: Sequence[Meal] | None = None,
    config: Weights | None = None,
    meal_window: str | None = None,
) -> PhfaiResult:
    """Compute PHFAI(u, x) plus the coverage and the five access gaps."""
    config = config or default_weights()
    if isinstance(origin, str):
        origin = find_start_point(origin)
    restaurants = restaurants if restaurants is not None else load_restaurants()
    meals = meals if meals is not None else load_meals()
    radius = float(config.phfai["radius_m"])
    min_denominator = int(config.phfai["min_denominator"])
    min_coverage = float(config.phfai["min_coverage"])

    candidates = circle_candidates(origin, restaurants, meals, radius)
    names = _ingredient_name_map()
    accessible, excluded, excluded_dishes = _evaluate_candidates(
        patient, candidates, config, names, meal_window
    )

    denominator = len(candidates)
    numerator = len(accessible)
    gap_list = gaps(patient, origin, restaurants, meals, config, meal_window)

    # coverage per dimension ------------------------------------------------ #
    context = get_nutrition_context()
    scored = [score_meal(candidate.meal, config, context) for candidate in candidates]
    with_price = sum(1 for candidate in candidates if candidate.price_tier is not None)
    coverage_by_dimension = {
        "carbs": 1.0 if scored and all(s.dimension_scores.get("carbs") is not None for s in scored) else (0.0 if not scored else None),
        "sugar": 1.0 if scored and all(s.dimension_scores.get("sugar") is not None for s in scored) else (0.0 if not scored else None),
        "fiber": 1.0 if scored and all(s.dimension_scores.get("fiber") is not None for s in scored) else (0.0 if not scored else None),
        "gi": 0.0,
        "cooking": 1.0 if scored and all(s.dimension_scores.get("cooking_method") is not None for s in scored) else (0.0 if not scored else None),
        "price": round(with_price / denominator, 4) if denominator else 0.0,
        "distance": 1.0 if denominator else 0.0,
        "time": 0.0,
    }
    evaluable = sum(1 for score in scored if score.data_sufficiency != "insufficient")
    coverage = round(evaluable / denominator, 4) if denominator else 0.0

    if denominator == 0:
        status = "insufficient_data"
        phfai_value = None
        note = INSUFFICIENT_NOTE + f"：{origin.name_zh} 生活圈內（半徑 {radius:.0f} m）沒有已收錄餐點。"
    elif denominator < min_denominator:
        status = "insufficient_data"
        phfai_value = None
        note = (
            INSUFFICIENT_NOTE
            + f"：生活圈內餐點樣本過少（|M|={denominator} < {min_denominator}），PHFAI 會劇烈跳動，不輸出數值。"
        )
    else:
        status = "ok"
        phfai_value = round(100.0 * numerator / denominator, 2)
        note = (
            f"PHFAI = 100 × |A| / |M| = 100 × {numerator} / {denominator} = {phfai_value:.2f}。"
        )

    low_coverage = coverage < min_coverage
    if low_coverage and status == "ok":
        note += f" 資料覆蓋率 {coverage:.0%} 低於門檻 {min_coverage:.0%}，不得單獨作為主要證據。"

    return PhfaiResult(
        patient_id=patient.patient_id,
        origin_id=origin.id,
        origin_name_zh=origin.name,
        status=status,
        numerator=numerator,
        denominator=denominator,
        phfai=phfai_value,
        coverage=coverage,
        low_coverage=low_coverage,
        coverage_by_dimension=coverage_by_dimension,
        gaps=gap_list,
        excluded_by_reason=dict(excluded, excluded_dishes=excluded_dishes),
        status_note=note,
        weights_version=config.version,
        weights_source=config.source,
    )
