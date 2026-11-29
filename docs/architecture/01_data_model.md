# 01 — 資料模型（Drift / SQLite）

> 對應 `00_system_architecture.md`。兩套 schema：**Drift（Flutter App 端）** 與 **SQLite（Python 研究層）**。
> 單位一律在欄位名稱或欄位說明標明：距離 `m`、時間 `min`、重量 `g`、金額 `TWD`、鈉 `mg`、熱量 `kcal`。
> 來源資料（`data/processed/*.csv`）的欄位字典見 `docs/data_provenance.md`（資料管線分支）。

---

## 0. 全域設計規則

### 0.1 貫穿所有表的詞彙

| 詞彙 | 型別 | 允許值 | 意義 |
|---|---|---|---|
| `confidence`（**營養域**） | TEXT | `Measured` / `Estimated` / `Unknown` | 這個值有多可信。`Measured`＝直接取自來源的實測值；`Estimated`＝推估值（含近似對應與型別推論）；`Unknown`＝沒有來源，不得編造 |
| `source`（**營養域**） | TEXT | `TFDA` / `USDA` / `type-inferred` / `model-derived` | 這個值從哪來。`TFDA`＝食藥署食品營養成分資料集；`USDA`＝USDA（V1 未使用，保留）；`type-inferred`＝由店家型別推論；`model-derived`＝由模型推導（**V1 未使用**；視覺模型不在 V1） |
| `data_sufficiency` | TEXT | `sufficient` / `partial` / `insufficient` | **資料不足不是錯誤**，要能被表達 |
| `provenance_note` | TEXT | 自由文字 | 這筆值怎麼來的、哪裡不確定、什麼是假設 |
| `dimension_provenance` | TEXT(JSON) | — | **五維度逐維度**的 `{source, confidence, note}`（見 §0.4） |

> **枚舉邊界（必須與引擎 v3 一致）**
> - 上表的 `source` / `confidence` 枚舉適用於**營養域**：`nutrition_reference`、
>   `dish_templates` 的營養欄位與 `dimension_provenance`。
> - **餐廳域**的 `source` 是資料集層級的值（`NTUFOOD`），不屬於上述營養枚舉。
> - `model-derived` 在 V1 **沒有任何實例**：V1 不含視覺模型與影像資料（擴充點保留給 V2，見 `02` §12）。

> `confidence` 詞彙調整說明：為配合「五維度欄位必須標註來源與可信度」的要求，
> 營養域的 `confidence` 定義為 `Measured` / `Estimated` / `Unknown` 三態；
> 企劃書 §4.2 的 `Verified` 對應到 `Measured`（值直接來自來源列）。

### 0.2 `data_sufficiency` 判定規則（App 端）

**評估對象 = 該筆資料在「可評估維度集合 A(v)」上的完整度**，而不是「所有欄位都有值」。

V1 的可評估維度集合固定為：

```
A(v) = { carbs(碳水), sugar(糖), fiber(纖維), cooking(烹調方式) }
```

`gi`（升糖指數）**不在 A(v) 內**——因為它**結構性無資料來源**（食藥署該資料集不含 GI），
屬於「永久缺失」，不是「這筆資料缺了」。因此：

| `data_sufficiency` | 判定條件 | App 行為 |
|---|---|---|
| `sufficient` | A(v) 全部可評估，且成分明細完整（可算出糖與烹調方式） | 可輸出燈號 |
| `partial` | A(v) 缺 1 個維度（例如無成分明細 → 糖不可算；或纖維值來源未列 → 纖維不可算） | 可輸出燈號，但該維度**不計分**（權重重新正規化）並在 UI 標示降級 |
| `insufficient` | A(v) 缺 ≥2 個維度，或 `carbs` 不可評估 | **不輸出任何燈號**，顯示「資料不足」 |

> **重點**：`gi` 缺失 **不影響** `data_sufficiency` 的判定，但**一定**讓評分進入
> `degraded` 模式（見 `03_scoring_and_phfai_rules.md` §2.3）。

### 0.3 「資料不足不得輸出 0 分或 100 分」的硬規則

| 規則 | 內容 | 常見違規 |
|---|---|---|
| **N1** | 維度值缺失 → **不得**以 0（最差）或 1.0（最好）代入 | 把缺纖維當 0 g → 該餐被誤判為紅燈 |
| **N2** | 維度值缺失 → **丟棄該維度**，剩餘權重**重新正規化**（`wᵢ / Σ_available w`），並標 `degraded=true` | 缺維度時整體分數被系統性拉低 |
| **N3** | 可用維度 < 2 → `data_sufficiency=insufficient` → **不輸出分數、不輸出燈號**，改顯示「資料不足」 | 空集合算成 0 分 = 宣稱「非常不適合」 |
| **N4** | 分母為 0 的比率（如 PHFAI 的 \|M(x)\|）→ 輸出「資料不足」，**不得**輸出 0 或 100 | 沒有資料時回報 0 分或 100 分 |
| **N5** | 已知但惡劣的值（例如 carbs = 80 g）**可以**產生 0 分——那是真實的評分，不是缺資料 | 混淆「0 分」與「沒資料」 |
| **N6** | 來源把「未列」寫成 `0` 時（例：FDA 樣品未列膳食纖維 → 記 0），必須由資料管線以旗標標記，App 視為**未知**而非 0 | 把未列當 0 → 纖維維度假扣分 |

