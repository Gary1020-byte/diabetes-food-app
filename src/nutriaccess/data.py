"""Data access for the NutriAccess AI engine.

Everything the engine reads comes from ``data/processed/*.csv`` which is
produced by the data pipeline (``scripts/fetch_sources.py`` +
``scripts/build_processed.py``).  Those files are **not** version controlled:
they are rebuilt from public sources and must not be redistributed.

Only the NTUFOOD restaurant list (176 records, used with the author's written
permission) and the Taiwan Food and Drug Administration nutrition dataset are
used.  V1 contains **no photo-recognition or vision-model data** (the visual
model is planned for V2), no photos and no image processing.
"""

from __future__ import annotations

import csv
import statistics
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable, Mapping, Sequence

from .weights import (
    CONFIDENCE_ESTIMATED,
    CONFIDENCE_MEASURED,
    SOURCE_TFDA,
    SOURCE_TYPE_INFERRED,
    load_weights,
)

REPO_ROOT = Path(__file__).resolve().parents[2]
DATA_DIR = REPO_ROOT / "data"
PROCESSED_DIR = DATA_DIR / "processed"
SCRIPTS_DIR = REPO_ROOT / "scripts"

RESTAURANTS_CSV = PROCESSED_DIR / "restaurants.csv"
MEALS_CSV = PROCESSED_DIR / "meals.csv"
NUTRITION_CSV = PROCESSED_DIR / "nutrition_reference.csv"
GENRE_MAP_CSV = PROCESSED_DIR / "genre_map.csv"
PATIENTS_CSV = PROCESSED_DIR / "simulated_patients.csv"


class DataMissingError(FileNotFoundError):
    """Raised when a processed dataset is not present on disk."""


def _require(path: Path, hint: str) -> Path:
    if not path.exists():
        raise DataMissingError(
            f"required dataset missing: {path}\n       {hint}"
        )
    return path


def _to_float(value: str | None) -> float | None:
    if value is None:
        return None
    text = value.strip()
    if text == "":
        return None
    return float(text)


def _to_int(value: str | None) -> int | None:
    number = _to_float(value)
    return None if number is None else int(number)


def _to_bool(value: str | None) -> bool:
    return (value or "").strip() == "1"


def _split(value: str | None) -> tuple[str, ...]:
    if not value:
        return ()
    return tuple(part.strip() for part in value.split("|") if part.strip())


# --------------------------------------------------------------------------- #
# models
# --------------------------------------------------------------------------- #
@dataclass(frozen=True)
class Restaurant:
    restaurant_id: str
    name_zh: str
    area: str
    genre: str
    genre_zh: str
    price_tier: int | None
    one_person: bool
    dating: bool
    gathering: bool
    fast_serve: bool
    slow_eat: bool
    lat: float
    lng: float
    source: str
    source_url: str
    source_fetched_at: str

    @property
    def has_price(self) -> bool:
        return self.price_tier is not None


@dataclass(frozen=True)
class Meal:
    """A representative dish inferred from a restaurant's genre.

    This is **not** a restaurant's real menu; every row carries the pipeline's
    provenance note saying so.
    """

    meal_id: str
    restaurant_id: str | None
    restaurant_name_zh: str | None
    genre: str
    genre_zh: str
    meal_name_zh: str
    staple_g: float
    protein_g: float
    veg_g: float
    sauce_g: float
    ingredient_keys: tuple[str, ...]
    est_kcal: float
    est_carbs_g: float
    est_protein_g: float
    est_fat_g: float
    est_fiber_g: float
    est_sodium_mg: float
    price_tier: int | None
    confidence: str
    nutrition_basis: str
    provenance_note: str
    source: str

    @property
    def template_source(self) -> str:
        """The dish template itself is inferred from the restaurant genre."""
        return SOURCE_TYPE_INFERRED

    @property
    def template_confidence(self) -> str:
        return CONFIDENCE_ESTIMATED


@dataclass(frozen=True)
class NutritionReference:
    ingredient_key: str
    name_zh: str
    category: str
    per100g_kcal: float
    per100g_carbs_g: float
    per100g_protein_g: float
    per100g_fat_g: float
    per100g_fiber_g: float
    per100g_sodium_mg: float
    fda_sample_name: str
    source: str
    source_url: str
    fetched_at: str

    #: 'TFDA' | 'USDA' | 'type-inferred' | 'model-derived'
    value_source: str = SOURCE_TFDA
    #: 'Measured' | 'Estimated' | 'Unknown'
    value_confidence: str = CONFIDENCE_MEASURED
    #: True when the FDA sample only approximates the ingredient.
    approximate: bool = False


