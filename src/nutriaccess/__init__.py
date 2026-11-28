"""NutriAccess AI — offline scoring and research engine.

The engine turns the processed NTUFOOD + TFDA datasets into the traffic-light
scores, the ranking and the PHFAI access analysis used by the Flutter app and
by the research layer.  It is **offline and deterministic**: no web framework,
no server, no paid model API, no network calls at run time.

Honest limits (must not be softened in any output):

* The weights in ``config/scoring_weights.yaml`` are **provisional**（暫用值・
  待營養師顧問核定）.  No dietitian or physician advisor is engaged at this
  point; the expert appropriateness evaluation is listed as pending after the
  first review（初審後待補）.
* GI has **no** legitimate source in this project, so it is always ``Unknown``
  and every score is a degraded score.
* The dishes are **inferred** from the restaurant genre — they are not any
  restaurant's real menu.
* Every patient used in the research layer is a **synthetic simulation**, never
  a real medical record.
"""

from __future__ import annotations

__version__ = "0.1.0"

from .clinical import HardCheck, evaluate_hard_constraints
from .data import (
    DATASET_STATS,
    Meal,
    NutritionReference,
    Patient,
    Restaurant,
    load_meals,
    load_nutrition,
    load_patients,
    load_restaurants,
)
from .recommend import Recommendation, recommend
from .scoring import (
    Dimensions,
    DishScore,
    RestaurantScore,
    light_level,
    score_meal,
    score_restaurant,
)
from .weights import ConfigError, Weights, load_weights

__all__ = [
    "__version__",
    "ConfigError",
    "DATASET_STATS",
    "Dimensions",
    "DishScore",
    "HardCheck",
    "Meal",
    "NutritionReference",
    "Patient",
    "Recommendation",
    "Restaurant",
    "RestaurantScore",
    "Weights",
    "evaluate_hard_constraints",
    "light_level",
    "load_meals",
    "load_nutrition",
    "load_patients",
    "load_restaurants",
    "load_weights",
    "recommend",
    "score_meal",
    "score_restaurant",
]