> N6 對應 `04_data_pipeline_to_app.md` §5「資料管線待修項 P1」。

### 0.4 五維度的來源與可信度（逐維度必填）

> **要求**：紅綠燈的五個維度（碳水、糖、纖維、GI、烹調方式）**每一個**都必須標註
> `source` 與 `confidence`，並可附 `note`。不得有任何維度「來源不明」。

| 維度 | source（V1 現況） | confidence | note（必填） |
|---|---|---|---|
| 碳水 `carbs` | `TFDA`（每 100g 實測值 × 推定量份量） | `Estimated` | 份量為型別推論的推定值，非店家實際份量 |
| 糖 `sugar` | `TFDA`（每 100g 碳水，用於代理推導添加糖負荷） | `Estimated` | FDA 該分析項未取「糖」，此為**近似對應**的代理值；低估精緻糖的成分（醬油／味噌／滷汁）已註明 |
| 纖維 `fiber` | `TFDA`（每 100g 膳食纖維） | `Measured` / `Unknown` | 部分 FDA 樣品未列膳食纖維 → 該維度 `Unknown`（不得以 0 代入） |
| GI `gi` | **無來源（NULL）** | `Unknown` | 食藥署該資料集不含 GI；**永不填值**，降級處理見 `03` §2 |
| 烹調方式 `cooking_method` | `type-inferred`（成分明細推論） | `Estimated` | 由成分推得，非店家揭露的實際工法 |

**禁止事項（硬規則）**

| # | 規則 |
|---|---|
| V1 | **V1 不含視覺模型與影像資料**；不得宣稱任何維度、燈號或權重「來自視覺模型」。`model-derived` 在 V1 **沒有任何實例**（擴充點保留給 V2）；若日後導入，必須標 `source=model-derived` 並註明模型名稱、版本、權重檔名稱與授權 |
| V2 | 不得讓 `confidence` 為空或缺欄位；每一維度都要能說出「這個數字從哪來、有多可信」 |
| V3 | **GI 永遠 `confidence=Unknown`** 且 `source` 為 NULL；不得以任何模型輸出冒充 GI |
| V4 | **型別推論一律 `source=type-inferred` ＋ `confidence=Estimated`**；**近似對應一律 `confidence=Estimated`** |

**落點**

- 資料集層級的宣告 → 新表 `DimensionProvenance`（§2.11），供「紅綠燈說明」頁直接引用。
- 每道菜層級 → `DishTemplates.dimensionProvenance`（JSON，§2.2）。

### 0.5 來源標記欄位（所有來源資料表必備）

| 欄位 | 型別 | 說明 |
|---|---|---|
| `source` | TEXT | 營養域：`TFDA` / `USDA` / `type-inferred` / `model-derived`；餐廳域：`NTUFOOD`；個人域：`synthetic` / `clinician` |
| `source_url` | TEXT | 來源網址（可空） |
| `fetched_at` | TEXT | ISO8601 含時區（`2026-11-28T23:47:42+08:00`）；使用者產生資料用 `created_at` |
| `provenance_note` | TEXT | 說明這筆怎麼來、哪裡是假設；**不得**為空（來源資料表） |
| `confidence` | TEXT | 見 §0.1 |
| `data_sufficiency` | TEXT | 見 §0.2 |

---

## 1. 資料模型總覽（實體關係）

```
                    ┌───────────────────────┐
                    │  Restaurants (176)    │  NTUFOOD 事實
                    │  R001..R176           │
                    └───────┬───────────────┘
                            │ 0..N（restaurant_id 可為 null = 型別通用餐點）
                            ▼
   ┌────────────────────────────────────────────────┐
   │  DishTemplates (93)  M001..M093                │  型別推論，confidence=Estimated
   │  meal_id, restaurant_id?, genre, est_* 營養     │
   └───────┬────────────────────────────────────────┘
           │ 1..N
           ▼
   ┌────────────────────────────────────────────────┐
   │  MealIngredients (每成分份量)                   │  讓 App 能重算、顯示食材、
   │  (meal_id, ingredient_key, grams, role)         │  計算「糖」與「烹調方式」維度
   └───────┬────────────────────────────────────────┘
           │ N..1
           ▼
   ┌────────────────────────────────────────────────┐
   │  NutritionReference (87) ingredient_key PK      │  每 100g 營養（FDA）
   └────────────────────────────────────────────────┘

   個人資料域（本機可寫，與上圖無外鍵）
   UserConditions · UserGoals · PersonalWeightProfile · Favorites · RecentlyViewed ·
   RecommendationLogs · Feedback
```

---

## 2. Drift schema（Flutter App 端）

> 檔案：`app/lib/data/db/app_database.dart`（Drift 2.x）。主鍵／型別以 Dart 宣告式描述。

