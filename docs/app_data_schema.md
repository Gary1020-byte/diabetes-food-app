# App 資料包 schema（`data/export/`）

> 匯出方式：`python scripts/export_app_data.py --out data/export/`
> 產生器：`src/nutriaccess/export.py`（呼叫端 `scripts/export_app_data.py`）
> 匯出檔**不進版控**（`data/` 已 git-ignore）；本文件與腳本進版控。

V1 **不連 server**：Flutter App 把這個資料包打包在安裝檔內，離線完成地圖、餐廳清單、
菜色詳情與紅綠燈的計算。Python 引擎是研究層與資料加工層，App 端**不呼叫**它。

> App 端目前可在本機建置 Android **debug APK**（僅 debug、無 release 簽章、未上架未發布）；對外發布與 release 簽章屬**決賽階段規劃**，目前**沒有**可下載的正式 App。
> 本資料包與 Python 引擎是決賽前可獨立驗證的資料與方法層。

---

## 0. 命名對照

| 來源 | 命名 | 說明 |
| --- | --- | --- |
| `docs/architecture/02_app_contracts.md`（架構線） | camelCase：`restaurantId`／`nameZh`／`position.lat` | App 端 Dart 類別的欄位名，本資料包沿用 |
| 本引擎（研究層／Python） | snake_case：`patient_id`／`meal_id` | `data/processed/*.csv` 的欄位名 |
| 起點 `start_points` | `id`／`name`／`lat`／`lng`／`derivation_note` | 依協調者指示，與 App 端 `StartPoint` 對應（`derivationNote`） |

> `docs/architecture/02_app_contracts.md` **尚未進入本分支**（架構線分支為
> `Gary1020-byte/nutriaccess-arch-2`）。本資料包以該文件已公開的 camelCase 命名為準，
> 起點欄位則採協調者指定的名稱；差異僅此兩處，已在 `start_points.json` 同時提供
> `derivation_note` 與 `derivationNote`、`name` 與 `nameZh` 兩個鍵，避免兩端歧義。

---

## 1. 檔案清單

| 檔案 | 列數 | 內容 |
| --- | --- | --- |
| `restaurants.json` | 176 | 餐廳（座標、區域、型別、價位、標記、來源） |
| `meal_templates.json` | 93 | 菜色模板（五維度欄位、source、confidence、coverage tier、provenance、份量單位） |
| `nutrition_reference.json` | 87 | 每 100g 營養參照（TFDA） |
| `condition_presets.json` | 3 組預設 | 使用者條件預設（V1 只有糖尿病一種） |
| `scoring_weights.json` | 1 | 權重表（含 `version`／`source`／`updated_at`）與全部換算常數 |
| `start_points.json` | 8 | 起點（由 NTUFOOD 座標推導；App 端只消費不計算） |
| `meta.json` | 1 | manifest：列數、檔案 bytes 與 sha256、資料來源、聲明 |

`meta.json.files` 記錄每個檔案的 `bytes` 與 `sha256`，**必須與實際檔案一致**
（匯出時即時計算，App 端可據此檢查資料包是否完整）。

---

## 2. `restaurants.json`

```jsonc
{
  "schemaVersion": "app-data-v1",
  "count": 176,
  "source": "NTUFOOD（作者 Po-Chun Wu 2026-11-25 書面同意使用，須標來源；不得再散布）",
  "items": [
    {
      "restaurantId": "R001",          // string, R001..R176
      "nameZh": "孫東寶牛排",            // string
      "area": "公館",                    // string, NTUFOOD 區域中文名
      "genre": "Steak",                 // string, 型別代碼
      "genreZh": "牛排館",               // string
      "priceTier": 1,                   // int | null（1-5；null = 上游無價位，不是 0）
      "position": { "lat": 25.018263, "lng": 121.531091 },  // number, WGS84
      "tags": {                         // bool（上游標記 O → true）
        "onePerson": false, "dating": true, "gathering": true,
        "fastServe": false, "slowEat": false
      },
      "templateScope": "restaurant",    // "restaurant" | "genre_only"
      "source": "NTUFOOD",              // string
      "sourceUrl": "https://github.com/pcwu2022/ntufood.git",  // string
      "fetchedAt": "2026-11-29T00:17:00+08:00",                   // ISO8601 +08:00
      "confidence": "Measured"          // "Measured" | "Estimated" | "Unknown"
    }
  ]
}
```

