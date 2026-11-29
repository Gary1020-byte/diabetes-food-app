#!/usr/bin/env python3
"""Read the goal profiles and derive the personal weights (the Python side).

The research layer (``src/nutriaccess/``) is **not** modified: this module
lives in ``app/tool/`` and only uses the public API of the engine.  The YAML
subset parser is a small local one — the same subset the Dart parser reads
(``app/lib/domain/util/yaml_mini.dart``): nested maps, inline flow mappings
(``{key: value}``), inline lists, scalars and ``#`` comments.

What it does
------------
1. reads ``config/goal_profiles.yaml`` (the file the app reads from
   ``assets/config/goal_profiles.yaml`` — byte for byte the same);
2. derives the personal weights with the **four steps of the spec §13.3**
   (clone → add the delta → normalise to a sum of 1.0 → source and versions),
   in the same order and with the same floating point guard as the Dart
   implementation, so both sides produce the very same numbers;
3. computes the personalised PHFAI (the spec §13.4): the numerator only keeps
   the dishes whose **personal score is at least the median** of the scores of
   the life circle.

Nothing here calls the network and nothing writes into the research layer.
"""

from __future__ import annotations

import statistics
from dataclasses import replace
from pathlib import Path
from typing import Any, Iterable, Mapping, Sequence

#: The five dimensions, in their canonical order (the sum order matters).
DIMENSION_ORDER: tuple[str, ...] = ("carbs", "sugar", "fiber", "gi", "cooking_method")

#: The repository copy of the goal configuration.
REPO_ROOT = Path(__file__).resolve().parents[2]
GOAL_PROFILES_PATH = REPO_ROOT / "config" / "goal_profiles.yaml"

#: The tolerance of the normalisation guard (the sum is already 1.0).
NORMALISATION_EPSILON = 1e-12


class GoalProfileError(RuntimeError):
    """Raised when the goal configuration is missing or incomplete."""


# --------------------------------------------------------------------------- #
# a minimal YAML-subset parser (the same subset the Dart parser reads)
# --------------------------------------------------------------------------- #
def _strip_comment(raw: str) -> str:
    out: list[str] = []
    quote: str | None = None
    for char in raw:
        if quote:
            out.append(char)
            if char == quote:
                quote = None
            continue
        if char in "\"'":
            quote = char
            out.append(char)
            continue
        if char == "#":
            break
        out.append(char)
    return "".join(out).rstrip()


def _tokenize(text: str) -> list[tuple[int, str]]:
    tokens: list[tuple[int, str]] = []
    for raw in text.splitlines():
        line = _strip_comment(raw)
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip(" "))
        tokens.append((indent, line.strip()))
    return tokens


def _split_key(text: str) -> tuple[str, str]:
    quote: str | None = None
    for index, char in enumerate(text):
        if quote:
            if char == quote:
                quote = None
            continue
        if char in "\"'":
            quote = char
            continue
        if char == ":":
            key = text[:index].strip()
            if len(key) >= 2 and key[0] == key[-1] and key[0] in "\"'":
                key = key[1:-1]
            return key, text[index + 1 :].strip()
    raise GoalProfileError(f"expected 'key: value' but got: {text}")


def _split_top_level(text: str, separator: str = ",") -> list[str]:
    parts: list[str] = []
    depth = 0
    quote: str | None = None
    current: list[str] = []
    for char in text:
        if quote:
            current.append(char)
            if char == quote:
                quote = None
            continue
        if char in "\"'":
            quote = char
            current.append(char)
            continue
        if char in "[{":
            depth += 1
        elif char in "]}":
            depth -= 1
        if char == separator and depth == 0:
            parts.append("".join(current).strip())
            current = []
            continue
        current.append(char)
    tail = "".join(current).strip()
    if tail or parts:
        parts.append(tail)
    return [part for part in parts if part]


def _parse_scalar(text: str) -> Any:
    value = text.strip()
    if not value:
        return None
    if value.startswith("{"):
        if not value.endswith("}"):
            raise GoalProfileError(f"unterminated flow mapping: {text}")
        inner = value[1:-1].strip()
        mapping: dict[str, Any] = {}
        if not inner:
            return mapping
        for part in _split_top_level(inner):
            key, rest = _split_key(part)
            mapping[key] = _parse_scalar(rest)
        return mapping
    if value.startswith("["):
        if not value.endswith("]"):
            raise GoalProfileError(f"unterminated inline list: {text}")
        inner = value[1:-1].strip()
        if not inner:
            return []
        return [_parse_scalar(part) for part in _split_top_level(inner)]
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    lowered = value.lower()
    if lowered in ("null", "~"):
        return None
    if lowered == "true":
        return True
    if lowered == "false":
        return False
    try:
        return int(value)
    except ValueError:
        pass
    try:
        return float(value)
    except ValueError:
        pass
    return value


