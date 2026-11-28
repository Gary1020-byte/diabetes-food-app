"""Engine tests for the NutriAccess AI scoring / ranking / PHFAI layer.

The tests **never download anything**.  When the processed datasets are not
present (they are git-ignored and rebuilt by the pipeline) the data-dependent
tests skip instead of failing:

    python scripts/fetch_sources.py     # once, on a networked machine
    python scripts/build_processed.py   # rebuilds data/processed/*.csv
    python scripts/build_patients.py    # rebuilds data/processed/simulated_patients.csv
    pytest -q
"""

from __future__ import annotations

import ast
import json
import os
import subprocess
import sys
import tempfile
from fnmatch import fnmatch
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = REPO_ROOT / "src"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from nutriaccess import accessibility, clinical, data, evaluate, scoring, weights  # noqa: E402
from nutriaccess.recommend import recommend  # noqa: E402
from nutriaccess.weights import ConfigError, load_weights  # noqa: E402

PROCESSED_DIR = REPO_ROOT / "data" / "processed"
CONFIG_PATH = REPO_ROOT / "config" / "scoring_weights.yaml"


# --------------------------------------------------------------------------- #
# fixtures
# --------------------------------------------------------------------------- #
@pytest.fixture(scope="module")
def config():
    return load_weights(CONFIG_PATH)


@pytest.fixture(scope="module")
def meals():
    if not data.MEALS_CSV.exists():
        pytest.skip("data/processed/meals.csv missing — run the data pipeline first")
    return data.load_meals()


@pytest.fixture(scope="module")
def restaurants():
    if not data.RESTAURANTS_CSV.exists():
        pytest.skip("data/processed/restaurants.csv missing — run the data pipeline first")
    return data.load_restaurants()


@pytest.fixture(scope="module")
def patients():
    if not data.PATIENTS_CSV.exists():
        pytest.skip(
            "data/processed/simulated_patients.csv missing — run scripts/build_processed.py "
            "(it generates the patients too) or scripts/build_patients.py"
        )
    return data.load_patients()


def _patient(patients, patient_id):
    return next(p for p in patients if p.patient_id == patient_id)


# --------------------------------------------------------------------------- #
# 1. the weights configuration
# --------------------------------------------------------------------------- #
def test_weights_come_from_the_config_file(config):
    assert config.version
    assert config.source == "暫用值・待營養師顧問核定"
    assert config.updated_at
    assert set(config.weights) == {"carbs", "sugar", "fiber", "gi", "cooking_method"}
    assert config.path.endswith("scoring_weights.yaml")


def test_missing_config_file_raises_a_clear_error(tmp_path):
    missing = tmp_path / "does-not-exist.yaml"
    with pytest.raises(ConfigError) as excinfo:
        load_weights(missing)
    assert "not found" in str(excinfo.value)


def test_missing_config_field_raises_a_clear_error(tmp_path):
    text = CONFIG_PATH.read_text(encoding="utf-8")
    without_source = "\n".join(
        line for line in text.splitlines() if not line.startswith("source:")
    )
    broken = tmp_path / "scoring_weights.yaml"
    broken.write_text(without_source, encoding="utf-8")
    with pytest.raises(ConfigError) as excinfo:
        load_weights(broken)
    assert "source" in str(excinfo.value)

    without_dimension = "\n".join(
        line for line in text.splitlines() if not line.strip().startswith("gi:")
    )
    broken2 = tmp_path / "scoring_weights2.yaml"
    broken2.write_text(without_dimension, encoding="utf-8")
    with pytest.raises(ConfigError) as excinfo:
        load_weights(broken2)
    assert "gi" in str(excinfo.value)


def test_editing_the_config_file_changes_the_scores(tmp_path, meals, config):
    """The behaviour must follow the file, not the code."""
    meal = meals[0]
    baseline = scoring.score_meal(meal, config)

    edited_text = CONFIG_PATH.read_text(encoding="utf-8")
    edited_text = edited_text.replace(
        "version: \"scoring-v1-provisional-2026-11-29\"",
        "version: \"scoring-v1-test-mutated\"",
    )
    # put every gram of the weight on the carbohydrate dimension
    edited_text = edited_text.replace(
        "  carbs: 0.30\n  sugar: 0.15\n  fiber: 0.20\n  gi: 0.15\n  cooking_method: 0.20",
        "  carbs: 1.00\n  sugar: 0.00\n  fiber: 0.00\n  gi: 0.00\n  cooking_method: 0.00",
    )
    edited = tmp_path / "scoring_weights.yaml"
    edited.write_text(edited_text, encoding="utf-8")

    mutated_config = load_weights(edited)
    mutated = scoring.score_meal(meal, mutated_config)

    assert mutated_config.version == "scoring-v1-test-mutated"
    assert mutated.composite_score != baseline.composite_score
    assert mutated.weights_version == "scoring-v1-test-mutated"
    assert mutated.weights_source == config.source


