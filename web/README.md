# NutriAccess AI — 初審 Web 示範線（FastAPI ＋ Leaflet）

這是 **初審用的 Web 示範版**：把引擎算出的紅綠燈與 PHFAI 畫成四個可以點的畫面，
讓初審現場能在瀏覽器上直接操作。**決賽版是 Flutter 離線 App**；Web 版只是示範線，
畫面語意對齊 `docs/MVP-範圍與UI設計.md` 與 `ui design.md`，兩份文件未被本線修改。

> **示範版聲明（與引擎 `nutriaccess.export` 逐字一致）**
>
> 示範版使用型別推論資料與暫用權重，非臨床核定結果。權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，專家適切性評估列為初審後待補）。

---

## 1. 評分邏輯：直接使用引擎套件（`web/` 內沒有第二套評分）

| 項目 | 內容 |
| --- | --- |
| 評分引擎 | `src/nutriaccess/`（`scoring.py` / `accessibility.py` / `recommend.py` / `weights.py`） |
| 權重設定檔 | `config/scoring_weights.yaml`（repo 根目錄，引擎持有） |
| 權重版本 `weights_version` | `scoring-v1-provisional-2026-11-29` |
| 權重來源 `weights_source` | `暫用值・待營養師顧問核定` |
| Web 端的 import 位置 | `web/adapter.py`（第 30–48 行：`from nutriaccess import …` / `from nutriaccess.accessibility import …` / `from nutriaccess.recommend import recommend`） |
| 切換點 | `web/adapter.py` 的 import block 與 `Service`；`web/app.py` 只呼叫 `adapter` 的方法 |

`web/adapter.py` 只做三件事：載入引擎的資料物件、呼叫引擎、把引擎輸出整理成前端需要的 JSON。
**Web 端不重寫任何權重、門檻、分段表或燈號規則**；引擎若無法 import，服務會直接以錯誤訊息停止啟動，
不會退回另一套規則。

> 引擎就位前的暫用 `fallback_to_type_inferred` adapter 已於改接時**移除**
> （`web/fallback_scoring.py`、`web/yamlmini.py`、`web/config/` 一併刪除）。

---

## 2. 如何取得資料（可重跑、資料不入版控）

資料全部由腳本從公開來源重建，**processed CSV 不進版控**（`data/` 已在 `.gitignore`）：

```bash
# 1. 抓取來源（NTUFOOD + 食藥署 TFDA 開放資料；需要網路，無 API key）
python3 scripts/fetch_sources.py

# 2. 產生 processed CSV（176 餐廳／93 菜色模板／87 食材／25 種型別）
#    最後一步會一併產生合成模擬病歷，所以跑完這兩支就已經齊全
python3 scripts/build_processed.py

# 3. （選用）只重寫研究層用的合成模擬病歷（PHFAI／硬限制篩選需要）
#    病歷表是固定的，重跑結果與 sha256 都不變
python3 scripts/build_patients.py
```

腳本會寫入 `data/raw/` 與 `data/processed/`，並記錄來源的 `url`／`sha256`／`fetched_at`
（`data/raw/sources_manifest.json`）。

**資料為什麼不入版控**：資料必須能由腳本重建（可重現、可稽核），而不是把資料快照放進
公開版控庫；來源授權與使用邊界記在 `docs/data_provenance.md`。
要讓評審看到資料夾帶時，請執行上面第 1、2 支腳本即可取得（`data/processed/simulated_patients.csv`
會由第 2 支一併產生），**不需要也不應該把 CSV commit 進去**。

---

## 3. 如何啟動（實測指令）

```bash
# 依賴（只用標準函式庫 + FastAPI + uvicorn；Leaflet 已 vendored，不需 npm）
python3 -m venv .venv
.venv/bin/pip install -r web/requirements.txt

# 啟動（在 repo 根目錄執行；8010 為本次實測埠，8000 若已被占用可自行換埠）
.venv/bin/python -m uvicorn app:app --app-dir web --host 127.0.0.1 --port 8010
```

開啟：

