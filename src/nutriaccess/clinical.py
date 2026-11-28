"""Clinical hard constraints (過敏／每餐醣類上限／每餐鈉上限).

Hard constraints are checked **before** any ranking and can never be offset
by a high score:

* an allergen hit excludes the dish;
* exceeding the per-meal carbohydrate cap excludes the dish;
* exceeding the sodium cap excludes the dish;
* a limit that has **not** been set must not be reported as "compliant" — the
  result is 「待確認」 (unknown);
* an allergen that cannot be mapped to ingredients is reported as unknown as
  well (we must never claim a dish is allergen-free).
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Mapping, Sequence

from .data import Meal, Patient
from .weights import Weights, default_weights

STATUS_OK = "ok"
STATUS_VIOLATED = "violated"
STATUS_UNKNOWN = "unknown"

#: Codes used in the exclusion statistics.
CODE_ALLERGEN = "allergen"
CODE_CARB_CAP = "carb_cap"
CODE_SODIUM_CAP = "sodium_cap"


@dataclass(frozen=True)
class ConstraintCheck:
    code: str
    label_zh: str
    status: str
    reason: str

    @property
    def ok(self) -> bool:
        return self.status == STATUS_OK

    @property
    def violated(self) -> bool:
        return self.status == STATUS_VIOLATED

    def to_dict(self) -> dict[str, Any]:
        return {
            "code": self.code,
            "label_zh": self.label_zh,
            "status": self.status,
            "reason": self.reason,
        }


@dataclass(frozen=True)
class HardCheck:
    """The outcome of the hard-constraint evaluation."""

    status: str
    checks: tuple[ConstraintCheck, ...]
    reasons: tuple[str, ...]

    @property
    def violated(self) -> bool:
        return self.status == STATUS_VIOLATED

    @property
    def ok(self) -> bool:
        """True only when every check passed (never asserted for unknown caps)."""
        return self.status == STATUS_OK

    @property
    def unknown(self) -> bool:
        return self.status == STATUS_UNKNOWN

    @property
    def exclusion_reason(self) -> str | None:
        """The reason a dish is excluded, or ``None`` when it is not excluded."""
        for check in self.checks:
            if check.violated:
                return check.reason
        return None

    @property
    def pending_reasons(self) -> tuple[str, ...]:
        """Reasons that must be surfaced as 「待確認」."""
        return tuple(check.reason for check in self.checks if check.status == STATUS_UNKNOWN)

    def to_dict(self) -> dict[str, Any]:
        return {
            "status": self.status,
            "checks": [check.to_dict() for check in self.checks],
            "reasons": list(self.reasons),
        }


def _allergen_map(config: Weights) -> Mapping[str, Sequence[str]]:
    return config.clinical.get("allergen_map", {})


def _lookup_allergen(name: str, config: Weights) -> tuple[list[str] | None, str]:
    """Map an allergy name to ingredient keys.

    Returns ``(keys, note)``; ``keys is None`` means the allergen is not
    covered by the mapping table, so the check cannot be performed.
    """
    mapping = _allergen_map(config)
    normalised = name.strip()
    if normalised in mapping:
        return list(mapping[normalised]), "exact"
    for key, values in mapping.items():
        if key in normalised or normalised in key:
            return list(values), "fuzzy"
    return None, "unmapped"


def evaluate_hard_constraints(
    patient: Patient,
    meal: Meal,
    weights: Weights | None = None,
    ingredient_names: Mapping[str, str] | None = None,
) -> HardCheck:
    """Evaluate the clinical hard constraints of *meal* for *patient*.

    The result is ``ok`` / ``violated`` / ``unknown``.  ``unknown`` means a
    limit (or an allergen) is not covered by the synthetic record, so no
    compliance may be claimed — only 「待確認」.
    """
    config = weights or default_weights()
    checks: list[ConstraintCheck] = []

    # --- allergens / contraindications ----------------------------------- #
    if not patient.allergies:
        checks.append(
            ConstraintCheck(
                code=CODE_ALLERGEN,
                label_zh="過敏／禁忌",
                status=STATUS_OK,
                reason="合成病歷未登錄過敏或禁忌（待確認時以醫療團隊設定為準）。",
            )
        )
    else:
        hits: list[str] = []
        unmapped: list[str] = []
        for allergy in patient.allergies:
            keys, mode = _lookup_allergen(allergy, config)
            if keys is None:
                unmapped.append(allergy)
                continue
            matched = [key for key in keys if key in meal.ingredient_keys]
            if matched:
                names = ", ".join(
                    (ingredient_names or {}).get(key, key) for key in matched
                )
                hits.append(f"{allergy}（{names}）")
        if hits:
            checks.append(
                ConstraintCheck(
                    code=CODE_ALLERGEN,
                    label_zh="過敏／禁忌",
                    status=STATUS_VIOLATED,
                    reason="命中過敏／禁忌：" + "、".join(hits) + "。",
                )
            )
        elif unmapped:
            checks.append(
                ConstraintCheck(
                    code=CODE_ALLERGEN,
                    label_zh="過敏／禁忌",
                    status=STATUS_UNKNOWN,
                    reason=(
                        "過敏原 " + "、".join(unmapped) + " 未建置成分對應，"
                        "無法確認是否含有（待確認），不得宣稱不含。"
                    ),
                )
            )
        else:
            checks.append(
                ConstraintCheck(
                    code=CODE_ALLERGEN,
                    label_zh="過敏／禁忌",
                    status=STATUS_OK,
                    reason="成分明細未命中已登錄的過敏／禁忌成分。",
                )
            )

    # --- per-meal carbohydrate cap --------------------------------------- #
    cap = patient.carbs_limit_g_per_meal
    if cap is None:
        checks.append(
            ConstraintCheck(
                code=CODE_CARB_CAP,
                label_zh="每餐醣類上限",
                status=STATUS_UNKNOWN,
                reason="每餐醣類上限尚未設定（待確認），不得宣稱符合。",
            )
        )
    elif meal.est_carbs_g > cap:
        checks.append(
            ConstraintCheck(
                code=CODE_CARB_CAP,
                label_zh="每餐醣類上限",
                status=STATUS_VIOLATED,
                reason=f"醣類 {meal.est_carbs_g:.0f} g 超過每餐上限 {cap:.0f} g。",
            )
        )
    else:
        checks.append(
            ConstraintCheck(
                code=CODE_CARB_CAP,
                label_zh="每餐醣類上限",
                status=STATUS_OK,
                reason=f"醣類 {meal.est_carbs_g:.0f} g 低於每餐上限 {cap:.0f} g。",
            )
        )

    # --- sodium cap ------------------------------------------------------- #
    sodium_cap = patient.sodium_limit_mg
    if sodium_cap is None:
        checks.append(
            ConstraintCheck(
                code=CODE_SODIUM_CAP,
                label_zh="每餐鈉上限",
                status=STATUS_UNKNOWN,
                reason="每餐鈉上限尚未設定（待確認），不得宣稱符合。",
            )
        )
    elif meal.est_sodium_mg > sodium_cap:
        checks.append(
            ConstraintCheck(
                code=CODE_SODIUM_CAP,
                label_zh="每餐鈉上限",
                status=STATUS_VIOLATED,
                reason=f"鈉 {meal.est_sodium_mg:.0f} mg 超過每餐上限 {sodium_cap:.0f} mg。",
            )
        )
    else:
        checks.append(
            ConstraintCheck(
                code=CODE_SODIUM_CAP,
                label_zh="每餐鈉上限",
                status=STATUS_OK,
                reason=f"鈉 {meal.est_sodium_mg:.0f} mg 低於每餐上限 {sodium_cap:.0f} mg。",
            )
        )

    if any(check.violated for check in checks):
        status = STATUS_VIOLATED
    elif any(check.status == STATUS_UNKNOWN for check in checks):
        status = STATUS_UNKNOWN
    else:
        status = STATUS_OK

    reasons = tuple(check.reason for check in checks)
    return HardCheck(status=status, checks=tuple(checks), reasons=reasons)
