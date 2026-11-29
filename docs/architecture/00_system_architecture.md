# 00 — 系統架構（NutriAccess AI V1）

> 狀態：架構定稿（2026-11-29）｜適用範圍：V1（Android + Windows，離線）
> 依據優先序：`docs/MVP-範圍與UI設計.md` > `ui design.md` > `docs/NutriAccessAI_企劃書_合併版.md`
> 配套文件：`01_data_model.md`（資料模型）、`02_app_contracts.md`（介面契約）、
> `03_scoring_and_phfai_rules.md`（評分與 PHFAI 規則）、`04_data_pipeline_to_app.md`（資料轉換）、
> `05_milestones_and_risks.md`（里程碑與風險）、`06_decisions_log.md`（決策紀錄）

---

## 1. 一句話架構

> **離線資料包 → 本機評分 → 裝置端結果。App 執行期間不連任何後端、不需帳號、不外傳個人資料。**

NutriAccess AI V1 是三層結構，彼此以「檔案」而非「網路」連接：

```
┌──────────────────────────────────────────────────────────────────────┐
│ L1 資料建置層（Python，離線跑在建置機，不在 App 內）                    │
│   scripts/fetch_sources.py  →  data/raw/  +  data/raw/sources_manifest.json
│   scripts/build_processed.py →  data/processed/*.csv（+ SHA256 記錄）   │
│   scripts/build_app_bundle.py（新增）→ app/assets/data/*               │
│   tests/test_data_contract.py（資料契約測試）                            │
└──────────────────────────────────────────────────────────────────────┘
                │  產出：版本化資料包（含 checksum）＋ provenance
                ▼
┌──────────────────────────────────────────────────────────────────────┐
│ L2 App 層（Flutter / Dart，Android + Windows，全離線）                  │
│   Drift(SQLite) ← 首次啟動匯入 seed                                   │
│   ├ 餐食資料域（唯讀）：Restaurants / DishTemplates / MealIngredients /  │
│   │                      NutritionReference                            │
│   ├ 個人資料域（本機可寫）：UserConditions / UserGoals /               │
│   │                        PersonalWeightProfile / Favorites /          │
│   │                        RecentlyViewed / RecommendationLogs /      │
│   │                        Feedback                                    │
│   └ 計算層（純函式，可單元測試）：MealScorer / LightLevel /            │
│          RestaurantScorer / GeoIndex / NutritionLookup / FilterState  │
│   五個畫面：地圖首頁 / 餐廳列表 / 餐廳詳情 / 側邊欄 / 篩選下拉            │
└───────────────┬──────────────────────────────────────────────────────┘
                │  只輸出本機 JSON / SQLite（離線產出）
                ▼
┌──────────────────────────────────────────────────────────────────────┐
│ L3 研究／評估層（Python，競賽證據用，非使用者路徑）                      │
│   research/  ├ patient_fixtures.py（合成患者）                         │
│              ├ phfai.py（PHFAI + 五項取得缺口）                         │
│              ├ baselines.py（Baseline A / B / Proposed）                 │
│              ├ metrics.py（臨床限制違反率、覆蓋率…）                     │
│              └ report.py → reports/（JSON + Markdown + 圖）            │
│   使用 L1 的同一份 processed CSV（單一資料來源，不重做資料層）            │
└──────────────────────────────────────────────────────────────────────┘
```

**分層的三條硬規則**

| # | 規則 | 理由 |
|---|---|---|
| A1 | App 執行期間**不連任何後端**（無 REST、無 WebSocket、無遙測） | V1 不連 server；離線可 demo、可稽核、不收集個資 |
| A2 | L1 是唯一寫入「餐食資料域」的地方；App 只能讀 | 資料可重跑、可驗證；App 內不可手改營養值 |
| A3 | L3 只讀 L1 的產出，**不得**另建第二套營養分數 | 避免 App 與研究層結果不一致（競賽問答最易被追問） |

---

## 2. L1 資料建置層（Python，不在 App 內）

### 2.1 職責

1. 取得上游來源（可重跑、可驗證、冪等）：
   - NTUFOOD（`pcwu2022/ntufood`，176 筆餐廳）— 已獲作者回信同意使用，需標註來源、**不得再散布**
   - 食藥署食品營養成分資料集（每 100g 營養；**不含 GI**）— 開放資料，需標註來源