class _Parser:
    """The block parser of the YAML subset."""

    def __init__(self, tokens: list[tuple[int, str]]) -> None:
        self.tokens = tokens
        self.index = 0

    def parse(self) -> Any:
        if not self.tokens:
            return None
        value = self._parse_block(self.tokens[0][0])
        if self.index != len(self.tokens):
            raise GoalProfileError(
                f"could not parse the configuration near: {self.tokens[self.index][1]}"
            )
        return value

    def _parse_block(self, indent: int) -> Any:
        if self.index >= len(self.tokens):
            return None
        if self.tokens[self.index][1].startswith("- "):
            return self._parse_list(indent)
        return self._parse_map(indent)

    def _parse_map(self, indent: int) -> dict[str, Any]:
        result: dict[str, Any] = {}
        while self.index < len(self.tokens):
            token_indent, text = self.tokens[self.index]
            if token_indent < indent:
                break
            if token_indent > indent:
                raise GoalProfileError(f"unexpected indentation at {text}")
            if text.startswith("- "):
                break
            key, rest = _split_key(text)
            if not rest:
                if self.index + 1 < len(self.tokens) and self.tokens[self.index + 1][0] > indent:
                    child_indent = self.tokens[self.index + 1][0]
                    self.index += 1
                    result[key] = self._parse_block(child_indent)
                else:
                    self.index += 1
                    result[key] = None
            else:
                result[key] = _parse_scalar(rest)
                self.index += 1
        return result

    def _parse_list(self, indent: int) -> list[Any]:
        result: list[Any] = []
        while self.index < len(self.tokens):
            token_indent, text = self.tokens[self.index]
            if token_indent < indent:
                break
            if token_indent > indent:
                raise GoalProfileError(f"unexpected indentation at {text}")
            if not text.startswith("- "):
                break
            item_text = text[2:].strip()
            if ":" in item_text and not item_text.startswith("["):
                child_indent = token_indent + 2
                sub_tokens = [(child_indent, item_text)]
                self.index += 1
                while self.index < len(self.tokens) and self.tokens[self.index][0] > token_indent:
                    sub_tokens.append(self.tokens[self.index])
                    self.index += 1
                result.append(_Parser(sub_tokens)._parse_map(child_indent))
            else:
                result.append(_parse_scalar(item_text))
                self.index += 1
        return result


def parse_yaml_subset(text: str) -> Any:
    """Parse *text* as the YAML subset the project uses."""
    return _Parser(_tokenize(text)).parse()


