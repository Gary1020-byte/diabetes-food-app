"""FastAPI service for the NutriAccess AI first-review web demo.

Start it with (the port must match the check tools' default, 8010)::

    cd web
    ../.venv/bin/python -m uvicorn app:app --host 127.0.0.1 --port 8010

or, from the repository root::

    .venv/bin/python -m uvicorn app:app --app-dir web --host 127.0.0.1 --port 8010

Screens: map home (``/``), restaurant list (``/list``), restaurant detail
(``/detail/{restaurant_id}``) and PHFAI / access gaps (``/phfai``).

Every number shown by this service is produced by the engine package in
``src/nutriaccess/`` — the web layer only shapes the output for the browser.
"""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Any

WEB_DIR = Path(__file__).resolve().parent
if str(WEB_DIR) not in sys.path:
    sys.path.insert(0, str(WEB_DIR))

from fastapi import FastAPI, HTTPException, Query  # noqa: E402
from fastapi.responses import HTMLResponse, JSONResponse, PlainTextResponse  # noqa: E402
from fastapi.staticfiles import StaticFiles  # noqa: E402

import adapter  # noqa: E402

STATIC_DIR = WEB_DIR / "static"

app = FastAPI(
    title="NutriAccess AI — 初審 Web 示範線",
    description=(
        "初審用示範版：型別推論資料、暫用權重，非臨床核定結果。"
        "評分與 PHFAI 由引擎套件 src/nutriaccess 計算。"
    ),
    version="0.2.0",
)

if STATIC_DIR.exists():
    app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")


def _service() -> adapter.Service:
    try:
        return adapter.get_service()
    except adapter.DataMissing as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc


def _page(name: str) -> HTMLResponse:
    path = STATIC_DIR / name
    if not path.exists():
        raise HTTPException(status_code=404, detail=f"missing template: {name}")
    return HTMLResponse(path.read_text(encoding="utf-8"))


# --------------------------------------------------------------------------- #
# pages
# --------------------------------------------------------------------------- #
@app.get("/", response_class=HTMLResponse)
def map_page() -> HTMLResponse:
    return _page("index.html")


@app.get("/list", response_class=HTMLResponse)
def list_page() -> HTMLResponse:
    return _page("list.html")


@app.get("/detail/{restaurant_id}", response_class=HTMLResponse)
def detail_page(restaurant_id: str) -> HTMLResponse:
    return _page("detail.html")


@app.get("/phfai", response_class=HTMLResponse)
def phfai_page() -> HTMLResponse:
    return _page("phfai.html")


# --------------------------------------------------------------------------- #
# API
# --------------------------------------------------------------------------- #
@app.get("/api/health")
def api_health() -> JSONResponse:
    service = _service()
    return JSONResponse(
        {
            "ok": True,
            "scoring_backend": service.scoring_backend,
            "engine_package": "nutriaccess",
            "weights_version": service.config.version,
            "weights_source": service.config.source,
        }
    )


@app.get("/api/meta")
def api_meta() -> JSONResponse:
    service = _service()
    stats = service.dataset_stats()
    dish_counts = stats["dish_light_distribution"]
    restaurant_counts = stats["restaurant_light_distribution"]
    legend = [
        {
            "key": token["key"],
            "label": token["label"],
            "symbol": token["symbol"],
            "color": token["color"],
            "shape": token["shape"],
            "dish_count": dish_counts.get(token["label"], 0),
            "restaurant_count": restaurant_counts.get(token["label"], 0),
            "description": description,
        }
        for token, description in [
            (adapter.LIGHT_TOKENS["適合"], "加權分數高，較適合糖尿病患飲食參考"),
            (adapter.LIGHT_TOKENS["留意"], "加權分數中段，需要留意份量與配菜"),
            (adapter.LIGHT_TOKENS["少吃"], "加權分數低，建議少吃或調整搭配"),
            (adapter.LIGHT_TOKENS["資料不足"], "可用維度不足 2 個，不輸出燈號"),
        ]
    ]
    return JSONResponse(
        {
            "disclaimer": service.disclaimer,
            "weights": service.weights_meta(),
            "engine": {
                "package": "nutriaccess",
                "scoring_backend": service.scoring_backend,
                "engine_version": adapter.ENGINE_VERSION,
                "switch_point": "web/adapter.py（直接 import src/nutriaccess，web/ 內無第二套評分）",
                "config_path": "config/scoring_weights.yaml",
            },
            "dataset": stats,
            "legend": legend,
            "dimensions": [
                {"key": key, "label": adapter.DIMENSION_LABELS[key]}
                for key in adapter.DIMENSION_ORDER
            ],
            "vocabulary": {
                "sources": adapter.SOURCE_LABELS,
                "confidences": adapter.CONFIDENCE_LABELS,
            },
            "origin": {
                "id": service.origin.id,
                "name": service.origin.name,
                "lat": service.origin.lat,
                "lng": service.origin.lng,
                "derivation": service.origin.derivation,
            },
            "origins": [
                {"id": point.id, "name": point.name, "lat": point.lat, "lng": point.lng}
                for point in adapter.START_POINTS
            ],
            "patients": service.patients_payload(),
            "not_included": service.not_included,
            "light_note": (
                "暫用門檻尚未校準（suitable_at="
                f"{service.config.light_thresholds.get('suitable_at')}"
                "／caution_at="
                f"{service.config.light_thresholds.get('caution_at')}）："
                f"{stats['dishes']} 道菜色為適合 {dish_counts.get('適合', 0)}／"
                f"留意 {dish_counts.get('留意', 0)}／少吃 {dish_counts.get('少吃', 0)}；"
                "沒有「少吃」是暫用門檻未校準的結果，不是資料錯誤。"
            ),
        }
    )


