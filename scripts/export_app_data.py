#!/usr/bin/env python3
"""Export the offline app data package (JSON) into ``data/export/``.

    python scripts/export_app_data.py --out data/export/

The package is what the Flutter app ships with: restaurants, dish templates
with their five-dimension fields and provenance, the nutrition reference, the
user-condition defaults, the weights table and the start points.  The app only
*consumes* this package; it never calls this engine.

The export is not version controlled (``data/`` is git-ignored).  The schema is
documented in ``docs/app_data_schema.md``.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SRC_DIR = REPO_ROOT / "src"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from nutriaccess.export import export_app_data  # noqa: E402
from nutriaccess.weights import load_weights  # noqa: E402


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="匯出 App 離線資料包（JSON）")
    parser.add_argument("--out", default="data/export", help="輸出目錄（預設 data/export）")
    parser.add_argument("--config", default=None, help="權重設定檔（預設 config/scoring_weights.yaml）")
    args = parser.parse_args(argv)

    weights = load_weights(args.config)
    files = export_app_data(args.out, config=weights)
    print(f"匯出完成｜權重版本 {weights.version}（{weights.source}）｜設定檔 {weights.path}")
    for name, path in files.items():
        print(f"  - {path}（{path.stat().st_size} bytes）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
