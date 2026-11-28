#!/usr/bin/env python3
"""Generate the synthetic simulated patients used by the research layer.

    python scripts/build_patients.py            # -> data/processed/simulated_patients.csv

**Every row is a synthetic simulation.**  No real medical record, no personal
identifier and no recruitment data is used: this project has no IRB path, so
the file only exists to demonstrate the *method* (clinical hard constraints,
ranking and PHFAI) on synthetic scenarios（模擬情境）.

The output lives under ``data/processed/`` which is **not** version controlled
(see ``docs/data_provenance.md``); this script is the reproducible source.

**Determinism**: the patient table below is a fixed, hand-written list.  No
randomness, no clock and no environment input is involved, so the same table
always produces a byte-identical ``simulated_patients.csv`` (same sha256 on
every rebuild).  ``scripts/build_processed.py`` calls :func:`write_patients`
at the end of its run so that one command rebuilds the whole processed
dataset, including the synthetic patients.
"""

from __future__ import annotations

import csv
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
PROCESSED_DIR = REPO_ROOT / "data" / "processed"
OUT_CSV = PROCESSED_DIR / "simulated_patients.csv"

HEADER = [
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
    "disliked",
    "preferences",
    "notes",
]

NOTE_PREFIX = "合成模擬，用於初審示範"

# patient_id, group, age_band, hba1c, carbs cap, sodium cap, budget, walk,
# meal windows, allergies, disliked, preferences
PATIENTS: list[tuple[str, str, str, str, str, str, str, str, str, str, str, str]] = [
    # ---- 大學生試點 (10) -------------------------------------------------- #
    ("P001", "大學生試點", "18-22", "", "", "1500", "80", "300", "lunch|dinner", "", "辣", "Bento|Light"),
    ("P002", "大學生試點", "18-22", "", "", "1500", "120", "500", "lunch|dinner", "", "", "Bento|Noodles"),
    ("P003", "大學生試點", "18-22", "", "60", "1500", "80", "300", "lunch|dinner", "海鮮", "", "Chinese|Noodles"),
    ("P004", "大學生試點", "19-21", "", "45", "1200", "120", "500", "lunch|dinner", "", "內臟", "Bento|Japanese"),
    ("P005", "大學生試點", "20-22", "", "", "1500", "120", "800", "lunch|dinner|night", "麩質不耐", "", "Bento|Chinese"),
    ("P006", "大學生試點", "21-23", "", "80", "2000", "160", "500", "lunch|dinner", "", "", "Japanese|Steak"),
    ("P007", "大學生試點", "19-22", "", "", "1500", "120", "300", "lunch|dinner", "海鮮|麩質不耐", "", "Light|Bento"),
    ("P008", "大學生試點", "22-24", "", "60", "1500", "200", "800", "lunch|dinner|night", "", "辣", "Bento|Buffet"),
    ("P009", "大學生試點", "20-23", "", "45", "1200", "80", "500", "lunch|dinner", "", "", "Vegetarian|Light"),
    ("P010", "大學生試點", "21-24", "", "", "1500", "160", "300", "lunch|dinner", "", "", "Cafe|Breakfast"),
    # ---- 糖尿病前期／第二型糖尿病 (8) ------------------------------------ #
    ("P011", "糖尿病前期／第二型糖尿病", "31-40", "5.9", "60", "1500", "160", "500", "lunch|dinner", "", "", "Bento|Light"),
    ("P012", "糖尿病前期／第二型糖尿病", "41-50", "6.3", "45", "1200", "120", "300", "lunch|dinner", "", "辣", "Bento|Chinese"),
    ("P013", "糖尿病前期／第二型糖尿病", "45-55", "6.8", "60", "1000", "120", "500", "lunch|dinner", "海鮮", "", "Light|Japanese"),
    ("P014", "糖尿病前期／第二型糖尿病", "51-60", "7.4", "45", "1000", "80", "300", "lunch|dinner", "", "內臟", "Bento|Vegetarian"),
    ("P015", "糖尿病前期／第二型糖尿病", "36-45", "6.5", "80", "1500", "200", "800", "lunch|dinner|night", "麩質不耐", "", "Chinese|Noodles"),
    ("P016", "糖尿病前期／第二型糖尿病", "55-65", "8.1", "45", "1200", "160", "500", "lunch|dinner", "", "", "Bento|Light"),
    ("P017", "糖尿病前期／第二型糖尿病", "40-50", "7.0", "", "1000", "120", "300", "lunch|dinner", "", "辣", "Bento|Noodles"),
    ("P018", "糖尿病前期／第二型糖尿病", "58-68", "7.9", "", "1200", "200", "800", "lunch|dinner", "海鮮", "", "Steak|Light"),
    # ---- 對照／其他 (7) ---------------------------------------------------- #
    ("P019", "對照／其他", "26-30", "", "80", "2000", "160", "500", "lunch|dinner", "", "", "Bento|Chinese"),
    ("P020", "對照／其他", "31-38", "", "60", "2000", "200", "800", "lunch|dinner|night", "", "辣", "Japanese|Italian"),
    ("P021", "對照／其他", "22-28", "", "", "2000", "80", "300", "lunch|dinner", "麩質不耐", "", "Light|Cafe"),
    ("P022", "對照／其他", "41-49", "", "", "1500", "120", "500", "lunch|dinner", "", "", "Bento|Japanese"),
    ("P023", "對照／其他", "33-40", "", "45", "1500", "160", "800", "lunch|dinner", "海鮮", "", "Chinese|Noodles"),
    ("P024", "對照／其他", "29-36", "", "60", "2000", "200", "300", "lunch|dinner", "", "內臟", "Buffet|Bento"),
    ("P025", "對照／其他", "45-55", "", "80", "1500", "120", "500", "lunch|dinner|night", "", "", "Vegetarian|Light"),
]