2. ETL 成結構化資料（`data/processed/`）：`restaurants.csv`、`nutrition_reference.csv`、
   `meals.csv`、`genre_map.csv`。
3. 產出 App 可打包的資料包（`app/assets/data/`）＋ manifest（版本、SHA256、列數、來源時間）。
4. 執行資料契約測試（`tests/test_data_contract.py`）：缺資料時 **skip**，**絕不自己下載**。

### 2.2 輸入與輸出（精確檔案）

| 階段 | 產出 | 版控 |
|---|---|---|
| fetch | `data/raw/ntufood/...`、`data/raw/fda/20_2.csv.zip`、`data/raw/sources_manifest.json`（url / fetched_at / sha256 / bytes） | 不進版控（`/data/` 已 gitignore；NTUFOOD 未見明確 LICENSE） |
| ETL | `data/processed/{restaurants,nutrition_reference,meals,genre_map}.csv` | 不進版控（可 100% 重建） |
| bundle | `app/assets/data/nutriaccess_bundle_v1.json`、`app/assets/data/manifest.json`（可另含 `nutriaccess_seed_v1.sqlite`） | **進版控**（App 執行所需） |
| 契約測試 | `tests/test_data_contract.py` | 進版控 |

### 2.3 可追溯性（每筆資料都帶）

`source` / `source_url` / `fetched_at`（ISO8601 +08:00）/ `provenance_note` / `confidence`，
外加 `data_sufficiency`（`sufficient` / `partial` / `insufficient`）
與**逐維度**的來源與可信度（`DimensionProvenance`）。
詳見 `01_data_model.md` §0.4–§0.5。

### 2.4 L1 的已知資料邊界（不可迴避）

| 有 | 沒有 |
|---|---|
| 176 筆餐廳：名稱、區域、型別、價位級距 1–5、座標、用餐標記 | 菜單、照片、餐點、價格金額、營業時間、評分 |
| 87 種食材每 100g 營養（熱量／醣類／蛋白質／脂肪／纖維／鈉） | **GI（升糖指數）** — 食藥署該資料集不含此項 |
| 93 筆「依型別推論」的代表性餐點（`confidence=Estimated`） | 店家實際菜單、實際份量、實際價格 |

> **餐點 93 筆全部是型別推論產物，不是任何店家的真實菜單**；App 與任何對外說法都不得如此描述。

---

## 3. L2 App 層（Flutter，離線）

### 3.1 技術選型（依 `docs/MVP-範圍與UI設計.md`）

| 項目 | 選擇 | 備註 |
|---|---|---|
| 框架 | Flutter，一份 code | 目標 Android + Windows；**不做 iOS / Web** |
| 地圖 | `flutter_map` + OpenStreetMap 圖磚 | 不使用 Google Maps 圖磚；`google_maps_url` 僅作「開啟導航」連結 |
| 資料庫 | Drift（SQLite） | 資料包在 App 內，離線可用 |
| 評分 | 裝置端計算 | 五維度加權 → 紅綠燈；排序見 `03_scoring_and_phfai_rules.md` |
| 網路 | **無** | V1 不連 server、不需帳號、不做雲端同步 |

### 3.2 模組地圖（對應 `02_app_contracts.md`）

```
app/lib/
├── main.dart                     啟動：seed 匯入 → Drift 開啟 → 地圖首頁
├── data/
│   ├── db/app_database.dart      Drift schema（見 01_data_model.md §2）
│   ├── db/seed_loader.dart       首次啟動匯入資料包（見 04 §6）
│   └── models/                   Restaurant / DishTemplate / Meal / NutritionValue / …
├── domain/
│   ├── scoring/weights.dart            Weights（預設值，待營養師顧問核定）
│   ├── scoring/meal_scorer.dart        MealScorer.score(Meal, Weights) → DishScore
│   ├── scoring/light_level.dart        LightLevel.classify(score)
│   ├── scoring/restaurant_scorer.dart  RestaurantScorer.overall(List<DishScore>)
│   ├── geo/geo_index.dart              GeoIndex + 起點集合（座標由引擎線匯入）
│   ├── nutrition/nutrition_lookup.dart NutritionLookup（每 100g / 份量縮放）
│   └── filter/filter_state.dart        FilterState（距離/價位/種類/燈號）
├── ui/
│   ├── map_home_page.dart        畫面 1
│   ├── restaurant_list_page.dart 畫面 2
│   ├── restaurant_detail_page.dart 畫面 3
│   ├── side_drawer.dart          畫面 4
│   └── filter_dropdown.dart      畫面 5
└── research/                     （App 內不執行研究；此資料夾不建）
```