### 2.1 `Restaurants` — 餐廳（唯讀，來自資料包）

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `restaurantId` | `Text` PK | 否 | — | `R001`…`R176` |
| `nameZh` | `Text` | 否 | — | 店家名稱（來源原文） |
| `area` | `Text` | 否 | — | 區域中文（公館／118 巷／新生南路／校內／六張犁／師大／台科大／醫學院） |
| `areaCode` | `Text` | 否 | — | 上游代碼（Gongguan…） |
| `genre` | `Text` | 否 | — | 型別代碼（Bento, Chinese, Japanese, Noodles…） |
| `genreZh` | `Text` | 否 | — | 型別中文 |
| `priceTier` | `Int` | **是** | 級 1–5 | 價位級距；上游 4 筆無價位 → NULL（**不是 0**） |
| `onePerson` / `dating` / `gathering` / `fastServe` / `slowEat` | `Int` | 否 | 0/1 | 上游標記為 `O` → 1 |
| `lat` | `Real` | 否 | 度 | WGS84 |
| `lng` | `Real` | 否 | 度 | WGS84（上游原值，網站自註位置不一定準確） |
| `googleMapsUrl` | `Text` | 是 | — | 僅供使用者主動點擊開啟導航；**不擷取、不儲存評論或照片** |
| `templateScope` | `Text` | 否 | — | `restaurant`（有模板）／`genre_only`（只用型別通用模板） |
| `source` | `Text` | 否 | — | `NTUFOOD`（**餐廳域**，資料集層級來源，不屬營養域枚舉） |
| `sourceUrl` | `Text` | 否 | — | 上游 repo URL |
| `fetchedAt` | `Text` | 否 | — | ISO8601 |
| `provenanceNote` | `Text` | 否 | — | 「座標為上游原值，未獨立校正；無菜單／金額／營業時間」 |
| `confidence` | `Text` | 否 | — | `Measured`（直接抄錄自來源清單） |
| `dataSufficiency` | `Text` | 否 | — | `partial`（缺菜單、金額、營業時間 → 不足以判斷「這家賣什麼」） |

> **為什麼餐廳是 `partial`**：能判斷「在哪裡、賣什麼類型、價位級距」，但不能判斷「賣什麼菜、幾點開」。
> 這正是模板菜色存在的理由，也是 UI 必須寫「代表性餐點」的原因。

### 2.2 `DishTemplates` — 菜色模板（唯讀）

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `mealId` | `Text` PK | 否 | — | `M001`…`M093` |
| `restaurantId` | `Text` FK→Restaurants | **是** | — | NULL = 該型別通用餐點（不掛任何店家） |
| `restaurantNameZh` | `Text` | 是 | — | 同上，NULL 時為 NULL |
| `genre` / `genreZh` | `Text` | 否 | — | 型別 |
| `mealNameZh` | `Text` | 否 | — | 餐點名（推論） |
| `stapleG` | `Real` | 否 | g | 主食總重 |
| `proteinG` | `Real` | 否 | g | 蛋白質成分總重 |
| `vegG` | `Real` | 否 | g | 蔬菜水果總重 |
| `sauceG` | `Real` | 否 | g | 醬料油脂總重 |
| `estKcal` | `Real` | 否 | kcal | 每 100g 營養 × 份量加總 |
| `estCarbsG` | `Real` | 否 | g | 總碳水化合物 |
| `estProteinG` | `Real` | 否 | g | 蛋白質 |
| `estFatG` | `Real` | 否 | g | 脂肪 |
| `estFiberG` | `Real` | 否 | g | 膳食纖維（來源未列者見 §2.5 `fiberReported`） |
| `estSodiumMg` | `Real` | 否 | mg | 鈉（含未稀釋濃高湯者為**上限估計**） |
| `priceTier` | `Int` | 是 | 級 1–5 | 推定值：同區域×同型別（或同型別、全體）中位數 |
| `containsDryWeight` | `Bool` | 否 | — | 含乾重成分（米／麵／粉）→ UI 必須標示 |
| `templateScope` | `Text` | 否 | — | `restaurant` / `genre` |
| `coverageTier` | `Text` | 否 | — | **模板覆蓋 tier**（取自設定檔 `coverage`）：`core`（V1 核心四類：便當／中式／日式／麵店）／`genre`（其他型別，分類層級估計） |
| `coverageNote` | `Text` | 是 | — | `genre` 時固定為設定檔 `coverage.genre_label`（「分類層級估計（待確認覆蓋範圍）」）；`core` 時為 `coverage.core_label` |
| `confidence` | `Text` | 否 | — | 一律 `Estimated`（型別推論） |
| `nutritionBasis` | `Text` | 否 | — | 一律 `fda_per100g_scaling` |
| `dimensionProvenance` | `Text` | 否 | JSON | **逐維度**的 `{source, confidence, note}`（五個維度全填；依 §0.4） |
| `dataSufficiency` | `Text` | 否 | — | 依 §0.2 判定（V1 實際為 `sufficient`／`partial`） |
| `provenanceNote` | `Text` | 否 | — | 固定含「依店家名稱與型別推論之代表性餐點，非店家實際菜單」 |
| `source` | `Text` | 否 | — | `type-inferred`（營養域枚舉；型別推論一律如此） |

> **模板覆蓋 tier 的來源**：`docs/MVP-範圍與UI設計.md`「模板先做四個最大種類：便當、中式、日式、麵店；
> 其他種類用分類層級估計（待確認覆蓋範圍）」，並由設定檔 `coverage.core_genres`
> （`Bento` / `Chinese` / `Japanese` / `Noodles`）決定；這四類合計涵蓋 82/176 間餐廳（46.6%）。
> 其餘 21 種型別的模板一律標 `genre` 並帶 `coverageNote`（`coverage.genre_label`）。