> `confidence: "Measured"` 只表示「這一筆是上游原樣記錄」；**餐廳本身沒有菜單**，
> 因此餐廳層的營養判斷一律是 `Estimated`（見 `meal_templates.json`）。

---

## 3. `meal_templates.json`（核心）

```jsonc
{
  "schemaVersion": "app-data-v1",
  "count": 93,
  "source": "NTUFOOD 型別推論 + TFDA 每100g 縮放（非店家實際菜單）",
  "items": [
    {
      "mealId": "M001",
      "restaurantId": "R003",            // string | null（null = 型別通用餐點）
      "restaurantNameZh": "大福利排骨大王", // string | null
      "genre": "Bento",
      "genreZh": "便當菜/快餐",
      "mealNameZh": "排骨飯",

      "portionGrams": {                  // 份量單位標記
        "staple": 200.0, "protein": 120.0, "veg": 60.0, "sauce": 20.0,
        "unit": "g",
        "note": "主食／蛋白質／蔬菜水果／醬料油脂四類成分總重；個別成分克數見 scripts/build_processed.py 的 MEAL_RECIPES。"
      },

      "nutrition": {
        "kcal": 669.4, "carbsG": 87.8, "proteinG": 29.5,
        "fatG": 21.0, "fiberG": 2.0, "sodiumMg": 734.5,
        "basis": "fda_per100g_scaling",
        "source": "TFDA",                // TFDA | USDA | type-inferred | model-derived
        "confidence": "Estimated"        // Measured | Estimated | Unknown
      },

      "dimensions": {                    // 五維度所需欄位
        "carbsG": 87.8,
        "sugarG": 0.0,                   // 糖負荷代理值（g）
        "fiberG": 2.0,
        "gi": null,                      // 恆為 null（本專案沒有合法 GI 來源）
        "cookingMethod": "滷"             // string，推定標籤
      },

      "dimensionProvenance": {           // 每個維度的來源與可信度
        "carbs": {
          "source": "TFDA", "confidence": "Estimated",
          "note": "每100g 值取自 TFDA 食品營養成分資料集；份量為型別推論，非店家實際份量。",
          "modelRef": null
        },
        "sugar": {
          "source": "model-derived", "confidence": "Estimated",
          "note": "代理值為下限：soy_sauce / miso / braising_sauce 的碳水不計入（避免高估精緻糖），mango 為天然糖則偏高估。",
          "modelRef": null
        },
        "fiber": {
          "source": "TFDA", "confidence": "Estimated",
          "note": "每100g 值取自 TFDA 食品營養成分資料集（部分食材來源未列 → 記 0，偏保守）；份量為型別推論。",
          "modelRef": null
        },
        "gi": {
          "source": "none", "confidence": "Unknown",
          "note": "本專案沒有任何合法可引用的 GI 來源，GI 恆為未知，不得編造或由其他維度反推。",
          "modelRef": null
        },
        "cooking_method": {
          "source": "type-inferred", "confidence": "Estimated",
          "note": "由成分清單推得（規則 braised），屬分類層級估計（待確認覆蓋範圍），非店家揭露的工法。",
          "modelRef": null
        }
      },

      "dimensionScores": {               // 0..1 子分數；不可評估者為 null
        "carbs": 0.322, "sugar": 1.0, "fiber": 0.45,
        "gi": null, "cooking_method": 0.804
      },

      "compositeScore": 58.5,            // number | null（0-100）
      "light": "留意",                    // 適合 | 留意 | 少吃 | 資料不足（固定三態文字）
      "degraded": true,                  // bool（V1 恆 true：GI 缺失）
      "missingDimensions": ["gi"],       // string[]
      "coverageTier": "core",            // "core" | "genre"
      "coverageLabel": "V1 核心覆蓋（便當／中式／日式／麵店）",
      "templateScope": "restaurant",     // "restaurant" | "genre_only"
      "templateSource": "type-inferred", // 模板本身來自型別推論
      "templateConfidence": "Estimated",
      "confidence": "Estimated",
      "priceTier": 2,                    // int | null
      "provenanceNote": "依店家名稱與型別推論之代表性餐點，非店家實際菜單;…",
      "source": "NTUFOOD_genre_inference+FDA_per100g"
    }
  ]
}
```