### 3.3 畫面 ↔ 契約對應

| 畫面 | 主要輸入 | 主要輸出 | 用到的契約 |
|---|---|---|---|
| 1 地圖首頁 | `FilterState`、起點／定位 | 餐廳節點（顏色＝整體燈號）、底部卡片（店名／距離／價位／種類／燈號／推薦菜 1–2 道） | `GeoIndex`、`RestaurantScorer`、`FilterState` |
| 2 餐廳列表 | `FilterState`、排序鍵（距離／分數） | 每列：店名、種類＋價位、距離、燈號（圓點＋**文字**）、店內最推薦的一道菜 | `RestaurantScorer`、`FilterState`、排序 `S(u,m)` |
| 3 餐廳詳情 | 餐廳 | 整體燈號＋一句話、菜色列表（照分數排）、五維度條狀圖 | `MealScorer`、`DishScore`、`NutritionLookup` |
| 4 側邊欄 | `UserConditions` | 功能／我的／說明 三區 | `UserConditions`（V1 僅糖尿病，預設勾選） |
| 5 篩選下拉 | `FilterState` | 距離 500/1000/2000/5000 m、價位 1–5、種類多選、燈號三選 | `FilterState` |

> 所有數字皆為**估計範圍**呈現；顏色之外一律附文字（紅／黃／綠 → 少吃／留意／適合）。

### 3.4 App 端不做的事（V1）

拍照辨識、完整病歷輸入、其他五種病（腎臟病／高血壓／高血脂／痛風／心血管）個人化、
帳號、雲端同步、血糖紀錄、後端伺服器、iOS、Web。

### 3.5 使用者目標層資料流（個人化權重）

> 目標→權重的**唯一**定義是 `config/goal_profiles.yaml`（App 端資產逐字相同）；
> canonical 權重檔 `config/scoring_weights.yaml` **仍是唯一的可調常數來源**。
> 介面簽名見 `02_app_contracts.md` §13，資料模型見 `01_data_model.md` §6，行為規則見 `03` §10。

```
App「我的目標」頁（勾選：少油／少鹽／少糖／清淡／想減肥／想減體脂／高纖維／想穩定血糖）
        │  唯讀設定檔 config/goal_profiles.yaml（App 端資產由 build_flutter_assets.py 逐字複製）
        ▼
compose(base＝canonical 權重, goals, profiles) → 個人權重（正規化，總和 1.0）
        │  寫本機（LocalStore）：UserGoals ＋ PersonalWeightProfile（含 source／版本／時間）
        ▼
燈號（五維度加權，餵入個人權重；GI 仍恆缺 → 重新正規化、標 degraded）
排序（S(u,m)：排序權重沿用 canonical sorting.w；F 併入目標偏好分數）
PHFAI（A(u,x)：通過硬限制且個人化分數 ≥ 該生活圈分數中位數）
        │
        ▼
全程離線：不需帳號、不上傳、不同步、不連後端；資料只存在使用者自己的手機
```

| # | 規則 |
|---|---|
| G-1 | 目標→權重的映射**只有一份**：`config/goal_profiles.yaml`；App 端資產由 `scripts/build_flutter_assets.py` 逐字複製（不手貼） |
| G-2 | canonical 權重檔 `config/scoring_weights.yaml` **仍是唯一的可調常數來源**；目標檔只放「目標→權重增量」與排序偏好，不含門檻／換算／PHFAI 參數 |
| G-3 | 勾選變動 → **立即**重算燈號、排序與 PHFAI（沿用既有 `FilterState` 即時重算機制） |
| G-4 | 個人權重與勾選**只存在本機**：不上傳、不同步、不連後端（與 D1／D2 一致） |
| G-5 | 目標層**不引入** g／mg 門檻；研究層的臨床門檻不進 App 介面 |
| G-6 | 目標→權重的對應是**暫用值・尚未經營養師顧問核定**；未勾任何目標時燈號與排序逐項等於 canonical 結果 |