def test_no_weight_constants_are_hardcoded_in_the_engine_source(config):
    """No tunable number may live in the Python source."""
    tunable: set[float] = set()
    tunable.update(config.weights.values())
    tunable.update(float(value) for value in config.light_thresholds.values())
    tunable.update(float(value) for value in config.sorting["w"].values())
    tunable.update(
        float(value) for value in config.sorting["confidence_to_c"].values() if value is not None
    )
    tunable.update(
        float(value) for value in config.sorting["price_tier_to_p"].values() if value is not None
    )
    tunable.add(float(config.sorting["distance_reference_m"]))
    tunable.add(float(config.sorting["preference_match_score"]))
    tunable.add(float(config.sorting["preference_default_score"]))
    tunable.add(float(config.sorting["dislike_penalty"]))
    tunable.add(float(config.phfai["radius_m"]))
    tunable.add(float(config.phfai["min_denominator"]))
    tunable.add(float(config.phfai["min_coverage"]))
    tunable.add(float(config.cooking_rules["oil_penalty_per_g"]))
    tunable.add(float(config.cooking_rules["oil_penalty_max"]))
    tunable.add(float(config.cooking_rules["oil_free_threshold_g"]))
    tunable.update(float(value) for value in config.cooking_rules["method_penalties"].values())
    tunable.update(float(value) for value in config.cooking_rules["method_bonuses"].values())
    # structural constants (bounds, scales, the earth radius, the ms factor)
    # are not tunables
    ignored = {0.0, 1.0, 2.0, 3.0, 50.0, 100.0, 1000.0, 6371008.8}
    tunable = {value for value in tunable if value not in ignored}

    literals: set[float] = set()
    for path in sorted((SRC_DIR / "nutriaccess").glob("*.py")):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if isinstance(node, ast.Constant) and isinstance(node.value, (int, float)):
                literals.add(float(node.value))

    offenders = sorted(literals & tunable)
    assert not offenders, f"tunable constants are hard-coded in the engine source: {offenders}"


# --------------------------------------------------------------------------- #
# 2. scoring: GI is unknown, degraded scoring, provenance
# --------------------------------------------------------------------------- #
def test_gi_is_always_unknown_and_never_invented(meals, config):
    for meal in meals:
        score = scoring.score_meal(meal, config)
        assert score.dimensions.gi is None
        assert score.dimension_scores["gi"] is None
        provenance = score.dimension_provenance["gi"]
        assert provenance.confidence == "Unknown"
        assert provenance.source == "none"
        assert "gi" in score.missing_dimensions
        assert score.degraded is True
        assert any("GI" in reason for reason in score.reasons)


def test_degraded_score_renormalises_over_the_available_dimensions(meals, config):
    meal = meals[0]
    score = scoring.score_meal(meal, config)
    available = {"carbs", "sugar", "fiber", "cooking_method"}
    weights = config.renormalized(available)
    assert "gi" not in weights
    assert pytest.approx(sum(weights.values()), abs=1e-9) == 1.0
    expected = 100.0 * sum(
        weights[name] * float(score.dimension_scores[name]) for name in available
    )
    assert score.composite_score == pytest.approx(round(expected, 1), abs=0.11)
    assert 0.0 <= score.composite_score <= 100.0


def test_every_dimension_carries_a_source_and_a_confidence(meals, config):
    for meal in meals[:10]:
        score = scoring.score_meal(meal, config)
        assert set(score.dimension_provenance) == {
            "carbs",
            "sugar",
            "fiber",
            "gi",
            "cooking_method",
        }
        for provenance in score.dimension_provenance.values():
            assert provenance.source in weights.VALID_SOURCES
            assert provenance.confidence in weights.VALID_CONFIDENCES
        # type inference is always Estimated
        assert score.dimension_provenance["cooking_method"].confidence == "Estimated"
        assert score.dimension_provenance["cooking_method"].source == "type-inferred"
        assert score.dimension_provenance["sugar"].source == "model-derived"


