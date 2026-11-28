# 04 — 資料管線 → App 資料的完整轉換路徑

> 輸入：`scripts/build_processed.py` 產生的 `data/processed/*.csv`（資料管線分支，commit `af1282f`）。
> 欄位字典見該分支的 `docs/data_provenance.md`。**本文件不重做資料層**，只描述「從 CSV 到 App 內」的轉換。

---

## 1. 全鏈路

```
scripts/fetch_sources.py
   │  NTUFOOD repo + 食藥署 zip
   │  → data/raw/… + data/raw/sources_manifest.json (url, fetched_at, sha256, bytes)
   ▼
scripts/build_processed.py
   │  → data/processed/restaurants.csv      (176 列)
   │  → data/processed/nutrition_reference.csv (87 列)
   │  → data/processed/meals.csv             (93 列)
   │  → data/processed/genre_map.csv         (25 列)
   ▼
scripts/build_app_bundle.py        ★ 新增（尚未實作，屬資料/引擎線）
   │  1. 讀 4 支 CSV
   │  2. 匯入 MEAL_RECIPES → meal_ingredients（每成分克數）
   │  3. 推導旗標：contains_dry_weight / is_added_sugar_source / fiber_reported
   │  4. 產生逐維度來源與可信度（dimension_provenance / DimensionProvenance 表）
   │  5. 產生 manifest（版本、SHA256、列數、來源時間、weightsVersion/weightsSource/weightsSha256）
   ▼
app/assets/data/nutriaccess_bundle_v1.json   ← App 打包用（canonical）
app/assets/data/manifest.json
app/assets/data/nutriaccess_seed_v1.sqlite   ← 可選加速用（見 §6.3）
   ▼
Drift seed（首次啟動匯入）→ Restaurants / DishTemplates / MealIngredients / NutritionReference
```

---

## 2. 欄位對映表

### 2.1 `restaurants.csv` → `Restaurants`

| CSV 欄位 | Drift 欄位 | 型別 | 轉換規則 |
|---|---|---|---|
| `restaurant_id` | `restaurantId` | Text | 直接（`R001`…） |
| `name_zh` | `nameZh` | Text | 直接 |
| `area` | `area` | Text | 直接（中文區域） |
| —（由 `area` 反查） | `areaCode` | Text | 由 `LOCATION_ZH` 反查；無對應則填 `area` 原文 |
| `genre` | `genre` | Text | 直接 |
| `genre_zh` | `genreZh` | Text | 直接 |
| `price_tier` | `priceTier` | Int? | **空字串 → NULL**（4 筆）；`"3"` → 3；**不得**轉 0 |
| `one_person`…`slow_eat` | 同名 | Int | `"1"`/`"0"` → 1/0 |
| `lat` / `lng` | `lat` / `lng` | Real | 直接（不四捨五入） |
| — | `googleMapsUrl` | Text? | 由 `name_zh` + 座標組成 `https://www.google.com/maps/search/?api=1&query=<name>@<lat>,<lng>`（**僅供使用者主動開啟導航；不擷取、不儲存評論或照片**） |
| — | `templateScope` | Text | `restaurant` = 該店有掛到模板餐點；`genre_only` = 只用型別通用模板 |
| `source` | `source` | Text | 直接（`NTUFOOD`；**餐廳域**，資料集層級來源，不屬營養域枚舉） |
| `source_url` | `sourceUrl` | Text | 直接 |
| `source_fetched_at` | `fetchedAt` | Text | 直接（ISO8601） |
| — | `provenanceNote` | Text | 「座標為上游原值，未獨立校正；無菜單、價格金額、營業時間、評分」 |
| — | `confidence` | Text | `Measured`（直接抄錄自來源清單） |
| — | `dataSufficiency` | Text | `partial`（缺菜單／金額／營業時間） |

### 2.2 `nutrition_reference.csv` → `NutritionReference`

| CSV 欄位 | Drift 欄位 | 轉換規則 |
|---|---|---|
| `ingredient_key` | `ingredientKey` | 直接 |
| `name_zh` | `nameZh` | 直接（含 `(...)` 近似註記） |
| `category` | `category` | 直接（FDA 食品分類） |
| `per100g_kcal` … `per100g_sodium_mg` | 同名 | 直接（單位：kcal / g / mg） |
| — | `fiberReported` | **需資料管線補旗標**（見 §5 P1）。過渡期規則見下 |
| — | `sugarReported` | V1 一律 `false`（FDA 該分析項未取「糖」） |
| `fda_sample_name` | `fdaSampleName` | 直接 |
| — | `approximationNote` | 由 `name_zh` 中的 `(...)` 抽出；無則 NULL |
| `source` | `source` | Text | `TFDA`（V1 只用食藥署；`USDA` 保留給未來） |
| `source_url` / `fetched_at` | 同名 | 直接 |
| — | `confidence` | `Measured`（直接取自 FDA 實測列）／`Estimated`（**近似對應**到最近似 FDA 樣品時） |
| — | `dataSufficiency` | `fiberReported==false` → `partial`；否則 `sufficient` |

