# 03 — 紅綠燈評分、排序與 PHFAI 規則

> **規範文件。** Dart（App）與 Python（研究層）共用**單一**設定檔 `config/scoring_weights.yaml`；
> 本文件是那份設定的來源說明。數值若與 `02_app_contracts.md` 衝突，以本文件為準。
>
> ⚠️ **2026-11-29 修訂（與引擎 v3 對齊）**
> - **權重設定檔**：`config/scoring_weights.yaml`（欄位 `version` / `source` / `updated_at` /
>   `weights{carbs, sugar, fiber, gi, cooking_method}`，與引擎 v3 完全一致）。
>   **所有**可調常數都在這同一個檔案裡（權重、門檻、分段表、烹調規則、排序、硬限制、PHFAI）。
>   程式碼不得寫死任何數值；
>   檔內不得放未標註來源與版本的權重數字。
> - **營養欄位列舉**（兩邊一致）：`source` ∈ {`TFDA`, `USDA`, `type-inferred`, `model-derived`}；
>   `confidence` ∈ {`Measured`, `Estimated`, `Unknown`}。型別推論一律 `type-inferred` ＋ `Estimated`；
>   近似對應標 `Estimated`；GI 一律 `Unknown`。
> - **視覺模型只留擴充點、不實作**：`NutritionSource` 介面 + 拋 `NotImplementedError` 的
>   `VisionNutritionSource` 佔位；**V1 不含視覺模型與影像資料、不得處理或存放照片**
>   （擴充點保留給 V2，見 `02` §12 與 `05` 的 V2 規劃）。
> - **使用者目標層（個人化）**：目標→權重的映射放在 `config/goal_profiles.yaml`
>   （App 端資產逐字相同）；**canonical 權重檔仍是唯一的可調常數來源**。
>   合成規則、排序與 PHFAI 的個人化定義見本文件 **§10**。

---

## 1. 紅綠燈＝五維度加權

### 1.1 五個維度

| 維度 | 依據 | source | V1 可得性 | confidence |
|---|---|---|---|---|
| 碳水 `carbs` | 每餐總碳水化合物克數 | `TFDA`（每 100g × 推定量份量） | ✅ 可算 | `Estimated` |
| 糖 `sugar` | 添加糖負荷代理值（成分層級推導） | `TFDA`（每 100g 碳水，近似對應） | ⚠️ 代理值 | `Estimated` |
| 纖維 `fiber` | 每餐膳食纖維克數 | `TFDA`（每 100g） | ⚠️ 部分食材來源未列 → 未知 | `Measured` / `Unknown` |
| GI `gi` | 升糖指數 | **無來源（NULL）** | ❌ **恆 Unknown** | `Unknown` |
| 烹調方式 `cooking_method` | 油量／滷醬／濃湯／生食訊號 | `type-inferred` | ✅ 可算 | `Estimated` |

> `confidence` 對應關係：`Measured` ≡ 企劃書 §4.2 的 `Verified`（直接取自來源實測值）。
> **禁止**：**V1 不含視覺模型與影像資料**；不得把任何維度、燈號或權重描述為來自視覺模型；
> `model-derived` 在 V1 沒有任何實例（擴充點保留給 V2，見 `02` §12）。

### 1.2 計算式

```
sᵢ ∈ [0, 1]（越高越適合）；不可評估者 sᵢ = null
A = { carbs, sugar, fiber, cooking } ∩ {可評估維度}     // gi 永不在 A 內

若 !config.canRenderTrafficLight（權重或門檻 TBD）:
    composite = null ; light = 權重待核定 ; 說明「權重與門檻待核定」
否則若 |A| < 2：
    composite = null ; light = 資料不足 ;  dataSufficiency = insufficient
否則：
    w'ᵢ = wᵢ / Σ_{j∈A} wⱼ                                // 重新正規化
    composite = 100 × Σ_{i∈A} w'ᵢ·sᵢ
    light = 門檻(composite)                              // 門檻來自設定檔
    degraded = (missingDimensions ≠ ∅)
```

- `wᵢ`：五維度權重，**來自 `config/scoring_weights.yaml`**（`weights.carbs` / `weights.sugar` /
  `weights.fiber` / `weights.gi` / `weights.cooking_method`）；該檔同時提供 `version` / `source` /
  `updated_at`，輸出時帶 `weights_version` / `weights_source`。
- `sᵢ`：維度子分數，由**分段常數表**（同一設定檔的 `dimension_bands`）算出。
- 門檻（`light_thresholds.suitable_at` / `caution_at`）：**來自同一設定檔**。

### 1.3 門檻

| composite | 燈號 | 文字（**統一三個中文字**） |
|---|---|---|
| ≥ `light_thresholds.suitable_at`（70.0） | 🟢 適合 | **適合** |
| `light_thresholds.caution_at`（45.0）≤ x < 70.0 | 🟡 留意 | **留意** |
| x < 45.0 | 🔴 少吃 | **少吃** |
| 無法計算（可用維度 < 2） | ⚪ 資料不足 | 資料不足 |
| 權重／門檻 TBD | ⚪ 權重待核定 | 權重待核定 |

> 門檻與權重皆為設定檔內的**可替換常數**，須由營養師顧問核定後填入（§8.2）；
> 核定後升 `version`（權重檔）並重跑研究層，舊版結果仍可用 `weights_version` / `weights_source` 回溯。

---

## 2. GI 缺失與降級規則

### 2.1 為什麼 GI 一定是 Unknown

- 食藥署「食品營養成分資料集」的營養分析項為：熱量、總碳水化合物、粗蛋白、粗脂肪、
  膳食纖維、鈉——**不含 GI（升糖指數）**。
- 專案**沒有**任何其他可合法引用的 GI 來源（不得抓外部資料、不得付費 API、不得用評論照片）。
- 因此：**GI 一律 Unknown，任何情況下都不得編造、不得由醣類／纖維反推、不得引用未核實的第三方表**，
  也**不得**以任何模型的輸出冒充 GI（GI 的 `modelRef` 恆為 null）。

### 2.2 降級規則（降級 ≠ 不給答案）

| # | 規則 | 效果 |
|---|---|---|
| **G-1** | GI 恆 `null`，且**不計入**權重分母 | 權重在剩下的四個維度上重新正規化 |
| **G-2** | 結果標 `degraded = true`、`missingDimensions = {gi}` | UI 顯示降級標章 |
| **G-3** | 菜色詳情頁的 GI 條狀圖**必須**顯示「GI 資料不足」，**不得**畫任何長度條 | 不得讓空白長條被誤讀為 0 |
| **G-4** | 說明文字必附：「GI 資料不足，此評分以可評估維度計算」 | 使用者知情 |
| **G-5** | **V1 不採用（未來選項）**：店內 > 50% 菜色為降級評分 → 整體燈號上限為「留意」 | **不是** App 端必檢查的不變式；理由見下方「G-5 為何 V1 不採用」 |
| **G-6** | 若因其他原因（如缺纖維值）再缺 1 維 → 該維度同樣丟棄並重新正規化，`degraded` 仍為 true | 規則一致 |
| **G-7** | 若可用維度 < 2 → **不輸出任何燈號**，顯示「資料不足」 | 見 `01` §0.3 N3 |