def test_light_level_always_has_text(meals, config):
    for score in (0.0, 44.9, 45.0, 69.9, 70.0, 100.0):
        label = scoring.light_level(score, config)
        assert label in {"適合", "留意", "少吃"}
        assert label  # never colour-only
    assert scoring.light_level(None, config) == "資料不足"


def test_restaurant_score_is_the_average_and_is_flagged_as_pending(meals, config):
    restaurant_meals = [m for m in meals if m.genre == "Bento"]
    score = scoring.score_restaurant(restaurant_meals, config)
    assert score.dish_count == len(restaurant_meals)
    expected = sum(scoring.score_meal(m, config).composite_score for m in restaurant_meals)
    assert score.composite_score == pytest.approx(round(expected / len(restaurant_meals), 1), abs=0.11)
    assert "待確認" in score.summary_text
    assert score.weights_version == config.version
    assert score.weights_source == config.source


# --------------------------------------------------------------------------- #
# 3. clinical hard constraints
# --------------------------------------------------------------------------- #
def test_allergen_hit_is_a_violation(patients, meals, config):
    patient = _patient(patients, "P003")  # 海鮮過敏
    assert "海鮮" in patient.allergies
    seafood = next(m for m in meals if "shrimp" in m.ingredient_keys)
    check = clinical.evaluate_hard_constraints(patient, seafood, config)
    assert check.violated is True
    assert check.ok is False
    assert any(check_item.code == "allergen" for check_item in check.checks)


def test_carb_cap_and_sodium_cap_are_violations(patients, meals, config):
    patient = _patient(patients, "P012")  # 45 g / 餐
    assert patient.carbs_limit_g_per_meal == 45
    rice_dish = next(m for m in meals if m.est_carbs_g > 45)
    check = clinical.evaluate_hard_constraints(patient, rice_dish, config)
    assert check.violated is True

    salty = next(m for m in meals if m.est_sodium_mg > (patient.sodium_limit_mg or 0))
    check2 = clinical.evaluate_hard_constraints(patient, salty, config)
    assert check2.violated is True
    assert any(item.code == "sodium_cap" for item in check2.checks)


def test_unset_carbs_cap_must_not_be_claimed_as_compliant(patients, meals, config):
    patient = _patient(patients, "P001")
    assert patient.carbs_limit_g_per_meal is None
    meal = meals[0]
    check = clinical.evaluate_hard_constraints(patient, meal, config)
    assert check.ok is False
    assert check.unknown is True
    carb_check = next(item for item in check.checks if item.code == "carb_cap")
    assert carb_check.status == "unknown"
    assert "待確認" in carb_check.reason
    assert "不得宣稱符合" in carb_check.reason


def test_unmapped_allergen_is_unknown_not_ok(patients, meals, config):
    patient = data.Patient(
        patient_id="P999",
        group="測試",
        age_band="20-30",
        hba1c=None,
        carbs_limit_g_per_meal=60,
        sodium_limit_mg=1500,
        budget_twd=120,
        max_walk_m=800,
        meal_windows=("lunch",),
        allergies=("盤尼西林",),
        disliked=(),
        preferences=(),
        notes="測試用合成資料",
    )
    check = clinical.evaluate_hard_constraints(patient, meals[0], config)
    allergen = next(item for item in check.checks if item.code == "allergen")
    assert allergen.status == "unknown"
    assert check.ok is False


def test_hard_constraints_are_applied_before_the_ranking(patients, meals, restaurants, config):
    patient = _patient(patients, "P003")  # 海鮮過敏
    result = recommend(patient, top_k=20, restaurants=restaurants, meals=meals, config=config)
    for item in result.recommendations:
        # no recommended dish may contain a seafood ingredient
        meal = next(m for m in meals if m.meal_id == item.meal_id)
        assert not ({"shrimp", "clam", "sea_bass", "salmon"} & set(meal.ingredient_keys))
    assert result.excluded_reasons["allergen"] > 0


