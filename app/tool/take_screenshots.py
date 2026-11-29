#!/usr/bin/env python3
"""Take the five phone-sized screenshots of the app.

    python app/tool/take_screenshots.py

The script

1. serves the built web app (``app/build/web``) with a local static server,
2. opens it in a **390 × 844** phone window (Playwright / Chromium),
3. walks through the five screens of ``ui design.md`` and writes
   ``app/screenshots/01…05`` (plus the bonus screens: the dish detail and
   the pages of the side drawer — the goals, the PHFAI, the traffic-light
   explanation, the two personal lists and the error report).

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


def _click_text(page, contains: str, index: int = 0) -> bool:
    """Click the *index*-th semantics node whose own text contains *contains*.

    Unlike [_click_button] this also finds the check boxes of the goal page
    (their role is ``checkbox``, not ``button``).  The semantics tree of the
    Flutter web app is rebuilt whenever a screen changes, so the node is
    looked up again and again for a short while.
    """
    for attempt in range(6):
        point = page.evaluate(
            """([needle, idx]) => {
                const nodes = Array.from(document.querySelectorAll('flt-semantics'));
                const matches = nodes.filter(el => {
                    const own = Array.from(el.childNodes)
                        .filter(n => n.nodeType === 3)
                        .map(n => n.textContent.trim())
                        .join('');
                    return own.includes(needle);
                });
                if (!matches.length) return null;
                // the smallest node wins (the label of the check box, not its parent)
                matches.sort((a, b) => {
                    const ra = a.getBoundingClientRect();
                    const rb = b.getBoundingClientRect();
                    return (ra.width * ra.height) - (rb.width * rb.height);
                });
                const el = matches[idx];
                if (!el) return null;
                const rect = el.getBoundingClientRect();
                return {x: rect.x + rect.width / 2, y: rect.y + rect.height / 2};
            }""",
            [contains, index],
        )
        if point:
            page.mouse.click(point["x"], point["y"])
            return True
        page.wait_for_timeout(700)
    return False


def _has_text(page, contains: str) -> bool:
    """True when a semantics node whose own text contains *contains* exists."""
    found = page.evaluate(
        """(needle) => Array.from(document.querySelectorAll('flt-semantics')).some(el => {
            const own = Array.from(el.childNodes)
                .filter(n => n.nodeType === 3)
                .map(n => n.textContent.trim())
                .join('');
            return own.includes(needle);
        })""",
        contains,
    )
    return bool(found)


def _click_checkbox(page, index: int) -> bool:
    """Click the *index*-th check box of the goal page.

    The Flutter web semantics tree exposes the check boxes of the goal page
    as ``role="checkbox"`` nodes **without** their labels, so they are
    addressed by their position (the order of the configuration file:
    less_oil / less_salt / less_sugar / light_taste / lose_weight /
    lose_fat / high_fiber / steady_glucose).
    """
    point = page.evaluate(
        """(idx) => {
            const nodes = Array.from(document.querySelectorAll('flt-semantics[role="checkbox"]'));
            const el = nodes[idx];
            if (!el) return null;
            const rect = el.getBoundingClientRect();
            return {x: rect.x + 24, y: rect.y + rect.height / 2};
        }""",
        index,
    )
    if not point:
        return False
    page.mouse.click(point["x"], point["y"])
    return True


def _open_goals_page(page) -> bool:
    """Open the 「我的目標」 page through the side drawer."""
    try:
        page.get_by_text("側邊欄", exact=True).first.click(timeout=20000)
        page.wait_for_timeout(1200)
    except Exception:  # pragma: no cover - the drawer is always there
        return False
    return _click_text(page, "我的目標")


def _open_drawer(page) -> bool:
    """Open the side drawer (the entry point of every drawer page)."""
    try:
        page.get_by_text("側邊欄", exact=True).first.click(timeout=20000)
        page.wait_for_timeout(1200)
        return True
    except Exception:  # pragma: no cover - the drawer is always there
        return False


def _shoot_drawer_page(page, label: str, name: str, note: str, extra=None) -> bool:
    """Open one page of the side drawer and write its screenshot.

    The page is reached the way the user reaches it: the drawer is opened and
    the entry is tapped.  ``extra`` is an optional
    ``(scroll_px, name, note)`` triple: the page is scrolled and a second
    screenshot is written (the lower half of the PHFAI page, for example).
    The function returns ``False`` when the entry is not there, so one missing
    page never stops the whole run.
    """
    if not _open_drawer(page):
        return False
    if not _click_text(page, label):
        return False
    page.wait_for_timeout(1500)
    _shot(page, name, note)
    if extra is not None:
        scroll_px, extra_name, extra_note = extra
        try:
            page.mouse.move(200, 500)
            page.mouse.wheel(0, scroll_px)
            page.wait_for_timeout(900)
            _shot(page, extra_name, extra_note)
        except Exception as error:  # pragma: no cover - the scroll is optional
            print(f"  ! the scrolled screenshot was skipped: {error}")
    try:
        page.get_by_text("Back", exact=True).first.click(timeout=8000)
        page.wait_for_timeout(1200)
    except Exception:  # pragma: no cover - the back button is always there
        pass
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
                page.get_by_text("篩選", exact=True).first.click(timeout=20000)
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
            page.get_by_text("側邊欄", exact=True).first.click(timeout=20000)
            page.wait_for_timeout(1200)
            _shot(page, "04_side_drawer.png", "側邊欄：功能／我的／說明")

            # --- 07: the goal page ----------------------------------------- #
            # (the side drawer is still open: click the entry directly)
            if _click_text(page, "我的目標"):
                page.wait_for_timeout(1500)
                _shot(page, "07_my_goals.png", "我的目標：八個目標多選＋一鍵預設＋目前套用的權重")
                # --- 08: the goal 「少鹽」 is picked ------------------------ #
                # (the second check box of the goal page: 少油／少鹽／…)
                if _click_checkbox(page, 1):
                    page.wait_for_timeout(1800)
                    _shot(
                        page,
                        "08_my_goals_less_salt.png",
                        "勾選「少鹽」後：權重立即重推導（烹調方式權重上升）並顯示來源",
                    )
                # --- 09: the app is restarted (the goal stays) -------------- #
                page.reload(wait_until="networkidle", timeout=60000)
                page.wait_for_timeout(6000)
                _enable_semantics(page)
                _shot(
                    page,
                    "09_map_with_goals.png",
                    "重開 App 後的地圖首頁：「少鹽」仍在，燈號依個人權重重算",
                )
                # --- 11: the goal page after the restart -------------------- #
                if _open_goals_page(page):
                    page.wait_for_timeout(1200)
                    _shot(
                        page,
                        "11_my_goals_after_restart.png",
                        "重開 App 後：「少鹽」仍在（資料只存在這支手機）",
                    )
                    try:
                        page.get_by_text("Back", exact=True).first.click(timeout=8000)
                        page.wait_for_timeout(1200)
                        # open the drawer again: the next step starts from it
                        page.get_by_text("側邊欄", exact=True).first.click(timeout=20000)
                        page.wait_for_timeout(1200)
                    except Exception:  # pragma: no cover
                        pass
            else:  # pragma: no cover - defensive
                print("  ! the goal page screenshots were skipped")

            # --- 02: the restaurant list ----------------------------------- #
            # (the side drawer carries the entry: open it when it is closed)
            if not _has_text(page, "餐廳列表"):
                page.get_by_text("側邊欄", exact=True).first.click(timeout=20000)
                page.wait_for_timeout(1200)
            page.get_by_text("餐廳列表", exact=True).first.click(timeout=20000)
            page.wait_for_timeout(1500)
            _shot(page, "02_restaurant_list.png", "餐廳列表：排序切換＋每列燈號與最推薦菜色")

            # --- 03: the restaurant detail --------------------------------- #
            rows = [text for text in _buttons(page) if "\n" in text and "最推薦" in text]
            if rows:
                _click_button(page, rows[0].split("\n")[0])
            else:  # pragma: no cover - defensive
                page.get_by_text("Back", exact=True).first.click(timeout=20000)
            page.wait_for_timeout(1500)
            _shot(page, "03_restaurant_detail.png", "餐廳詳情：整體燈號＋菜色列表（依分數排序）")

            # --- 10: the detail with the personal weights ------------------- #
            try:
                page.mouse.wheel(0, 900)
                page.wait_for_timeout(900)
                _shot(
                    page,
                    "10_detail_with_goals.png",
                    "餐廳詳情（勾選「少鹽」後）：標註燈號依你的目標推導的權重計算",
                )
            except Exception as error:  # pragma: no cover
                print(f"  ! the personalised detail screenshot was skipped: {error}")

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
                    page.get_by_text("Back", exact=True).first.click(timeout=8000)
                    page.wait_for_timeout(1000)
                except Exception:  # pragma: no cover
                    break

            # --- the pages of the side drawer ------------------------------- #
            _shoot_drawer_page(
                page,
                "紅綠燈說明",
                "12_light_explanation.png",
                "紅綠燈說明：三個燈號（顏色＋文字＋圖示）＋五維度權重＋不會告訴你的事",
            )
            _shoot_drawer_page(
                page,
                "資料涵蓋",
                "13_phfai.png",
                "資料涵蓋（PHFAI）：分子／分母／覆蓋率／各維度覆蓋率／五項取得缺口",
                extra=(
                    1400,
                    "13b_phfai_gaps.png",
                    "資料涵蓋（PHFAI）（捲動）：五項取得缺口與權重聲明",
                ),
            )
            _shoot_drawer_page(
                page,
                "最近看過",
                "14_recently_viewed.png",
                "最近看過：只存在這支手機的瀏覽紀錄（每列都有燈號）",
            )
            _shoot_drawer_page(
                page,
                "收藏",
                "15_favourites.png",
                "收藏：空狀態（還沒有收藏）",
            )
            _shoot_drawer_page(
                page,
                "回報錯誤",
                "16_report_error.png",
                "回報錯誤：內容只留在裝置與剪貼簿，App 不會自動送出",
            )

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
