# Dart／Python 評分一致性報告（V1）

> 本報告由 `python app/tool/verify_against_engine.py` 產生，比較 **App 端（Dart）**
> 與 **引擎端（Python）** 對同一批餐點算出的燈號與分數。

## 0. 設定

- `weights_version`：`scoring-v1-provisional-2026-11-29`
- `weights_source`：`暫用值・待營養師顧問核定`
- 設定檔：`config/scoring_weights.yaml`（Dart 端由 `app/assets/config/scoring_weights.yaml` 載入，逐字相同）
- 目標設定檔：`config/goal_profiles.yaml`（Dart 端由 `app/assets/config/goal_profiles.yaml` 載入，逐字相同；由 `scripts/build_flutter_assets.py` 複製）
- 資料：93 道菜色模板、176 間餐廳、8 個起點
- 比較基準：Python 端直接呼叫 `nutriaccess.scoring.score_meal` / `score_restaurant` / `nutriaccess.accessibility.phfai`；
  Dart 端由 `dart run tool/score_dump.dart` 讀取 **App 內建的同一份 assets** 計算，兩端皆不連 server。

## 1. 結論

**差異筆數：0。**

- 93 道菜色模板：燈號與加權分數 **全部一致**。
- 176 間餐廳的整體分數（店內模板菜色平均）：燈號與分數 **全部一致**。
- 8 個起點的 PHFAI（分子／分母／指數／覆蓋率）：**全部一致**。
- 勾選「less_salt」後再比一次（個人化權重）：菜色、餐廳與 PHFAI **仍然全部一致**。

## 2. 燈號分布（Python 引擎端）

| 燈號 | 菜色數 |
| --- | --- |
| 適合 | 48 |
| 留意 | 45 |
| 少吃 | 0 |
| 資料不足 | 0 |

分數範圍：49.1 ～ 95.1（暫用門檻 suitable_at=70.0 / caution_at=45.0，**尚未校準**）。

> 暫用門檻下沒有任何菜色落到「少吃」——這是門檻未校準的結果，不是評分模型的問題；
> 門檻待營養師顧問核定，我們不自行調參。

## 3. 兩端計算流程一致性

| 步驟 | 規則 | 兩端一致 |
| --- | --- | --- |
| 糖負荷代理值 | `nutrition.added_sugar_sources` × 每 100g 碳水 × 克數 / 100（四捨五入到小數 2 位） | ✅ |
| 烹調方式 | `cooking_rules.rules` 依序比對，第一個命中的規則勝出 | ✅ |
| 油量懲罰 | `min(oil_penalty_max, oil_penalty_per_g × max(0, 油量 − oil_free_threshold_g))` | ✅ |
| 維度子分數 | `dimension_bands` 分段線性內插 | ✅ |
| GI | 恆為 Unknown，不參與計分 | ✅ |
| 重新正規化 | 缺維度權重歸零後重新加權（不代入 0/1） | ✅ |
| 綜合分數 | `round(100 × Σ w′ᵢ·sᵢ, 1)` | ✅ |
| 燈號門檻 | `light_thresholds.suitable_at` / `caution_at` | ✅ |
| 餐廳整體 | 店內可用菜色平均（不足者不進平均） | ✅ |

> 四捨五入：Python 的 `round()` 對 **二進位精確值** 做四捨六入五成雙；
> Dart 端以 `lib/domain/util/rounding.dart` 的 `roundLikePython()` 重現同一規則，
> 因此兩端的捨入結果逐位元一致（沒有 ±0.1 的浮點誤差）。

## 4. 差異明細

（無差異）

## 5. 已知的**標籤**差異（非數值差異）

引擎把「糖負荷代理值」的來源標為 `model-derived`；App 端依
`docs/architecture/02_app_contracts.md` §12 的規則 VS4（V1 沒有任何 `model-derived` 實例）
把它標為 `TFDA` ＋ `Estimated`——該代理值是由食藥署每 100g 碳水近似對應推得，並非模型輸出。
此差異**只影響顯示標籤**，不影響任何數值：兩端的糖負荷值、加權分數與燈號完全相同。

（共有 93 道菜色有此標籤差異：糖維度 `source` 欄位；其餘欄位一致。）

## 6. 個人化（勾選目標後）的第二輪比較

- 勾選的目標：`less_salt`（`config/goal_profiles.yaml`）
- 個人權重版本：`scoring-v1-provisional-2026-11-29+goal-profiles-v1`
- 個人權重來源：`個人化推導（依你的勾選：less_salt）＋暫用值・待營養師顧問核定`
- 兩端的做法完全相同：clone → 加 delta → 正規化（總和 1.0）→ 組出 source／version；
  Python 端在 `app/tool/goal_profiles.py`（研究層 `src/nutriaccess/` **未修改**）。

| 檢查 | 結果 |
| --- | --- |
| 菜色燈號與加權分數（93 道） | 一致（差異 0） |
| 餐廳整體分數（176 間） | 一致（差異 0） |
| PHFAI 分子／分母／指數／覆蓋率（8 個起點） | 一致（差異 0） |

### 6.1 分子 ≠ 分母（個人化規則生效）

| 起點 | canonical 分子／分母 | 個人化 分子／分母 | 個人化 PHFAI |
| --- | --- | --- | --- |
| campus | 73／73 | 37／73 | 50.68 |
| gongguan | 79／79 | 40／79 | 50.63 |
| heping118 | 58／58 | 29／58 | 50.00 |
| liuzhangli | 10／10 | 5／10 | 50.00 |
| ntumed | 4／4 | 2／4 | 資料不足 |
| ntust | 57／57 | 29／57 | 50.88 |
| shida | 53／53 | 27／53 | 50.94 |
| xinsheng | 78／78 | 39／78 | 50.00 |

> 未勾選任何目標時，App 與引擎都用 canonical 權重，PHFAI 的分子等於分母（研究層的定義）；
> 勾選目標後，|A| 另外只保留「個人化分數 ≥ 該生活圈分數中位數」的餐點，
> 因此分子不再等於分母——兩端的算法相同，所以差異仍是 0。

> **五項缺口的說明**：價格／距離／選擇三個缺口跟著個人化的 |A| 走，
> 引擎端的 `gaps()` 沒有個人化的鉤子（研究層不修改），因此本報告只比較
> 分子／分母／指數／覆蓋率這四個欄位；資訊缺口（GI 恆缺 → 100%）兩端一致。

## 7. 資料與限制

- 菜色模板是 **依店家名稱與型別推論** 的代表性餐點，**不是任何店家的實際菜單**。
- 營養值是食藥署（TFDA）每 100g 基準 × 推定量份量的 **推估值**。
- GI 沒有任何合法來源，恆為未知；因此 V1 的每一個燈號都是 **降級評分**。
- 權重與門檻是 **暫用值・待營養師顧問核定**，未經臨床或專業人員核定；
  目標→權重的對應同樣尚未經營養師顧問核定。
- 本報告只證明 **兩端實作一致**，不是健康效益證據。