def test_restaurant_light_is_not_capped_by_the_degraded_ratio(meals, config):
    """G-5 is not applied in V1: a fully degraded restaurant may still be green.

    GI is unknown for every dish, so every dish is degraded.  Capping the
    overall light at 「留意」 would make all 176 restaurants yellow and would
    destroy the three-colour demo, so the rule (and its toggle) was removed.
    """
    restaurant_meals = [m for m in meals if m.genre == "Light"]
    assert restaurant_meals
    scores = [scoring.score_meal(m, config) for m in restaurant_meals]
    assert all(score.degraded for score in scores), "every V1 dish is degraded"
    restaurant = scoring.score_restaurant(restaurant_meals, config)
    assert restaurant.degraded_ratio == 1.0
    assert restaurant.composite_score is not None
    assert restaurant.light == scoring.light_level(restaurant.composite_score, config)
    assert not hasattr(restaurant, "light_capped")
    # the engine must not carry a G-5 toggle at all
    assert "restaurant" not in config.raw


def test_light_distribution_reports_the_observed_gap(meals, config):
    distribution = evaluate.light_distribution(meals, config)
    assert distribution["dishes"] == len(meals)
    assert sum(distribution["counts"].values()) == len(meals)
    assert set(distribution["counts"]) == {"適合", "留意", "少吃", "資料不足"}
    # the thresholds reported are the ones in the configuration file
    assert distribution["thresholds"]["suitable_at"] == float(
        config.light_thresholds["suitable_at"]
    )
    assert distribution["thresholds"]["caution_at"] == float(
        config.light_thresholds["caution_at"]
    )
    composite = distribution["composite"]
    assert composite["min"] <= composite["median"] <= composite["max"]
    # the sensitivity block is informative only: it must not move the thresholds
    sensitivity = distribution["sensitivity"]
    assert "未套用" in sensitivity["note"]
    assert float(config.light_thresholds["suitable_at"]) == 70.0
    assert float(config.light_thresholds["caution_at"]) == 45.0


# --------------------------------------------------------------------------- #
# 4. PHFAI
# --------------------------------------------------------------------------- #
def test_phfai_numerator_denominator_and_gaps(patients, restaurants, meals, config):
    patient = _patient(patients, "P011")
    origin = accessibility.find_start_point("公館")
    result = accessibility.phfai(patient, origin, restaurants=restaurants, meals=meals, config=config)

    assert result.status == "ok"
    assert result.numerator <= result.denominator
    assert result.denominator > 0
    assert result.phfai == pytest.approx(
        round(100.0 * result.numerator / result.denominator, 2), abs=0.01
    )
    assert result.coverage is not None
    assert {gap.code for gap in result.gaps} == {
        "price",
        "distance",
        "choice",
        "time",
        "information",
    }
    time_gap = next(gap for gap in result.gaps if gap.code == "time")
    assert time_gap.computable is False
    assert time_gap.value is None
    assert "資料不足" in time_gap.note
    assert result.weights_version == config.version
    assert result.weights_source == config.source


def test_phfai_reports_insufficient_data_instead_of_zero_or_hundred(patients, restaurants, meals, config):
    patient = _patient(patients, "P011")
    origin = accessibility.find_start_point("醫學院")
    result = accessibility.phfai(patient, origin, restaurants=restaurants, meals=meals, config=config)
    assert result.status == "insufficient_data"
    assert result.phfai is None
    assert "資料不足" in result.status_note
    assert result.phfai not in (0, 100)


def test_start_points_are_derived_from_the_dataset(restaurants, config):
    points = accessibility.START_POINTS
    assert 5 <= len(points) <= 10
    assert len(points) == 8
    for point in points:
        assert point.name
        assert point.derivation_note
        assert "NTUFOOD" in point.derivation_note
        assert "非官方地標座標" in point.derivation_note
        assert 25.0 < point.lat < 25.1
        assert 121.4 < point.lng < 121.7
    # the centroid must be reproducible from the restaurant coordinates
    by_area: dict[str, list[tuple[float, float]]] = {}
    for restaurant in restaurants:
        by_area.setdefault(restaurant.area, []).append((restaurant.lat, restaurant.lng))
    gongguan = next(point for point in points if point.id == "gongguan")
    coords = list(dict.fromkeys(by_area["公館"]))
    mean_lat = sum(lat for lat, _ in coords) / len(coords)
    mean_lng = sum(lng for _, lng in coords) / len(coords)
    assert gongguan.lat == pytest.approx(mean_lat, abs=1e-6)
    assert gongguan.lng == pytest.approx(mean_lng, abs=1e-6)


