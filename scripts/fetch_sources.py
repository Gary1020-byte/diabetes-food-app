#!/usr/bin/env python3
"""Fetch the two upstream data sources used by the NutriAccess AI data pipeline.

    python scripts/fetch_sources.py                # fetch (or reuse) both sources
    python scripts/fetch_sources.py --refresh      # force re-download / re-clone
    python scripts/fetch_sources.py --offline      # only rebuild the manifest
    python scripts/fetch_sources.py --only ntufood # fetch a single source

Sources
-------
1. NTUFOOD - https://github.com/pcwu2022/ntufood
   176 restaurant records.  The upstream repo ships exactly one dataset:
   ``generate/data.csv`` (and the generated ``frontend/data.json``), with the
   columns Restaurant, Location, Genre, Price, OnePerson, Dating, Gathering,
   FastServe, SlowEat, Coordinates, Comments.
   There is **no menu, no photo, no dish, no price amount and no opening hour**
   in that dataset.  Cloned with ``git clone --depth 1``; the upstream commit
   SHA is recorded in the manifest.

2. 食藥署「食品營養成分資料集」
   - https://data.fda.gov.tw/data/opendata/export/20/csv
   A ~3.1 MB zip that expands to a ~66 MB CSV.  The zip is kept as downloaded;
   the CSV is **never** expanded into the repository.  ``build_processed.py``
   streams it straight out of the zip file.

Every source is public, needs **no API key**, and is fetched over plain
HTTPS / git.  The script is idempotent: re-running it re-uses already
downloaded artefacts and only re-writes the manifest.

Usage boundaries (please read before extending this script)
-----------------------------------------------------------
* **Google Maps is a query reference only.**  We never scrape it, we never
  store review text / ratings / photos, and it is never fed to an AI model as
  parsing material.  If a future feature wants a Maps lookup, it must be a
  user-initiated query whose result is cached in memory only.
* The 餐點 (meal) catalogue produced by ``build_processed.py`` is **inferred**
  from restaurant name + genre.  It is *not* any restaurant's real menu and
  must never be presented as one.
* No paid model API, no real patient records, no credentials of any kind.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tarfile
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DATA_DIR = REPO_ROOT / "data"
RAW_DIRNAME = "raw"

NTUFOOD_GIT_URL = "https://github.com/pcwu2022/ntufood.git"
NTUFOOD_TARBALL_URL = "https://github.com/pcwu2022/ntufood/archive/refs/heads/master.tar.gz"
NTUFOOD_SITE = "https://www.ntufood.com/"
# The data files that actually carry the 176 restaurants.
NTUFOOD_DATA_FILES = ("generate/data.csv", "frontend/data.json")

FDA_URL = "https://data.fda.gov.tw/data/opendata/export/20/csv"
FDA_LANDING = "https://data.fda.gov.tw/"

TAIPEI_TZ = timezone(timedelta(hours=8))
USER_AGENT = "nutriaccess-data-fetch/1.0 (+https://github.com/Gary1020-byte/diabetes-food-app)"

NTUFOOD_LICENSE_NOTE = (
    "上游 repo 未見明確 LICENSE 檔，資料不在任何開放授權之下；"
    "本專案僅內部使用、不再散布，引用時標註 NTUFOOD / ntufood.com。"
)
FDA_LICENSE_NOTE = "食藥署開放資料（政府資料開放平臺），可依其開放資料使用規範引用。"


# --------------------------------------------------------------------------- #
# helpers
# --------------------------------------------------------------------------- #
def now_iso() -> str:
    """Current time in ISO-8601 with the +08:00 offset."""
    return datetime.now(TAIPEI_TZ).replace(microsecond=0).isoformat()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def sha256_of_tree(root: Path, rel_paths: tuple[str, ...]) -> str:
    """Deterministic digest over (relative path, file digest) pairs."""
    digest = hashlib.sha256()
    for rel in sorted(rel_paths):
        path = root / rel
        digest.update(rel.encode("utf-8"))
        digest.update(b"\0")
        digest.update(sha256_file(path).encode("ascii"))
        digest.update(b"\0")
    return digest.hexdigest()


def human_bytes(size: int) -> str:
    value = float(size)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if value < 1024 or unit == "GiB":
            return f"{value:.1f} {unit}"
        value /= 1024
    return f"{value:.1f} GiB"


class OfflineError(RuntimeError):
    """Raised when the network is unavailable and no local copy exists."""


# --------------------------------------------------------------------------- #
# NTUFOOD
# --------------------------------------------------------------------------- #
def _git_clone(url: str, dest: Path) -> None:
    try:
        subprocess.run(
            ["git", "clone", "--depth", "1", url, str(dest)],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
    except FileNotFoundError as exc:  # pragma: no cover - depends on the host
        raise RuntimeError("git executable not found") from exc
    except subprocess.CalledProcessError as exc:
        output = (exc.output or b"").decode("utf-8", "replace")
        raise RuntimeError(f"git clone failed:\n{output}") from exc


def _tarball_clone(url: str, dest: Path) -> None:
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": USER_AGENT}), timeout=120) as response:
        payload = response.read()
    tmp_tar = dest.with_suffix(".tar.gz")
    tmp_tar.write_bytes(payload)
    try:
        with tarfile.open(tmp_tar, "r:gz") as tar:
            members = tar.getmembers()
            root = members[0].name.split("/")[0]
            tar.extractall(dest, filter="data")
        extracted = dest / root
        for item in extracted.iterdir():
            item.rename(dest / item.name)
        extracted.rmdir()
    finally:
        tmp_tar.unlink(missing_ok=True)


def fetch_ntufood(raw_dir: Path, refresh: bool, offline: bool) -> dict:
    """Clone (or reuse) NTUFOOD and describe it for the manifest."""
    target = raw_dir / "ntufood"
    repo_dir = target / "ntufood"
    reused = False
    commit = None
    method = "git"

    if repo_dir.exists() and refresh:
        shutil.rmtree(repo_dir)

    if repo_dir.exists():
        reused = True
        head = subprocess.run(
            ["git", "-C", str(repo_dir), "rev-parse", "HEAD"],
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        commit = head.stdout.decode().strip() or None
    else:
        if offline:
            raise OfflineError(
                f"NTUFOOD is not present at {repo_dir} and --offline was requested. "
                "Run without --offline on a networked machine first."
            )
        target.mkdir(parents=True, exist_ok=True)
        staging = target / ".ntufood.staging"
        shutil.rmtree(staging, ignore_errors=True)
        try:
            try:
                _git_clone(NTUFOOD_GIT_URL, staging)
            except RuntimeError:
                shutil.rmtree(staging, ignore_errors=True)
                method = "github-tarball"
                _tarball_clone(NTUFOOD_TARBALL_URL, staging)
            shutil.move(str(staging), str(repo_dir))
        finally:
            shutil.rmtree(staging, ignore_errors=True)
        head = subprocess.run(
            ["git", "-C", str(repo_dir), "rev-parse", "HEAD"],
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        commit = head.stdout.decode().strip() or None

    files = {}
    total_bytes = 0
    for rel in NTUFOOD_DATA_FILES:
        path = repo_dir / rel
        if not path.exists():
            raise RuntimeError(f"expected upstream file missing: {path}")
        files[rel] = {"sha256": sha256_file(path), "bytes": path.stat().st_size}
        total_bytes += path.stat().st_size

    return {
        "name": "ntufood",
        "kind": "git-repository",
        "url": NTUFOOD_GIT_URL,
        "homepage": NTUFOOD_SITE,
        "local_path": str(repo_dir.relative_to(REPO_ROOT)) if repo_dir.is_relative_to(REPO_ROOT) else str(repo_dir),
        "upstream_commit": commit,
        "fetch_method": method,
        "reused_local_copy": reused,
        "sha256": sha256_of_tree(repo_dir, NTUFOOD_DATA_FILES),
        "bytes": total_bytes,
        "files": files,
        "license": NTUFOOD_LICENSE_NOTE,
        "usage_limits": [
            "上游資料只有 176 筆餐廳：沒有菜單、沒有照片、沒有餐點、沒有價格金額、沒有營業時間。",
            "不得再散布（上游 repo 未見明確 LICENSE）；引用時標註 NTUFOOD / ntufood.com。",
            "Google Maps 僅作查詢參考：不擷取、不永久儲存評論或照片、不作為 AI 解析素材。",
        ],
    }


# --------------------------------------------------------------------------- #
# FDA
# --------------------------------------------------------------------------- #
def _download(url: str, dest: Path, attempts: int = 3) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    last_error: Exception | None = None
    for attempt in range(1, attempts + 1):
        tmp = dest.with_suffix(dest.suffix + ".part")
        try:
            request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(request, timeout=180) as response, tmp.open("wb") as handle:
                shutil.copyfileobj(response, handle, length=1024 * 1024)
            tmp.replace(dest)
            return
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            last_error = exc
            tmp.unlink(missing_ok=True)
            if attempt < attempts:
                wait = 2 ** attempt
                print(f"  ! download failed ({exc}); retrying in {wait}s [{attempt}/{attempts}]", file=sys.stderr)
                time.sleep(wait)
    raise OfflineError(
        f"could not download {url}: {last_error}. "
        "The network looks unavailable; rerun with a connection, or keep the existing "
        "file in data/raw/fda/ and use --offline to rebuild the manifest."
    )


def fetch_fda(raw_dir: Path, refresh: bool, offline: bool) -> dict:
    """Download the food-composition dataset zip (kept zipped, never expanded)."""
    target_dir = raw_dir / "fda"
    target_dir.mkdir(parents=True, exist_ok=True)
    existing = sorted(target_dir.glob("*.zip"))
    if refresh:
        for path in existing:
            path.unlink()
        existing = []

    zip_path = existing[0] if existing else target_dir / "20_2.csv.zip"
    reused = zip_path.exists()
    if not reused:
        if offline:
            raise OfflineError(
                f"FDA dataset not present at {zip_path} and --offline was requested. "
                "Run without --offline on a networked machine first."
            )
        print(f"  downloading {FDA_URL} -> {zip_path}")
        _download(FDA_URL, zip_path)

    return {
        "name": "fda_nutrition",
        "kind": "http-zip",
        "url": FDA_URL,
        "landing_page": FDA_LANDING,
        "local_path": str(zip_path.relative_to(REPO_ROOT)) if zip_path.is_relative_to(REPO_ROOT) else str(zip_path),
        "reused_local_copy": reused,
        "sha256": sha256_file(zip_path),
        "bytes": zip_path.stat().st_size,
        "archive_contents": _zip_contents(zip_path),
        "license": FDA_LICENSE_NOTE,
        "usage_limits": [
            "zip 直接保留在 data/raw/fda/；66MB CSV 只在 build_processed.py 中串流讀取，不進版控。",
            "營養值為每 100g 基準，供推估使用，不代表任何店家實際供應的份量。",
        ],
    }


def _zip_contents(zip_path: Path) -> list[dict]:
    import zipfile

    entries = []
    with zipfile.ZipFile(zip_path) as archive:
        for info in archive.infolist():
            entries.append({"name": info.filename, "bytes": info.file_size})
    return entries


# --------------------------------------------------------------------------- #
# manifest
# --------------------------------------------------------------------------- #
def load_previous_manifest(path: Path) -> dict:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError):
        return {}


def previous_fetched_at(previous: dict, name: str) -> str | None:
    for entry in previous.get("sources", []):
        if entry.get("name") == name:
            return entry.get("fetched_at")
    return None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Fetch NTUFOOD + FDA nutrition sources.")
    parser.add_argument("--data-dir", default=str(DEFAULT_DATA_DIR), help="data directory (default: ./data)")
    parser.add_argument("--refresh", action="store_true", help="re-download / re-clone even if present")
    parser.add_argument("--offline", action="store_true", help="do not touch the network; rebuild the manifest only")
    parser.add_argument("--only", choices=("ntufood", "fda"), help="fetch a single source")
    args = parser.parse_args(argv)

    data_dir = Path(args.data_dir).resolve()
    raw_dir = data_dir / RAW_DIRNAME
    raw_dir.mkdir(parents=True, exist_ok=True)
    manifest_path = raw_dir / "sources_manifest.json"
    previous = load_previous_manifest(manifest_path)

    sources = []
    try:
        if args.only in (None, "ntufood"):
            print("==> NTUFOOD (github.com/pcwu2022/ntufood)")
            entry = fetch_ntufood(raw_dir, args.refresh, args.offline)
            sources.append(entry)
        if args.only in (None, "fda"):
            print("==> FDA 食品營養成分資料集 (data.fda.gov.tw)")
            entry = fetch_fda(raw_dir, args.refresh, args.offline)
            sources.append(entry)
    except OfflineError as exc:
        sys.stdout.flush()
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    # keep the original fetch timestamp when the artefact did not change
    for entry in sources:
        old = previous_fetched_at(previous, entry["name"])
        if entry.get("reused_local_copy") and old:
            entry["fetched_at"] = old
        else:
            entry["fetched_at"] = now_iso()
        entry["bytes_human"] = human_bytes(entry["bytes"])

    manifest = {
        "generated_at": now_iso(),
        "generator": "scripts/fetch_sources.py",
        "note": (
            "Sources are fetched without any API key. Google Maps is used as a query "
            "reference only: no reviews, no photos, never stored, never used as AI "
            "parsing material."
        ),
        "sources": sources,
    }
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(f"\nmanifest -> {manifest_path.relative_to(REPO_ROOT) if manifest_path.is_relative_to(REPO_ROOT) else manifest_path}")
    for entry in sources:
        print(
            "  - {name}: sha256={sha} bytes={bytes} fetched_at={ts}".format(
                name=entry["name"],
                sha=entry["sha256"][:16] + "...",
                bytes=entry["bytes_human"],
                ts=entry["fetched_at"],
            )
        )
        if entry.get("upstream_commit"):
            print(f"    upstream commit: {entry['upstream_commit']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