def build_rows() -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    for entry in PATIENTS:
        (
            patient_id,
            group,
            age_band,
            hba1c,
            carbs_cap,
            sodium_cap,
            budget,
            walk,
            windows,
            allergies,
            disliked,
            preferences,
        ) = entry
        notes = (
            f"{NOTE_PREFIX}：非真實病歷、無個資，用於模擬情境下的引擎示範與方法驗證；"
            "每餐醣類上限留空者代表醫療團隊尚未設定（待確認）。"
        )
        rows.append(
            {
                "patient_id": patient_id,
                "group": group,
                "age_band": age_band,
                "hba1c": hba1c,
                "carbs_limit_g_per_meal": carbs_cap,
                "sodium_limit_mg": sodium_cap,
                "budget_twd": budget,
                "max_walk_m": walk,
                "meal_windows": windows,
                "allergies": allergies,
                "disliked": disliked,
                "preferences": preferences,
                "notes": notes,
            }
        )
    return rows


def write_patients(out_csv: Path = OUT_CSV) -> list[dict[str, str]]:
    """Write the synthetic patients to ``out_csv`` and return the written rows.

    The output is a pure function of the fixed :data:`PATIENTS` table, so
    repeated calls with the same table produce byte-identical files.
    """
    out_csv.parent.mkdir(parents=True, exist_ok=True)
    rows = build_rows()
    with out_csv.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=HEADER)
        writer.writeheader()
        writer.writerows(rows)
    return rows


def main() -> int:
    rows = write_patients(OUT_CSV)

    groups: dict[str, int] = {}
    for row in rows:
        groups[row["group"]] = groups.get(row["group"], 0) + 1
    unset_caps = sum(1 for row in rows if not row["carbs_limit_g_per_meal"])
    print(f"wrote {OUT_CSV} ({len(rows)} rows)")
    for group, count in groups.items():
        print(f"  - {group}: {count}")
    print(f"  - 每餐醣類上限留空（待確認）: {unset_caps} 組")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
