"""Data contract tests for the NutriAccess AI processed datasets.

The processed CSVs are **not** version controlled (see docs/data_provenance.md),
so every test that needs them skips when they are missing:

    python scripts/fetch_sources.py     # once, on a networked machine
    python scripts/build_processed.py   # rebuilds data/processed/*.csv
    pytest -q

The tests never download anything themselves.
"""

from __future__ import annotations

import csv
import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = REPO_ROOT / "data"
PROCESSED_DIR = DATA_DIR / "processed"
SCRIPTS_DIR = REPO_ROOT / "scripts"

RESTAURANTS_CSV = PROCESSED_DIR / "restaurants.csv"
GENRE_MAP_CSV = PROCESSED_DIR / "genre_map.csv"
NUTRITION_CSV = PROCESSED_DIR / "nutrition_reference.csv"
MEALS_CSV = PROCESSED_DIR / "meals.csv"

RESTAURANT_HEADER = [
    "restaurant_id",
    "name_zh",
    "area",
    "genre",
    "genre_zh",
    "price_tier",
    "one_person",
    "dating",
    "gathering",
    "fast_serve",
    "slow_eat",
    "lat",
    "lng",
    "source",
    "source_url",
    "source_fetched_at",
]

NUTRITION_HEADER = [
    "ingredient_key",
    "name_zh",
    "category",
    "per100g_kcal",
    "per100g_carbs_g",
    "per100g_protein_g",
    "per100g_fat_g",
    "per100g_fiber_g",
    "per100g_sodium_mg",
    "fda_sample_name",
    "source",
    "source_url",
    "fetched_at",
]

MEAL_HEADER = [
    "meal_id",
    "restaurant_id",
    "restaurant_name_zh",
    "genre",
    "genre_zh",
    "meal_name_zh",
    "staple_g",
    "protein_g",
    "veg_g",
    "sauce_g",
    "ingredient_keys",
    "est_kcal",
    "est_carbs_g",
    "est_protein_g",
    "est_fat_g",
    "est_fiber_g",
    "est_sodium_mg",
    "price_tier",
    "confidence",
    "nutrition_basis",
    "provenance_note",
    "source",
]

EXPECTED_RESTAURANT_COUNT = 176
LAT_RANGE = (24.9, 25.2)
LNG_RANGE = (121.4, 121.6)
VALID_PRICE_TIERS = {"1", "2", "3", "4", "5"}
REQUIRED_PHRASE = "非店家實際菜單"


def _require(path: Path):
    if not path.exists():
        pytest.skip(
            f"{path.relative_to(REPO_ROOT)} is missing - run "
            "`python scripts/fetch_sources.py && python scripts/build_processed.py` first"
        )
    with path.open("r", encoding="utf-8-sig", newline="") as handle:
        reader = csv.reader(handle)
        rows = list(reader)
    if not rows:
        pytest.skip(f"{path.relative_to(REPO_ROOT)} is empty")
    return rows[0], [dict(zip(rows[0], row)) for row in rows[1:]]


@pytest.fixture(scope="module")
def restaurants():
    return _require(RESTAURANTS_CSV)


@pytest.fixture(scope="module")
def nutrition_rows():
    return _require(NUTRITION_CSV)


@pytest.fixture(scope="module")
def meals():
    return _require(MEALS_CSV)


@pytest.fixture(scope="module")
def recipes():
    """The recipe table that produced meals.csv (source of truth for portions)."""
    if str(SCRIPTS_DIR) not in sys.path:
        sys.path.insert(0, str(SCRIPTS_DIR))
    try:
        import build_processed  # type: ignore
    except ImportError as exc:  # pragma: no cover - defensive
        pytest.skip(f"cannot import scripts/build_processed.py: {exc}")
    return build_processed


# --------------------------------------------------------------------------- #
# restaurants
# --------------------------------------------------------------------------- #
def test_restaurants_header_and_order(restaurants):
    header, _rows = restaurants
    assert header == RESTAURANT_HEADER


def test_restaurants_row_count_and_unique_ids(restaurants):
    _header, rows = restaurants
    assert len(rows) == EXPECTED_RESTAURANT_COUNT
    ids = [row["restaurant_id"] for row in rows]
    assert len(set(ids)) == len(ids)
    assert ids[0] == "R001"
    assert ids[-1] == f"R{EXPECTED_RESTAURANT_COUNT:03d}"