# --------------------------------------------------------------------------- #
# 5. evaluation
# --------------------------------------------------------------------------- #
def test_evaluation_has_zero_clinical_violations(patients, restaurants, meals, config):
    report = evaluate.run_evaluation(
        24, patients=patients, restaurants=restaurants, meals=meals, config=config
    )
    assert report.cases == 24
    assert report.metrics["clinical_violation_rate"] == 0.0
    assert report.metrics["clinical_violations_count"] == 0
    assert report.metrics["repeat_consistency"] == 1.0
    assert report.metrics["dimension_provenance_rate"] == 1.0
    assert report.weights_version == config.version


# --------------------------------------------------------------------------- #
# 6. the CLI
# --------------------------------------------------------------------------- #
def _run_cli(*args: str) -> subprocess.CompletedProcess:
    env = dict(os.environ)
    env["PYTHONPATH"] = str(SRC_DIR) + os.pathsep + env.get("PYTHONPATH", "")
    return subprocess.run(
        [sys.executable, "-m", "nutriaccess.cli", *args],
        capture_output=True,
        text=True,
        env=env,
        cwd=str(REPO_ROOT),
    )


def test_cli_is_runnable(tmp_path):
    result = _run_cli("weights", "--show")
    assert result.returncode == 0, result.stderr
    assert "暫用值・待營養師顧問核定" in result.stdout

    result = _run_cli("recommend", "--patient", "P001", "--top-k", "3")
    assert result.returncode == 0, result.stderr
    assert "P001" in result.stdout

    result = _run_cli("phfai", "--origin", "公館", "--patient", "P001")
    assert result.returncode == 0, result.stderr
    assert "PHFAI" in result.stdout

    result = _run_cli("export", "--out", str(tmp_path / "export"))
    assert result.returncode == 0, result.stderr
    assert (tmp_path / "export" / "meta.json").exists()


# --------------------------------------------------------------------------- #
# 7. the exported app data package
# --------------------------------------------------------------------------- #
def test_export_schema(tmp_path, config):
    out = tmp_path / "export"
    from nutriaccess.export import export_app_data

    written = export_app_data(out, config=config)
    expected = {
        "restaurants.json",
        "meal_templates.json",
        "nutrition_reference.json",
        "condition_presets.json",
        "scoring_weights.json",
        "start_points.json",
        "meta.json",
    }
    assert expected.issubset(set(written))

    restaurants = json.loads((out / "restaurants.json").read_text(encoding="utf-8"))
    assert restaurants["count"] == len(restaurants["items"])
    first = restaurants["items"][0]
    for key in ("restaurantId", "nameZh", "area", "genre", "genreZh", "position", "source"):
        assert key in first
    assert first["position"]["lat"] and first["position"]["lng"]

    meals = json.loads((out / "meal_templates.json").read_text(encoding="utf-8"))
    assert meals["count"] == len(meals["items"])
    meal = meals["items"][0]
    for key in (
        "mealId",
        "dimensions",
        "dimensionProvenance",
        "coverageTier",
        "coverageLabel",
        "provenanceNote",
        "portionGrams",
        "confidence",
    ):
        assert key in meal
    assert set(meal["dimensions"]) == {"carbsG", "sugarG", "fiberG", "gi", "cookingMethod"}
    assert meal["dimensions"]["gi"] is None
    assert meal["portionGrams"]["unit"] == "g"
    assert meal["coverageTier"] in {"core", "genre"}

    nutrition = json.loads((out / "nutrition_reference.json").read_text(encoding="utf-8"))
    assert nutrition["count"] == len(nutrition["items"])
    reference = nutrition["items"][0]
    assert reference["source"] in weights.VALID_SOURCES
    assert reference["confidence"] in weights.VALID_CONFIDENCES

    weights_payload = json.loads((out / "scoring_weights.json").read_text(encoding="utf-8"))
    assert weights_payload["version"] == config.version
    assert weights_payload["source"] == config.source
    assert set(weights_payload["weights"]) == set(config.weights)

    points = json.loads((out / "start_points.json").read_text(encoding="utf-8"))
    assert points["count"] == 8
    assert len(points["items"]) == 8
    for item in points["items"]:
        assert set(("id", "name", "lat", "lng", "derivation_note")) <= set(item)
        assert item["name"]
        assert item["derivation_note"]
        assert 25.0 < item["lat"] < 25.1
        assert 121.4 < item["lng"] < 121.7

    meta = json.loads((out / "meta.json").read_text(encoding="utf-8"))
    assert meta["counts"]["startPoints"] == 8
    assert meta["counts"]["restaurants"] == restaurants["count"]
    assert meta["counts"]["mealTemplates"] == meals["count"]
    assert meta["weightsVersion"] == config.version
    # the manifest must describe the files that were actually written
    for name, entry in meta["files"].items():
        path = out / name
        assert path.exists()
        assert entry["bytes"] == path.stat().st_size
        import hashlib

        assert entry["sha256"] == hashlib.sha256(path.read_bytes()).hexdigest()