> **G-1 的連帶效果（必須寫在說明裡）**：因為 V1 所有餐點的 GI 都缺失，
> 所以 V1 的每一個燈號都是**降級評分**。這不是 bug，是資料現實；App 的「紅綠燈說明」頁
> 應主動說明。

#### G-5 為何 V1 不採用

| # | 理由 |
|---|---|
| 1 | **GI 恆缺失 → 全店降級**：V1 每道菜都是降級評分（G-1），套用「> 50% 降級 → 上限留意」後 176 間店**全部只能黃燈**，MVP 的三色燈號展示直接失效 |
| 2 | **門檻尚未校準**：暫用門檻（`suitable_at` 70.0／`caution_at` 45.0）未經營養師／醫師顧問核定（`source`＝「暫用值・待營養師顧問核定」）。在未校準的門檻上再疊一層「降級上限」判斷，等於用未校準門檻做二次判斷 |
| 3 | **未來選項，待核定後再開啟**：待營養師／醫師顧問核定權重與門檻後，若仍有需要，再**以設定檔區塊**開啟（開關與門檻值放進 `config/scoring_weights.yaml`），**不需改動程式碼** |

> 引擎線已於 `reports/sample_results.md` §2 記錄同一決定（V1 不採用 G-5）與其理由；
> 架構文件與引擎文件必須一致。**設定檔未因此改動**：`version` 仍為
> `scoring-v1-provisional-2026-11-29`、`source` 仍為「暫用值・待營養師顧問核定」。

### 2.3 「降級」不等於「不能給」

缺一個維度時，**正確**做法是：用剩下的維度重新正規化計分，並標示降級。
**錯誤**做法是把缺的維度當 0（會把分數系統性拉低 → 全部變紅）或當 1.0（會美化）。

---

## 3. 排序模型 `S(u,m)`

企劃書 §4.5：

```
S(u,m) = wₕ·H(u,m) + wₚ·P(u,m) + w𝒹·D(u,m) + w𝒻·F(u,m) + w𝒸·C(m)
```

> `wₕ, wₚ, w𝒹, w𝒻, w𝒸` 全部來自**設定檔** `sorting.w`（權威值 TBD，§8.2）。

### 3.1 各項定義

| 項 | 意義 | V1 定義 | 是否可分辨 |
|---|---|---|---|
| **H** | 營養適切性 | **直接取自紅綠燈分數**：菜色層 `H = composite/100`；餐廳層 `H = RestaurantScore.composite/100`。**不另立第二套營養分數** | ✅ 主要依據 |
| **P** | 可負擔性 | 由 `price_tier`（1–5）換算，換算表在設定檔 `sorting.price_tier_to_p` | ✅ |
| **D** | 地理可近性 | `D = clamp(1 − d / R, 0, 1)`，`d` = 距離（m），`R` = 設定檔 `sorting.distance_reference_m`（1000.0 m；口徑見 §3.3） | ✅ |
| **F** | 偏好符合度 | `sorting.preference_match_score`（命中＝1.0）／`preference_default_score`（0.5）／`dislike_penalty`（0.5）；V1 App 無偏好設定 → **恆 0.5** | ❌ V1 恆定 |
| **C** | 資料可信度 | 設定檔 `sorting.confidence_to_c`：`Measured`＝1.0、`Estimated`＝0.6、`Unknown`＝丟棄該維度。V1 餐點皆為 `Estimated` → 恆 0.6 | ❌ V1 恆定 |

### 3.2 P 的換算（**預設假設，非資料**）

| `price_tier` | P（`sorting.price_tier_to_p`） |
|---|---|
| 1 | 1.00 |
| 2 | 0.85 |
| 3 | 0.65 |
| 4 | 0.45 |
| 5 | 0.25 |
| null（上游無價位，4 間） | **維度丟棄**（重新正規化），並標 `priceUnknown = true` |

另有 `sorting.budget_twd_to_max_price_tier`（預算 → 可接受的最大價位級距）：
80→1、120→2、160→3、200→4。**預算為預設假設**（級距非金額），不得當成實際價格。

> **換算假設的性質（必須在文件中說明）**：NTUFOOD 的 `price` 是**價位級距 1–5**（網站上的 🪙 數量），
> **不是金額**；本專案沒有任何一筆真實價格。所以 P 是「越便宜越可負擔」的**序位代理值**，
> 不是 TWD 金額換算。對應表是**待核定的預設假設**（`sorting.priceTierToP`）。
> **不得**把它說成「實際價格」或用於計算任何 TWD 金額。

### 3.3 D 的參考半徑

- 若 D 依「目前篩選半徑」計算，改篩選就會改變分數 → 同一間店在 500 m 篩選與 2 km 篩選下分數不同，
  使用者會困惑，且跨篩選的分數不可比較。
- 因此 **D 用固定的參考半徑 R**（設定檔 `sorting.distance_reference_m` = 1000.0 m）；距離是**硬條件**
  （篩選），分數是**軟排序**，兩者分開呈現（畫面 2 同時顯示「距離」與「分數」）。
- 替代方案（D 隨篩選半徑變動）記為**待產品確認**，預設不採用。

### 3.4 權重（**只存在於設定檔，不在程式碼中寫死**）

| 項 | 權重 | 來源 |
|---|---|---|
| wₕ | 0.45 | `sorting.w.H` |
| wₚ | 0.15 | `sorting.w.P` |
| w𝒹 | 0.25 | `sorting.w.D` |
| w𝒻 | 0.05 | `sorting.w.F` |
| w𝒸 | 0.10 | `sorting.w.C` |

> **兩組權重要分清楚**：
> ① **燈號權重**（五維度加權）→ 設定檔的 `weights{}`：`carbs` 0.30、`sugar` 0.15、
> `fiber` 0.20、`gi` 0.15、`cooking_method` 0.20；
> ② **排序權重**（H/P/D/F/C）→ 設定檔的 `sorting.w{}`。
> 兩者都在**同一個檔案**內，皆待營養師顧問核定；待填表見 §8.2。

### 3.5 V1 的誠實結論（demo 必須能講清楚）

V1 中 **F 恆 0.5、C 恆定**，因此排序的**有效分歧**來自 H、P、D 三項。
這不是缺陷，是「資料只有這些」的誠實描述；研究層可用合成患者帶入真實偏好與不同 confidence，
做出 F、C 有分辨力的比較（見 §5）。

### 3.6 硬限制 → 排序前濾除（不可被分數抵銷）