### 2.3 `MealIngredients` — 每成分份量（唯讀）

> **必要性**：`meals.csv` 只輸出四類成分的**總重**，個別成分克數只存在於
> `scripts/build_processed.py` 的 `MEAL_RECIPES`。App 若沒有這張表，就無法
> (a) 重算營養、(b) 顯示含哪些食材、(c) 算「糖」與「烹調方式」兩個維度。
> 因此 bundle builder **必須**把 `MEAL_RECIPES` 展開成這張表（見 `04` §3）。

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `mealId` | `Text` FK→DishTemplates | 否 | — | 複合主鍵之一 |
| `ingredientKey` | `Text` FK→NutritionReference | 否 | — | 複合主鍵之二 |
| `grams` | `Real` | 否 | g | 該成分在這道菜中的份量（**推定量**） |
| `role` | `Text` | 否 | — | `staple` / `protein` / `veg` / `sauce` |
| `isAddedSugarSource` | `Bool` | 否 | — | 是否為「添加糖來源」成分（`sugar`/`honey`/`mango`/`ketchup`/`chili_sauce`/`curry_roux`/`mayonnaise`…）→ 糖維度用 |
| `isDryWeight` | `Bool` | 否 | — | 是否以乾重計 → UI 標示用 |
| `source` | `Text` | 否 | — | `build_processed.py:MEAL_RECIPES` |

### 2.4 `NutritionReference` — 營養參照（唯讀，每 100g）

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `ingredientKey` | `Text` PK | 否 | — | 穩定鍵 |
| `nameZh` | `Text` | 否 | — | 中文名；近似對應者附 `(...)` 說明 |
| `category` | `Text` | 否 | — | FDA 食品分類（穀物類／肉類／蔬菜類…） |
| `per100gKcal` | `Real` | 否 | kcal | 熱量 |
| `per100gCarbsG` | `Real` | 否 | g | 總碳水化合物（**非糖**；FDA 該分析項未取「糖」） |
| `per100gProteinG` | `Real` | 否 | g | 粗蛋白 |
| `per100gFatG` | `Real` | 否 | g | 粗脂肪 |
| `per100gFiberG` | `Real` | 否 | g | 膳食纖維 |
| `per100gSodiumMg` | `Real` | 否 | mg | 鈉 |
| `fiberReported` | `Bool` | 否 | — | FDA 該樣品**有列**膳食纖維？`false` → 纖維視為未知（N6） |
| `sugarReported` | `Bool` | 否 | — | FDA 該樣品有列「糖」？V1 一律 `false` → 糖維度只能靠代理推估 |
| `fdaSampleName` | `Text` | 否 | — | 實際取值的 FDA 樣品名（可回查） |
| `approximationNote` | `Text` | 是 | — | 近似對應說明 |
| `source` | `Text` | 否 | — | `TFDA`（V1 只用食藥署；`USDA` 保留給未來） |
| `sourceUrl` / `fetchedAt` | `Text` | 否 | — | 來源標記 |
| `confidence` | `Text` | 否 | — | `Measured`（直接取自 FDA 實測列）／`Estimated`（**近似對應**到最近似 FDA 樣品時，例：「雞胸肉→里肌肉」） |
| `dataSufficiency` | `Text` | 否 | — | `sufficient` / `partial`（纖維或糖未列時為 `partial`） |

### 2.5 `UserConditions` — 使用者條件（個人資料域，V1 僅糖尿病）

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `conditionId` | `Text` PK | 否 | — | 本機產生的 UUID |
| `conditionCode` | `Text` | 否 | — | V1 唯一值 `T2DM`（第二型糖尿病） |
| `labelZh` | `Text` | 否 | — | 「糖尿病」 |
| `isActive` | `Bool` | 否 | — | V1 預設 `true`（側邊欄勾選） |
| `maxCarbsPerMealG` | `Real` | **是** | g | 每餐醣類上限；**NULL = 未設定 → UI 標「待確認」，不得自行假設** |
| `carbTargetSource` | `Text` | 是 | — | `clinician_set` / `none`（NULL 對應未設定） |
| `excludedIngredients` | `Text` | 是 | — | 逗號分隔的 `ingredient_key`（過敏／明確禁忌）；V1 可空 |
| `maxDistanceM` | `Int` | 是 | m | 每餐醣類／步行距離上限；研究層患者有值，App V1 多為 NULL |
| `budgetTwd` | `Int` | 是 | TWD | 預算；**金額資料不存在**，V1 為 NULL |
| `mealTime` | `Text` | 是 | — | `lunch` / `dinner` / `night`；營業時間資料不存在，V1 為 NULL |
| `preferredGenres` | `Text` | 是 | — | 逗號分隔型別代碼（偏好，與「篩選」不同） |
| `isSynthetic` | `Bool` | 否 | — | V1 恆 `true`（**無真實病歷**） |
| `source` | `Text` | 否 | — | `synthetic`（V1）／`clinician`（未來，須經授權） |
| `createdAt` | `Text` | 否 | — | ISO8601 |
| `note` | `Text` | 是 | — | 自由說明 |

> `maxCarbsPerMealG = NULL` 時，排序**不套用**醣類上限篩選，UI 顯示
> 「未設定每餐醣類上限（待確認）」——不得預設 45g 或任何其他數字。