> **`fiberReported` 的過渡期處理（務必照做）**：目前 `per100g_fiber_g` 在 FDA 未列該項時被寫成 `0`。
> 若直接使用，會把「未列」當成「0 g 纖維」→ 該餐纖維維度被低估 → **違反 N1/N6**。
> 過渡期規則：`per100g_fiber_g == 0` 且 `category` ∈ {蔬菜類, 豆類, 穀物類, 水果類} → 視為**未知**
> （`fiberReported = false`）。此為啟發式，**必須**由 P1 的上游修正取代。

### 2.3 `meals.csv` → `DishTemplates`

| CSV 欄位 | Drift 欄位 | 轉換規則 |
|---|---|---|
| `meal_id` | `mealId` | 直接 |
| `restaurant_id` | `restaurantId` | 空字串 → **NULL**（型別通用餐點） |
| `restaurant_name_zh` | `restaurantNameZh` | 空字串 → NULL |
| `genre` / `genre_zh` | 同名 | 直接 |
| `meal_name_zh` | `mealNameZh` | 直接 |
| `staple_g` / `protein_g` / `veg_g` / `sauce_g` | 同名 | 直接（g） |
| `est_kcal` | `estKcal` | 直接（kcal） |
| `est_carbs_g` … `est_sodium_mg` | 同名 | 直接（g / mg） |
| `price_tier` | `priceTier` | 空字串 → NULL |
| — | `containsDryWeight` | 由 `meal_ingredients` 中任一 `isDryWeight` 推導 |
| — | `templateScope` | `restaurant_id` 非空 → `restaurant`；否則 `genre` |
| `confidence` | `confidence` | 直接（`Estimated`） |
| `nutrition_basis` | `nutritionBasis` | 直接 |
| — | `dimensionProvenance` | **逐維度**的 `{source, confidence, note}`（依 `01` §0.4；由 bundle builder 依成分與來源規則產生） |
| `provenance_note` | `provenanceNote` | 直接（**不得**改寫或刪減「非店家實際菜單」字樣） |
| `source` | `source` | 直接 |
| — | `dataSufficiency` | 依 `01` §0.2 計算（見 §2.5） |

### 2.4 `MEAL_RECIPES` → `MealIngredients`（**CSV 沒有，必須另外取得**）

> ⚠️ **關鍵限制**：`meals.csv` 只輸出四類成分的**總重**（`staple_g`…`sauce_g`）與
> `ingredient_keys`（以 `|` 分隔的鍵順序）；**每個成分的個別克數只存在於
> `scripts/build_processed.py` 的 `MEAL_RECIPES`**（`[(ingredient_key, grams), ...]`）。
>
> **若沒有這張表，App 無法**：(a) 重算營養值、(b) 顯示含哪些食材、(c) 計算「糖」與「烹調方式」
> 兩個維度（見 `02` §4.1）。因此 bundle builder **必須** `import` 該常數並展開。

| 來源 | Drift 欄位 | 轉換規則 |
|---|---|---|
| `MEAL_RECIPES[i].items[j][0]` | `ingredientKey` | 直接 |
| `MEAL_RECIPES[i].items[j][1]` | `grams` | 直接（g） |
| `INGREDIENT_ROLE[key]` | `role` | 直接（`staple`/`protein`/`veg`/`sauce`） |
| `DRY_STATE_INGREDIENTS` | `isDryWeight` | 直接 |
| 甜味成分集合（見 `02` §4.1） | `isAddedSugarSource` | 直接 |
| — | `source` | `build_processed.py:MEAL_RECIPES` |

> **上游待修（P2，強烈建議）**：在 `meals.csv` 增加一個 `ingredient_grams_json` 欄位
> （`[{key, grams, role}]`），讓 CSV 自帶成分明細，App 就不必依賴 Python 常數。

### 2.5 `dataSufficiency` 的計算（bundle builder 執行）

