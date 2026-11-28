"""Make ``src/`` importable for pytest even when the package is not installed.

    pytest -q                     # works without installing anything
    pip install -e .              # optional: installs the ``nutriaccess`` CLI

The engine itself only needs the Python standard library (PyYAML is used when
present, otherwise a small built-in YAML-subset parser takes over).
"""

from __future__ import annotations

import sys
from pathlib import Path

SRC_DIR = Path(__file__).resolve().parent / "src"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))
