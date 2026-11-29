#!/usr/bin/env python3
"""Copy the offline data package into the Flutter app's assets.

    python scripts/build_flutter_assets.py

What it does
------------
1. copies ``data/export/*.json`` (produced by ``scripts/export_app_data.py``)
   into ``app/assets/data/``;
2. copies ``config/scoring_weights.yaml`` **byte for byte** into
   ``app/assets/config/`` — the Dart app loads the weights from that asset,
   never from a hard-coded value, and the file must be identical to the one
   the Python engine reads;
3. copies ``config/goal_profiles.yaml`` **byte for byte** into
   ``app/assets/config/`` — the goal → weight-delta mapping used by the
   on-device personalisation layer.  It is the **only** definition of that
   mapping; the app asset must be identical to the repository file (never
   hand-copied);
4. writes ``app/assets/data/meal_ingredients.json``: the per-ingredient
   portions of every dish template.  The export format does not carry them
   (the pipeline publishes only four aggregate weight categories), but the
   Dart scorer needs them to compute the sugar-load proxy and the added-oil
   penalty.  The portions are read from the **same** source of truth the
   engine uses (``scripts/build_processed.py::MEAL_RECIPES``) via the public
   loader ``nutriaccess.data.load_meal_ingredients`` — the pipeline is not
   rebuilt and no file of the engine line is modified;
5. writes ``app/assets/data/assets_manifest.json`` with the sha256 of every
   copied file (``files`` = the data package, ``config_files`` = the copied
   configuration files).

The generated assets are **not** version controlled (``app/.gitignore``);
rebuild them with this script.

Usage boundaries: this script never touches the network, never writes a photo
and never calls a model.  V1 has no vision model and no image data.
"""

from __future__ import annotations

import hashlib
import json
import shutil
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = REPO_ROOT / "src"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

EXPORT_DIR = REPO_ROOT / "data" / "export"
CONFIG_PATH = REPO_ROOT / "config" / "scoring_weights.yaml"
#: The goal → weight-delta mapping (the only definition of that mapping).
GOAL_PROFILES_PATH = REPO_ROOT / "config" / "goal_profiles.yaml"
APP_DIR = REPO_ROOT / "app"
ASSET_DATA_DIR = APP_DIR / "assets" / "data"
ASSET_CONFIG_DIR = APP_DIR / "assets" / "config"

#: The files of the exported package that the app consumes.
EXPORT_FILES = (
    "restaurants.json",
    "meal_templates.json",
    "nutrition_reference.json",
    "condition_presets.json",
    "scoring_weights.json",
    "start_points.json",
    "meta.json",
)

#: The expected number of start points (an invariant of the contract).
EXPECTED_START_POINTS = 8


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _fail(message: str) -> "None":
    raise SystemExit(f"[build_flutter_assets] {message}")


def _copy_exports() -> dict[str, Path]:
    if not EXPORT_DIR.exists():
        _fail(
            f"the exported data package is missing: {EXPORT_DIR}\n"
            "       Run: python scripts/fetch_sources.py && python scripts/build_processed.py "
            "&& python scripts/export_app_data.py"
        )
    ASSET_DATA_DIR.mkdir(parents=True, exist_ok=True)
    copied: dict[str, Path] = {}
    for name in EXPORT_FILES:
        source = EXPORT_DIR / name
        if not source.exists():
            _fail(f"missing exported file: {source}")
        target = ASSET_DATA_DIR / name
        shutil.copyfile(source, target)
        copied[name] = target
    return copied


def _copy_config() -> Path:
    if not CONFIG_PATH.exists():
        _fail(f"the scoring configuration is missing: {CONFIG_PATH}")
    ASSET_CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    target = ASSET_CONFIG_DIR / "scoring_weights.yaml"
    shutil.copyfile(CONFIG_PATH, target)
    if _sha256(target) != _sha256(CONFIG_PATH):
        _fail("the copied scoring configuration is not identical to the repository one")
    return target