| 網址 | 畫面 |
| --- | --- |
| http://127.0.0.1:8010/ | 地圖首頁（176 個餐廳節點） |
| http://127.0.0.1:8010/list | 餐廳列表 |
| http://127.0.0.1:8010/detail/R003 | 餐廳詳情（範例：大福利排骨大王） |
| http://127.0.0.1:8010/phfai | PHFAI／取得缺口 |

JSON API（供檢查工具使用）：`/api/meta`、`/api/restaurants`、`/api/restaurants/{id}`、
`/api/phfai?patient=P011&origin=gongguan`、`/api/dataset`（CSV）、`/api/health`。

### 自我檢查工具

三支工具的 `--base-url` 預設值都是 **http://127.0.0.1:8010**（與上面的啟動指令一致）。
**若改用其他埠，請帶 `--base-url`**（例如 `--base-url http://127.0.0.1:8020`），
否則會打到別的服務而拿到 404。

```bash
# 契約檢查：燈號必有文字、每個營養數字必有 source/confidence、GI 恆未知、
#           PHFAI 分子/分母/覆蓋率、Time Gap＝資料不足、Information Gap＝100%
.venv/bin/python web/tools/smoke_check.py --base-url http://127.0.0.1:8010

# 逐頁用真實瀏覽器開啟，確認畫面有內容
.venv/bin/pip install playwright && .venv/bin/playwright install chromium
.venv/bin/python web/tools/check_pages.py --base-url http://127.0.0.1:8010

# 重新產生截圖到 web/screenshots/（桌機 1280×800 ＋ 手機 390×844 各一組）
.venv/bin/python web/tools/capture_screenshots.py --base-url http://127.0.0.1:8010

# 設計系統資產（字型／token 表／分段表）與 App 端保持同步，並自我檢查
.venv/bin/python web/tools/sync_web_assets.py build
.venv/bin/python web/tools/sync_web_assets.py verify --base-url http://127.0.0.1:8010
```

---

## 4. 畫面對應 MVP 文件哪一節

| Web 畫面 | 對應 `docs/MVP-範圍與UI設計.md` | 對應 `ui design.md` |
| --- | --- | --- |
| `/` 地圖首頁 | 畫面 1：地圖（節點顏色＝整體燈號、點節點開卡片、搜尋、篩選、圖例） | 「地圖首頁」區塊 |
| `/list` 餐廳列表 | 畫面 2：餐廳列表（排序切換距離／分數；每一列＝店名、種類＋價位、距離、紅綠燈圓點＋文字、最推薦的一道菜） | 「餐廳列表」區塊 |
| `/detail/{id}` 餐廳詳情 | 畫面 3：餐廳詳情（整體燈號＋一句話、菜色照分數排序、展開五維度條狀圖、數字是估計值） | 「餐廳詳情」區塊 |
| `/phfai` PHFAI／取得缺口 | 企劃書 §5 的取得缺口分析（分子／分母／覆蓋率／五項缺口）＋畫面 5 的篩選條件 | 「篩選下拉選單」的條件來源 |
| 側邊抽屜＋底部 sheet（功能／我的／說明、篩選、起點） | 畫面 5：篩選下拉選單（距離、價位、種類、燈號） | 「側邊欄」與「篩選下拉選單」區塊 |

> **版面已於設計系統改造（Recipe Keeper 契約）換成手機 App 版面**：
> 頂列 [≡][搜尋列][篩選]、側邊抽屜（功能／我的／說明）、底部 sheet（篩選／起點）、
> 地圖＋定位鈕＋底部推薦卡；列表與詳情改為卡片式版面。抽屜與 sheet 取代舊版的左側篩選 sidebar。

---

## 5. 四個畫面在做什麼

1. **地圖首頁**：Leaflet ＋ OpenStreetMap 圖磚，176 個餐廳節點；節點以
   **顏色＋形狀＋符號＋文字**四重標示燈號（適合／留意／少吃／資料不足），色盲可讀；
   頂列 [≡][搜尋列][篩選]；側邊抽屜（功能／我的／說明）內含圖例與權重說明；
   篩選與起點在底部 sheet；地圖右下有定位鈕，點節點開底部推薦卡。
2. **餐廳列表**：`< 餐廳` ＋ [距離|分數] 排序；每一列＝●燈號 ＋ 店名 ＋ 型別 ＋ 價位級距 ＋ 距離
   ＋ 分數，次行為「適合 · 最推薦：…」。