def test_restaurants_coordinates_in_taipei_bounds(restaurants):
    _header, rows = restaurants
    for row in rows:
        lat = float(row["lat"])
        lng = float(row["lng"])
        assert LAT_RANGE[0] <= lat <= LAT_RANGE[1], f"{row['restaurant_id']} lat={lat}"
        assert LNG_RANGE[0] <= lng <= LNG_RANGE[1], f"{row['restaurant_id']} lng={lng}"


def test_restaurants_price_tier_domain(restaurants):
    _header, rows = restaurants
    for row in rows:
        assert row["price_tier"] == "" or row["price_tier"] in VALID_PRICE_TIERS, row


def test_restaurants_tag_flags_are_boolean(restaurants):
    _header, rows = restaurants
    for row in rows:
        for flag in ("one_person", "dating", "gathering", "fast_serve", "slow_eat"):
            assert row[flag] in {"0", "1"}, f"{row['restaurant_id']}.{flag}={row[flag]!r}"


# --------------------------------------------------------------------------- #
# nutrition reference
# --------------------------------------------------------------------------- #
def test_nutrition_header_and_order(nutrition_rows):
    header, _rows = nutrition_rows
    assert header == NUTRITION_HEADER


def test_nutrition_has_at_least_60_ingredients(nutrition_rows):
    _header, rows = nutrition_rows
    assert len(rows) >= 60
    keys = [row["ingredient_key"] for row in rows]
    assert len(set(keys)) == len(keys)


def test_nutrition_values_are_sane(nutrition_rows):
    _header, rows = nutrition_rows
    for row in rows:
        key = row["ingredient_key"]
        kcal = float(row["per100g_kcal"])
        carbs = float(row["per100g_carbs_g"])
        protein = float(row["per100g_protein_g"])
        fat = float(row["per100g_fat_g"])
        fiber = float(row["per100g_fiber_g"])
        sodium = float(row["per100g_sodium_mg"])
        for name, value in (
            ("kcal", kcal),
            ("carbs", carbs),
            ("protein", protein),
            ("fat", fat),
            ("fiber", fiber),
            ("sodium", sodium),
        ):
            assert value >= 0, f"{key}.{name}={value}"
        assert kcal <= 900, f"{key}.kcal={kcal}"
        assert carbs <= 100, f"{key}.carbs={carbs}"
        assert sodium <= 60000, f"{key}.sodium={sodium}"
        assert row["fda_sample_name"], f"{key} has no FDA sample name"
        assert row["source_url"].startswith("http"), key


def test_nutrition_approximations_are_annotated(nutrition_rows):
    """A sample that is not the plain ingredient must say so in name_zh."""
    _header, rows = nutrition_rows
    for row in rows:
        sample = row["fda_sample_name"]
        name = row["name_zh"]
        if sample != name and "(" not in name:
            pytest.fail(f"{row['ingredient_key']}: '{name}' does not explain the '{sample}' mapping")


# --------------------------------------------------------------------------- #
# meals
# --------------------------------------------------------------------------- #
def test_meals_header_and_order(meals):
    header, _rows = meals
    assert header == MEAL_HEADER


def test_meals_row_count(meals):
    _header, rows = meals
    assert 50 <= len(rows) <= 100


def test_meals_ingredient_keys_exist_in_reference(meals, nutrition_rows):
    _n_header, nutrition = nutrition_rows
    known = {row["ingredient_key"] for row in nutrition}
    _m_header, rows = meals
    for row in rows:
        keys = [key for key in row["ingredient_keys"].split("|") if key]
        assert keys, f"{row['meal_id']} has no ingredients"
        unknown = [key for key in keys if key not in known]
        assert not unknown, f"{row['meal_id']} references unknown ingredients {unknown}"


def test_meals_confidence_and_provenance(meals):
    _header, rows = meals
    for row in rows:
        assert row["confidence"] == "Estimated", row["meal_id"]
        assert row["nutrition_basis"] == "fda_per100g_scaling", row["meal_id"]
        assert REQUIRED_PHRASE in row["provenance_note"], row["meal_id"]


def test_meals_price_tier_domain(meals):
    _header, rows = meals
    for row in rows:
        assert row["price_tier"] == "" or row["price_tier"] in VALID_PRICE_TIERS, row["meal_id"]