---

## 4. L3 研究／評估層（Python，競賽證據，非使用者路徑）

### 4.1 定位

- **不是** App 的一部分；App 使用者永遠看不到 PHFAI 數字。
- 用途：初審／決賽的「證據」——Baseline A/B vs Proposed 比較、PHFAI 與五項取得缺口、
  臨床硬限制違反率、資料覆蓋率、資料缺失率。
- 輸入與 App **同一份** `data/processed/*.csv`（單一真相來源）。

### 4.2 模組

| 檔案 | 職責 | 主要輸出 |
|---|---|---|
| `research/patient_fixtures.py` | 20–30 組**合成**患者（糖尿病 + 大學生），全部 `is_synthetic=1` | `patients.json` |
| `research/phfai.py` | `PHFAI(u,x) = 100 × |A(u,x)| / |M(x)|` ＋ 五項取得缺口 ＋ 覆蓋率 | `phfai.json` / `phfai.csv` |
| `research/baselines.py` | Baseline A（價格/距離/類別）、Baseline B（生成式 AI，**V1 不執行**）、Proposed | `baselines.json` |
| `research/metrics.py` | 臨床硬限制違反率、預算符合率、距離符合率、重複輸入一致性、未知資訊辨識率、Top-K、反應時間 | `metrics.json` |
| `research/report.py` | 彙整成 Markdown + 圖 | `reports/` |

### 4.3 合成患者（不是真實病歷）

- 20–30 組，全部為**人工構造的合成情境**（含 HbA1c、預算、步行距離、用餐時段、每餐醣類上限）。
- 每組帶 `is_synthetic=1` 與 `source='synthetic_fixture'`；任何輸出都必須標註「模擬患者」。
- **不得使用真實病歷**；不得宣稱健康效益或推論糖尿病風險下降；不得建議用藥。

### 4.4 與 App 的關係

| 面向 | App（L2） | 研究層（L3） |
|---|---|---|
| 條件來源 | 使用者端 V1 只有「糖尿病」開關 | 20–30 組合成患者情境 |
| 每餐醣類上限 | 預設 **未設定 → 標「待確認」** | 合成患者有明確上限（實驗需要） |
| 排序對象 | 餐廳 / 餐點（使用者可操作） | 餐點（批次評估） |
| 輸出 | 燈號 + 排序 + 理由 | PHFAI + 五缺口 + 三模型指標 |
| 共用 | 同一份 `data/processed/*.csv`、同一套權重常數、同一套硬限制規則 | 同左 |

> **共用常數的落實方式**：**所有**可調常數（權重、燈號門檻、維度分段表、烹調規則、
> 排序換算、硬限制對應、PHFAI 參數）都在**同一個**機器可讀設定檔
> `config/scoring_weights.yaml`（引擎 v3 canonical 版，欄位與引擎一致）；
> Dart 端與 Python 端各自載入同一份檔案，避免兩套實作漂移
> （見 `03_scoring_and_phfai_rules.md` §7–§8）。
> **程式碼不得寫死任何數值；權重與門檻目前的性質標記是「暫用值・待營養師顧問核定」
> （目前沒有營養師／醫師顧問可用），設定檔未解析時 App 不顯示任何紅綠燈。**

---

## 5. 資料域分離（個人資料域 vs 餐食資料域）

| | 餐食資料域（Food Domain） | 個人資料域（Personal Domain） |
|---|---|---|
| 內容 | Restaurants、DishTemplates、MealIngredients、NutritionReference | UserConditions、UserGoals、PersonalWeightProfile、Favorites、RecentlyViewed、RecommendationLogs、Feedback |
| 來源 | L1 資料建置層（公開授權資料） | 使用者在本機的動作與設定 |
| 寫入者 | 只有 L1（App 唯讀） | 只有 App（使用者裝置本機） |
| 離開裝置 | 否（V1 無上傳） | 否（V1 無帳號、無同步） |
| 個資 | 無 | V1 僅「糖尿病」開關、**勾選的目標與推導出的個人權重**、收藏／瀏覽紀錄，**不含真實病歷** |

