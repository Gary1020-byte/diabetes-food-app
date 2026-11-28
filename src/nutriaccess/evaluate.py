"""Research-layer evaluation: metrics over synthetic patient × origin × window cases.

The metrics are deliberately conservative: the engine is measured on whether
it *refuses* to over-claim, not on whether it looks good.  A clinical hard
constraint violation rate above 0 in a recommendation list is a bug, not a
trade-off.

Nothing here is evidence of health benefit; it only demonstrates that the
method is mechanically reproducible.
"""

from __future__ import annotations

import math
import statistics
import time
from dataclasses import dataclass, field
from typing import Any, Iterable, Mapping, Sequence

from .accessibility import START_POINTS, StartPoint, phfai
from .clinical import evaluate_hard_constraints
from .data import Meal, Patient, Restaurant, load_meals, load_nutrition, load_patients, load_restaurants
from .recommend import _max_price_tier, recommend
from .scoring import get_nutrition_context, score_meal
from .weights import DIMENSIONS, Weights, default_weights

#: Meal windows used by the synthetic cases (V1 has no opening-hours data).
MEAL_WINDOWS: tuple[str, ...] = ("lunch", "dinner", "night")


@dataclass(frozen=True)
class EvaluationCase:
    """One synthetic evaluation case."""

    patient_id: str
    origin_id: str
    meal_window: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "patient_id": self.patient_id,
            "origin_id": self.origin_id,
            "meal_window": self.meal_window,
        }


@dataclass(frozen=True)
class EvaluationReport:
    """The metrics produced by :func:`run_evaluation`."""

    cases: int
    metrics: Mapping[str, Any]
    case_results: tuple[Mapping[str, Any], ...] = field(default=(), repr=False)
    weights_version: str = ""
    weights_source: str = ""
    weights_updated_at: str = ""
    config_path: str = ""

    def to_dict(self) -> dict[str, Any]:
        return {
            "cases": self.cases,
            "metrics": dict(self.metrics),
            "weights_version": self.weights_version,
            "weights_source": self.weights_source,
            "weights_updated_at": self.weights_updated_at,
            "config_path": self.config_path,
            "case_results": [dict(item) for item in self.case_results],
        }


