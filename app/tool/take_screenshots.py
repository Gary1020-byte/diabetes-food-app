#!/usr/bin/env python3
"""Take the five phone-sized screenshots of the app.

    python app/tool/take_screenshots.py

The script

1. serves the built web app (``app/build/web``) with a local static server,
2. opens it in a **390 × 844** phone window (Playwright / Chromium),
3. walks through the five screens of ``ui design.md`` and writes
   ``app/screenshots/01…05`` (plus one bonus screen: the dish detail).

Usage:

    flutter build web --release      # in app/
    python app/tool/take_screenshots.py

Requirements: the Python ``playwright`` package with the Chromium build that
is already installed on this machine (``~/.cache/ms-playwright``).  The script
never touches the network except for the OpenStreetMap tiles of the map.
"""

from __future__ import annotations

import argparse
import http.server
import socketserver
import threading
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
APP_DIR = REPO_ROOT / "app"
WEB_DIR = APP_DIR / "build" / "web"
SHOT_DIR = APP_DIR / "screenshots"

VIEWPORT = {"width": 390, "height": 844}


class _Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(WEB_DIR), **kwargs)

    def log_message(self, fmt, *args):  # noqa: D401 - silence the server log
        pass


def _serve(port: int) -> socketserver.TCPServer:
    socketserver.TCPServer.allow_reuse_address = True
    server = socketserver.TCPServer(("127.0.0.1", port), _Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def _enable_semantics(page) -> None:
    """Turn on the Flutter web semantics tree so the widgets can be found."""
    page.evaluate(
        """() => {
            const placeholder = document.querySelector('flt-semantics-placeholder');
            if (placeholder) { placeholder.click(); return true; }
            return false;
        }"""
    )
    page.wait_for_timeout(1200)


def _shot(page, name: str, note: str) -> None:
    SHOT_DIR.mkdir(parents=True, exist_ok=True)
    path = SHOT_DIR / name
    page.screenshot(path=str(path))
    print(f"  - {path.relative_to(REPO_ROOT)}（{note}）")


def _buttons(page) -> list[str]:
    """The labels of the interactive widgets of the current screen."""
    return page.evaluate(
        """() => Array.from(document.querySelectorAll('flt-semantics[role="button"]')).map(el => {
            const own = Array.from(el.childNodes).filter(n => n.nodeType === 3).map(n => n.textContent.trim()).join('');
            return own;
        }).filter(text => text.length > 0)"""
    )


def _click_button(page, contains: str, index: int = 0) -> bool:
    """Click the *index*-th interactive widget whose label contains *contains*.

    Flutter web draws everything on a canvas, so the widgets are addressed
    through the semantics tree and clicked by their coordinates.
    """
    point = page.evaluate(
        """([needle, idx]) => {
            const nodes = Array.from(document.querySelectorAll('flt-semantics[role="button"]'));
            const matches = nodes.filter(el => {
                const own = Array.from(el.childNodes)
                    .filter(n => n.nodeType === 3)
                    .map(n => n.textContent.trim())
                    .join('');
                return own.includes(needle);
            });
            const el = matches[idx];
            if (!el) return null;
            const rect = el.getBoundingClientRect();
            return {x: rect.x + rect.width / 2, y: rect.y + rect.height / 2};
        }""",
        [contains, index],
    )
    if not point:
        return False
    page.mouse.click(point["x"], point["y"])
    return True


def take_screenshots(port: int) -> None:
    from playwright.sync_api import sync_playwright

    server = _serve(port)
    url = f"http://127.0.0.1:{port}/"
    try:
        with sync_playwright() as playwright:
            browser = playwright.chromium.launch(args=["--no-sandbox"])
            context = browser.new_context(
                viewport=VIEWPORT,
                device_scale_factor=2,
                is_mobile=True,
                has_touch=True,
                locale="zh-TW",
            )
            page = context.new_page()
            page.goto(url, wait_until="networkidle", timeout=60000)
            page.wait_for_selector("flt-glass-pane", state="attached", timeout=60000)
            # Wait until the map tiles and the data package are loaded.
            page.wait_for_timeout(6000)
            _enable_semantics(page)

            # --- 01: the map home screen ---------------------------------- #
            _shot(page, "01_map_home.png", "地圖首頁：搜尋列＋側邊欄鈕＋地圖節點＋定位鈕")

            # --- 05: the filter drop-down ---------------------------------- #
            try:
                page.get_by_text("篩選", exact=True).click(timeout=20000)
                page.wait_for_timeout(1500)
                _shot(page, "05_filter_dropdown.png", "篩選下拉：距離／價位／種類／燈號")
                # The panel is scrollable: capture the traffic-light row as well.
                page.mouse.move(200, 500)
                page.mouse.wheel(0, 1200)
                page.wait_for_timeout(900)
                _shot(page, "05b_filter_traffic_lights.png", "篩選下拉（捲動）：燈號篩選與說明")
                # Close the panel again (tap outside of it, on the left).
                page.mouse.click(20, 400)
                page.wait_for_timeout(800)
            except Exception as error:  # pragma: no cover
                print(f"  ! the filter screenshot was skipped: {error}")

            # --- 04: the side drawer -------------------------------------- #
            page.get_by_text("側邊欄", exact=True).click(timeout=20000)
            page.wait_for_timeout(1200)
            _shot(page, "04_side_drawer.png", "側邊欄：功能／我的／說明")

            # --- 02: the restaurant list ----------------------------------- #
            page.get_by_text("餐廳列表", exact=True).click(timeout=20000)
            page.wait_for_timeout(1500)
            _shot(page, "02_restaurant_list.png", "餐廳列表：排序切換＋每列燈號與最推薦菜色")

            # --- 03: the restaurant detail --------------------------------- #
            rows = [text for text in _buttons(page) if "\n" in text and "最推薦" in text]
            if rows:
                _click_button(page, rows[0].split("\n")[0])
            else:  # pragma: no cover - defensive
                page.get_by_text("Back", exact=True).click(timeout=20000)
            page.wait_for_timeout(1500)
            _shot(page, "03_restaurant_detail.png", "餐廳詳情：整體燈號＋菜色列表（依分數排序）")

            # --- 06 (bonus): the dish detail -------------------------------- #
            try:
                dishes = [text for text in _buttons(page) if "碳水" in text]
                if dishes:
                    _click_button(page, dishes[0].split("\n")[0])
                    page.wait_for_timeout(1200)
                    _shot(page, "06_dish_detail.png", "菜色詳情：五維度條狀顯示（GI 顯示未知）")
                    page.keyboard.press("Escape")
                    page.wait_for_timeout(600)
            except Exception as error:  # pragma: no cover - the bonus shot is optional
                print(f"  ! the dish detail screenshot was skipped: {error}")

            # --- back to the map (the filter screen is done) ---------------- #
            for _ in range(3):
                try:
                    page.get_by_text("Back", exact=True).click(timeout=8000)
                    page.wait_for_timeout(1000)
                except Exception:  # pragma: no cover
                    break

            browser.close()
    finally:
        server.shutdown()
        server.server_close()


def main() -> int:
    parser = argparse.ArgumentParser(description="產生手機視窗截圖")
    parser.add_argument("--port", type=int, default=8765, help="本機靜態伺服器的埠")
    args = parser.parse_args()

    if not (WEB_DIR / "index.html").exists():
        raise SystemExit(
            f"the web build is missing: {WEB_DIR}\n"
            "       Run: cd app && flutter build web --release"
        )
    print("[screenshots] 開始擷取 390×844 手機視窗截圖")
    take_screenshots(args.port)
    print("[screenshots] 完成")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