@dataclass(frozen=True)
class Patient:
    """A **synthetic** simulated patient (never a real medical record)."""

    patient_id: str
    group: str
    age_band: str
    hba1c: float | None
    carbs_limit_g_per_meal: float | None
    sodium_limit_mg: float | None
    budget_twd: int | None
    max_walk_m: int | None
    meal_windows: tuple[str, ...]
    allergies: tuple[str, ...]
    disliked: tuple[str, ...]
    preferences: tuple[str, ...]
    notes: str


# --------------------------------------------------------------------------- #
# loaders
# --------------------------------------------------------------------------- #
def load_restaurants(path: str | Path | None = None) -> list[Restaurant]:
    """Load the 176 NTUFOOD restaurants."""
    csv_path = Path(path) if path is not None else RESTAURANTS_CSV
    _require(csv_path, "Run: python scripts/fetch_sources.py && python scripts/build_processed.py")
    rows: list[Restaurant] = []
    with csv_path.open("r", encoding="utf-8-sig", newline="") as handle:
        for row in csv.DictReader(handle):
            rows.append(
                Restaurant(
                    restaurant_id=row["restaurant_id"],
                    name_zh=row["name_zh"],
                    area=row["area"],
                    genre=row["genre"],
                    genre_zh=row["genre_zh"],
                    price_tier=_to_int(row.get("price_tier")),
                    one_person=_to_bool(row.get("one_person")),
                    dating=_to_bool(row.get("dating")),
                    gathering=_to_bool(row.get("gathering")),
                    fast_serve=_to_bool(row.get("fast_serve")),
                    slow_eat=_to_bool(row.get("slow_eat")),
                    lat=float(row["lat"]),
                    lng=float(row["lng"]),
                    source=row.get("source", ""),
                    source_url=row.get("source_url", ""),
                    source_fetched_at=row.get("source_fetched_at", ""),
                )
            )
    return rows


def load_meals(path: str | Path | None = None) -> list[Meal]:
    """Load the 93 genre-inferred dish templates."""
    csv_path = Path(path) if path is not None else MEALS_CSV
    _require(csv_path, "Run: python scripts/fetch_sources.py && python scripts/build_processed.py")
    rows: list[Meal] = []
    with csv_path.open("r", encoding="utf-8-sig", newline="") as handle:
        for row in csv.DictReader(handle):
            restaurant_id = (row.get("restaurant_id") or "").strip() or None
            restaurant_name = (row.get("restaurant_name_zh") or "").strip() or None
            rows.append(
                Meal(
                    meal_id=row["meal_id"],
                    restaurant_id=restaurant_id,
                    restaurant_name_zh=restaurant_name,
                    genre=row["genre"],
                    genre_zh=row["genre_zh"],
                    meal_name_zh=row["meal_name_zh"],
                    staple_g=float(row["staple_g"]),
                    protein_g=float(row["protein_g"]),
                    veg_g=float(row["veg_g"]),
                    sauce_g=float(row["sauce_g"]),
                    ingredient_keys=_split(row.get("ingredient_keys")),
                    est_kcal=float(row["est_kcal"]),
                    est_carbs_g=float(row["est_carbs_g"]),
                    est_protein_g=float(row["est_protein_g"]),
                    est_fat_g=float(row["est_fat_g"]),
                    est_fiber_g=float(row["est_fiber_g"]),
                    est_sodium_mg=float(row["est_sodium_mg"]),
                    price_tier=_to_int(row.get("price_tier")),
                    confidence=row.get("confidence", CONFIDENCE_ESTIMATED),
                    nutrition_basis=row.get("nutrition_basis", ""),
                    provenance_note=row.get("provenance_note", ""),
                    source=row.get("source", ""),
                )
            )
    return rows


def load_nutrition(path: str | Path | None = None) -> list[NutritionReference]:
    """Load the per-100 g nutrition reference (87 TFDA rows).

    A row whose ``name_zh`` carries a ``(...)`` note is only an *approximate*
    TFDA sample and is therefore flagged ``Estimated`` instead of ``Measured``.
    """
    csv_path = Path(path) if path is not None else NUTRITION_CSV
    _require(csv_path, "Run: python scripts/fetch_sources.py && python scripts/build_processed.py")
    rows: list[NutritionReference] = []
    with csv_path.open("r", encoding="utf-8-sig", newline="") as handle:
        for row in csv.DictReader(handle):
            name_zh = row.get("name_zh", "")
            approximate = "(" in name_zh and ")" in name_zh
            rows.append(
                NutritionReference(
                    ingredient_key=row["ingredient_key"],
                    name_zh=name_zh,
                    category=row.get("category", ""),
                    per100g_kcal=float(row["per100g_kcal"]),
                    per100g_carbs_g=float(row["per100g_carbs_g"]),
                    per100g_protein_g=float(row["per100g_protein_g"]),
                    per100g_fat_g=float(row["per100g_fat_g"]),
                    per100g_fiber_g=float(row["per100g_fiber_g"]),
                    per100g_sodium_mg=float(row["per100g_sodium_mg"]),
                    fda_sample_name=row.get("fda_sample_name", ""),
                    source=row.get("source", ""),
                    source_url=row.get("source_url", ""),
                    fetched_at=row.get("fetched_at", ""),
                    value_source=SOURCE_TFDA,
                    value_confidence=CONFIDENCE_ESTIMATED if approximate else CONFIDENCE_MEASURED,
                    approximate=approximate,
                )
            )
    return rows