### 3.1 `source` 詞彙

| 值 | 意義 |
| --- | --- |
| `TFDA` | 數值直接取自食藥署「食品營養成分資料集」 |
| `USDA` | 取自 USDA（V1 未使用，保留給後續） |
| `type-inferred` | 由型別／成分推論而來（模板本身、烹調方式） |
| `model-derived` | 由本專案的代理模型推導（糖負荷代理值） |
| `none` | **沒有任何來源**（僅 GI）。這是 `source` 詞彙表唯一的例外值，用來誠實表達「查不到」，避免假裝有來源。 |

### 3.2 `confidence` 詞彙

| 值 | 意義 |
| --- | --- |
| `Measured` | 與來源樣品完全對應的實測值（營養參照表中未標近似者） |
| `Estimated` | 型別推論、份量推定、或對應到近似樣品 |
| `Unknown` | 沒有資料（GI） |

> **規則**：型別推論一律 `Estimated` ＋ `type-inferred`；近似對應者仍標 `Estimated`；
> GI 一律 `Unknown`。

### 3.3 `coverageTier`

| 值 | 意義 |
| --- | --- |
| `core` | V1 核心四類（便當 Bento／中式 Chinese／日式 Japanese／麵店 Noodles） |
| `genre` | 其餘型別 → **分類層級估計（待確認覆蓋範圍）** |

---

## 4. `nutrition_reference.json`

```jsonc
{
  "schemaVersion": "app-data-v1",
  "count": 87,
  "source": "食藥署食品營養成分資料集（TFDA）",
  "items": [
    {
      "ingredientKey": "rice_white",
      "nameZh": "白飯",
      "category": "穀物類",
      "per100g": {
        "kcal": 183.0, "carbsG": 41.0, "proteinG": 3.1,
        "fatG": 0.3, "fiberG": 0.6, "sodiumMg": 2.0
      },
      "fdaSampleName": "白飯",           // 實際取值的 FDA 樣品名稱（可回查原始 CSV）
      "source": "TFDA",
      "confidence": "Measured",          // 近似對應者為 "Estimated"
      "approximate": false,              // bool
      "sourceUrl": "https://data.fda.gov.tw/…",
      "fetchedAt": "2026-11-29T00:17:00+08:00"
    }
  ]
}
```

> `nameZh` 帶 `(...)` 者即為**近似對應**（例：`雞腿(以去皮去骨雞腿計)`），
> 該列 `confidence` 為 `Estimated`、`approximate` 為 `true`。

---

## 5. `condition_presets.json`（使用者條件預設）

| 鍵 | 型別 | 說明 |
| --- | --- | --- |
| `presets[].id` | string | 預設條件代號 |
| `presets[].labelZh` | string | 中文標籤 |
| `presets[].carbsLimitGPerMeal` | number \| null | 每餐醣類上限；**null = 待確認**（醫療團隊尚未設定，App 不得自行假設數值） |
| `presets[].carbsLimitStatus` | string | 待確認說明文字 |
| `presets[].sodiumLimitMg` | number \| null | 每餐鈉上限；null = 待確認 |
| `presets[].maxWalkM` | number | 預設步行距離（與生活圈半徑一致） |
| `presets[].budgetTwdOptions` | number[] | 預算選項（**以價位級距換算，不是實際價格**） |
| `filterDefaults.distanceM` | number[] | 篩選距離四階：500 / 1000 / 2000 / 5000 |
| `filterDefaults.priceTiers` | number[] | 價位級距 1–5 |
| `filterDefaults.lightLevels` | string[] | 燈號三態（適合／留意／少吃） |
| `disclaimer` | string | 「示範版使用型別推論資料與暫用權重，非臨床核定結果。權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，專家適切性評估列為初審後待補）。」 |

---

## 6. `scoring_weights.json`（權重表）