def _copy_goal_profiles() -> Path:
    """Copy ``config/goal_profiles.yaml`` into the app assets, byte for byte."""
    if not GOAL_PROFILES_PATH.exists():
        _fail(f"the goal profiles configuration is missing: {GOAL_PROFILES_PATH}")
    ASSET_CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    target = ASSET_CONFIG_DIR / "goal_profiles.yaml"
    shutil.copyfile(GOAL_PROFILES_PATH, target)
    if _sha256(target) != _sha256(GOAL_PROFILES_PATH):
        _fail("the copied goal profiles configuration is not identical to the repository one")
    return target


def _write_meal_ingredients() -> Path:
    """Write the per-ingredient portions of every dish template."""
    from nutriaccess.data import load_meal_ingredients  # noqa: PLC0415

    try:
        portions = load_meal_ingredients()
    except FileNotFoundError as exc:  # pragma: no cover - defensive
        _fail(f"cannot read the per-ingredient portions: {exc}")

    from nutriaccess.data import load_meals, load_nutrition  # noqa: PLC0415

    meals = {meal.meal_id: meal for meal in load_meals()}
    names = {row.ingredient_key: row.name_zh for row in load_nutrition()}

    items = []
    for meal_id in sorted(portions):
        meal = meals.get(meal_id)
        items.append(
            {
                "mealId": meal_id,
                "mealNameZh": meal.meal_name_zh if meal else "",
                "ingredients": [
                    {
                        "ingredientKey": key,
                        "nameZh": names.get(key, key),
                        "grams": grams,
                    }
                    for key, grams in portions[meal_id]
                ],
            }
        )

    payload = {
        "schemaVersion": "app-data-v1",
        "count": len(items),
        "source": (
            "scripts/build_processed.py::MEAL_RECIPES（經 nutriaccess.data.load_meal_ingredients 讀出）；"
            "個別成分克數為型別推論的推定份量"
        ),
        "items": items,
    }
    target = ASSET_DATA_DIR / "meal_ingredients.json"
    target.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return target


def _write_manifest(files: dict[str, Path], config_files: dict[str, Path]) -> Path:
    manifest = {
        "generatedBy": "scripts/build_flutter_assets.py",
        "note": "本檔由腳本產生，請勿手改；重新執行腳本即可重建。",
        "files": {
            name: {"bytes": path.stat().st_size, "sha256": _sha256(path)}
            for name, path in sorted(files.items())
        },
        "config_files": {
            name: {"bytes": path.stat().st_size, "sha256": _sha256(path)}
            for name, path in sorted(config_files.items())
        },
    }
    target = ASSET_DATA_DIR / "assets_manifest.json"
    target.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return target


def _check_counts() -> None:
    restaurants = json.loads((ASSET_DATA_DIR / "restaurants.json").read_text(encoding="utf-8"))
    meals = json.loads((ASSET_DATA_DIR / "meal_templates.json").read_text(encoding="utf-8"))
    points = json.loads((ASSET_DATA_DIR / "start_points.json").read_text(encoding="utf-8"))
    if restaurants.get("count") != len(restaurants.get("items", [])):
        _fail("restaurants.json: the count does not match the number of items")
    if meals.get("count") != len(meals.get("items", [])):
        _fail("meal_templates.json: the count does not match the number of items")
    if points.get("count") != EXPECTED_START_POINTS:
        _fail(
            f"start_points.json: expected {EXPECTED_START_POINTS} start points, "
            f"got {points.get('count')}"
        )


def main() -> int:
    copied = _copy_exports()
    config_target = _copy_config()
    goal_profiles_target = _copy_goal_profiles()
    ingredients_target = _write_meal_ingredients()
    copied[ingredients_target.name] = ingredients_target
    _check_counts()
    manifest_target = _write_manifest(
        copied,
        {
            config_target.name: config_target,
            goal_profiles_target.name: goal_profiles_target,
        },
    )

    print("[build_flutter_assets] App 資料包已產生（未入版控，請勿手改）")
    for name, path in sorted(copied.items()):
        print(f"  - app/assets/data/{name}（{path.stat().st_size} bytes）")
    print(f"  - app/assets/config/scoring_weights.yaml（{config_target.stat().st_size} bytes）")
    print(
        f"  - app/assets/config/goal_profiles.yaml（{goal_profiles_target.stat().st_size} bytes）"
    )
    print(f"  - app/assets/data/{manifest_target.name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