```
A(v) = {carbs, sugar, fiber, cooking}
carbs  可評估 ⟺ meal_ingredients 中至少一項的 carbs 可得 且 est_carbs_g 有值
sugar  可評估 ⟺ 有 isAddedSugarSource 成分 且其 per100gCarbsG 可得
fiber  可評估 ⟺ 所有成分的 fiberReported 都為 true
cooking 可評估 ⟺ ingredients 完整（可判斷用油/滷醬/高湯/生食）
missing = |A(v) \ 可評估|
missing == 0 → sufficient
missing == 1 → partial
missing >= 2 或 carbs 不可評估 → insufficient
```

### 2.6 `dimensionProvenance` 的產生（bundle builder 執行）

> **要求**：五維度每一個都要標註來源與可信度；不得有維度「來源不明」。
> `confidence` 詞彙（**只有三個值**）：`Measured` / `Estimated` / `Unknown`
> （`Measured` ≡ 企劃書 §4.2 的 `Verified`，即直接取自來源的實測值）。
> `model-derived` 是 **source** 的值，不是 confidence；V1 沒有任何 `model-derived` 實例。

| 維度 | source | confidence | 產生規則 |
|---|---|---|---|
| `carbs` | `TFDA`（每 100g 實測值 × 推定量份量） | `Estimated` | 固定 |
| `sugar` | `TFDA`（每 100g 碳水，近似對應的代理推導） | `Estimated` | 固定；note 必含「FDA 未取『糖』，為代理推導值」 |
| `fiber` | `TFDA`（每 100g 膳食纖維） | `Measured` | 若任一成分 `fiberReported == false` → 該道菜的纖維維度為 `Unknown` |
| `gi` | NULL（無來源） | `Unknown` | 固定；`modelRef` 恆 null |
| `cooking_method` | `type-inferred` | `Estimated` | 固定；note 必含「由成分推得，非店家揭露的實際工法」 |

**禁止**：**V1 不含視覺模型與影像資料**；不得在任何欄位、UI、文件或報告中把上述維度或權重
描述為來自視覺模型；`model-derived` 在 V1 **沒有任何實例**（擴充點保留給 V2）。
若日後導入，必須改標 `source=model-derived` 並填 `modelRef`（模型名稱／版本／權重檔／授權），
見 `03` §8.3 與 `02` §12。

資料集層級的宣告另寫入 `DimensionProvenance` 表（供「紅綠燈說明」頁引用）。

---

## 3. 份量單位與 UI 標示

### 3.1 兩種重量狀態

| 狀態 | 食材 | 說明 |
|---|---|---|
| **乾重（dry weight）** | `rice_white`, `rice_brown`, `noodles`, `spaghetti`, `rice_noodle`, `flour`, `soba`(濕麵，例外), `udon`(冷凍，例外) | FDA 對米、麵、粉只有**乾燥值**，因此克數是生／乾重（例：乾麵條 90 g 煮成一份麵） |
| **可食重（as-served）** | 其餘（`udon`、`soba` 為可食狀態；`sea_bass` 以清蒸熟重計） | — |

### 3.2 UI 標示規則（強制）

| 位置 | 必備標示 |
|---|---|
| 菜色詳情頁的份量說明 | 含乾重成分者：**「份量含乾重成分（米／麵／粉以乾重計）」** |
| `containsDryWeight == true` 的菜色 | 列表與詳情皆加一個小標記 `乾重` |
| 高湯類餐點 | **「高湯以未稀釋濃高湯計，鈉為上限估計」**（`provenance_note` 已含，UI 須顯示） |
| 所有營養數字 | 以**範圍**呈現（`lo–hi`），並附「數字是範圍，僅供參考」 |
| 近似對應的食材 | 顯示 FDA 對應說明（例：`雞腿(以去皮去骨雞腿計)`） |

> **為什麼這是硬規則**：使用者看到「白飯 200 g」會以為是熟飯的 200 g；乾重 200 g 米飯煮熟約
> 500–600 g。若不標示，使用者會**低估份量**，而本 App 的核心價值就是份量判斷。

### 3.3 估計範圍的產生

```
u = 設定檔的相對不確定度（`phfai` 區段；目前 0.20，待核定）
u = 0 當 confidence == measured
lo = value × (1 − u)；hi = value × (1 + u)
```

- 例（`u = 0.20` 時）：`est_carbs_g = 58.0` → 顯示「醣類 46–70 g」（不是「58 g」）。
- `u` 是**預設假設**（未經驗證的不確定度），權威值待營養師／專家校準；只放在
  單一設定檔 `config/scoring_weights.yaml` 的 `phfai` 區段，程式碼不得寫死。

---

## 4. confidence / 推估值的 UI 標示規則