排序**之前**先做硬限制過濾；被排除者不得因其他分數高而回來。依企劃書 §4.5
「**醫療硬限制不可被其他高分抵銷**」。

| 硬限制 | V1 資料狀態 | 處理 |
|---|---|---|
| **過敏原** | App 端使用者的 `excludedIngredients`（合成條件） | 成分明細命中 → **排除**，記錄原因 `allergen` |
| **明確禁忌** | 同上（`excludedIngredients`） | 命中 → 排除，記錄原因 `contraindication` |
| **每餐醣類上限** | `maxCarbsPerMealG` **預設 NULL** | NULL → **不套用篩選**，UI 顯示「未設定每餐醣類上限（待確認）」；**不得**自行假設 45 g 或任何值 |
| **每餐醣類上限（已設定）** | 研究層合成患者有值 | `estCarbsG` 上限之上 → 排除，記錄原因 `carb_cap` |
| **資料不足** | `data_sufficiency == insufficient` | **不進入排序**；但**顯示**在詳情頁並標「資料不足」（不是隱藏），記錄原因 `insufficient` |

**三條安全紅線**

| # | 紅線 |
|---|---|
| H1 | 過敏／禁忌命中 → 一律排除，**即使 composite = 100** 也不得顯示為「適合」 |
| H2 | 成分明細不完整 → **不得**宣稱「不含過敏原」；文案只能是「資料不足，無法確認是否含 XXX」 |
| H3 | 每餐醣類上限未設定 → 不得假設預設值；須顯示「待確認」 |

### 3.7 排序流程（實作順序）

```
1. 地理範圍查詢（GeoIndex.withinRadius(origin, filter.distance)）
2. 篩選（價位、種類、燈號）→ 候選集合
3. 硬限制過濾（過敏／禁忌／醣類上限／資料不足）→ 記錄 excludedReasons
4. 計算 H（燈號分數）、P、D、F、C；不可得者丟棄維度並重新正規化
5. S(u,m) 排序（同分 → 以距離、再以 mealId 穩定排序）
6. 回傳結果 + 排除原因 + coverage
```

---

## 4. 餐廳整體分數

- 採**店內模板菜色分數平均**（`docs/MVP-範圍與UI設計.md`，標記為**待確認**）。
- `insufficient` 的菜色不進平均，但計入 `insufficientCount`。
- 無可用菜色 → `composite = null`、`light = 資料不足`（**不得** 0 或 100）。
- 替代取法（最佳菜色）保留於 `RestaurantScorer.alternativeOverallByBestDish()`，未啟用。

---

## 5. 研究層指標

### 5.1 必做指標

| 指標 | 定義 | 期望 | 備註 |
|---|---|---|---|
| 臨床硬限制違反率 | 推薦結果中違反硬限制者 / 推薦總數 | Proposed = **0** | Baseline A 預期 > 0；**不得**以自訂分數代替 |
| 預算符合率 | 符合預算價位上限者 / 推薦總數 | 越高越好 | 以價位級距計（非金額） |
| 距離符合率 | 距離 ≤ 使用者距離上限者 / 推薦總數 | 越高越好 | — |
| 重複輸入一致性 | 同輸入重跑 5 次，Top-K 重合率 | ≥ 0.95 | 離線確定性運算應可達 1.0 |
| 未知資訊辨識率 | 正確標示「資料不足」的項目 / 真正資料不足的項目 | ≥ 0.9 | 直接驗證「不編造」 |
| Top-K 適切性 | 專家評分（無專家時標為待補） | — | 初審後待補 |
| 反應時間 | 端到端評分耗時（ms） | < 100 ms | — |
| 資料覆蓋率 | 可評估餐點數 / 已收錄餐點數 | 報告實值 | V1 預期偏低，須如實報告 |
| **維度來源標註率** | 有完整 `dimensionProvenance` 的餐點 / 全部餐點 | 100% | 驗證「每個數字都說得出來源」 |

### 5.2 Baseline 定義

| 模型 | 方法 | V1 執行狀態 |
|---|---|---|
| **Baseline A** | 依價格、距離及餐廳類別排序（不含營養適切性、不做硬限制） | ✅ 執行 |
| **Baseline B** | 一般生成式 AI 直接推薦 | ❌ **未執行**：禁止呼叫付費模型 API，且研究層為離線確定性運算、無外部推論服務。報告時標明「未執行」與原因，不得以猜測數字填補 |
| **Proposed** | 臨床硬限制過濾 → 五維度加權燈號 → 多目標排序 | ✅ 執行 |

> 三組模型使用**相同候選餐點集合**與**相同合成患者資料**，差異只在推薦邏輯。
> **研究層報告必須標明所用的 `weights_version` 與 `weights_source`**；
> `weights_source` 為「暫用值・待營養師顧問核定」時，報告須原樣顯示該字樣，
> 不得當成定案結果。

---

## 6. PHFAI

### 6.1 定義

```
PHFAI(u,x) = 100 × |A(u,x)| / |M(x)|
```

| 符號 | 定義 | V1 實作 |
|---|---|---|
| `M(x)` | 起點 x 生活圈內**已收錄**的餐點 | 該範圍內的**餐點記錄**（`DishTemplates`）；**不是**全體餐點數、不是餐廳數。型別通用餐點（`restaurant_id` 空）只在「該型別在範圍內至少有一間店」時計入一次 |
| `A(u,x)` | 同時符合**臨床硬限制**與**生活條件**（價格／距離／時段）的餐點 | 硬限制：醣類上限、過敏／禁忌排除、資料不足排除；生活條件：`price_tier` ≤ 預算級距、距離 ≤ 上限、時段可取得 |
| `u` | 使用者（合成患者） | `synthetic_patients` |
| `x` | 起點 | `origins`（＝引擎線 `src/nutriaccess/accessibility.py` 的 `START_POINTS`，經 `scripts/export_app_data.py` 匯入；App 端不手寫座標，見 `02` §7.1） |

### 6.2 必備輸出（企劃書 §5 明列）

每次計算**必須**同時輸出：

1. **分子** `|A(u,x)|`
2. **分母** `|M(x)|`
3. **PHFAI 數值**（僅在狀態可用時）
4. **資料覆蓋率**（含各維度覆蓋率）
5. **五項取得缺口**（不可計算者明確標「資料不足」）

### 6.3 資料不足規則（對應 `01` §0.3 N4）

| 條件 | 狀態 | 輸出 |
|---|---|---|
| `\|M(x)\| == 0` | `insufficient_data` | 「資料不足」；**不得** 0 或 100 |
| `\|M(x)\| < phfai.min_denominator`（5） | `insufficient_data` | 同上（樣本過少，數值會劇烈跳動） |
| `coverage < phfai.min_coverage`（0.5） | `ok` + `lowCoverage=true` | 數值 + 「低覆蓋率」標記；**不得**作為主要證據單獨引用 |
| `coverage == 0` | `insufficient_data` | 「資料不足」 |