def load_patients(path: str | Path | None = None) -> list[Patient]:
    """Load the synthetic simulated patients.

    These are **generated** by ``scripts/build_patients.py`` and contain no real
    medical record.
    """
    csv_path = Path(path) if path is not None else PATIENTS_CSV
    _require(csv_path, "Run: python scripts/build_patients.py")
    rows: list[Patient] = []
    with csv_path.open("r", encoding="utf-8-sig", newline="") as handle:
        for row in csv.DictReader(handle):
            rows.append(
                Patient(
                    patient_id=row["patient_id"],
                    group=row.get("group", ""),
                    age_band=row.get("age_band", ""),
                    hba1c=_to_float(row.get("hba1c")),
                    carbs_limit_g_per_meal=_to_float(row.get("carbs_limit_g_per_meal")),
                    sodium_limit_mg=_to_float(row.get("sodium_limit_mg")),
                    budget_twd=_to_int(row.get("budget_twd")),
                    max_walk_m=_to_int(row.get("max_walk_m")),
                    meal_windows=_split(row.get("meal_windows")),
                    allergies=_split(row.get("allergies")),
                    disliked=_split(row.get("disliked")),
                    preferences=_split(row.get("preferences")),
                    notes=row.get("notes", ""),
                )
            )
    return rows


def load_genre_map(path: str | Path | None = None) -> dict[str, str]:
    """genre -> genre_zh dictionary."""
    csv_path = Path(path) if path is not None else GENRE_MAP_CSV
    if not csv_path.exists():
        return {}
    with csv_path.open("r", encoding="utf-8-sig", newline="") as handle:
        return {row["genre"]: row["genre_zh"] for row in csv.DictReader(handle)}


# --------------------------------------------------------------------------- #
# per-ingredient portions (source of truth: scripts/build_processed.py)
# --------------------------------------------------------------------------- #
def load_meal_ingredients(
    meals: Sequence[Meal] | None = None,
) -> dict[str, tuple[tuple[str, float], ...]]:
    """Per-ingredient grams for every dish.

    ``meals.csv`` publishes only four aggregate weight categories; the real
    per-ingredient grams live in ``scripts/build_processed.py`` (``MEAL_RECIPES``),
    which the data contract test also uses as the source of truth.  We read
    them from there instead of re-deriving (the pipeline must not be rebuilt).
    """
    if str(SCRIPTS_DIR) not in sys.path:
        sys.path.insert(0, str(SCRIPTS_DIR))
    try:
        import build_processed  # type: ignore
    except ImportError as exc:  # pragma: no cover - defensive
        raise DataMissingError(
            "cannot import scripts/build_processed.py (needed for per-ingredient portions): "
            f"{exc}"
        ) from exc

    recipes: dict[tuple[str, str], tuple[tuple[str, float], ...]] = {}
    for genre, meal_name, items in build_processed.MEAL_RECIPES:
        recipes[(genre, meal_name)] = tuple((key, float(grams)) for key, grams in items)

    if meals is None:
        meals = load_meals()
    result: dict[str, tuple[tuple[str, float], ...]] = {}
    for meal in meals:
        candidate = recipes.get((meal.genre, meal.meal_name_zh))
        if candidate is None:
            continue
        if tuple(key for key, _ in candidate) != meal.ingredient_keys:
            # names collide across genres; keep only an exact key-sequence match
            matches = [
                items
                for (genre, name), items in recipes.items()
                if genre == meal.genre
                and name == meal.meal_name_zh
                and tuple(key for key, _ in items) == meal.ingredient_keys
            ]
            if not matches:
                continue
            candidate = matches[0]
        result[meal.meal_id] = candidate
    return result


# --------------------------------------------------------------------------- #
# coverage tiers
# --------------------------------------------------------------------------- #
def coverage_tier(genre: str, config: Mapping[str, Any] | None = None) -> tuple[str, str]:
    """Return ``(tier, label)`` for a genre.

    ``core``  = V1 的四個重點型別（便當／中式／日式／麵店）
    ``genre`` = 其他型別 → 分類層級估計（待確認覆蓋範圍）
    """
    if config is None:
        config = load_weights().raw["coverage"]
    core = set(config["core_genres"])
    if genre in core:
        return "core", str(config["core_label"])
    return "genre", str(config["genre_label"])