# --------------------------------------------------------------------------- #
# 8. the synthetic patients
# --------------------------------------------------------------------------- #
def test_simulated_patients_are_synthetic_and_diverse(patients):
    assert len(patients) == 25
    groups = {}
    for patient in patients:
        groups[patient.group] = groups.get(patient.group, 0) + 1
        assert "合成模擬" in patient.notes
        assert "初審示範" in patient.notes
        assert "非真實病歷" in patient.notes
    assert groups["大學生試點"] == 10
    assert groups["糖尿病前期／第二型糖尿病"] == 8
    assert groups["對照／其他"] == 7

    assert sum(1 for p in patients if p.carbs_limit_g_per_meal is None) >= 3
    assert {p.carbs_limit_g_per_meal for p in patients if p.carbs_limit_g_per_meal} == {45, 60, 80}
    assert {p.budget_twd for p in patients} == {80, 120, 160, 200}
    assert {p.max_walk_m for p in patients} == {300, 500, 800}
    allergies = {a for p in patients for a in p.allergies}
    assert "海鮮" in allergies
    assert "麩質不耐" in allergies


def test_simulated_patients_are_reproducible(patients, tmp_path):
    """A rebuild of the synthetic patients must be byte-identical.

    The generator has no randomness and no clock input, so the file on disk is
    exactly what a fresh run produces (same sha256).
    """
    import hashlib
    import importlib.util

    script = REPO_ROOT / "scripts" / "build_patients.py"
    spec = importlib.util.spec_from_file_location("nutriaccess_build_patients", script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)

    rebuilt = tmp_path / "simulated_patients.csv"
    module.write_patients(rebuilt)
    on_disk = PROCESSED_DIR / "simulated_patients.csv"
    assert hashlib.sha256(rebuilt.read_bytes()).hexdigest() == hashlib.sha256(
        on_disk.read_bytes()
    ).hexdigest()


def test_build_processed_also_generates_the_patients(patients, tmp_path):
    """One command must rebuild the whole processed dataset.

    ``scripts/build_processed.py`` ends by generating the synthetic patients,
    so a single pipeline run can no longer forget them (the CLI ``recommend``
    command fails without ``data/processed/simulated_patients.csv``).
    """
    import hashlib

    raw_dir = REPO_ROOT / "data" / "raw"
    if not (raw_dir / "sources_manifest.json").exists():
        pytest.skip("data/raw is missing — run scripts/fetch_sources.py first")

    data_dir = tmp_path / "data"
    data_dir.mkdir()
    (data_dir / "raw").symlink_to(raw_dir, target_is_directory=True)

    result = subprocess.run(
        [sys.executable, str(REPO_ROOT / "scripts" / "build_processed.py"),
         "--data-dir", str(data_dir)],
        capture_output=True,
        text=True,
        cwd=str(REPO_ROOT),
    )
    assert result.returncode == 0, result.stderr

    generated = data_dir / "processed" / "simulated_patients.csv"
    assert generated.exists(), "build_processed.py did not generate the patients"
    assert hashlib.sha256(generated.read_bytes()).hexdigest() == hashlib.sha256(
        (PROCESSED_DIR / "simulated_patients.csv").read_bytes()
    ).hexdigest()