def build_cases(
    count: int,
    patients: Sequence[Patient] | None = None,
    origins: Sequence[StartPoint] | None = None,
) -> list[EvaluationCase]:
    """Deterministic case grid: patient × origin × meal window."""
    patients = list(patients if patients is not None else load_patients())
    origins = list(origins if origins is not None else START_POINTS)
    if not patients or not origins:
        return []
    cases: list[EvaluationCase] = []
    index = 0
    while len(cases) < count:
        patient = patients[index % len(patients)]
        origin = origins[(index // len(patients)) % len(origins)]
        window = MEAL_WINDOWS[(index // (len(patients) * len(origins))) % len(MEAL_WINDOWS)]
        cases.append(
            EvaluationCase(
                patient_id=patient.patient_id,
                origin_id=origin.id,
                meal_window=window,
            )
        )
        index += 1
    return cases


def run_evaluation(
    cases: int | Iterable[EvaluationCase],
    patients: Sequence[Patient] | None = None,
    origins: Sequence[StartPoint] | None = None,
    restaurants: Sequence[Restaurant] | None = None,
    meals: Sequence[Meal] | None = None,
    config: Weights | None = None,
    top_k: int = 10,
) -> EvaluationReport:
    """Run the evaluation and return the metrics.

    ``cases`` is either a number (a deterministic case grid is built) or an
    iterable of :class:`EvaluationCase`.
    """
    config = config or default_weights()
    patients = list(patients if patients is not None else load_patients())
    restaurants = list(restaurants if restaurants is not None else load_restaurants())
    meals = list(meals if meals is not None else load_meals())
    origin_by_id = {point.id: point for point in (origins if origins is not None else START_POINTS)}
    patient_by_id = {patient.patient_id: patient for patient in patients}

    if isinstance(cases, int):
        case_list = build_cases(cases, patients, list(origin_by_id.values()))
    else:
        case_list = list(cases)

    context = get_nutrition_context()
    names = {row.ingredient_key: row.name_zh for row in load_nutrition()}
    meal_index = {meal.meal_id: meal for meal in meals}

    total_recommendations = 0
    clinical_violations = 0
    budget_ok = 0
    distance_ok = 0
    top_k_hit = 0
    any_hit_cases = 0
    unknown_detected = 0
    unknown_total = 0
    phfai_insufficient_reported = 0
    phfai_insufficient_expected = 0
    phfai_values: list[float] = []
    light_counts = {"適合": 0, "留意": 0, "少吃": 0, "資料不足": 0}
    composite_values: list[float] = []
    timings: list[float] = []
    consistency_scores: list[float] = []
    excluded_by_reason: dict[str, int] = {}
    case_results: list[Mapping[str, Any]] = []

    for case in case_list:
        patient = patient_by_id.get(case.patient_id)
        origin = origin_by_id.get(case.origin_id)
        if patient is None or origin is None:
            continue

        started = time.perf_counter()
        result = recommend(
            patient,
            top_k=top_k,
            origin=origin,
            restaurants=restaurants,
            meals=meals,
            config=config,
            meal_window=case.meal_window,
        )
        phfai_result = phfai(
            patient,
            origin,
            restaurants=restaurants,
            meals=meals,
            config=config,
            meal_window=case.meal_window,
        )
        elapsed_ms = (time.perf_counter() - started) * 1000.0
        timings.append(elapsed_ms)

        for key, value in result.excluded_reasons.items():
            excluded_by_reason[key] = excluded_by_reason.get(key, 0) + value

        green_hit = False
        any_hit = False
        for item in result.recommendations:
            total_recommendations += 1
            check = evaluate_hard_constraints(patient, meal_index[item.meal_id], config, names)
            if check.violated:
                clinical_violations += 1
            tier_cap = _max_price_tier(patient, config)
            if item.price_tier is None or tier_cap is None or item.price_tier <= tier_cap:
                budget_ok += 1
            if patient.max_walk_m is None or item.distance_m <= patient.max_walk_m:
                distance_ok += 1
            if item.degraded and any("GI" in reason for reason in item.reasons):
                unknown_detected += 1
            unknown_total += 1
            if item.light == "適合":
                green_hit = True
            any_hit = True
            light_counts[item.light] = light_counts.get(item.light, 0) + 1
            if item.composite_score is not None:
                composite_values.append(float(item.composite_score))
        if green_hit:
            top_k_hit += 1
        if any_hit:
            any_hit_cases += 1

        # repeatability: the same input must give the same ranking
        repeat = recommend(
            patient,
            top_k=top_k,
            origin=origin,
            restaurants=restaurants,
            meals=meals,
            config=config,
            meal_window=case.meal_window,
        )
        first_ids = [item.meal_id for item in result.recommendations]
        second_ids = [item.meal_id for item in repeat.recommendations]
        overlap = len(set(first_ids) & set(second_ids))
        union = len(set(first_ids) | set(second_ids))
        consistency_scores.append(1.0 if union == 0 else overlap / union)

        if phfai_result.status == "insufficient_data":
            phfai_insufficient_reported += 1
            phfai_insufficient_expected += 1
            if phfai_result.phfai is not None:
                # a value of 0 or 100 would be a fabrication
                phfai_insufficient_expected -= 1
        elif phfai_result.phfai is not None:
            phfai_values.append(phfai_result.phfai)

        case_results.append(
            {
                **case.to_dict(),
                "recommendations": len(result.recommendations),
                "excluded": result.excluded_count,
                "phfai": phfai_result.phfai,
                "phfai_status": phfai_result.status,
                "phfai_denominator": phfai_result.denominator,
                "phfai_numerator": phfai_result.numerator,
                "elapsed_ms": round(elapsed_ms, 3),
            }
        )

    scored = [score_meal(meal, config, context) for meal in meals]
    evaluable = sum(1 for score in scored if score.data_sufficiency != "insufficient")
    sufficient = sum(1 for score in scored if score.data_sufficiency == "sufficient")
    degraded = sum(1 for score in scored if score.degraded)
    provenance_complete = sum(
        1 for score in scored if len(score.dimension_provenance) == len(DIMENSIONS)
    )

    metrics: dict[str, Any] = {
        "cases": len(case_results),
        "clinical_violation_rate": round(clinical_violations / total_recommendations, 6)
        if total_recommendations
        else 0.0,
        "clinical_violations_count": clinical_violations,
        "recommendations_total": total_recommendations,
        "budget_compliance_rate": round(budget_ok / total_recommendations, 4)
        if total_recommendations
        else 0.0,
        "distance_compliance_rate": round(distance_ok / total_recommendations, 4)
        if total_recommendations
        else 0.0,
        "unknown_information_detection_rate": round(unknown_detected / unknown_total, 4)
        if unknown_total
        else 0.0,
        "top_k_hit_rate": round(top_k_hit / len(case_results), 4) if case_results else 0.0,
        "top_k_any_rate": round(any_hit_cases / len(case_results), 4) if case_results else 0.0,
        "repeat_consistency": round(statistics.fmean(consistency_scores), 4)
        if consistency_scores
        else 0.0,
        "repeat_consistency_min": round(min(consistency_scores), 4) if consistency_scores else 0.0,
        "response_time_ms_mean": round(statistics.fmean(timings), 3) if timings else 0.0,
        "response_time_ms_p95": round(sorted(timings)[int(len(timings) * 0.95) - 1], 3)
        if timings
        else 0.0,
        "phfai_insufficient_reported": phfai_insufficient_reported,
        "phfai_median": round(statistics.median(phfai_values), 2) if phfai_values else None,
        "phfai_min": round(min(phfai_values), 2) if phfai_values else None,
        "phfai_max": round(max(phfai_values), 2) if phfai_values else None,
        "data_coverage_rate": round(evaluable / len(meals), 4) if meals else 0.0,
        "data_sufficiency_rate": round(sufficient / len(meals), 4) if meals else 0.0,
        "degraded_dish_rate": round(degraded / len(meals), 4) if meals else 0.0,
        "dimension_provenance_rate": round(provenance_complete / len(meals), 4) if meals else 0.0,
        "light_distribution": dict(light_counts),
        "composite_min": round(min(composite_values), 1) if composite_values else None,
        "composite_max": round(max(composite_values), 1) if composite_values else None,
        "sugar_proxy_nonzero": sum(
            1 for score in scored if (score.dimensions.sugar_g or 0) > 0
        ),
        "sugar_proxy_zero_rate": round(
            sum(1 for score in scored if not (score.dimensions.sugar_g or 0)) / len(meals), 4
        )
        if meals
        else 0.0,
        "excluded_by_reason": dict(sorted(excluded_by_reason.items())),
        "top_k": top_k,
    }

    return EvaluationReport(
        cases=len(case_results),
        metrics=metrics,
        case_results=tuple(case_results),
        weights_version=config.version,
        weights_source=config.source,
        weights_updated_at=config.updated_at,
        config_path=config.path,
    )




# --------------------------------------------------------------------------- #
# light-level distribution and threshold sensitivity
# --------------------------------------------------------------------------- #
def _percentile(sorted_values: Sequence[float], fraction: float) -> float | None:
    """Linear-interpolated percentile of an already sorted sequence."""
    if not sorted_values:
        return None
    position = (len(sorted_values) - 1) * fraction
    lower = math.floor(position)
    upper = math.ceil(position)
    if lower == upper:
        return float(sorted_values[int(position)])
    weight = position - lower
    return float(sorted_values[lower] + (sorted_values[upper] - sorted_values[lower]) * weight)


def light_distribution(
    meals: Sequence[Meal],
    config: Weights | None = None,
) -> dict[str, Any]:
    """The light-level distribution of every dish at the configured thresholds.

    Besides the counts this returns a **sensitivity statement**: which
    threshold levels would produce a three-colour split over the observed
    dishes.  The thresholds in the configuration file are **never** modified
    here — this is a description for the dietitian review, not a calibration.
    """
    config = config or default_weights()
    context = get_nutrition_context()
    scores = [score_meal(meal, config, context) for meal in meals]

    counts = {"適合": 0, "留意": 0, "少吃": 0, "資料不足": 0}
    composites: list[float] = []
    for score in scores:
        counts[score.light] = counts.get(score.light, 0) + 1
        if score.composite_score is not None:
            composites.append(float(score.composite_score))
    composites.sort()

    histogram: dict[str, int] = {}
    for value in composites:
        bucket = f"{int(value // 10) * 10}-{int(value // 10) * 10 + 9}"
        histogram[bucket] = histogram.get(bucket, 0) + 1

    suitable_at = float(config.light_thresholds["suitable_at"])
    caution_at = float(config.light_thresholds["caution_at"])
    third = _percentile(composites, 1 / 3)
    two_thirds = _percentile(composites, 2 / 3)

    return {
        "dishes": len(scores),
        "thresholds": {"suitable_at": suitable_at, "caution_at": caution_at},
        "counts": counts,
        "composite": {
            "min": round(min(composites), 1) if composites else None,
            "median": round(statistics.median(composites), 1) if composites else None,
            "max": round(max(composites), 1) if composites else None,
        },
        "histogram": histogram,
        "sensitivity": {
            "note": "敏感度說明用，未套用：設定檔的門檻值未被改動。",
            "caution_at_for_thirds": round(third, 1) if third is not None else None,
            "suitable_at_for_thirds": round(two_thirds, 1) if two_thirds is not None else None,
            "explanation": (
                "若要讓三色燈號大致各占三分之一，caution_at 需下移到約 "
                f"{round(third, 1) if third is not None else '—'} 附近、suitable_at 需下移到約 "
                f"{round(two_thirds, 1) if two_thirds is not None else '—'} 附近；"
                "實際門檻必須由顧問依臨床分布核定（目前沒有顧問在案），本引擎不自行調整。"
            ),
        },
    }