# --------------------------------------------------------------------------- #
# the goal profiles
# --------------------------------------------------------------------------- #
def load_goal_profiles(path: Path | str | None = None) -> dict[str, Any]:
    """Read and validate the goal configuration."""
    config_path = Path(path) if path is not None else GOAL_PROFILES_PATH
    if not config_path.exists():
        raise GoalProfileError(f"the goal configuration is missing: {config_path}")
    data = parse_yaml_subset(config_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise GoalProfileError(f"the goal configuration must be a mapping: {config_path}")
    for key in ("version", "source", "updated_at", "base_weights_ref", "goals"):
        if key not in data or data[key] is None:
            raise GoalProfileError(
                f"missing required configuration field {key!r} in {config_path}"
            )
    if not isinstance(data["goals"], dict):
        raise GoalProfileError(f"'goals' in {config_path} must be a mapping")
    for goal_id, goal in data["goals"].items():
        if not isinstance(goal, dict):
            raise GoalProfileError(f"goal {goal_id!r} must be a mapping")
        for key in ("label", "description"):
            if key not in goal or goal[key] is None:
                raise GoalProfileError(f"missing required field {key!r} in goal {goal_id!r}")
        delta = goal.get("weight_delta")
        if delta is not None and not isinstance(delta, dict):
            raise GoalProfileError(f"'weight_delta' of goal {goal_id!r} must be a mapping")
    return data


def compose_weights(base, goal_ids: Sequence[str], profiles: Mapping[str, Any], updated_at: str):
    """Derive the personal weights (the four steps of the spec §13.3).

    The order of the operations and the floating point guard are the ones of
    the Dart implementation, so both sides derive the very same numbers.
    """
    values: dict[str, float | None] = {name: base.weights.get(name) for name in DIMENSION_ORDER}

    # --- 2. the delta of every picked goal -------------------------------- #
    goals = profiles.get("goals") or {}
    for goal_id in goal_ids:
        goal = goals.get(goal_id)
        if goal is None:
            continue
        for dimension, delta in (goal.get("weight_delta") or {}).items():
            current = values.get(dimension)
            if current is None:
                continue
            values[dimension] = current + float(delta)

    # --- 3. normalise: the sum of the known weights is 1.0 ----------------- #
    total = 0.0
    for name in DIMENSION_ORDER:
        value = values[name]
        if value is not None:
            total += value
    if total <= 0:
        raise GoalProfileError(f"the weights sum to {total}; cannot normalise them")
    already_normalised = abs(total - 1.0) <= NORMALISATION_EPSILON
    normalised = {
        name: (value if already_normalised else value / total)
        for name, value in values.items()
        if value is not None
    }

    # --- 4. the source, the versions and the time ------------------------- #
    source = (
        "個人化推導（依你的勾選："
        + "、".join(goal_ids)
        + "）＋暫用值・待營養師顧問核定"
    )
    version = f"{base.version}+{profiles['version']}"
    return replace(
        base,
        version=version,
        source=source,
        updated_at=updated_at,
        weights=normalised,
    )


def personalised_phfai(
    patient,
    origin,
    restaurants: Sequence[Any],
    meals: Sequence[Any],
    weights,
    score_meal,
    circle_candidates,
    evaluate_candidates,
    load_nutrition,
) -> dict[str, Any]:
    """The PHFAI of a personalised run (the spec §13.4).

    The numerator keeps the dishes that pass the hard constraints **and**
    whose personal score is at least the median of the scores of the life
    circle; the denominator stays the number of collected dishes.
    """
    radius = float(weights.phfai["radius_m"])
    min_denominator = int(weights.phfai["min_denominator"])
    min_coverage = float(weights.phfai["min_coverage"])

    candidates = circle_candidates(origin, restaurants, meals, radius)
    names = {row.ingredient_key: row.name_zh for row in load_nutrition()}
    accessible, excluded, excluded_dishes = evaluate_candidates(
        patient, candidates, weights, names
    )

    scores: dict[str, float | None] = {}
    for candidate in candidates:
        score = score_meal(candidate.meal, weights)
        scores[candidate.meal.meal_id] = score.composite_score

    values = [value for value in scores.values() if value is not None]
    median = statistics.median(values) if values else 0.0
    kept = [
        candidate
        for candidate in accessible
        if scores.get(candidate.meal.meal_id) is not None
        and scores[candidate.meal.meal_id] >= median
    ]

    denominator = len(candidates)
    numerator = len(kept)
    excluded["personalized_score"] = excluded.get("personalized_score", 0) + (
        len(accessible) - numerator
    )
    excluded_dishes += len(accessible) - numerator

    if denominator == 0:
        status = "insufficient_data"
        phfai_value = None
        note = "資料不足：生活圈內沒有已收錄餐點。"
    elif denominator < min_denominator:
        status = "insufficient_data"
        phfai_value = None
        note = f"資料不足：生活圈內餐點樣本過少（|M|={denominator} < {min_denominator}）。"
    else:
        status = "ok"
        phfai_value = round(100.0 * numerator / denominator, 2)
        note = (
            f"PHFAI = 100 × |A| / |M| = 100 × {numerator} / {denominator} = {phfai_value:.2f}。"
            f" 個人化規則：|A| 另取「個人化分數 ≥ 該生活圈分數中位數 {median}」的餐點。"
        )

    evaluable = sum(
        1
        for candidate in candidates
        if score_meal(candidate.meal, weights).data_sufficiency != "insufficient"
    )
    coverage = round(evaluable / denominator, 4) if denominator else 0.0

    return {
        "status": status,
        "numerator": numerator,
        "denominator": denominator,
        "phfai": phfai_value,
        "coverage": coverage,
        "low_coverage": coverage < min_coverage,
        "median": median,
        "note": note,
        "excluded_by_reason": dict(excluded, excluded_dishes=excluded_dishes),
    }