### 6.4 五項取得缺口（V1 可計算性）

| 缺口 | 企劃書定義 | V1 實作 | 可計算 |
|---|---|---|---|
| **Price Gap** | 適切餐食相較一般餐食的最低額外費用 | 適切餐點的 `price_tier` 中位數 − 全部餐點的 `price_tier` 中位數 | ⚠️ **以價位級距計，非 TWD 金額**（無金額資料），單位標 `TWD(tier)` |
| **Distance Gap** | 取得適切餐食的額外距離 | 適切餐點平均距離（m） − 全部餐點平均距離（m）；另報「最近適切餐點距離 − 最近任何餐點距離」 | ✅ m |
| **Choice Gap** | 臨床及生活限制使選擇減少的程度 | `100 − PHFAI`，並附**分解**：臨床限制剔除數、生活條件剔除數、兩者同時剔除數 | ✅ ratio |
| **Time Gap** | 供應時間與使用者作息落差 | — | ❌ **無營業時間資料 → 不可計算 → 顯示「資料不足」**，並在覆蓋率中以 `time: 0.0` 呈現 |
| **Information Gap** | 因食材、份量或營養資訊不足而無法判斷的比例 | `1 − |{d ∈ M(x) : data_sufficiency == sufficient}| / |M(x)|`（不足 + 降級皆計） | ✅ ratio |

> **誠實原則**：五項缺口全部輸出；不可計算者**明確寫「資料不足」**，不得以 0 代替。
> Time Gap 是 V1 最大的結構性缺口——上游完全沒有營業時間。

### 6.5 敏感度分析

同一組 (u, x) 下，至少跑以下參數變體並比較 PHFAI 與各缺口：

| 變體 | 參數 |
|---|---|
| 生活圈半徑 | `phfai.radius_m`＝**800 m**（固定）；敏感度另跑 300 / 500 / 800 m |
| 預算 | 80 / 120 / 160 TWD（對應 `sorting.budget_twd_to_max_price_tier` 的級距 1 / 2 / 3） |
| 用餐時段 | lunch / dinner / night（V1 因無營業時間，三者結果相同 → **此變體在 V1 無資訊量，須如實說明**） |
| 醣類上限 | 30 / 45 / 60 g/餐（或 NULL = 待確認） |
| 覆蓋率門檻 | `phfai.min_coverage`（0.5）± 0.1 / ± 0.2 |
| **權重擾動** | 對每個權重做 ±20% 擾動，報告燈號變動率與排序變動率（Top-10 重合率） |

---

## 7. 機器可讀設定檔（**單一檔**）

> **所有**權重、門檻、分段常數、烹調規則、換算常數、硬限制對應與 PHFAI 參數
> **都在同一個檔案**：`config/scoring_weights.yaml`。
> Dart 與 Python 兩端**載入同一份檔案**，避免實作漂移；
> **程式碼內不得硬編碼任何一個數值**。
> 本檔為**引擎 v3 的 canonical 版本**；文件中的所有數值以本檔為準。

### 7.1 頂層欄位

| 欄位 | 內容 |
|---|---|
| `version` | `scoring-v1-provisional-2026-11-29` → 每個對外輸出帶 `weights_version` |
| `source` | `暫用值・待營養師顧問核定` → 每個對外輸出帶 `weights_source` |
| `updated_at` | `2026-11-29` |
| `description` | 設定說明 |
| `weights` | 五維度權重（唯一權重來源） |
| `light_thresholds` | 燈號門檻 |
| `dimension_bands` | 維度子分數分段線性常數表（`gi` 恆空） |
| `cooking_rules` | 烹調方式規則（油量懲罰、做法判定、懲罰／加成表） |
| `nutrition` | 營養推論參數（添加糖來源、油脂／高湯／乾重成分） |
| `sorting` | 排序權重與換算（`w`／`price_tier_to_p`／`distance_reference_m`／`confidence_to_c`／偏好／預算→級距） |
| `clinical` | 硬限制：`allergen_map` 過敏原對應表與說明 |
| `phfai` | `radius_m`／`min_denominator`／`min_coverage` + 說明 |
| `coverage` | `core_genres`（V1 核心四類）＋ `core_label`／`genre_label` |

### 7.2 燈號五維度權重（`weights`）

| 維度 | 權重 | 說明 |
|---|---|---|
| `carbs` | 0.30 | 碳水 |
| `sugar` | 0.15 | 糖（添加糖負荷代理值） |
| `fiber` | 0.20 | 纖維 |
| `gi` | 0.15 | GI：**保留位置但不參與計分**（恆 Unknown） |
| `cooking_method` | 0.20 | 烹調方式 |

### 7.3 燈號門檻（`light_thresholds`）

| 參數 | 值 | 意義 |
|---|---|---|
| `suitable_at` | 70.0 | composite ≥ 70.0 → **適合** |
| `caution_at` | 45.0 | composite ≥ 45.0 → **留意**；< 45.0 → **少吃** |

> **燈號輸出值統一三個中文字：適合 / 留意 / 少吃**（不得另創名詞）。
> 另有两个非燈號狀態字串固定為「資料不足」與「權重待核定」，它們**不是**燈號值。

### 7.4 維度子分數分段表（`dimension_bands`）

```
direction = lower_is_better  → points 依值域遞增、分數隨之遞減
direction = higher_is_better → points 依值域遞增、分數隨之遞增
落在兩點之間以線性內插；超出端點取端點值
```

| 維度 | direction | points（值域 → 子分數） |
|---|---|---|
| `carbs` | lower_is_better | 0→1.0、30→1.0、45→0.8、60→0.6、80→0.4、100→0.2、120→0.05、130→0.0 |
| `sugar` | lower_is_better | 0→1.0、5→0.9、10→0.75、15→0.6、25→0.35、40→0.15、60→0.0 |
| `fiber` | higher_is_better | 0→0.0、1→0.25、2→0.45、3→0.6、5→0.75、7→0.85、10→1.0 |
| `gi` | lower_is_better | **空**（恆 Unknown，不設分段表，也不得由其他維度反推） |

### 7.5 烹調方式規則（`cooking_rules`）

| 參數 | 值 |
|---|---|
| `oil_penalty_per_g` | 0.008 |
| `oil_penalty_max` | 0.45 |
| `oil_free_threshold_g` | 3.0 |

做法判定規則**依序比對，第一個命中的規則勝出**：
`fried`（油炸）→ `braised`（滷）→ `broth`（濃湯）→ `stir_fried`（炒）→ `steamed`（清蒸）→
`cold`（涼拌）→ `grilled`（燒烤）→ `default`（其他）。