**分離的四條實作規則**

| # | 規則 |
|---|---|
| S1 | App 端任何使用者動作**只寫個人資料域**；不得回寫餐食資料域的營養或燈號欄位 |
| S2 | `RecommendationLogs` 只存**識別碼**（`mealId` / `restaurantId`）與排序參數，不複製營養值快照（避免兩份真相） |
| S3 | 個人資料域的表在資料包匯入時**不被覆寫**（seed 只寫餐食資料域 + `AppMeta`） |
| S4 | 個資欄位（`UserConditions`）標 `isSynthetic=1` 與 `source`；無真實病歷進入本 App |

> 研究層的合成患者與 App 的個人資料域是**不同實體、不同儲存位置**：
> 前者在 Python fixtures（`research/`），後者在裝置 SQLite。兩者不合流、不互相匯入。

---

## 6. 資料流（端到端）

```
NTUFOOD repo + 食藥署 zip
        │  fetch_sources.py（記 url/fetched_at/sha256/bytes）
        ▼
   data/raw/ + sources_manifest.json
        │  build_processed.py（串流掃 FDA zip，不解壓 66MB CSV）
        ▼
data/processed/*.csv ── build_app_bundle.py（欄位對映＋每成分份量＋manifest）──▶ app/assets/data/*
        │                                                                │
        │  tests/test_data_contract.py（缺檔 skip，不下載）               │ 首次啟動匯入
        ▼                                                                ▼
   契約測試通過                                          Drift(SQLite) ── MealScorer/LightLevel/
                                                                      RestaurantScorer/GeoIndex ── 五畫面
                                                                              │
                                             JSON/SQLite（本機產出）            ▼
                                                          research/ ── PHFAI / baselines / metrics ── reports/
```

**唯一允許的跨層通道**：L1 → L2 的資料包（檔案 + checksum）、L3 → 報告檔（不回流到 L1/L2）。

---

## 7. 失敗與降級總表（架構層級）

| 故障 | 偵測點 | 降級行為 |
|---|---|---|
| 資料包缺檔／checksum 不符 | `seed_loader` 比對 `manifest.json` | 進入「資料未匯入」畫面，**不顯示任何燈號**（不得以 0/100 代替） |
| `flutter` SDK 未安裝 | 建置機 | 無法編譯／執行 App → 改以 L3 研究層 + 畫面稿交付（見 `05_milestones_and_risks.md` R1/R2） |
| 權重／門檻未核定（`source` 為暫用值） | `Weights.isResolved == false` 或門檻未解析 | 顯示「權重待核定」＋「權重為暫定值，待營養師顧問核定」，**不顯示任何燈號**；不得以預設數字運算 |
| GI 無資料來源 | `MealScorer` | 該維度恆為 Unknown → 以可用維度重新正規化權重計分 + `degraded=true` + UI 標示降級 |
| 上游不再更新 | `AppMeta.dataVersion` | 資料包版本凍結；App 顯示資料擷取日期，不宣稱會持續更新 |

---

## 8. 與企劃書的差異（已裁決，以 MVP 範圍文件為準）

| 企劃書 §10 / §4.2 的規劃 | V1 實際採用 | 裁決依據 |
|---|---|---|
| 前端 React / Next.js + Streamlit（Web） | Flutter（Android + Windows） | `docs/MVP-範圍與UI設計.md`「平台與技術」 |
| 後端 Python / FastAPI + PostgreSQL / Supabase | **無後端**；資料包在 App 內 | MVP 文件「V1 不連 server、不需帳號」 |
| Leaflet + OpenStreetMap | `flutter_map` + OpenStreetMap | 同上（地圖方案一致，渲染套件換成 Flutter 生態） |
| 後端 API + 登入 + RBAC | **無帳號、無權限系統** | MVP 文件「不在 V1：帳號、雲端同步、後端伺服器」 |
| 多模態 LLM／OCR／VLM 解析菜單與照片 | **不做** | 上游 NTUFOOD 無菜單、無照片，無素材可用 |
| 雲端部署、醫療端／政府端 | 全部列為路線圖 | MVP 文件與初審最小成果 |

差異的完整理由見 `06_decisions_log.md` D1／D2／D3／D4。