| 鍵 | 型別 | 說明 |
| --- | --- | --- |
| `version` | string | 權重版本（例如 `scoring-v1-provisional-2026-11-29`） |
| `source` | string | **「暫用值・待營養師顧問核定」**（目前沒有營養師／醫師顧問在案；專家適切性評估列為初審後待補） |
| `updatedAt` | string | 設定檔更新日期 |
| `isProvisional` | bool | 恆 `true`，App 必須顯示「暫用值」標章 |
| `weights` | object | 五維度權重（carbs／sugar／fiber／gi／cooking_method） |
| `lightThresholds` | object | `suitable_at`／`caution_at` |
| `dimensionBands` | object | 各維度的分段常數表 |
| `sorting` | object | 排序權重與換算表（H/P/D/F/C、price_tier_to_p、confidence_to_c…） |
| `phfai` | object | 生活圈半徑、最小分母、最低覆蓋率 |
| `coverage` | object | 核心型別清單與覆蓋層級標籤 |
| `disclaimer` | string | 權重未經臨床或專業人員核定 |

> 權重**只存在於設定檔**；換檔即換行為，程式碼不得寫死任何權重數字。
> 目前**沒有營養師／醫師顧問在案**，權重與門檻都是暫用值，專家適切性評估列為**初審後待補**；
> 門檻不為了讓三色燈號好看而自行調整。
> 匯出的這份 JSON 是 `config/scoring_weights.yaml` 的 App 端副本，兩者必須同版本。

---

## 7. `start_points.json`（起點）

| 鍵 | 型別 | 說明 |
| --- | --- | --- |
| `id` | string | 穩定 key（`gongguan`／`heping118`／`xinsheng`／`campus`／`shida`／`liuzhangli`／`ntust`／`ntumed`） |
| `name` | string | 中文名稱（非空） |
| `lat` / `lng` | number | 臺北市範圍內；**由 NTUFOOD 176 筆餐廳座標按區域取重心推導（先去重）** |
| `derivation_note` | string | 推導依據（非空）；明寫「非官方地標座標，精度只到生活圈層級」 |
| `derivationNote` | string | 同上（camelCase 別名，供 Dart `StartPoint` 直接使用） |
| `nameZh` | string | 同 `name`（camelCase 別名） |
| `nRestaurants` | int | 該區域已收錄餐廳數（代表性依據） |

數量恆為 **8**（規格允許 5–10）。App 端只消費不計算；架構端不變式 G4：
讀入的起點集合與資料包 `start_points` 數量或 key 不符時，視為資料不一致，
不顯示任何起點並記錄警告。

---

## 8. `meta.json`（manifest）

| 鍵 | 型別 | 說明 |
| --- | --- | --- |
| `schemaVersion` | string | 資料包格式版本 |
| `generatedBy` | string | 產生腳本 |
| `weightsVersion` / `weightsSource` / `weightsUpdatedAt` | string | 權重 metadata |
| `counts` | object | `restaurants`／`mealTemplates`／`nutritionReference`／`startPoints` 的實際列數 |
| `files` | object | 每個檔案的 `bytes` 與 `sha256`（**與實際檔案一致**） |
| `dataSources` | string[] | NTUFOOD（須標來源、不得再散布）、TFDA |
| `notIncluded` | string[] | 照片／影像處理／照片辨識與視覺模型資料（視覺模型為 V2 規劃）、第三方地圖服務的評論或照片、真實病歷 |
| `disclaimer` | string | 「示範版使用型別推論資料與暫用權重，非臨床核定結果。權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，專家適切性評估列為初審後待補）。」 |

---

## 9. 不在資料包裡的東西（明講）

* **沒有照片、沒有影像處理結果**，也沒有為照片辨識／視覺模型預留的資料欄位
  （視覺模型為 V2 規劃，V1 完全不碰）。
* **沒有任何照片辨識或視覺模型資料**。
* **沒有第三方地圖服務的評論或照片**。
* **沒有真實病歷**：使用者條件預設不含任何個人資料；研究層的合成病歷留在
  `data/processed/simulated_patients.csv`，**不**進 App 資料包。
* **沒有價格金額**：NTUFOOD 的 `priceTier` 是 1–5 級距，不是 TWD。
* **沒有營業時間**：因此 PHFAI 的 Time Gap 恆為「資料不足」。