`method_penalties`：油炸 0.25、滷 0.18、濃湯 0.22、炒 0.10、燒烤 0.05、清蒸 0.0、涼拌 0.0、其他 0.05。
`method_bonuses`：清蒸 0.10、涼拌 0.05、燒烤 0.05。

> 做法判定是**分類層級估計**（成分訊號 + 菜名關鍵字），覆蓋範圍待確認（見 §7.8）。

### 7.6 營養推論參數（`nutrition`）

| 參數 | 內容 |
|---|---|
| `added_sugar_sources` | `sugar` / `honey` / `ketchup` / `chili_sauce` / `curry_roux` / `mayonnaise` / `mango` |
| `added_sugar_note` | 代理值為下限：`soy_sauce`／`miso`／`braising_sauce` 的碳水不計入（避免高估精緻糖）；`mango` 為天然糖則偏高估。**此註記須顯示於 UI** |
| `oil_ingredients` | `salad_oil` / `olive_oil` |
| `broth_ingredients` | `broth`（未稀釋濃高湯 → 鈉為上限估計） |
| `dry_weight_ingredients` | `rice_white` / `rice_brown` / `noodles` / `spaghetti` / `flour` / `rice_noodle` / `winter_noodle`（UI 必須標示「份量以乾重計」） |

### 7.7 排序與硬限制（`sorting` / `clinical`）

| 參數 | 值 |
|---|---|
| `sorting.w` | H 0.45、P 0.15、D 0.25、F 0.05、C 0.10 |
| `sorting.price_tier_to_p` | 1→1.0、2→0.85、3→0.65、4→0.45、5→0.25、null→丟棄維度 |
| `sorting.distance_reference_m` | 1000.0 |
| `sorting.confidence_to_c` | Measured→1.0、Estimated→0.6、Unknown→丟棄維度 |
| `sorting.preference_match_score` / `preference_default_score` / `dislike_penalty` | 1.0 / 0.5 / 0.5 |
| `sorting.budget_twd_to_max_price_tier` | 80→1、120→2、160→3、200→4 |
| `clinical.allergen_map` | 海鮮／甲殼類／貝類／麩質／麩質不耐／蛋／乳製品／牛奶／花生／堅果／牛肉／豬肉 → 成分鍵清單 |

> 設定檔註記（照實引用）：NTUFOOD 價位是 **1–5 級距不是金額**，
> 因此 P 與預算換算都是**序位代理值（預設假設，待核定）**，不得當成實際價格。
> 麩質不耐採**保守處理**（與過敏原相同，一律排除），此為暫用保守策略，待營養師顧問確認。

### 7.8 PHFAI 與覆蓋層級（`phfai` / `coverage`）

| 參數 | 值 | 說明 |
|---|---|---|
| `phfai.radius_m` | 800.0 | 生活圈半徑（預設假設），**與 App 篩選半徑無關**；固定半徑以確保可比較 |
| `phfai.min_denominator` | 5 | 低於此值 → 回報「資料不足」 |
| `phfai.min_coverage` | 0.5 | 低於此值 → 標記低覆蓋率 |
| `coverage.core_genres` | `Bento` / `Chinese` / `Japanese` / `Noodles` | V1 核心四類（便當／中式／日式／麵店） |
| `coverage.core_label` | V1 核心覆蓋（便當／中式／日式／麵店） | UI 標示 |
| `coverage.genre_label` | 分類層級估計（待確認覆蓋範圍） | 其餘型別的 UI 標示 |

---

## 8. 權重來源：現況與處理規則

### 8.1 現況

- **目前沒有營養師／醫師顧問可用。**
- 五維度權重與燈號門檻的性質標記固定為 **`暫用值・待營養師顧問核定`**
  （寫在 `config/scoring_weights.yaml` 的 `source` 欄）；**所有**可調常數都在這一個檔案。
- **`weights_source` 對外輸出必須顯示這個字樣**（`RecommendationLogs`、
  `RecommendationResult`、`DishScore`、研究層報告皆然）。
- 所有文件（README、demo 腳本、報告）都必須寫明：
  **權重是暫用值，未經臨床或專業人員核定**；初審若被問到，照實回答
  （見 `05` §8 附錄 A）。
- **V1 的權重來源只有一條：營養師／醫師顧問核定**
  （`docs/MVP-範圍與UI設計.md` 的既定方向：「權重初始值：等營養師顧問」）。
  **目前沒有顧問可用**，因此權重一律標示為暫用值，且 App 必須顯示
  「權重為暫定值，待營養師顧問核定」；**專家適切性評估列為初審後待補**。
- **視覺模型（含其訓練／權重來源的評估）屬於 V2 規劃**，與 V1 的評分權重無關；
  V1 不含拍照辨識、不做視覺模型（見 §8.3 與 `05` 的 V2 規劃段落）。

### 8.2 待填表（權重相關）

| 項目 | 設定檔欄位 | 現況（暫用值） | 候選來源 | 核定者 | 核定日 | 狀態 |
|---|---|---|---|---|---|---|
| 燈號權重・碳水 | `weights.carbs` | 0.30 | 營養師／醫師顧問核定（**V1 唯一來源**） | 營養師顧問 | — | 未決 |
| 燈號權重・糖 | `weights.sugar` | 0.15 | 同上 | 營養師顧問 | — | 未決 |
| 燈號權重・纖維 | `weights.fiber` | 0.20 | 同上 | 營養師顧問 | — | 未決 |
| 燈號權重・GI | `weights.gi` | 0.15（**保留位置，不參與計分**） | 同上 | 營養師顧問 | — | 未決 |
| 燈號權重・烹調方式 | `weights.cooking_method` | 0.20 | 同上 | 營養師顧問 | — | 未決 |
| 燈號門檻 | `light_thresholds.suitable_at` / `caution_at` | 70.0 / 45.0 | 與權重同批核定 | 營養師顧問 | — | 未決 |
| 維度分段表 | `dimension_bands.{carbs,sugar,fiber}` | 見 §7.4 | 營養師顧問 + 以 93 筆實測分布校準 | 營養師顧問 | — | 未決 |
| 烹調規則 | `cooking_rules.*` | 見 §7.5 | 分類層級估計，覆蓋範圍待確認 | 營養師顧問 | — | 未決 |
| 營養推論參數 | `nutrition.*` | 見 §7.6 | 架構提議 + 專家確認 | 營養師顧問 | — | 未決 |
| 排序權重 | `sorting.w.{H,P,D,F,C}` | 0.45 / 0.15 / 0.25 / 0.05 / 0.10 | 與權重同批核定 | 營養師顧問 + PM | — | 未決 |
| 價位級距換算 | `sorting.price_tier_to_p` | 見 §7.7（假設值，非金額） | 架構提議 + 營養師／社經顧問確認 | 營養師顧問 | — | 未決 |
| 距離參考半徑 | `sorting.distance_reference_m` | 1000.0 | 架構提議 | PM | — | 未決 |
| 可信度換算 | `sorting.confidence_to_c` | Measured 1.0 / Estimated 0.6 / Unknown null | 架構提議 | PM | — | 未決 |
| 預算→級距 | `sorting.budget_twd_to_max_price_tier` | 80→1 / 120→2 / 160→3 / 200→4 | 架構提議 | 研究負責人 | — | 未決 |
| 過敏原對應 | `clinical.allergen_map` | 見 §7.7 | 營養師顧問（麩質不耐採保守排除，待確認） | 營養師顧問 | — | 未決 |
| PHFAI 參數 | `phfai.radius_m` / `min_denominator` / `min_coverage` | 800.0 / 5 / 0.5 | 架構提議 + 專家審查 | 研究負責人 | — | 未決 |
| 覆蓋層級 | `coverage.core_genres` / `core_label` / `genre_label` | 四類 + 兩個標籤 | PM（覆蓋範圍待確認） | PM | — | 未決 |

