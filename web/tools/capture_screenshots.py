"""Capture the review screenshots of the web demo.

Usage (server must be running)::

    cd web
    ../.venv/bin/python tools/capture_screenshots.py --base-url http://127.0.0.1:8010

Produces ``web/screenshots/*.png`` — the same five screens twice, once for
the desktop viewport (1280x800) and once for the phone viewport (390x844,
the size of the Flutter app's screens), including one shot that blocks the
OpenStreetMap tile requests to prove the offline fallback works.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

WEB_DIR = Path(__file__).resolve().parent.parent
SHOTS_DIR = WEB_DIR / "screenshots"

VIEWPORTS = (
    ("desktop", 1280, 800),
    ("mobile", 390, 844),
)


def capture(base_url: str, out_dir: Path) -> list[Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    written: list[Path] = []
    restaurant_id = "R003"

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(args=["--no-sandbox"])
        for tag, width, height in VIEWPORTS:
            suffix = "" if tag == "desktop" else f"_{tag}"
            context = browser.new_context(
                viewport={"width": width, "height": height}, device_scale_factor=1
            )
            page = context.new_page()

            # 1. map home ------------------------------------------------------- #
            page.goto(f"{base_url}/", wait_until="networkidle")
            page.wait_for_selector(".marker", timeout=20000)
            page.wait_for_timeout(2500)
            path = out_dir / f"01_map_home{suffix}.png"
            page.screenshot(path=str(path))
            written.append(path)

            # 1b. the side drawer (功能／我的／說明) ---------------------------- #
            page.click("#drawer-toggle")
            page.wait_for_timeout(700)
            path = out_dir / f"06_side_drawer{suffix}.png"
            page.screenshot(path=str(path))
            written.append(path)
            page.keyboard.press("Escape")
            page.wait_for_timeout(400)

            # 2. restaurant list ------------------------------------------------ #
            page.goto(f"{base_url}/list", wait_until="networkidle")
            page.wait_for_selector("#rows tr", timeout=20000)
            page.wait_for_timeout(600)
            path = out_dir / f"02_restaurant_list{suffix}.png"
            page.screenshot(path=str(path))
            written.append(path)

            # 3. restaurant detail (one dish expanded) --------------------------- #
            page.goto(f"{base_url}/detail/{restaurant_id}", wait_until="networkidle")
            page.wait_for_selector(".dish-row", timeout=20000)
            page.wait_for_timeout(400)
            page.locator(".dish-row button").first.click()
            page.wait_for_selector(".dim", timeout=20000)
            page.wait_for_timeout(400)
            path = out_dir / f"03_restaurant_detail{suffix}.png"
            page.screenshot(path=str(path))
            written.append(path)

            # 4. PHFAI / access gaps --------------------------------------------- #
            page.goto(f"{base_url}/phfai", wait_until="networkidle")
            page.wait_for_selector(".stat", timeout=20000)
            page.wait_for_timeout(400)
            path = out_dir / f"04_phfai_gaps{suffix}.png"
            page.screenshot(path=str(path))
            written.append(path)

            # 5. offline fallback (map tiles blocked) ---------------------------- #
            page.route(
                "**://tile.openstreetmap.org/**",
                lambda route: route.abort(),
            )
            page.goto(f"{base_url}/", wait_until="domcontentloaded")
            page.wait_for_selector(".marker", timeout=20000)
            page.wait_for_timeout(5000)
            path = out_dir / f"05_map_offline_fallback{suffix}.png"
            page.screenshot(path=str(path))
            written.append(path)

            context.close()
        browser.close()
    return written


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Capture demo screenshots.")
    parser.add_argument("--base-url", default="http://127.0.0.1:8010")
    parser.add_argument("--out-dir", default=str(SHOTS_DIR))
    args = parser.parse_args(argv)

    written = capture(args.base_url.rstrip("/"), Path(args.out_dir))
    for path in written:
        print(path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