### 2.6 `Favorites` — 收藏

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `favoriteId` | `Int` PK autoincrement | 否 | — | — |
| `restaurantId` | `Text` FK→Restaurants | 否 | — | 收藏餐廳 |
| `mealId` | `Text` FK→DishTemplates | 是 | — | 收藏特定菜色（可空） |
| `note` | `Text` | 是 | — | 備註 |
| `createdAt` | `Text` | 否 | — | ISO8601 |

### 2.7 `RecentlyViewed` — 最近看過

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `viewId` | `Int` PK autoincrement | 否 | — | — |
| `restaurantId` | `Text` FK | 否 | — | — |
| `mealId` | `Text` FK | 是 | — | 看到菜色層時填 |
| `viewCount` | `Int` | 否 | 次 | 同一筆累加 |
| `viewedAt` | `Text` | 否 | — | 最近一次檢視時間 |

### 2.8 `RecommendationLogs` — 推薦紀錄

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `recId` | `Int` PK autoincrement | 否 | — | — |
| `createdAt` | `Text` | 否 | — | ISO8601 |
| `originLat` / `originLng` | `Real` | 否 | 度 | 起點（引擎線匯入的起點集合，或使用者定位） |
| `originLabel` | `Text` | 是 | — | 起點集合的 `id`（引擎線 `START_POINTS` 匯入）；使用者定位為 NULL |
| `filterSnapshot` | `Text` | 否 | JSON | `FilterState` 快照 |
| `weightsVersion` | `Text` | 否 | — | 評分設定檔 `version`（例：`scoring-v1-provisional-2026-11-29`） |
| `weightsSource` | `Text` | 否 | — | 評分設定檔 `source`（V1 恆為「暫用值・待營養師顧問核定」）；**對外輸出必須顯示這個字樣** |
| `modelVersion` | `Text` | 否 | — | 例：`s_v1` |
| `candidateCount` | `Int` | 否 | 筆 | 進入排序前的候選數 |
| `returnedCount` | `Int` | 否 | 筆 | 實際呈現數 |
| `excludedCount` | `Int` | 否 | 筆 | 被硬限制／資料不足濾除數 |
| `excludedReasons` | `Text` | JSON | — | `{"carb_cap":3,"insufficient":12}` 便于稽核 |
| `coverage` | `Real` | 是 | 0–1 | 本次結果的資料覆蓋率 |
| `topResults` | `Text` | JSON | — | `[{mealId, composite, light, rank}]`（**只存 id 與分數，不複製營養值**） |
| `appVersion` / `deviceModel` | `Text` | 是 | — | 執行環境 |

### 2.9 `Feedback` — 回饋

| 欄位 | Drift 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `feedbackId` | `Int` PK autoincrement | 否 | — | — |
| `recId` | `Int` FK→RecommendationLogs | 是 | — | 關聯的推薦紀錄 |
| `mealId` / `restaurantId` | `Text` | 是 | — | 被評的對象 |
| `rating` | `Int` | 是 | 1–5 | 滿意度 |
| `adopted` | `Bool` | 是 | — | 是否實際選擇／購買（推薦 ≠ 攝取） |
| `reasonCode` | `Text` | 是 | — | `price` / `distance` / `info_missing` / `taste` / `other` |
| `freeText` | `Text` | 是 | — | 自由說明 |
| `consentShared` | `Bool` | 否 | — | V1 恆 `false`（本機儲存不外傳） |
| `createdAt` | `Text` | 否 | — | ISO8601 |

### 2.10 `AppMeta` — 資料包與版本 meta

| 欄位 | Drift 型別 | 說明 |
|---|---|---|
| `key` | `Text` PK | `dataVersion` / `bundleSha256` / `schemaVersion` / `builtAt` / `sourceManifestSha256` / `weightsVersion` / `weightsSource` / `weightsSha256` |
| `value` | `Text` | — |

> `weightsVersion` / `weightsSource` / `weightsSha256` 記錄**評分設定檔**
> （`config/scoring_weights.yaml`）的版本、來源標記（「暫用值・待營養師顧問核定」）與校驗值，
> 使每次評分結果都能回溯到「當時用哪一份權重／門檻」。權重來源若更換（見 `06` 未決事項），
> 只需換設定檔並升 `version`，**不需改動程式碼**。

### 2.11 `DimensionProvenance` — 維度層級的來源與可信度宣告

| 欄位 | Drift 型別 | 可空 | 說明 |
|---|---|---|---|
| `dimension` | `Text` PK | 否 | `carbs` / `sugar` / `fiber` / `gi` / `cooking_method` |
| `source` | `Text` | **是** | — | 營養域枚舉：`TFDA` / `USDA` / `type-inferred` / `model-derived`；**GI 為 NULL（無來源）** |
| `sourceDetail` | `Text` | 否 | 具體說明（欄位、推導方式、限制） |
| `confidence` | `Text` | 否 | — | `Measured` / `Estimated` / `Unknown` |
| `modelRef` | `Text` | 是 | 若為模型推導：模型名稱／版本／權重檔；**V1 恆 NULL**（V1 不含視覺模型；擴充點保留給 V2） |
| `note` | `Text` | 否 | 使用者看得懂的說明（「GI 資料不足，評分以可評估維度計算」等） |
| `updatedAt` | `Text` | 否 | ISO8601 |