def test_meals_restaurant_links_are_consistent(meals, restaurants):
    """A meal with a restaurant_id must name an existing restaurant."""
    _r_header, restaurant_rows = restaurants
    _m_header, rows = meals
    by_id = {row["restaurant_id"]: row for row in restaurant_rows}
    for row in rows:
        if row["restaurant_id"]:
            assert row["restaurant_id"] in by_id, row["meal_id"]
            assert row["restaurant_name_zh"] == by_id[row["restaurant_id"]]["name_zh"]
            assert row["genre"] == by_id[row["restaurant_id"]]["genre"]
        else:
            assert row["restaurant_name_zh"] == "", row["meal_id"]


def test_meals_kcal_matches_recomputed_portions(meals, nutrition_rows, recipes):
    """est_kcal must be the per-100g nutrition of the meal scaled by its portions."""
    _n_header, nutrition = nutrition_rows
    _m_header, rows = meals
    per100g = {
        row["ingredient_key"]: {
            "kcal": float(row["per100g_kcal"]),
            "carbs": float(row["per100g_carbs_g"]),
            "protein": float(row["per100g_protein_g"]),
            "fat": float(row["per100g_fat_g"]),
            "fiber": float(row["per100g_fiber_g"]),
            "sodium": float(row["per100g_sodium_mg"]),
        }
        for row in nutrition
    }
    recipe_by_name = {(genre, name): items for genre, name, items in recipes.MEAL_RECIPES}
    role_of = {key: role for key, _name, _sample, role in recipes.INGREDIENTS}

    for row in rows:
        recipe = recipe_by_name.get((row["genre"], row["meal_name_zh"]))
        assert recipe is not None, f"{row['meal_id']} has no recipe in build_processed.py"
        expected_keys = [key for key, _grams in recipe]
        assert row["ingredient_keys"].split("|") == expected_keys, row["meal_id"]

        totals = {key: 0.0 for key in ("kcal", "carbs", "protein", "fat", "fiber", "sodium")}
        role_totals = {"staple": 0.0, "protein": 0.0, "veg": 0.0, "sauce": 0.0}
        for key, grams in recipe:
            role_totals[role_of[key]] += grams
            factor = grams / 100.0
            for field in totals:
                totals[field] += factor * per100g[key][field]

        # the four published gram columns must match the recipe's category totals
        assert float(row["staple_g"]) == pytest.approx(role_totals["staple"], abs=0.05)
        assert float(row["protein_g"]) == pytest.approx(role_totals["protein"], abs=0.05)
        assert float(row["veg_g"]) == pytest.approx(role_totals["veg"], abs=0.05)
        assert float(row["sauce_g"]) == pytest.approx(role_totals["sauce"], abs=0.05)

        # kcal within 15% of the recomputed value
        recomputed = totals["kcal"]
        published = float(row["est_kcal"])
        assert recomputed > 0
        assert abs(published - recomputed) / recomputed < 0.15, (
            f"{row['meal_id']} est_kcal={published} vs recomputed={recomputed:.1f}"
        )
        # the other nutrients must match tightly
        for field, column in (
            ("carbs", "est_carbs_g"),
            ("protein", "est_protein_g"),
            ("fat", "est_fat_g"),
            ("fiber", "est_fiber_g"),
            ("sodium", "est_sodium_mg"),
        ):
            assert float(row[column]) == pytest.approx(totals[field], abs=0.2), f"{row['meal_id']}.{column}"


# --------------------------------------------------------------------------- #
# repository hygiene
# --------------------------------------------------------------------------- #
def test_data_directory_is_gitignored():
    gitignore = REPO_ROOT / ".gitignore"
    assert gitignore.exists()
    content = gitignore.read_text(encoding="utf-8")
    assert "/data/" in content or "data/" in content, "data/ must be git-ignored"


def test_genre_map_matches_restaurants():
    header, rows = _require(GENRE_MAP_CSV)
    assert header == ["genre", "genre_zh"]
    mapped = {row["genre"]: row["genre_zh"] for row in rows}
    assert len(mapped) >= 25
    _r_header, restaurant_rows = _require(RESTAURANTS_CSV)
    for row in restaurant_rows:
        assert mapped.get(row["genre"], row["genre"]) == row["genre_zh"]