| `confidence` | UI 呈現 | 允許的文案 |
|---|---|---|
| `Measured` | 正常數值（無範圍） | 「來源標示值」 |
| `Estimated` | **範圍 + 標章** | 標章「估計值」；文案「依型別推論之代表性餐點，非店家實際菜單」 |
| （無 `model-derived` 實例） | — | `source=model-derived` 在 V1 **沒有任何實例**（視覺模型屬 V2）；因此缺少維度的 `confidence` 一律是 `Unknown`，不會出現「模型推導值」這種 confidence |
| `Unknown` | **不得呈現數值** | 只顯示「資料不足」 |

### 4.1 三層誠實標示（固定文案）

| 層 | 出現位置 | 文案 |
|---|---|---|
| L-a | 每道菜（列表與詳情） | 標章：**估計值** |
| L-b | 餐廳詳情頁的菜色列表上方 | 「以下為依店家名稱與型別推論的代表性餐點，**非店家實際菜單**」 |
| L-c | 「說明 → 紅綠燈說明」頁 | 「餐點、份量與營養皆為推估值；GI 資料不足；權重為暫定值，待營養師顧問核定；資料不足者一律標示『資料不足』，不給 0 分或 100 分。」 |

### 4.2 價格標示

`price_tier` 1–5 顯示為 🪙 數量（與 NTUFOOD 網站一致）或 `$`～`$$$$$`；
**不得**顯示任何 TWD 金額（沒有金額資料）。無價位者顯示「無價位資料」。

---

## 5. 資料管線待修項（不阻塞 App，但影響正確性）

| # | 項目 | 影響 | 建議 |
|---|---|---|---|
| **P1** | `nutrition_reference.csv` 缺 `fiber_reported` 旗標（未列膳食纖維被寫成 `0`） | 纖維維度被低估 → 違反 N1/N6 | `build_processed.py` 在 FDA 無該列時輸出空字串而非 0；bundle builder 讀空字串 → 未知 |
| **P2** | `meals.csv` 無每成分克數 | App 無法重算營養、無法算糖／烹調維度 | 加 `ingredient_grams_json` 欄位 |
| **P3** | FDA 資料集有「糖」分析項，但管線只取 6 項 | 糖維度只能用代理值 | 視時間允許，擴充 `ANALYSIS_ITEMS` 加「糖」（注意 FDA 資料集該列可能大量缺漏 → 仍可能維持代理值） |
| **P4** | `meals.csv` 無 `data_sufficiency` 欄位 | 各層判定邏輯不一致 | 由 bundle builder 統一計算（§2.5），或上游直接輸出 |
| **P5** | `restaurants.csv` 無 `area_code` | App 無法做區域分組 | 由 `area` 反查（§2.1），或上游加欄位 |

> **P1 與 N1/N6 是同一件事的兩端**：App 端已寫好「缺值不得當 0」的規則，
> 資料端卻把「未列」寫成 0。兩邊都要對齊，否則規則會被資料繞過。

---

## 6. 資料更新流程

### 6.1 建置端（人工觸發，非 App 自動）

```bash
python scripts/fetch_sources.py          # 冪等；--refresh 強制重抓；--offline 只重建 manifest
python scripts/build_processed.py        # 重建 data/processed/*.csv
pytest -q                                # 資料契約測試（缺檔 skip，絕不自己下載）
python scripts/build_app_bundle.py       # → app/assets/data/* ＋ manifest.json
git commit -am "Update app data bundle vN"   # 資料包進版控（App 執行所需）
```

> **NTUFOOD 不會再更新**（作者已離開台大，無使用者回報即停止），因此
> `data/processed/restaurants.csv` 在實務上是**凍結**的；更新流程主要用於
> 食藥署資料集更新或管線邏輯修正。App **不得**宣稱資料會持續更新。

### 6.2 manifest.json（版本與校驗）

```json
{
  "dataVersion": "v1.0.0",
  "builtAt": "2026-11-29T10:00:00+08:00",
  "schemaVersion": 3,
  "weightsVersion": "scoring-v1-provisional-2026-11-29",
  "weightsSource": "暫用值・待營養師顧問核定",
  "weightsSha256": "…",
  "files": [
    { "name": "nutriaccess_bundle_v1.json", "sha256": "…", "bytes": 214567 },
    { "name": "nutriaccess_seed_v1.sqlite", "sha256": "…", "bytes": 332100 }
  ],
  "rowCounts": { "restaurants": 176, "dish_templates": 93,
                 "meal_ingredients": 402, "nutrition_reference": 87 },
  "sourceManifestSha256": "…",
  "notes": "NTUFOOD 已獲作者授權使用，標註來源、不再散布"
}
```

