"""Open every demo page in a real browser and print what it renders.

    cd web
    ../.venv/bin/python tools/check_pages.py --base-url http://127.0.0.1:8010

Used as the "actually open every page" evidence for the review: it fails loudly
when a page shows an error instead of content.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

PAGES = [
    ("/", "地圖首頁", ".marker"),
    ("/list", "餐廳列表", "#rows tr"),
    ("/detail/R003", "餐廳詳情", ".dish-row"),
    ("/phfai", "PHFAI／取得缺口", ".stat"),
]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Check that every demo page renders.")
    parser.add_argument("--base-url", default="http://127.0.0.1:8010")
    args = parser.parse_args(argv)
    base = args.base_url.rstrip("/")

    failures: list[str] = []
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(args=["--no-sandbox"])
        page = browser.new_context(viewport={"width": 1440, "height": 900}).new_page()
        errors: list[str] = []
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        for path, name, selector in PAGES:
            errors.clear()
            page.goto(base + path, wait_until="networkidle")
            try:
                page.wait_for_selector(selector, timeout=20000)
            except Exception:
                failures.append(f"{name} ({path}): selector {selector} not found")
                continue
            if errors:
                failures.append(f"{name} ({path}): JS errors {errors[:2]}")
            body = page.inner_text("body")
            for needle in ("示範版聲明", "暫用權重"):
                if needle not in body:
                    failures.append(f"{name} ({path}): missing '{needle}'")
            print(f"OK  {name:<16} {path:<16} 字數 {len(body)}")
            for line in body.splitlines()[:6]:
                if line.strip():
                    print(f"      | {line.strip()[:110]}")
        browser.close()

    if failures:
        print("FAIL")
        for message in failures:
            print(f"  - {message}")
        return 1
    print("所有頁面皆可正常載入")
    return 0


if __name__ == "__main__":
    sys.exit(main())
