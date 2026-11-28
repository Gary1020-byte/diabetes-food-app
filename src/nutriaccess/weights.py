"""Configuration loading for the NutriAccess AI engine.

Every tunable number (dimension weights, light thresholds, band tables,
sorting constants, PHFAI thresholds, allergen mapping) lives in
``config/scoring_weights.yaml``.  **No weight or threshold may be hard-coded
in Python source** — this module is the only place where the configuration is
read, and it fails loudly when the file is missing or incomplete.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from functools import lru_cache
from pathlib import Path
from typing import Any, Mapping

from ._yaml import YamlError, safe_load

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG_PATH = REPO_ROOT / "config" / "scoring_weights.yaml"

#: The five scoring dimensions, in their canonical order.
DIMENSIONS: tuple[str, ...] = ("carbs", "sugar", "fiber", "gi", "cooking_method")

#: Source vocabulary for nutrition values.
SOURCE_TFDA = "TFDA"
SOURCE_USDA = "USDA"
SOURCE_TYPE_INFERRED = "type-inferred"
SOURCE_MODEL_DERIVED = "model-derived"
SOURCE_NONE = "none"  # no source exists (only GI in V1)

#: Confidence vocabulary for nutrition values.
CONFIDENCE_MEASURED = "Measured"
CONFIDENCE_ESTIMATED = "Estimated"
CONFIDENCE_UNKNOWN = "Unknown"

VALID_SOURCES = (SOURCE_TFDA, SOURCE_USDA, SOURCE_TYPE_INFERRED, SOURCE_MODEL_DERIVED, SOURCE_NONE)
VALID_CONFIDENCES = (CONFIDENCE_MEASURED, CONFIDENCE_ESTIMATED, CONFIDENCE_UNKNOWN)

#: Every tunable lives in the configuration file; these are the keys that must
#: be present.  A missing key is a hard error, never a silent default.
REQUIRED_SECTIONS: Mapping[str, tuple[str, ...]] = {
    "light_thresholds": ("suitable_at", "caution_at"),
    # the cooking_method dimension is computed by the rule table, not by a band table
    "dimension_bands": ("carbs", "sugar", "fiber", "gi"),
    "cooking_rules": (
        "oil_penalty_per_g",
        "oil_penalty_max",
        "oil_free_threshold_g",
        "method_penalties",
        "method_bonuses",
        "rules",
    ),
    "nutrition": (
        "added_sugar_sources",
        "added_sugar_note",
        "oil_ingredients",
        "broth_ingredients",
        "dry_weight_ingredients",
    ),
    "sorting": (
        "w",
        "price_tier_to_p",
        "price_tier_note",
        "distance_reference_m",
        "confidence_to_c",
        "preference_match_score",
        "preference_default_score",
        "dislike_penalty",
        "budget_twd_to_max_price_tier",
        "budget_note",
    ),
    "clinical": ("allergen_map", "allergen_note"),
    "phfai": ("radius_m", "min_denominator", "min_coverage"),
    "coverage": ("core_genres", "core_label", "genre_label"),
}


class ConfigError(RuntimeError):
    """Raised when the scoring configuration is missing or invalid."""


@dataclass(frozen=True)
class Weights:
    """The scoring configuration, loaded from ``config/scoring_weights.yaml``.

    ``weights`` holds the five dimension weights.  The remaining sections
    (thresholds, band tables, sorting constants, ...) are carried along so the
    whole engine is driven by exactly one file.
    """

    version: str
    source: str
    updated_at: str
    weights: Mapping[str, float]
    path: str
    raw: Mapping[str, Any] = field(repr=False, default_factory=dict)

    # -- accessors for the other configuration sections --------------------- #
    @property
    def light_thresholds(self) -> Mapping[str, Any]:
        return self.raw["light_thresholds"]

    @property
    def dimension_bands(self) -> Mapping[str, Any]:
        return self.raw["dimension_bands"]

    @property
    def cooking_rules(self) -> Mapping[str, Any]:
        return self.raw["cooking_rules"]

    @property
    def nutrition(self) -> Mapping[str, Any]:
        return self.raw["nutrition"]

    @property
    def sorting(self) -> Mapping[str, Any]:
        return self.raw["sorting"]

    @property
    def clinical(self) -> Mapping[str, Any]:
        return self.raw["clinical"]

    @property
    def phfai(self) -> Mapping[str, Any]:
        return self.raw["phfai"]

    @property
    def coverage(self) -> Mapping[str, Any]:
        return self.raw["coverage"]

    def renormalized(self, available: set[str]) -> dict[str, float]:
        """Re-normalise the weights over *available* dimensions.

        Missing dimensions are dropped and the remaining weights are rescaled
        so that they sum to 1.  A missing dimension must never be substituted
        by 0 or 1 (that would systematically bias the score).
        """
        selected = {name: float(self.weights[name]) for name in available if name in self.weights}
        total = sum(selected.values())
        if total <= 0:
            raise ConfigError(
                f"weights for {sorted(selected)} sum to {total}; cannot renormalise "
                f"(config: {self.path})"
            )
        return {name: value / total for name, value in selected.items()}

    def to_metadata(self) -> dict[str, str]:
        """Metadata attached to every outward-facing result."""
        return {
            "weights_version": self.version,
            "weights_source": self.source,
            "weights_updated_at": self.updated_at,
        }


def _require(mapping: Mapping[str, Any], key: str, path: Path) -> Any:
    if key not in mapping or mapping[key] is None:
        raise ConfigError(f"missing required configuration field {key!r} in {path}")
    return mapping[key]


def load_config(path: str | Path | None = None) -> dict[str, Any]:
    """Load and validate the configuration file, returning the raw mapping."""
    config_path = Path(path) if path is not None else DEFAULT_CONFIG_PATH
    if not config_path.exists():
        raise ConfigError(
            f"scoring configuration not found: {config_path}\n"
            "       Expected the weights file to live at config/scoring_weights.yaml."
        )
    try:
        text = config_path.read_text(encoding="utf-8")
    except OSError as exc:
        raise ConfigError(f"cannot read scoring configuration {config_path}: {exc}") from exc
    try:
        data = safe_load(text)
    except YamlError as exc:
        raise ConfigError(f"cannot parse scoring configuration {config_path}: {exc}") from exc
    if not isinstance(data, dict):
        raise ConfigError(f"scoring configuration {config_path} must be a mapping, got {type(data).__name__}")
    for key in ("version", "source", "updated_at", "weights"):
        _require(data, key, config_path)
    weights = data["weights"]
    if not isinstance(weights, dict):
        raise ConfigError(f"'weights' in {config_path} must be a mapping")
    missing = [name for name in DIMENSIONS if name not in weights or weights[name] is None]
    if missing:
        raise ConfigError(
            f"missing dimension weights {missing} in {config_path}; "
            f"required dimensions are {list(DIMENSIONS)}"
        )
    for name in DIMENSIONS:
        try:
            weights[name] = float(weights[name])
        except (TypeError, ValueError) as exc:
            raise ConfigError(f"weight {name!r} in {config_path} is not a number: {weights[name]!r}") from exc
    for section, keys in REQUIRED_SECTIONS.items():
        block = _require(data, section, config_path)
        if not isinstance(block, dict):
            raise ConfigError(f"section {section!r} in {config_path} must be a mapping")
        for key in keys:
            if key not in block:
                raise ConfigError(f"missing required configuration field {section}.{key} in {config_path}")
    if "restaurant" in data:
        restaurant = data["restaurant"]
        if not isinstance(restaurant, dict):
            raise ConfigError(f"section 'restaurant' in {config_path} must be a mapping")
        for key in ("degraded_light_cap_enabled", "degraded_dish_ratio_threshold"):
            if key not in restaurant:
                raise ConfigError(
                    f"missing required configuration field restaurant.{key} in {config_path}"
                )
    # YAML turns ``1:`` into an int key and ``null:`` into a None key; the
    # engine always looks the tables up by their string key.
    for table in (
        data["sorting"]["price_tier_to_p"],
        data["sorting"]["budget_twd_to_max_price_tier"],
        data["sorting"]["confidence_to_c"],
        data["clinical"]["allergen_map"],
    ):
        for key in list(table):
            table["null" if key is None else str(key)] = table.pop(key)
    for name in ("carbs", "sugar", "fiber", "gi"):
        band = data["dimension_bands"][name]
        if not isinstance(band, dict) or "direction" not in band or "points" not in band:
            raise ConfigError(
                f"dimension_bands.{name} in {config_path} must define 'direction' and 'points'"
            )
    return data


def load_weights(path: str | Path | None = None) -> Weights:
    """Load the scoring weights (and the rest of the configuration).

    Raises :class:`ConfigError` when the file is missing, unparsable, or is
    missing any required field.  There are no fallback defaults: a missing
    configuration must never silently change the scoring behaviour.
    """
    config_path = Path(path) if path is not None else DEFAULT_CONFIG_PATH
    data = load_config(config_path)
    return Weights(
        version=str(data["version"]),
        source=str(data["source"]),
        updated_at=str(data["updated_at"]),
        weights={name: float(data["weights"][name]) for name in DIMENSIONS},
        path=str(config_path),
        raw=data,
    )


@lru_cache(maxsize=1)
def default_weights() -> Weights:
    """The default configuration, cached for the hot paths.

    Use :func:`load_weights` when a specific (or edited) file must be read.
    """
    return load_weights()