### 6.3 App 首次啟動的資料匯入方式（Drift seed）

**採用策略：canonical JSON bundle + 一次性匯入；SQLite seed 僅為啟動加速的可選項。**

理由：JSON 是 canonical（可 diff、可 checksum、跨 SQLite 版本安全）；直接以預建 `.sqlite`
作為 seed 會綁定 SQLite 檔案格式與 schema 版本，Drift 升版時容易出錯。

**流程**

```
App 啟動
 └─ Drift.open() → MigrationStrategy
      ├─ beforeOpen:
      │    1. 讀 AppMeta.dataVersion
      │    2. 若與 manifest.dataVersion 相同 → 跳過匯入（後續啟動 < 1 s）
      │    3. 否則：
      │       a. 讀 asset 'assets/data/nutriaccess_bundle_v1.json'
      │       b. 計算 SHA256 → 與 manifest 比對
      │          · 不符 → 進入「資料未匯入／需更新」畫面（不得顯示任何燈號）
      │       c. 比對 schemaVersion：不相容 → **不嘗試匯入**，保留舊資料並提示
      │       d. 單一 transaction：batch.insertAll(4 張表)
      │          （只寫餐食資料域；個人資料域完全不動）
      │       e. 寫入 AppMeta：dataVersion / bundleSha256 / schemaVersion / builtAt
      └─ onCreate → onUpgrade → 依 schemaVersion 做 migration
```

**匯入實作要點**

| # | 要點 |
|---|---|
| I1 | 匯入在 `beforeOpen` 中以**單一 transaction** 完成；失敗則整批 rollback，不得留下半套資料 |
| I2 | 匯入只寫 `Restaurants` / `DishTemplates` / `MealIngredients` / `NutritionReference` / `DimensionProvenance` + `AppMeta`；`UserConditions` / `Favorites` / `RecentlyViewed` / `RecommendationLogs` / `Feedback` **完全不動**（資料域分離規則 S3） |
| I3 | 匯入前先 `DELETE` 舊的餐食資料域列（同 transaction），避免版本殘留 |
| I4 | 匯入後跑一次**自我檢查**：`restaurants == 176`、`dish_templates == 93`、`meal_ingredients` 每列 ≥ 2；不符 → 標記 `dataIntegrity = false` 並在 UI 顯示警告（**不影響其他功能，但燈號須標示「資料可能有誤」**） |
| I5 | 若改用預建 `.sqlite` 作為加速：啟動時 `rootBundle.load` → 寫入 app files dir → 以 `PRAGMA user_version` 與 Drift `schemaVersion` 比對；**不一致就退回 JSON 匯入路徑**，不得勉強開啟 |
| I6 | 匯入耗時目標 < 3 s（176 + 93 + ~400 列，`batch.insertAll` 應遠低於此） |
| I7 | 首次啟動若資料包缺失（asset 打包遺漏）→ 顯示可讀錯誤畫面 + App 版本 + manifest 期望值，**不得**以空資料啟動後顯示滿版「資料不足」 |

**Drift schema 版本對照**

| `schemaVersion` | 變更 |
|---|---|
| 1 | 初版（`01_data_model.md` §2） |
| 2 | 加 `MealIngredients`（P2 落地後） |
| 3 | 加 `NutritionReference.fiberReported` / `sugarReported`（P1 落地後） |
| 4 | 加 `DimensionProvenance` 表與 `DishTemplates.dimensionProvenance` |

> 每次 schema 變更都要**同時**更新 `manifest.schemaVersion` 與 Drift `schemaVersion`，
> 否則 I5 的 SQLite 加速路徑會開到舊 schema。

---

## 7. 轉換的失敗模式與處理

| 失敗 | 偵測 | 處理 |
|---|---|---|
| CSV 缺欄／欄位改名 | bundle builder 開頭做欄位斷言 | 立即失敗並印出差異（**不要**默默填 0） |
| `price_tier` 空字串 | 轉換時 | → NULL（不是 0） |
| `restaurant_id` 空字串（通用餐點） | 轉換時 | → NULL + `templateScope='genre'` |
| `est_*` 值為 0（可能是真 0，也可能是缺） | 依 `confidence` + `provenance_note` 判讀 | `Estimated` 且 `provenance_note` 含「未列」→ 視為未知 |
| 資料包 checksum 不符 | 啟動時 | 進入錯誤畫面，**不顯示燈號** |
| App schema 版本高於資料包 | 啟動時 | 拒絕匯入，顯示「請更新資料」 |
| JSON 解析失敗 | 讀取時 | 同 checksum 失敗處理 |