@app.get("/api/restaurants")
def api_restaurants(
    q: str | None = Query(default=None),
    light: str | None = Query(default=None),
    genre: str | None = Query(default=None),
    max_distance: int | None = Query(default=None),
    sort: str = Query(default="distance"),
    origin: str | None = Query(default=None),
) -> JSONResponse:
    service = _service()
    start = service.resolve_origin(origin)
    rows = [service.restaurant_payload(r, start) for r in service.restaurants]

    if q:
        needle = q.strip().lower()
        rows = [
            row
            for row in rows
            if needle in str(row["name_zh"]).lower()
            or needle in str(row["genre_zh"]).lower()
            or needle in str(row["area"]).lower()
        ]
    if light:
        wanted = {part for part in light.split(",") if part}
        rows = [row for row in rows if row["light"]["label"] in wanted]
    if genre:
        wanted_genres = {part for part in genre.split(",") if part}
        rows = [row for row in rows if row["genre"] in wanted_genres]
    if max_distance:
        rows = [row for row in rows if float(row["distance_m"]) <= float(max_distance)]

    if sort == "score":
        rows.sort(
            key=lambda row: (
                -(row["composite"] if row["composite"] is not None else -1),
                float(row["distance_m"]),
            )
        )
    elif sort == "name":
        rows.sort(key=lambda row: str(row["name_zh"]))
    else:
        rows.sort(key=lambda row: float(row["distance_m"]))

    genres = sorted({str(r.genre) for r in service.restaurants})
    genre_labels = {str(r.genre): str(r.genre_zh) for r in service.restaurants}
    return JSONResponse(
        {
            "origin": {
                "id": start.id,
                "name": start.name,
                "lat": start.lat,
                "lng": start.lng,
                "derivation": start.derivation,
            },
            "count": len(rows),
            "total": len(service.restaurants),
            "genres": [{"key": g, "label": genre_labels.get(g, g)} for g in genres],
            "weights_version": service.config.version,
            "weights_source": service.config.source,
            "disclaimer": service.disclaimer,
            "scoring_backend": service.scoring_backend,
            "restaurants": rows,
        }
    )


@app.get("/api/restaurants/{restaurant_id}")
def api_restaurant(restaurant_id: str, origin: str | None = Query(default=None)) -> JSONResponse:
    service = _service()
    start = service.resolve_origin(origin)
    detail = service.restaurant_detail(restaurant_id, start)
    if detail is None:
        raise HTTPException(status_code=404, detail=f"unknown restaurant: {restaurant_id}")
    detail["scoring_backend"] = service.scoring_backend
    return JSONResponse(detail)


@app.get("/api/phfai")
def api_phfai(
    patient: str | None = Query(default=None),
    origin: str | None = Query(default=None),
) -> JSONResponse:
    service = _service()
    start = service.resolve_origin(origin)
    subject = service.resolve_patient(patient)
    payload = service.phfai_payload(subject, start)
    payload["dataset"] = service.dataset_stats()
    return JSONResponse(payload)


@app.get("/api/dataset", response_class=PlainTextResponse)
def api_dataset_csv() -> PlainTextResponse:
    """Plain CSV of the restaurant list (handy when copying numbers out)."""
    service = _service()
    start = service.origin
    header = (
        "restaurant_id,name_zh,area,genre_zh,price_tier,distance_m,"
        "composite_score,light,weights_version,weights_source\n"
    )
    lines = []
    for restaurant in service.restaurants:
        payload = service.restaurant_payload(restaurant, start)
        lines.append(
            ",".join(
                str(value)
                for value in [
                    payload["restaurant_id"],
                    payload["name_zh"],
                    payload["area"],
                    payload["genre_zh"],
                    payload["price_tier"] if payload["price_tier"] is not None else "",
                    payload["distance_m"],
                    payload["composite"] if payload["composite"] is not None else "",
                    payload["light"]["label"],
                    payload["weights_version"],
                    payload["weights_source"],
                ]
            )
        )
    return PlainTextResponse(header + "\n".join(lines) + "\n")


@app.get("/healthz")
def healthz() -> JSONResponse:
    return JSONResponse({"ok": True})