> 這張表是「紅綠燈說明」頁的**直接資料來源**：App 必須能回答「這個分數是用什麼算出來的」。

---

## 3. SQLite schema（Python 研究層）

> 檔案：`research/schema.sql`。**讀**同一份 `data/processed/*.csv`；
> 寫入自己的分析結果。與 Drift 的差異：多了合成患者、起點、PHFAI 執行紀錄、模型比較。

### 3.1 鏡像的餐食資料域（與 §2.1–2.3 同構，欄位 snake_case）

```sql
CREATE TABLE restaurants (
  restaurant_id TEXT PRIMARY KEY, name_zh TEXT NOT NULL, area TEXT NOT NULL,
  area_code TEXT NOT NULL, genre TEXT NOT NULL, genre_zh TEXT NOT NULL,
  price_tier INTEGER,                -- NULL = 上游無價位
  one_person INTEGER NOT NULL, dating INTEGER NOT NULL, gathering INTEGER NOT NULL,
  fast_serve INTEGER NOT NULL, slow_eat INTEGER NOT NULL,
  lat REAL NOT NULL, lng REAL NOT NULL,
  source TEXT NOT NULL, source_url TEXT NOT NULL, fetched_at TEXT NOT NULL,
  provenance_note TEXT NOT NULL, confidence TEXT NOT NULL,
  data_sufficiency TEXT NOT NULL
);

CREATE TABLE dish_templates (
  meal_id TEXT PRIMARY KEY, restaurant_id TEXT,            -- NULL = 型別通用
  restaurant_name_zh TEXT, genre TEXT NOT NULL, genre_zh TEXT NOT NULL,
  meal_name_zh TEXT NOT NULL,
  staple_g REAL NOT NULL, protein_g REAL NOT NULL,
  veg_g REAL NOT NULL, sauce_g REAL NOT NULL,
  est_kcal REAL NOT NULL, est_carbs_g REAL NOT NULL,
  est_protein_g REAL NOT NULL, est_fat_g REAL NOT NULL,
  est_fiber_g REAL NOT NULL, est_sodium_mg REAL NOT NULL,
  price_tier INTEGER, contains_dry_weight INTEGER NOT NULL,
  template_scope TEXT NOT NULL,
  coverage_tier TEXT NOT NULL,           -- core / genre（取自設定檔 coverage.core_genres）
  coverage_note TEXT,                    -- core_label / genre_label
  confidence TEXT NOT NULL, nutrition_basis TEXT NOT NULL,
  dimension_provenance TEXT NOT NULL,   -- JSON: 五維度 {source, confidence, note}
  data_sufficiency TEXT NOT NULL, provenance_note TEXT NOT NULL, source TEXT NOT NULL
);

CREATE TABLE dimension_provenance (
  dimension TEXT PRIMARY KEY,          -- carbs / sugar / fiber / gi / cooking_method
  source TEXT,                         -- TFDA / USDA / type-inferred / model-derived；GI 為 NULL
  source_detail TEXT NOT NULL,
  confidence TEXT NOT NULL,            -- Measured / Estimated / Unknown
  model_ref TEXT,                      -- V1 恆 NULL；視覺模型不在 V1
  note TEXT NOT NULL, updated_at TEXT NOT NULL
);

CREATE TABLE meal_ingredients (
  meal_id TEXT NOT NULL, ingredient_key TEXT NOT NULL,
  grams REAL NOT NULL, role TEXT NOT NULL,
  is_added_sugar_source INTEGER NOT NULL, is_dry_weight INTEGER NOT NULL,
  source TEXT NOT NULL,
  PRIMARY KEY (meal_id, ingredient_key)
);

CREATE TABLE nutrition_reference (
  ingredient_key TEXT PRIMARY KEY, name_zh TEXT NOT NULL, category TEXT NOT NULL,
  per100g_kcal REAL NOT NULL, per100g_carbs_g REAL NOT NULL,
  per100g_protein_g REAL NOT NULL, per100g_fat_g REAL NOT NULL,
  per100g_fiber_g REAL NOT NULL, per100g_sodium_mg REAL NOT NULL,
  fiber_reported INTEGER NOT NULL, sugar_reported INTEGER NOT NULL,
  fda_sample_name TEXT NOT NULL, approximation_note TEXT,
  source TEXT NOT NULL, source_url TEXT NOT NULL, fetched_at TEXT NOT NULL,
  confidence TEXT NOT NULL,             -- Measured / Estimated / Unknown
  data_sufficiency TEXT NOT NULL
);
```

### 3.2 個人資料域（合成）