### 8.3 V2 規劃：視覺模型（營養來源擴充點）

> **定位**：視覺模型（照片辨識／餐點影像解析）屬於 **V2 roadmap**，
> **不是 V1 的缺憾，也不是已排入初審的工作**。
> **V1 不含拍照辨識、不做視覺模型、不處理或存放照片**；
> V1 只保留擴充點（`NutritionSource` 介面 + 拋 `NotImplementedError` 的
> `VisionNutritionSource` 佔位，見 `02` §12），營養值一律來自 TFDA 參照與型別推論的成分明細。
>
> **與 V1 權重的關係**：視覺模型及其訓練／權重來源的評估**與 V1 的評分權重無關**；
> V1 的權重來源只有營養師／醫師顧問一條（見 §8.1）。

V2 若要推進，需要先完成：

1. **素材與授權**：取得可合法使用的菜單／照片素材，並確認授權範圍（署名、商用、衍生資料）。
2. **評估設計**：定義與本專案五維度的映射方式、評估方法（精確度／召回率／誤差）與專家審閱流程。
3. **不得宣稱**：在評估完成與 `modelRef` 填寫前，**任何**文件、UI、報告都不得宣稱
   維度或燈號「來自視覺模型」。
4. **落實方式**：沿用既有的 `NutritionSource` 擴充點與 `model-derived` 來源標記；
   設定檔與資料包欄位沿用 `config/scoring_weights.yaml` 的 `source` 標記機制，程式碼不需大改。
5. **重跑與版本**：若影響評分結果，須升 `version` 並重跑研究層全部指標。

### 8.4 硬規則

| # | 規則 |
|---|---|
| X1 | **所有可調常數只存在於 `config/scoring_weights.yaml`（單一檔）**；Dart 與 Python 共用；不得另立第二份設定檔 |
| X2 | 設定檔中 `null` = TBD。讀取時**不得**以任何預設數字補上 |
| X3 | 權重／門檻 TBD 時，App **不顯示任何燈號**（`LightLevel.unresolved`），改顯示「權重待核定」 |
| X4 | **V1 不含視覺模型與影像資料**；不得宣稱任何維度、燈號、權重來自視覺模型；`model-derived` 在 V1 沒有任何實例（擴充點保留給 V2） |
| X5 | **GI 永遠不填值**，即使未來導入模型；GI 的 `source` 恆 NULL、`confidence` 恆 `Unknown` |
| X6 | 每次評分結果必須記錄 `weights_version` + `weights_source`（以及設定檔 SHA256），確保可回溯 |
| X7 | 研究層報告必須標明 `weights_version` / `weights_source`；來源為「暫用值」者須加註「暫定值，待營養師顧問核定」 |
| X8 | **型別推論一律 `source=type-inferred` ＋ `confidence=Estimated`**；**近似對應一律 `confidence=Estimated`** |

## 9. 對外可說與不可說（評分相關）

| ✅ 可說 | ❌ 不可說 |
|---|---|
| 「紅綠燈是依五維度加權評分，**權重與門檻是暫用值・待營養師顧問核定**（目前沒有顧問可用）」 | 「本 App 的評分已通過臨床驗證」 |
| 「權重集中在設定檔，之後換正式來源只改檔不改程式」 | 「權重已由營養師核定」 |
| 「GI 資料不足，評分以可評估維度計算」 | 「這個 GI 分數是準的」 |
| 「餐點是依店家名稱與型別推論的代表性餐點」 | 「這家店賣這些菜」 |
| 「營養為每 100g 基準的推估值」 | 「這份便當有 XX 大卡」 |
| 「資料不足時顯示資料不足，不會給你 0 分」 | 「沒有資料的餐點就是不適合」 |
| 「每個維度都標註了來源與可信度（實測／推估／模型推導／無來源）」 | 「這個分數是 AI 算出來的（未說明模型）」 |
| 「暫用門檻下 93 道菜目前沒有落到『少吃』（最低 49.1 高於 caution_at 45.0），這是門檻尚未校準的結果；門檻待顧問核定，我們不自行調參」 | 「我們的燈號分布已驗證／已校準」 |
| 「PHFAI 衡量的是已收錄餐點的可近性比例」 | 「這個指數代表糖尿病風險下降」 |

---

## 10. 使用者目標層與個人化權重

> **權威來源**：本節逐字對應規格 `docs/specs/goal-based-personalization-spec.md` §13.1–§13.4
> （§13 為權威形狀）。App 端類別簽名見 `02_app_contracts.md` §13。
>
> **分層原則（§2）**：App 使用者只面對 **A 層（使用者目標層）**——生活化目標勾選，
> **不顯示任何 g／mg 數字輸入**；**B 層（臨床研究層）**維持既有樣貌（每餐醣類上限、鈉上限、過敏原），
> 只存在於 `src/nutriaccess` 研究層與 `docs/`，**不進 App 使用者介面**。
> 兩層共用同一套引擎與同一份 canonical 權重檔。

### 10.1 設定檔與「單一設定檔」原則

| 項目 | 內容 |
|---|---|
| 目標→權重映射 | `config/goal_profiles.yaml`：`version: goal-profiles-v1`、`source: 暫用值・待營養師顧問核定`、`updated_at: 2026-11-29`、`base_weights_ref: config/scoring_weights.yaml`、8 個 goal 的 `label` / `description` / `weight_delta` / `preference` |
| App 端資產 | `assets/config/goal_profiles.yaml` —— **逐字相同**，由 `scripts/build_flutter_assets.py` 複製（不手寫、不手貼） |
| 基礎權重 | `config/scoring_weights.yaml`（canonical，**一字不動**）；本文件所有數值仍以該檔為準 |