# --------------------------------------------------------------------------- #
# dataset statistics
# --------------------------------------------------------------------------- #
def _missing_rates(rows: Sequence[Mapping[str, str]], columns: Iterable[str]) -> dict[str, float]:
    if not rows:
        return {column: 1.0 for column in columns}
    total = len(rows)
    return {
        column: round(sum(1 for row in rows if not (row.get(column) or "").strip()) / total, 4)
        for column in columns
    }


def _read_rows(path: Path) -> list[dict[str, str]]:
    if not path.exists():
        return []
    with path.open("r", encoding="utf-8-sig", newline="") as handle:
        return list(csv.DictReader(handle))


def dataset_stats() -> dict[str, Any]:
    """Row counts, per-column missing rates and coverage rates.

    Missing datasets are reported as ``rows: 0`` instead of raising, so that
    the statistics can be printed even before the pipeline has been run.
    """
    restaurants = _read_rows(RESTAURANTS_CSV)
    meals = _read_rows(MEALS_CSV)
    nutrition = _read_rows(NUTRITION_CSV)
    patients = _read_rows(PATIENTS_CSV)

    stats: dict[str, Any] = {
        "restaurants": {
            "rows": len(restaurants),
            "missing_rate": _missing_rates(
                restaurants,
                ["restaurant_id", "name_zh", "area", "genre", "price_tier", "lat", "lng"],
            ),
            "coverage": {
                "with_coordinates": round(
                    sum(1 for row in restaurants if row.get("lat") and row.get("lng")) / len(restaurants), 4
                )
                if restaurants
                else 0.0,
                "with_price_tier": round(
                    sum(1 for row in restaurants if (row.get("price_tier") or "").strip()) / len(restaurants), 4
                )
                if restaurants
                else 0.0,
            },
        },
        "meals": {
            "rows": len(meals),
            "missing_rate": _missing_rates(
                meals,
                ["meal_id", "restaurant_id", "genre", "meal_name_zh", "est_kcal", "est_carbs_g", "price_tier"],
            ),
            "coverage": {
                "linked_to_restaurant": round(
                    sum(1 for row in meals if (row.get("restaurant_id") or "").strip()) / len(meals), 4
                )
                if meals
                else 0.0,
                "with_price_tier": round(
                    sum(1 for row in meals if (row.get("price_tier") or "").strip()) / len(meals), 4
                )
                if meals
                else 0.0,
                "estimated_confidence": round(
                    sum(1 for row in meals if row.get("confidence") == "Estimated") / len(meals), 4
                )
                if meals
                else 0.0,
            },
        },
        "nutrition_reference": {
            "rows": len(nutrition),
            "missing_rate": _missing_rates(
                nutrition,
                ["ingredient_key", "name_zh", "per100g_kcal", "per100g_carbs_g", "per100g_fiber_g", "per100g_sodium_mg"],
            ),
            "coverage": {
                "measured": round(
                    sum(1 for row in nutrition if "(" not in (row.get("name_zh") or "")) / len(nutrition), 4
                )
                if nutrition
                else 0.0,
                "approximate": round(
                    sum(1 for row in nutrition if "(" in (row.get("name_zh") or "")) / len(nutrition), 4
                )
                if nutrition
                else 0.0,
            },
        },
        "simulated_patients": {
            "rows": len(patients),
            "missing_rate": _missing_rates(
                patients,
                [
                    "patient_id",
                    "group",
                    "age_band",
                    "hba1c",
                    "carbs_limit_g_per_meal",
                    "sodium_limit_mg",
                    "budget_twd",
                    "max_walk_m",
                    "meal_windows",
                    "allergies",
                    "preferences",
                ],
            ),
            "coverage": {
                "with_carbs_limit": round(
                    sum(1 for row in patients if (row.get("carbs_limit_g_per_meal") or "").strip()) / len(patients), 4
                )
                if patients
                else 0.0,
                "with_allergies": round(
                    sum(1 for row in patients if (row.get("allergies") or "").strip()) / len(patients), 4
                )
                if patients
                else 0.0,
            },
        },
    }
    if meals:
        carbs = [float(row["est_carbs_g"]) for row in meals]
        fiber = [float(row["est_fiber_g"]) for row in meals]
        sodium = [float(row["est_sodium_mg"]) for row in meals]
        stats["meals"]["distribution"] = {
            "est_carbs_g": {"min": min(carbs), "median": round(statistics.median(carbs), 2), "max": max(carbs)},
            "est_fiber_g": {"min": min(fiber), "median": round(statistics.median(fiber), 2), "max": max(fiber)},
            "est_sodium_mg": {"min": min(sodium), "median": round(statistics.median(sodium), 2), "max": max(sodium)},
        }
    return stats


#: Dataset statistics (row counts, missing rates, coverage rates).
DATASET_STATS: dict[str, Any] = dataset_stats()
