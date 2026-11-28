"""Contract smoke check for the web demo (standard library only).

Start the server first, then::

    cd web
    ../.venv/bin/python tools/smoke_check.py --base-url http://127.0.0.1:8000

Checks the hard rules of the demo:
  * every traffic light carries a Chinese word (never colour only)
  * every nutrition number carries a source and a confidence
  * GI is always "未知" / Unknown
  * PHFAI reports numerator / denominator / coverage, and missing data is a
    string ("資料不足") rather than 0
  * no forbidden dataset names leak into any response
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.request

FORBIDDEN = ("CNFOOD", "ChineseFoodNet", "cfood", "chinesefoodnet")
LIGHT_WORDS = {"適合", "留意", "少吃", "資料不足"}


def get(base_url: str, path: str) -> object:
    with urllib.request.urlopen(base_url.rstrip("/") + path, timeout=30) as response:
        return json.loads(response.read().decode("utf-8"))


def walk_strings(node: object):
    if isinstance(node, dict):
        for value in node.values():
            yield from walk_strings(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk_strings(value)
    elif isinstance(node, str):
        yield node


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Web demo contract smoke check.")
    parser.add_argument("--base-url", default="http://127.0.0.1:8000")
    args = parser.parse_args(argv)
    base = args.base_url.rstrip("/")

    failures: list[str] = []

    def check(condition: bool, message: str) -> None:
        if not condition:
            failures.append(message)

    meta = get(base, "/api/meta")
    check(bool(meta["weights"]["version"]), "meta.weights.version is empty")
    check(bool(meta["weights"]["source"]), "meta.weights.source is empty")
    check(
        "暫用值" in meta["weights"]["source"],
        f"weights.source must say it is provisional: {meta['weights']['source']!r}",
    )
    check(
        meta["engine"]["scoring_backend"] == "engine",
        f"the web demo must use the engine, got {meta['engine']['scoring_backend']!r}",
    )
    check(
        meta["disclaimer"].startswith("示範版使用型別推論資料與暫用權重，非臨床核定結果。"),
        f"disclaimer is not the engine's verbatim string: {meta['disclaimer']!r}",
    )
    check(
        "專家適切性評估列為初審後待補" in meta["disclaimer"],
        "disclaimer must state that the expert evaluation is pending",
    )
    for item in meta["legend"]:
        check(item["label"] in LIGHT_WORDS, f"legend label not a Chinese word: {item['label']!r}")
        check(bool(item["symbol"]), f"legend symbol missing: {item['label']!r}")

    listing = get(base, "/api/restaurants?sort=distance")
    check(len(listing["restaurants"]) == 176, f"expected 176 restaurants, got {len(listing['restaurants'])}")
    for row in listing["restaurants"]:
        check(row["light"]["label"] in LIGHT_WORDS, f"light without text: {row['light']}")
        check(bool(row["light"]["symbol"]), f"light without symbol: {row['restaurant_id']}")
        check(row["distance_m"] is not None, f"missing distance: {row['restaurant_id']}")
        check(bool(row["price_display"]), f"missing price display: {row['restaurant_id']}")

    detail = get(base, "/api/restaurants/R003")
    check(bool(detail["weights_version"]), "detail.weights_version missing")
    check(bool(detail["weights_source"]), "detail.weights_source missing")
    check(bool(detail["dishes"]), "detail has no dishes")
    for dish in detail["dishes"]:
        for dim in dish["dimensions"]:
            check(dim["confidence"] in {"Measured", "Estimated", "Unknown"},
                  f"bad confidence: {dim['confidence']!r}")
            check(bool(dim["display"]), f"dimension without display: {dim['key']}")
            if dim["key"] == "gi":
                check(dim["confidence"] == "Unknown", "GI confidence must be Unknown")
                check(dim["display"] == "未知", f"GI display must be 未知, got {dim['display']!r}")
                check(dim["score"] is None, "GI must not be scored")
            if dim["included"]:
                check(bool(dim["source"]), f"included dimension without source: {dim['key']}")
        check(bool(dish["reasons"]), f"dish without reasons: {dish['meal_id']}")

    phfai = get(base, "/api/phfai")
    for key in ("numerator", "denominator", "coverage"):
        check(phfai[key] is not None, f"phfai.{key} is null")
    check(phfai["denominator"] > 0, "phfai denominator must be the collected dish count")
    check(phfai["numerator"] <= phfai["denominator"], "phfai numerator > denominator")
    gaps = {gap["code"]: gap for gap in phfai["gaps"]}
    for code in ("price", "distance", "choice", "time", "information"):
        check(code in gaps, f"missing access gap: {code}")
    for code, gap in gaps.items():
        if not gap["computable"]:
            check(gap["value"] is None, f"gap {code} is not computable but has a value")
        else:
            check(gap["value"] is not None, f"gap {code} is computable but has no value")
    check(gaps["time"]["value"] is None, "Time Gap must be reported as missing (None)")
    check(gaps["time"]["computable"] is False, "Time Gap must not be computable")
    check(abs(float(gaps["information"]["value"]) - 1.0) < 1e-9,
          f"Information Gap must be 100% (GI always unknown), got {gaps['information']['value']!r}")

    for payload in (meta, listing, detail, phfai):
        for text in walk_strings(payload):
            for bad in FORBIDDEN:
                check(bad not in text, f"forbidden dataset reference found: {bad}")

    if failures:
        print(f"FAIL ({len(failures)})")
        for message in failures:
            print(f"  - {message}")
        return 1

    print("OK — web contract smoke check passed")
    print(f"  restaurants      : {len(listing['restaurants'])}")
    print(f"  dishes (R003)    : {len(detail['dishes'])}")
    print(f"  scoring backend  : {meta['engine']['scoring_backend']} (src/nutriaccess)")
    print(f"  weights          : {meta['weights']['version']} / {meta['weights']['source']}")
    print(f"  phfai            : {phfai['numerator']}/{phfai['denominator']} = {phfai['phfai']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