```sql
CREATE TABLE synthetic_patients (
  patient_id TEXT PRIMARY KEY, label_zh TEXT NOT NULL,
  cohort TEXT NOT NULL,              -- 't2dm' | 'university'
  condition_code TEXT NOT NULL,      -- 'T2DM' | 'NONE'
  hba1c REAL,                        -- 合成值，非真實病歷
  budget_twd INTEGER,                -- 80 / 120 / 160
  max_carbs_per_meal_g REAL,         -- 每餐醣類上限 g（可 NULL = 待確認）
  max_distance_m INTEGER,            -- 300 / 500 / 800
  meal_time TEXT,                    -- lunch / dinner / night
  excluded_ingredients TEXT,         -- 逗號分隔
  preferred_genres TEXT,             -- 逗號分隔
  is_synthetic INTEGER NOT NULL DEFAULT 1 CHECK (is_synthetic = 1),
  source TEXT NOT NULL DEFAULT 'synthetic_fixture'
);

CREATE TABLE origins (
  origin_id TEXT PRIMARY KEY, name_zh TEXT NOT NULL,
  lat REAL NOT NULL, lng REAL NOT NULL,
  derivation TEXT NOT NULL,          -- 依據說明（見 02 §5）
  source TEXT NOT NULL, n_restaurants INTEGER
);

CREATE TABLE patient_constraints (
  patient_id TEXT NOT NULL, constraint_code TEXT NOT NULL,
  constraint_type TEXT NOT NULL,     -- 'hard' | 'life'
  value_json TEXT NOT NULL, source TEXT NOT NULL,
  PRIMARY KEY (patient_id, constraint_code)
);
```

### 3.3 分析產出

```sql
CREATE TABLE phfai_runs (
  run_id TEXT PRIMARY KEY, patient_id TEXT NOT NULL, origin_id TEXT NOT NULL,
  computed_at TEXT NOT NULL, model_version TEXT NOT NULL, params_json TEXT NOT NULL,
  status TEXT NOT NULL,              -- 'ok' | 'insufficient_data'
  numerator INTEGER, denominator INTEGER,
  phfai REAL,                        -- NULL when status != 'ok'（N3/N4）
  coverage REAL,                     -- 0..1
  coverage_json TEXT NOT NULL,       -- per-dimension coverage
  excluded_json TEXT NOT NULL        -- 各條件剔除數
);

CREATE TABLE phfai_gaps (
  run_id TEXT NOT NULL, gap_code TEXT NOT NULL,   -- price|distance|choice|time|information
  value REAL, unit TEXT, computable INTEGER NOT NULL,
  note TEXT NOT NULL,
  PRIMARY KEY (run_id, gap_code)
);

CREATE TABLE model_comparisons (
  run_id TEXT NOT NULL, model_code TEXT NOT NULL,  -- 'A' | 'B' | 'Proposed'
  executed INTEGER NOT NULL, not_executed_reason TEXT,
  clinical_violation_rate REAL, budget_compliance REAL, distance_compliance REAL,
  repeat_consistency REAL, unknown_detection_rate REAL,
  topk_precision REAL, latency_ms REAL, notes TEXT,
  PRIMARY KEY (run_id, model_code)
);

CREATE TABLE recommendation_logs (
  log_id TEXT PRIMARY KEY, patient_id TEXT, origin_id TEXT,
  created_at TEXT NOT NULL, model_code TEXT NOT NULL,
  candidate_count INTEGER, returned_count INTEGER,
  excluded_count INTEGER, excluded_json TEXT,
  weights_version TEXT NOT NULL, top_results_json TEXT NOT NULL
);

CREATE TABLE feedback (
  feedback_id TEXT PRIMARY KEY, log_id TEXT, meal_id TEXT, restaurant_id TEXT,
  rating INTEGER, adopted INTEGER, reason_code TEXT, free_text TEXT,
  consent_shared INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL
);
```

> 研究層的 `feedback` 與 App 的 `Feedback` 語義相同但**不互通**：
> App 不外傳，研究層的資料是人工／合成情境填入。

---

## 4. 欄位字典速查（單位與可空性）

| 概念 | 欄位 | 單位 | 可空 | 空值代表什麼 |
|---|---|---|---|---|
| 距離 | `maxDistanceM` / `lat,lng`→距離 | **m**（公尺） | 否／可空 | NULL = 未設定（不是 0） |
| 時間 | `mealTime` / `computed_at` | **min**（分鐘）或 ISO8601 | 是 | NULL = 條件未設定 |
| 重量 | `grams` / `staple_g` 等 | **g** | 否 | 不可空 |
| 金額 | `budgetTwd` | **TWD**（新臺幣元） | 是 | NULL = 未設定；**注意：來源沒有金額，只有價位級距** |
| 鈉 | `estSodiumMg` / `per100gSodiumMg` | **mg** | 否 | — |
| 熱量 | `estKcal` / `per100gKcal` | **kcal** | 否 | — |
| 價位 | `priceTier` | 級 1–5 | 是 | NULL = 上游無價位（4 筆） |
| 醣類 | `estCarbsG` | g | 否 | 總碳水（非糖） |
| 糖 | 計算值 `estAddedSugarG` | g | — | 推估代理值，`confidence=Estimated` |

---

## 5. 索引與效能（Drift）

```sql
CREATE INDEX idx_restaurants_genre  ON restaurants (genre);
CREATE INDEX idx_restaurants_area   ON restaurants (area);
CREATE INDEX idx_dish_restaurant    ON dish_templates (restaurant_id);
CREATE INDEX idx_dish_genre         ON dish_templates (genre);
CREATE INDEX idx_mi_meal            ON meal_ingredients (meal_id);
CREATE INDEX idx_fav_restaurant     ON favorites (restaurant_id);
CREATE INDEX idx_recent_restaurant  ON recently_viewed (restaurant_id, viewed_at DESC);
```

- 176 間餐廳 + 93 筆餐點 → 全表掃描即可，**不需要** PostGIS / R-tree。
  距離查詢在記憶體中一次算完（`GeoIndex`，見 `02_app_contracts.md` §5）。