# --------------------------------------------------------------------------- #
# 9. V1 must not mention concrete third-party vision datasets
# --------------------------------------------------------------------------- #
# The guard protects the **V1 product artefacts**: the engine source, the
# pipeline scripts, the scoring configuration, the generated reports and the
# engine documentation (the app data schema, the engine rules, the data
# provenance record and the architecture contracts).
#
# Proposal / review documents are excluded **on purpose**: they legitimately
# discuss the vision datasets that were ruled out for V1 and why, so naming
# them there is deliberate documentation, not a V1 leak.  The exclusion list
# is written out explicitly so the scope is not a matter of guesswork:
#   * ``docs/proposal_rewrite_notes_*.md`` - rewrite working notes (V2 roadmap)
#   * ``docs/proposal_review_*.md``        - the reviewer's review report
#   * ``docs/NutriAccessAI_*.md``          - the proposal itself
EXCLUDED_PROPOSAL_DOC_PATTERNS = (
    "proposal_rewrite_notes_*.md",
    "proposal_review_*.md",
    "NutriAccessAI_*.md",
)

# The scanned scope: engine code + engine documentation only.  It is *not*
# the whole repository and it is *not* all of ``docs/``.
V1_GUARD_ROOTS = (
    SRC_DIR / "nutriaccess",
    REPO_ROOT / "scripts",
    REPO_ROOT / "config",
    REPO_ROOT / "reports",
    REPO_ROOT / "docs" / "app_data_schema.md",
    REPO_ROOT / "docs" / "engine_rules.md",
    REPO_ROOT / "docs" / "data_provenance.md",
    REPO_ROOT / "docs" / "architecture",
)

# The file types the guard reads (unchanged from the original guard).
GUARDED_SUFFIXES = {".py", ".md", ".yaml", ".json"}


def _is_excluded_proposal_doc(path: Path) -> bool:
    """True for proposal / review documents that are out of the V1 scope."""
    return any(fnmatch(path.name, pattern) for pattern in EXCLUDED_PROPOSAL_DOC_PATTERNS)


def _v1_guard_targets() -> list[Path]:
    """The files the V1 guard scans."""
    targets: list[Path] = []
    for root in V1_GUARD_ROOTS:
        # a typo in the scope must fail loudly instead of shrinking the guard
        assert root.exists(), f"V1 guard root is missing: {root}"
        if root.is_dir():
            candidates = sorted(p for p in root.rglob("*") if p.is_file())
        else:
            candidates = [root]
        for path in candidates:
            if path.suffix not in GUARDED_SUFFIXES:
                continue
            if "__pycache__" in path.parts:
                continue
            if _is_excluded_proposal_doc(path):
                continue
            targets.append(path)
    return targets


def test_v1_files_do_not_name_third_party_vision_datasets():
    """V1 has no photo recognition and no vision model.

    The engine and its documentation therefore must not name concrete
    third-party vision datasets at all — not even as an exclusion list.  The
    needles are assembled at run time so that this test file does not contain
    the names either.
    """
    needles = ("CN" + "FOOD-241", "Chinese" + "FoodNet")
    offenders: list[str] = []
    for path in _v1_guard_targets():
        text = path.read_text(encoding="utf-8", errors="ignore")
        for needle in needles:
            if needle.lower() in text.lower():
                offenders.append(f"{path}: {needle}")
    assert not offenders, f"concrete third-party dataset names found: {offenders}"


def test_no_advisor_is_claimed_in_the_outputs():
    """The weights are provisional; no dietitian advisor is engaged (yet)."""
    from nutriaccess.export import export_app_data

    out = Path(tempfile.mkdtemp())
    export_app_data(out)
    disclaimer = json.loads((out / "meta.json").read_text(encoding="utf-8"))["disclaimer"]
    assert "示範版使用型別推論資料與暫用權重，非臨床核定結果。" in disclaimer
    assert "目前沒有營養師／醫師顧問在案" in disclaimer
    assert "初審後待補" in disclaimer


# --------------------------------------------------------------------------- #
# 10. the dataset statistics
# --------------------------------------------------------------------------- #
def test_dataset_stats_report_rows_missing_rate_and_coverage(restaurants, meals):
    stats = data.dataset_stats()
    assert stats["restaurants"]["rows"] == len(restaurants)
    assert stats["meals"]["rows"] == len(meals)
    for block in stats.values():
        assert "missing_rate" in block
        assert "coverage" in block
    assert 0.0 <= stats["restaurants"]["missing_rate"]["price_tier"] <= 1.0