> **§7／§8.4 X1 的「單一設定檔」原則仍然成立**：可調常數（權重、門檻、分段表、烹調規則、換算、
> 硬限制對應、PHFAI 參數）**只有 `config/scoring_weights.yaml` 一份**。
> `config/goal_profiles.yaml` 只放「目標 → 權重增量」與排序偏好，**不含**任何門檻／換算／PHFAI 參數，
> 因此不是第二份可調常數來源。

**目標清單（V1 共 8 個；id 即設定檔 key）**

| id | label | description | weight_delta | preference |
|---|---|---|---|---|
| `less_oil` | 少油 | 偏好少用油的料理 | `cooking_method: 0.15` | `{kind: oil_g, direction: lower}` |
| `less_salt` | 少鹽 | 偏好口味清淡、鈉含量較低的餐點 | `cooking_method: 0.10` | `{kind: sodium_mg, direction: lower}` |
| `less_sugar` | 少糖 | 偏好糖分較低的餐點 | `sugar: 0.10` | — |
| `light_taste` | 清淡 | 少油 ＋ 少鹽 | `cooking_method: 0.20` | `{kind: sodium_mg, direction: lower}` |
| `lose_weight` | 想減肥（控制熱量） | 偏好熱量較低的餐點 | `{}`（空） | `{kind: kcal, direction: lower}` |
| `lose_fat` | 想減體脂 | 偏好脂肪密度低、蛋白質不低的餐點 | `{}`（空） | `{kind: fat_density, direction: lower}` |
| `high_fiber` | 高纖維 | 偏好纖維較多的餐點 | `fiber: 0.10` | — |
| `steady_glucose` | 想穩定血糖 | 偏好碳水負擔較低的餐點（GI 無資料來源，以碳水近似） | `carbs: 0.10` | — |

- `preference.kind` 允許值：`oil_g` / `sodium_mg` / `kcal` / `fat_density`；
  `preference.direction` 目前只允許 `lower`。
- `weight_delta` 的鍵必須是既有五維度 key：`carbs` / `sugar` / `fiber` / `gi` / `cooking_method`。

### 10.2 目標 → 權重的合成規則（規格 §13.3，逐字）

```
compose(base, goals, profiles):
  1. w = base.weights（clone）
  2. 對每個已選 goalId（依 profiles.goals 的 key 存在與否）：w[dim] += delta（找不到 goal 或 delta 缺該維度則略過）
  3. 正規化：各非 null 權重除以總和，總和為 1.0（gi 若為 null 則不計入總和）
  4. source = "個人化推導（依你的勾選：${goalIds.join('、')}）＋暫用值・待營養師顧問核定"
     version = "${base.version}+${profiles.version}"
     goalProfilesVersion = profiles.version；baseWeightsVersion = base.version；derivedAt = now
```

**規則**

| # | 規則 |
|---|---|
| **GC-1** | 個人權重 = canonical 權重（clone）＋ Σ 各勾選目標的 `weight_delta`，再**正規化為總和 1.0**（`gi` 為 null 時不計入總和） |
| **GC-2** | 找不到 goal 或該 delta 缺該維度 → **略過**（不得拋錯、不得補預設值） |
| **GC-3** | `source` 字串**逐字**照上式（含使用者勾選的目標清單）；`version` = `base.version` ＋ `"+"` ＋ `profiles.version`。畫面對外顯示時另須附「暫用值・尚未經營養師顧問核定」字樣（措辭規範見規格 §13.6） |
| **GC-4** | 任一版本變動（canonical 權重檔或 goal profiles 檔）→ 必須**重新推導**並在畫面提示 |
| **GC-5** | **未勾任何目標時，個人權重必須逐項等於 canonical 權重**（研究層 parity 基準，見 §10.3） |

### 10.3 燈號：餵入個人權重（降級規則不變）

- **燈號**：仍用五維度加權，但餵入的是 `compose()` 產生的 `PersonalWeightProfile.weights`；
  計算式、分段表、門檻**全部不變**（§1.2、§7.2–§7.4）。
- **GI 仍恆缺** → 以可用維度重新正規化並標 `degraded=true`（§2.2 的 G-1…G-7 既有行為不變）。
- **門檻不變**：`light_thresholds.suitable_at`（70.0）／`caution_at`（45.0）仍是 canonical 值；
  目標層**不引入**新的門檻。
- **未勾任何目標** → 餵入的權重逐項等於 canonical 權重 → 燈號結果與未個人化時**逐項相同**
  （這是 Python／Dart parity 的基準條件）。

### 10.4 排序：排序權重不個人化，H 用個人權重，F 併入目標偏好分數

（規格 §13.4，逐字）

- **排序**：`S(u,m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C`；
  `F`（偏好符合度）＝既有偏好符合度與**目標偏好分數**取較高者；
  目標偏好分數由該 goal 的 `preference.kind` 對餐點數值做同向正規化（值越符合方向則分數越高）。
  `H/P/D/C` 的權重同樣取自個人權重（此時 `w_h` 對應 `H`…需在文件中說明：
  排序權重沿用 canonical 的 `sorting.w`，只有**燈號五維度權重**會被個人化，避免兩套權重來源；
  燈號與排序的差異要在文件寫明）。

**本文件的明確化（避免兩套權重來源）**

| 項 | 個人化？ | 來源 |
|---|---|---|
| **燈號五維度權重**（`carbs`／`sugar`／`fiber`／`gi`／`cooking_method`） | ✅ **會** | `compose()` 的結果（§10.2） |
| **排序權重**（`w_h`／`w_p`／`w_d`／`w_f`／`w_c` ＝ 0.45／0.15／0.25／0.05／0.10） | ❌ **不會** | canonical `sorting.w`（§3.4） |
| **H**（燈號分數） | ✅ 間接 | H 取自**個人權重下**算出的燈號分數（§3.1） |
| **F**（偏好符合度） | ✅ 併入 | `F = max(既有偏好符合度, 目標偏好分數)`；既有部分（`preference_match_score` 1.0／`preference_default_score` 0.5／`dislike_penalty` 0.5）仍由 canonical `sorting` 區段提供 |

- **兩者的差異必須寫在文件與畫面**：燈號是「依**你的目標對應的權重**算出的暫用值」；
  排序則是「多目標排序（價格／距離／資料可信度）＋ 你的目標偏好微調」。
- **P／D／C 不變**：P 仍為價位級距換算（§3.2）、D 仍用固定參考半徑（§3.3）、C 仍為 confidence 換算（§3.1）。

### 10.5 PHFAI：個人化後的 `A(u,x)`

（規格 §13.4，逐字）

- **PHFAI**：`A(u,x)`＝該生活圈內**通過硬限制**且**個人化分數 ≥ 該生活圈分數中位數**的餐點；
  `M(x)`＝已收錄餐點數（不變）；覆蓋率與五項缺口照舊；資料不足回字串不輸出 0/100。