3. **餐廳詳情**：`< 店名` ＋ 型別·$·距離；整體燈號（顏色＋文字）與誠實說明；
   菜色清單（**營養值以設定檔分段區間呈現**，例如「碳水 80–100 g」）、點一列展開五維度長條；
   頁尾為暫用權重／型別推論／PHFAI 入口。
4. **PHFAI／取得缺口**：分子 `|A|`、分母 `|M|`、PHFAI 值、資料覆蓋率（含各維度覆蓋率）、
   五項取得缺口（Price／Distance／Choice／Time／Information）、硬限制剔除統計、
   可切換起點與合成模擬病歷；資料不足一律顯示字串而非 0。

### 燈號規則（引擎 `scoring.py`）

* 五維度加權 → 0–100 分 → 門檻切成 **適合／留意／少吃**；顏色之外一律附文字。
* **GI 恆為「未知」**：沒有合法 GI 來源，不編造、不由其他維度反推、不參與計分；
  缺維度時以可評估維度重新正規化並標 `degraded`。
* 燈號旁一律顯示「暫用權重・未校準」標記。

---

## 6. 已知限制（如實陳述）

* **資料是型別推論**：93 道菜色是依店家名稱與型別推論的代表性餐點，**不是任何店家的實際菜單**；
  畫面上一律標「推估（Estimated）／型別推論（type-inferred）」。
* **權重與門檻是暫用值**：目前沒有營養師／醫師顧問在案，未經任何臨床專業人員核定；
  專家適切性評估列為初審後待補。畫面上的 `weights_version` 與 `weights_source` 隨每個結果顯示。
* **GI 恆為未知** → V1 每一個燈號都是降級評分 → 完整覆蓋率 0%、Information Gap 100%。
* **燈號三色在暫用門檻下不會出現「少吃」**：93 道菜色為適合 48／留意 45／少吃 0，
  分數最小 49.1、中位 70.0、最大 95.1（最低分仍高於暫用 `caution_at` 45.0）。
  這是**暫用門檻尚未校準**的結果，**不是資料錯誤**；門檻與權重待顧問核定後重跑，
  不為了讓 demo 好看而自行調參。
* **Time Gap 無法計算**：上游沒有營業時間欄位，顯示「資料不足」（不以 0 代替）。
* **價位是級距不是金額**：NTUFOOD 的 price 為 1–5 級距，本專案沒有任何一筆真實價格；
  Price Gap 以「價位級距」計。
* **離線可用但需要先產生資料**：評分與 PHFAI 皆離線確定性運算，引擎不呼叫任何外部 API；
  但 `data/processed/` 必須由腳本產生後才能啟動（缺資料時服務會回 503 並說明原因）。
* **地圖圖磚需要網路**：圖磚來自 OpenStreetMap；離線時自動切換為佔位底圖並顯示提示，
  餐點節點仍以正確座標顯示（見 `web/screenshots/05_map_offline_fallback.png`）。
* **V1 不含照片辨識／視覺模型（視覺模型為 V2 規劃）**，不處理或存放照片，
  也不擷取任何第三方地圖服務的評論或照片。
* **所有病歷皆為合成模擬（模擬情境）**：本專案沒有招募或倫理審查流程，畫面上的病歷參數
  全部來自 `scripts/build_patients.py` 產生的合成資料。
* **不得推論**：本示範版不構成健康效益證據，不能推論糖尿病風險下降。
* **Flutter App 的執行性屬決賽階段規劃**；本線只交付 Web 示範線。

---

## 7. 設計系統（Recipe Keeper 契約）

Web 示範線與 Flutter App 共用同一套設計系統，權威契約是 Gary 的
`DESIGN.en.md`（`/home/gary/services/open-design/.od/projects/698fab0e-…/DESIGN.en.md`），
對照說明見 `docs/design-system-recipe-keeper.md`。