- 資料包匯入用 `batch.insertAll`（單一 transaction），首次啟動應 < 1 秒。

---

## 6. 個人化層的本機資料（`UserGoals`／`PersonalWeightProfile`／`LocalStore`）

> **權威簽名**在 `02_app_contracts.md` §13（`GoalProfiles`／`GoalProfile`／`GoalPreference`／
> `UserGoals`／`PersonalWeightProfile`／`LocalStore`／`PrefsLocalStore`）；
> 本節只補**資料模型層的欄位與型別**。評分、排序與 PHFAI 的行為規則在 `03` §10。
> 目標→權重的映射設定檔：`config/goal_profiles.yaml`（App 端資產 `assets/config/goal_profiles.yaml` 逐字相同）。
> 規格來源：`docs/specs/goal-based-personalization-spec.md` §8／§13（已入版控）。

### 6.1 `UserGoals` — 使用者勾選的目標（個人資料域）

| 欄位 | 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `goalIds` | `Set<String>`（Dart）／TEXT(JSON array) | 否 | — | 已勾選的目標 id 集合；id 取自 `config/goal_profiles.yaml` 的 `goals` key：`less_oil`／`less_salt`／`less_sugar`／`light_taste`／`lose_weight`／`lose_fat`／`high_fiber`／`steady_glucose` |
| `updatedAt` | TEXT | 是 | — | ISO8601；最後一次勾選變動時間（顯示用） |

- **空集合 ＝ 未個人化**：燈號與排序逐項等於 canonical 權重（`03` §10.3、§10.8 GX-8）。
- **不含**任何 g／mg 欄位：目標層不得引入臨床門檻（`03` §10.8 GX-1）；研究層的 g／mg 門檻不進 App。
- 不含使用者身分、位置或任何可回傳到伺服器的識別碼（V1 無帳號、無上傳）。

### 6.2 `PersonalWeightProfile` — 推導出的個人權重（個人資料域）

| 欄位 | 型別 | 可空 | 單位 | 說明 |
|---|---|---|---|---|
| `weights` | 物件（`Map<Dimension, double>`）／JSON | 否 | 比例 | 合成後、正規化（總和 1.0）的五維度權重；`gi` 為 null 時不計入總和（`03` §10.2 GC-1） |
| `goalIds` | `Set<String>`／TEXT(JSON array) | 否 | — | 推導時使用的目標集合（與 `UserGoals` 同步） |
| `source` | TEXT | 否 | — | 權重來源標記：`provisional-base`（未選目標）／`personalized-derived`（勾選後推導）／`clinical-research`（研究層，**不在 App**）；顯示字樣見 `03` §10.6 |
| `derivedAt` | TEXT | 否 | — | ISO8601；推導時間 |
| `baseWeightsVersion` | TEXT | 否 | — | `config/scoring_weights.yaml` 的 `version` |
| `goalProfilesVersion` | TEXT | 否 | — | `config/goal_profiles.yaml` 的 `version`（`goal-profiles-v1`） |

- `weights` 是**衍生值**：可由 `config/scoring_weights.yaml` ＋ `config/goal_profiles.yaml` ＋ `goalIds` 重算；
  儲存它只是為了開機即用與可回溯（`03` §10.2 GC-4：任一版本變動必須重新推導並在畫面提示）。
- **權重與門檻的性質標記一律是暫用值**：「暫用值・尚未經營養師顧問核定」。

### 6.3 `LocalStore` — 本機儲存抽象（V1 最小版）

| 操作 | 型別 | 說明 |
|---|---|---|
| `readGoals()`／`writeGoals(UserGoals)` | `Future` | 讀寫勾選集合 |
| `readPersonalWeights()`／`writePersonalWeights(PersonalWeightProfile)` | `Future` | 讀寫推導出的個人權重 |
| `readFavourites()`／`writeFavourites(Set<String>)` | `Future` | 收藏（餐廳／餐點 id） |
| `readRecentlyViewed()`／`writeRecentlyViewed(List<String>)` | `Future` | 最近看過（id 列表） |
| `clearAll()` | `Future<void>` | **只刪本機**（沒有伺服器可清）；「清除我的資料」按鈕的唯一入口 |

**V1 實體儲存（暫代）**：MVP 文件指定 **Drift（SQLite）**；V1 最小版以 **`shared_preferences`** 暫代，
key 命名：`nutriaccess.goals`、`nutriaccess.personal_weights`、`nutriaccess.favourites`、`nutriaccess.recently_viewed`
（`app/README.md` 必須寫明這是暫代）。資料格式已設計成**可直接換成 Drift 而不動 UI**。

**硬規則**

| # | 規則 |
|---|---|
| **PG-1** | 個人資料域**只寫本機**：不上傳、不同步、不連後端（D1／D2）；「你的資料只存在這支手機」 |
| **PG-2** | 缺檔 → 空目標集合（＝ canonical 權重）；寫入即時；**不得**因缺檔而報錯，也不得以預設權重代替 |
| **PG-3** | 目標層**不得**引入 g／mg 門檻欄位；App 介面不出現 g／mg 輸入 |
| **PG-4** | 過敏仍是唯一硬排除；目標與權重都不得抵銷硬限制（`03` §10.8 GX-3） |