| 符號 | 目標層生效時的定義 |
|---|---|
| `M(x)` | 起點 x 生活圈內**已收錄**的餐點數（**不變**，§6.1） |
| `A(u,x)` | 該生活圈內**通過硬限制**且**個人化分數 ≥ 該生活圈分數中位數**的餐點 |
| 個人化分數 | 該餐點在**個人權重**下的排序分數（§10.4 的 `S(u,m)`） |

- **資料不足規則不變**（§6.3）：`|M(x)| == 0` 或 `< phfai.min_denominator` → 回字串「資料不足」，
  **不得**輸出 0 或 100；覆蓋率與五項缺口照舊輸出（§6.2／§6.4）。
- **研究層（B 層）維持 §6.1 的 `A(u,x)` 不變**：研究層沒有「使用者目標」、沒有個人權重；
  §10.5 只在 App 端使用者勾選目標時生效。**兩層的差異必須如實說明**（見 §10.9 連動清單）。
- 過敏仍是**唯一**硬排除；任何目標、任何權重都不得抵銷（§3.6 H1）。

### 10.6 權重來源三種標記（不可混用）

| 來源標記 | 什麼時候用 | 畫面顯示 |
|---|---|---|
| `provisional-base` | 使用 canonical 權重、**尚未選任何目標** | 「權重為暫用值・尚未經營養師顧問核定」 |
| `personalized-derived` | 使用者勾選目標後**推導出的個人權重** | 「依你的勾選推導（少鹽、想減肥）＋ 暫用值・尚未經營養師顧問核定」 |
| `clinical-research` | **研究層**的模擬病患情境 | 只出現在 `docs/` 與研究報告，**不在 App** |

- 個人權重檔要存：`weights`（五維度）、`goals`（勾了哪些）、`source`、`derived_at`、
  `base_weights_version`、`goal_profiles_version`（§10.2 的 GC-3／GC-4）。
- **任一版本變動時要重新推導並在畫面提示**（GC-4）。
- 標記**不可混用**：同一份輸出只帶一個 `source`；`clinical-research` 不得出現在 App。

### 10.7 目標偏好（鈉／熱量／脂肪）只影響排序，不改燈號

- `preference.kind` ∈ {`oil_g`, `sodium_mg`, `kcal`, `fat_density`} 的偏好分數**只**進入排序的 `F`（§10.4）。
- **鈉、熱量、脂肪密度都不在燈號五維度內**（五維度＝碳水／糖／纖維／GI／烹調方式，§1.1），
  因此**不得**用它們改變燈號分數或燈號階級。
- **原因（一句話）**：鈉、熱量、脂肪這三個數值**不在五維度**（碳水／糖／纖維／GI／烹調方式）內，
  若拿來改燈號，就會讓 App 的燈號與**研究層的五維度定義不一致**（燈號的可比性與 Python／Dart parity 都會失效），
  因此這三個目標偏好**只影響排序**。
- 避免「熱量低」把燈號也拉低（熱量不在五維度裡），也避免使用者看到「燈號變差」的假象。
- `weight_delta` 為空的目標（`lose_weight`／`lose_fat`）**只**透過 `preference` 影響排序；
  `weight_delta` 非空的目標則**兩者皆有**（權重影響燈號、`preference` 影響排序微調）。

### 10.8 硬規則

| # | 規則 |
|---|---|
| **GX-1** | 目標層**不得**引入任何 g／mg 門檻；App 介面不出現 g／mg 輸入欄位 |
| **GX-2** | 目標層**不得**讓勾選「減脂」變成對健康狀況的建議或健康效果暗示（措辭規範見規格 §13.6） |
| **GX-3** | 過敏仍是**唯一**硬排除；不可被任何目標、任何權重、任何排序分數抵銷 |
| **GX-4** | **目標→權重的對應尚未經營養師／醫師顧問核定**，是**暫用值**；對外一律標示「暫用值・尚未經營養師顧問核定」 |
| **GX-5** | 排序權重沿用 canonical `sorting.w`；**只有燈號五維度權重會被個人化**（不得出現第二套權重來源） |
| **GX-6** | 目標偏好（鈉／熱量／脂肪密度）**只**影響排序，**不改**燈號 |
| **GX-7** | 目標層的權重、勾選與清單**只存在使用者自己的裝置**；不上傳、不同步、不連後端 |
| **GX-8** | 未勾任何目標 → 個人權重逐項等於 canonical 權重 → 燈號與排序結果與未個人化時**逐項相同**（parity 基準） |

### 10.9 跨線連動清單（需 PM 裁定或派工；架構線不自行修改）

| # | 項目 | 為什麼需要 | 歸屬 |
|---|---|---|---|
| 1 | **YAML 子集要支援 flow mapping**：App 端 `app/lib/domain/util/yaml_mini.dart` 與 Python 端 `src/nutriaccess/_yaml.py` 目前**只支援 inline list**，`config/goal_profiles.yaml` 的 `weight_delta: {cooking_method: 0.15}` 解析不出來 | 設定檔形狀以規格 §13.1 為準（不得改寫成 block style），故須擴充解析器 | App 線（`app/lib`）／引擎線（`src/`） |
| 2 | **Python 端若要做「勾選少鹽」的 parity 報告**，需要能讀 `config/goal_profiles.yaml` 的 Python 載入器與合成函式 | 規格 §9.3 要求新增一份個人化 parity 報告 | 引擎線（`src/`） |
| 3 | **App 端儲存層**：`shared_preferences` 相依、`LocalStore`／`PrefsLocalStore` 實作、「清除我的資料」 | 規格 §13.5 要求（V1 最小版） | App 線（`app/`） |
| 4 | **`app/README.md` 補「個人化層：目標→權重、儲存方式、已知限制」**，並寫明 MVP 指定 Drift、本階段以 shared_preferences 暫代 | 規格 §13.5 明文要求 | App 線（`app/README.md`） |
| 5 | **`01_data_model.md` 的資料模型表**要不要補 `UserGoals`／`PersonalWeightProfile`／`LocalStore` | 架構線未經指示不動 `01`；但 01 是資料模型契約，App 線新增持久化實體後可能需要連動 | **PM 決定** |
| 6 | **`00_system_architecture.md` 的分層圖**要不要畫出「使用者目標層 → 個人權重」的資料流 | 架構線未經指示不動 `00` | **PM 決定** |
| 7 | **研究層 `A(u,x)`**（§6.1）與目標層 `A(u,x)`（§10.5）定義不同，須在 `06` 決策日誌或研究報告說明兩者關係 | 避免被誤讀為「研究層指標被改掉」 | **PM 決定**（`06` 本線未經指示不動） |
| 8 | **規格檔 `docs/specs/goal-based-personalization-spec.md` 已入版控**（原只存在於 PM 的工作目錄） | 02／03 引用該權威來源，檔案必須可追溯、引用不得懸空 | **已完成**（本線：commit `docs(spec): track the goal-based personalization spec`） |