| 項目 | Web 端的來源 |
| --- | --- |
| Token（色票／字級階梯／圓角／動效） | `web/static/css/design_tokens.css`（由 `web/tools/sync_web_assets.py` 從 `app/assets/design_tokens.css` 逐字複製 `:root` 區塊） |
| 字型 | `web/static/fonts/*.woff2`（Baloo 2 700/800、Nunito 400/700、Noto Sans TC 400/700/900 的 unicode-range 分檔 ＋ Web 專用補丁檔）；`@font-face` 宣告在 `web/static/css/style.css`，全部相對路徑、無外連 |
| 燈號語意色 | `--light-good / --light-caution / --light-avoid / --light-neutral`（綠／深琥珀／紅／中性），**不受裝飾橘紅影響**；每個燈號＝顏色＋形狀＋圖示＋文字 |
| 推估值範圍 | `web/static/data/scoring_bands.json`（由 `config/scoring_weights.yaml` 的分段表產生），把推估值呈現為區間而非假精確數字 |

紀律：唯一動效曲線 `cubic-bezier(0.23,1,0.32,1)`、**禁 `ease-in`**、**禁漸層**、
橘紅一個畫面最多兩個物件、橘紅底上的白字 ≥18px、`:focus-visible` 3px 橘框、
hover 只動背景／陰影／位移（前景不變淡）、sunken 底上的小字用 `--ink-soft`。

```bash
# 重建並自我檢查（字型覆蓋、token 一致、無外連、API 字元覆蓋）
.venv/bin/python web/tools/sync_web_assets.py build
.venv/bin/python web/tools/sync_web_assets.py verify --base-url http://127.0.0.1:8010
```

---

## 8. 截圖

`web/screenshots/`（由 `web/tools/capture_screenshots.py` 產生，可重跑）：
桌機 1280×800 與手機 390×844 各一組。

| 檔案 | 內容 |
| --- | --- |
| `01_map_home.png` / `01_map_home_mobile.png` | 地圖首頁：頂列 [≡][搜尋列][篩選]、176 個節點、定位鈕、聲明列 |
| `02_restaurant_list.png` / `02_restaurant_list_mobile.png` | 餐廳列表：●燈號 ＋ 店名 ＋ 型別 ＋ 價位 ＋ 距離、次行「適合 · 最推薦：…」 |
| `03_restaurant_detail.png` / `03_restaurant_detail_mobile.png` | 餐廳詳情：整體燈號、菜色清單（營養值以範圍呈現）、展開的五維度長條、source/confidence |
| `04_phfai_gaps.png` / `04_phfai_gaps_mobile.png` | PHFAI／取得缺口：分子／分母／PHFAI／覆蓋率／五項缺口 |
| `05_map_offline_fallback.png` / `05_map_offline_fallback_mobile.png` | 圖磚被擋掉時的離線 fallback（佔位底圖＋提示，節點仍在） |
| `06_side_drawer.png` / `06_side_drawer_mobile.png` | 側邊抽屜：功能／我的／說明、燈號圖例、權重說明 |

錄影腳本與初審問答：`web/demo_script.md`。

---

## 9. 目錄結構

```
web/
├── README.md              本文件
├── demo_script.md         錄影腳本＋初審問答
├── requirements.txt       FastAPI + uvicorn（Leaflet 已 vendored）
├── adapter.py             ★ 直接 import src/nutriaccess 的轉接層（唯一切換點）
├── app.py                 FastAPI 服務與路由
├── static/
│   ├── index.html list.html detail.html phfai.html
│   ├── css/style.css           樣式（@import design_tokens.css；@font-face 在此）
│   ├── css/design_tokens.css   ← 從 app/assets/design_tokens.css 逐字複製
│   ├── fonts/*.woff2           ← App 字型 ＋ Web 專用補丁檔（全本機）
│   ├── data/scoring_bands.json ← 設定檔分段表（推估值以範圍呈現）
│   ├── js/{common,map,list,detail,phfai}.js
│   └── vendor/leaflet/    Leaflet 1.9.4（本地，离線可用）
├── tools/
│   ├── capture_screenshots.py  產生截圖（桌機＋手機）
│   ├── check_pages.py          逐頁開啟確認
│   ├── smoke_check.py          契約檢查（標準函式庫）
│   └── sync_web_assets.py      設計系統資產同步與自我檢查
└── screenshots/           截圖輸出
```
