# 規格：App「我的目標」個人化層（目標式條件 ＋ 裝置端權重）

> 狀態：**已派工**（2026-11-29；App 個人化層：設定檔線 ＋ App 實作線）。**§13 為實作契約的權威形狀**，兩條線逐字照做。
> 本檔已入版控（`docs/specs/goal-based-personalization-spec.md`）；目標→權重的對應是**暫用值・尚未經營養師顧問核定**。
> 對應：Gary 指示「我的條件不應該是醣類上限或是鈉的上限這類這麼難以被判斷的標準，應該是我要少油少鹽、想要減肥、想要減體脂這種比較好被普通人判斷的標準」
> 適用 repo：`diabetes-food-app`（App 在 `app/`，引擎在 `src/nutriaccess/`，權重設定檔 `config/scoring_weights.yaml`）

---

## 0. 一句話目標

把 App 的個人化從「填臨床數值上限」改成「勾選生活化目標（少油、少鹽、想減脂…）」，由這些目標推導出**這個人專屬的評分權重**，**存在使用者自己的手機上**，全程離線、不連後端、不需帳號。

---

## 1. 現況（PM 實測，非轉述）

| 事實 | 證據 |
|---|---|
| App 全離線、裝置端評分、不連後端、不需帳號 | `docs/MVP-範圍與UI設計.md`；`app/lib/ui/app_state.dart` 無網路層 |
| 權重來自 App 內建 assets | `app/lib/ui/app_state.dart:130` 讀 `assets/config/scoring_weights.yaml`；`app/lib/domain/scoring/weights.dart` 解析 |
| **沒有任何持久化套件** | `app/pubspec.yaml` 相依只有 flutter／material_ui／cupertino_icons／flutter_map／latlong2／url_launcher（無 shared_preferences／drift／sqlite）→ 關掉 App 設定就沒了 |
| `UserCondition` 已有欄位但沒有輸入 UI | `app/lib/domain/clinical/clinical.dart:81` 有 `carbsLimitGPerMeal`／`sodiumLimitMg`／`allergies`／`maxWalkM`／`budgetTwd`；`app/lib/ui/screens/condition_screen.dart` 只有一個「糖尿病」勾選 |
| 燈號五維度 | `carbsG`／`sugarG`／`fiberG`／`gi`（恆 null）／`cookingMethod`（`app/lib/domain/scoring/meal_scorer.dart`） |
| 另有可用但沒進燈號的營養值 | `meals.csv` 有 `est_kcal`／`est_fat_g`／`est_sodium_mg`／`est_protein_g` |
| 因為沒有個人條件，硬限制不生效 → PHFAI 分子＝分母＝100 | `app/README.md` §8 已知限制第 8、9 點 |

---

## 2. 分層原則（最重要的一條）

| 層 | 給誰看 | 內容 | 出現在哪 |
|---|---|---|---|
| **A. 使用者目標層**（新增） | App 使用者 | 生活化目標勾選：少油／少鹽／少糖／清淡／想減肥（控熱量）／想減體脂／高纖維／想穩定血糖 | App「我的目標」頁（**不顯示任何 g／mg 數字輸入**） |
| **B. 臨床研究層**（既有，不動） | 競賽證據／研究者 | 模擬病患的醫療限制：每餐醣類上限、鈉上限、過敏原 | 只在 `src/nutriaccess` 研究層與 `docs/`；**不進 App 使用者介面** |

- A 層決定「這個人想要什麼」→ 推導個人權重 → 燈號與排序。
- B 層維持「臨床情境如何評估」→ 支撐指標（臨床違規率 0/1388、PHFAI…）與競賽敘事。
- 兩層共用同一套引擎與同一個 canonical 權重檔，**B 層的數值門檻不會出現在 App 畫面**。

---

## 3. 目標清單與映射規則

### 3.1 目標定義（V1 只做這些，共 8 個）

| id | 顯示名稱 | 一句話說明（使用者看得到） | 影響機制 |
|---|---|---|---|
| `less_oil` | 少油 | 偏好少用油的料理 | 權重：`cooking_method` ↑；排序偏好：每餐油量更低者優先 |
| `less_salt` | 少鹽 | 偏好口味清淡、鈉含量較低的餐點 | 權重：`cooking_method` ↑（滷／濃湯扣分加重）；排序偏好：`est_sodium_mg` 越低越前 |
| `less_sugar` | 少糖 | 偏好糖分較低的餐點 | 權重：`sugar` ↑ |
| `light_taste` | 清淡 | 少油 ＋ 少鹽 | ＝ `less_oil` ＋ `less_salt` 的聯集 |
| `lose_weight` | 想減肥（控制熱量） | 偏好熱量較低的餐點 | 排序偏好：`est_kcal` 越低越前（**不改燈號五維度**） |
| `lose_fat` | 想減體脂 | 偏好脂肪密度低、蛋白質不低的餐點 | 排序偏好：`est_fat_g / est_kcal` 越低越前，且 `est_protein_g` 低於門檻者扣分 |
| `high_fiber` | 高纖維 | 偏好纖維較多的餐點 | 權重：`fiber` ↑ |
| `steady_glucose` | 想穩定血糖 | 偏好碳水負擔較低的餐點 | 權重：`carbs` ↑（**GI 無資料來源，只能以碳水近似**，畫面要說明） |

### 3.2 權重如何合成（規則寫死在設定檔，不寫死在程式）

```
個人權重 = canonical 權重（config/scoring_weights.yaml）+ Σ 各勾選目標的 delta
→ 正規化後總和為 1.0
→ 用這組權重算五維度燈號（與 canonical 同一套算法）
```

新增設定檔 `config/goal_profiles.yaml`（App 端 assets 也要有同一份，逐字相同）：

```yaml
version: goal-profiles-v1
source: 暫用值・待營養師顧問核定   # ← 目標→權重的對應也尚未經顧問核定
updated_at: 2026-11-29
base_weights_ref: config/scoring_weights.yaml
goals:
  less_oil:     {label: 少油,           weight_delta: {cooking_method: 0.15}}
  less_salt:    {label: 少鹽,           weight_delta: {cooking_method: 0.10}}
  less_sugar:   {label: 少糖,           weight_delta: {sugar: 0.10}}
  light_taste:  {label: 清淡,           weight_delta: {cooking_method: 0.20}}
  lose_weight:  {label: 想減肥（控制熱量）, preference: {kcal: lower}}
  lose_fat:     {label: 想減體脂,        preference: {fat_density: lower, protein_floor: 8.0}}
  high_fiber:   {label: 高纖維,         weight_delta: {fiber: 0.10}}
  steady_glucose: {label: 想穩定血糖,    weight_delta: {carbs: 0.10}}
```

**排序偏好（preference）不進燈號**，只用於同分或排序微調（避免「熱量低」把燈號也拉低，因為熱量不在五維度裡）。

### 3.3 硬限制仍只認過敏

- **過敏原**在任何情況下都是硬排除（不可被分數抵銷）——這是安全底線，與目標層無關。
- 目標層**不得**引入任何 g／mg 門檻；也**不得**讓勾選「減脂」變成對健康狀況的建議或療效宣稱。

---

## 4. 權重來源標記（新增第三種，不可混用）

| 來源標記 | 什麼時候用 | 畫面顯示 |
|---|---|---|
| `provisional-base` | 使用 canonical 權重、尚未選任何目標 | 「權重為暫用值・尚未經營養師顧問核定」 |
| `personalized-derived` | 使用者勾選目標後推導出的個人權重 | 「依你的勾選推導（少鹽、想減脂）＋ 暫用值・尚未經營養師顧問核定」 |
| `clinical-research` | 研究層的模擬病患情境 | 只出現在 `docs/` 與研究報告，不在 App |

個人權重檔要存：`weights`（五維度）、`goals`（勾了哪些）、`source`、`derived_at`、`base_weights_version`、`goal_profiles_version`。**任一版本變動時要重新推導並在畫面提示。**

---

## 5. UI 規格

### 5.1 側邊欄 →「我的目標」（取代現有「我的條件」頁的使用者可見內容）

```
我的目標
┌────────────────────────────────────┐
│ 你今天想怎麼吃？（可複選）           │
│ [✓] 少油      [ ] 少鹽            │
│ [ ] 少糖      [✓] 清淡            │
│ [ ] 想減肥（控制熱量）              │
│ [ ] 想減體脂   [ ] 高纖維           │
│ [ ] 想穩定血糖                      │
│ 一鍵預設：〔均衡〕〔清淡〕〔減脂〕   │
├────────────────────────────────────┤
│ 目前套用的權重：                    │
│ 碳水 0.22 / 糖 0.21 / 纖維 0.24 /    │
│ GI 0.15（無資料來源，未參與計分）／  │
│ 烹調方式 0.18                        │
│ 來源：依你的勾選推導（少油、清淡）   │
│ ＋ 暫用值・尚未經營養師顧問核定      │
├────────────────────────────────────┤
│ 你的資料只存在這支手機。不需帳號、    │
│ 不上傳、不連後端。                   │
└────────────────────────────────────┘
```

- 勾選變動 → **立即**重算燈號、排序與 PHFAI（沿用既有 `FilterState` 即時重算機制）。
- 保留一個唯讀區塊「臨床限制（研究層）」？**不保留**——App 不出現 g／mg。
- 「紅綠燈說明」頁要加一句：燈號是依「你的目標對應的權重」算出的暫用值。

### 5.2 其他畫面的連帶

- 地圖首頁／餐廳列表／餐廳詳情：燈號旁維持「顏色＋文字」，並在詳情頁標註「依你的目標：少油、清淡 推導的權重」。
- PHFAI 頁：分子不再等於分母（高鈉餐點被 `less_salt` 排序偏好與門檻排除後會變動）；仍要顯示覆蓋率與「資料不足」字串。

---

## 6. 儲存規格（裝置端）

- 技術選型：**Drift（SQLite）**，與 `docs/MVP-範圍與UI設計.md` 的指定一致（`Drift`／SQLite 資料包在 App 內）。
  - 最小可行版本可用 `shared_preferences`（key–value JSON），但**方向要留 Drift**；若為趕時間用 shared_preferences，必須在 `app/README.md` 寫明「MVP 指定 Drift，本階段以 shared_preferences 暫代」。
- 需要存的：`UserGoals`（勾選的目標 id 集合）、`PersonalWeights`（推導出的權重＋來源＋版本＋時間）、`Favourites`、`RecentlyViewed`（V1 已畫了「收藏／最近看過」頁但沒存）。
- 行為：啟動時讀取 → 缺檔則用預設（空目標集合 ＝ canonical 權重）→ 任何改動即時寫入 → **關掉 App 重開仍在**。
- 提供「清除我的資料」按鈕（只刪本機資料，不影響任何伺服器，因為沒有伺服器）。
- **不做**：雲端同步、帳號、多裝置同步、任何網路請求。

---

## 7. 評分與排序的資料流

```
使用者勾選目標
  → 依 goal_profiles.yaml 合成個人權重（canonical + Σdelta，正規化）
  → 存本機（帶來源與版本）
  → 五維度燈號 = 個人權重 × 維度分（GI 仍恆缺 → 重新正規化、標 degraded）
  → 排序 = S(u,m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C，其中 H 為該個人權重下的燈號分，
             再疊加「目標偏好」（鈉／熱量／脂肪密度）作排序微調
  → PHFAI = 100 × |A| / |M|，A = 同時符合（硬限制 ∩ 個人權重下的排序前段 ∩ 價格／距離／時段）
```

---

## 8. 資料模型變更（App 端）

| 現行 | 改成 |
|---|---|
| `UserCondition`（clinical.dart:81，含 g／mg 欄位） | 保留但**不在 App 使用者介面使用**（研究層仍用）；新增 `UserGoals`（`Set<String> goalIds`）供 App 使用 |
| — | 新增 `PersonalWeightProfile`（`weights`、`goalIds`、`source`、`derivedAt`、`baseWeightsVersion`、`goalProfilesVersion`） |
| — | 新增 `LocalStore` 抽象（Drift 或 shared_preferences 實作）＋`Favourites`／`RecentlyViewed` 的本機儲存 |

---

## 9. 驗收標準

1. `flutter analyze` 無 error；`flutter test` 全綠（既有 13 個不得 regression，另加本功能相關測試）。
2. **新測試**：勾選「少鹽」→ 鈉較高的餐點排序下降且燈號依個人權重改變；未勾任何目標 → 與 canonical 結果**逐項相同**；權重正規化後總和為 1；`source` 標記正確。
3. **Parity 不破壞**：`python3 app/tool/verify_against_engine.py` 在**未選任何目標（canonical）**時仍為 `differences: 0`；另新增一份「選了『少鹽』」的 parity 報告，說明差異只來自個人權重（預期 Dart 與 Python 套用同一份 goal_profiles 時仍為 0）。
4. **持久化實測**：輸入目標 → 殺掉 App → 重開 → 設定仍在；收藏與最近看過也能保留。
5. **PHFAI 實測**：勾選「少鹽」後分子 ≠ 分母（畫面不再恆 100），並保留覆蓋率與「資料不足」字串。
6. 截圖更新：`app/screenshots/` 補「我的目標頁」「勾選後的地圖／詳情（顯示個人權重來源）」。
7. 文件：`app/README.md` 補「個人化層：目標→權重、儲存方式、已知限制」；`docs/architecture/02_app_contracts.md` 補新類別簽名；`docs/architecture/03_scoring_and_phfai_rules.md` 補目標層章節。
8. 誠實措辭檢查（grep）：不得出現「已核定／已簽署／療效／保證瘦」「已上傳／已同步」等字樣；必含「暫用值・尚未經營養師顧問核定」「你的資料只存在這支手機」。

---

## 10. 明確不做

不做後端、不做帳號、不上傳、不雲端同步；不做其他五種病（腎臟病／高血壓／高血脂／痛風／心血管疾病）的目標；不做 GI（無資料來源）；不把研究層的 g／mg 門檻放進 App；不做健康效益宣稱；不推翻既有 canonical 權重與研究層指標（初始審的燈號分布 48／45／0 與報告數字維持不變）。

---

## 11. 已知限制（要寫進文件與畫面）

1. 目標→權重的對應**尚未經營養師／醫師顧問核定**，是暫用值。
2. 餐點為**型別推論非實際菜單**、份量為假設值 → 「少油」的油量判定只能靠烹調方式與成分規則推估，精度有限。
3. **GI 無資料來源** → 想穩定血糖只能用碳水近似；每個燈號皆為降級評估。
4. 鈉／熱量／脂肪的排序偏好**不在燈號五維度內** → 只影響排序，不改燈號。
5. 權重與條件都存在本機，**換手機不會保留**（沒有帳號與雲端同步，這是刻意的取捨）。

---

## 12. 派工切分（Gary 點頭後才執行）

| # | 工作 | 內容 | 交付 |
|---|---|---|---|
| 1 | 設定檔與文件 | `config/goal_profiles.yaml`＋`docs/architecture/03` 目標層章節＋`02` 新類別簽名 | 設定檔（version/source/updated_at）＋文件 diff |
| 2 | App 實作 | `UserGoals`／`PersonalWeightProfile`／`LocalStore`／權重合成／UI／即時重算／持久化 | `app/` 變更＋測試＋截圖＋README |
| 3 | 驗收 | PM 實測（analyze／test／parity／持久化／PHFAI≠100／措辭 grep） | 驗收報告 |

- 分支規則：從 `origin/main` 開分支、每階段 additive commit、**不 push**（等 Gary）。
- worker：`pi --model minimax/MiniMax-M3 --effort high`（codex 額度用到 2026-12-12）；Orca structured worker 會在 PM 回合結束時被取消 → 工作要能在單一回合內完成或分階段 commit。
- 範圍邊界：**只動 `app/`、`config/goal_profiles.yaml`、`docs/architecture/`**；不動 `src/nutriaccess/`（研究層）、不動 `web/`、不動企劃書本體（企劃書要提到「目標式個人化」時另開一條線）。

---

## 13. 實作契約（兩條 worker 線共用，逐字一致；本節為權威）

### 13.1 `config/goal_profiles.yaml`（權威形狀）

```yaml
version: goal-profiles-v1
source: 暫用值・待營養師顧問核定
updated_at: 2026-11-29
base_weights_ref: config/scoring_weights.yaml
goals:
  less_oil:
    label: 少油
    description: 偏好少用油的料理
    weight_delta: {cooking_method: 0.15}
    preference: {kind: oil_g, direction: lower}
  less_salt:
    label: 少鹽
    description: 偏好口味清淡、鈉含量較低的餐點
    weight_delta: {cooking_method: 0.10}
    preference: {kind: sodium_mg, direction: lower}
  less_sugar:
    label: 少糖
    description: 偏好糖分較低的餐點
    weight_delta: {sugar: 0.10}
  light_taste:
    label: 清淡
    description: 少油 ＋ 少鹽
    weight_delta: {cooking_method: 0.20}
    preference: {kind: sodium_mg, direction: lower}
  lose_weight:
    label: 想減肥（控制熱量）
    description: 偏好熱量較低的餐點
    weight_delta: {}
    preference: {kind: kcal, direction: lower}
  lose_fat:
    label: 想減體脂
    description: 偏好脂肪密度低、蛋白質不低的餐點
    weight_delta: {}
    preference: {kind: fat_density, direction: lower}
  high_fiber:
    label: 高纖維
    description: 偏好纖維較多的餐點
    weight_delta: {fiber: 0.10}
  steady_glucose:
    label: 想穩定血糖
    description: 偏好碳水負擔較低的餐點（GI 無資料來源，以碳水近似）
    weight_delta: {carbs: 0.10}
```

- `preference.kind` 允許值：`oil_g`／`sodium_mg`／`kcal`／`fat_density`；`direction` 目前只允許 `lower`。
- `weight_delta` 的鍵必須是既有五維度 key：`carbs`／`sugar`／`fiber`／`gi`／`cooking_method`。
- App assets 必須有一份**逐字相同**的 `assets/config/goal_profiles.yaml`（由 `scripts/build_flutter_assets.py` 複製，不手動貼）。

### 13.2 Dart 類別與簽名（權威命名，兩線不得自創）

```dart
enum GoalPreferenceKind { oilG, sodiumMg, kcal, fatDensity }
enum GoalPreferenceDirection { lower }

class GoalPreference { final GoalPreferenceKind kind; final GoalPreferenceDirection direction; }

class GoalProfile {
  final String id;            // 例：less_oil
  final String label;         // 例：少油
  final String description;
  final Map<Dimension, double> weightDelta;
  final GoalPreference? preference;
}

class GoalProfiles {
  final String version;        // goal-profiles-v1
  final String source;         // 暫用值・待營養師顧問核定
  final String updatedAt;
  final String baseWeightsRef;
  final Map<String, GoalProfile> goals;
  static GoalProfiles parse(String yamlText);
}

class UserGoals {
  final Set<String> goalIds;
  const UserGoals.empty();
  UserGoals toggle(String goalId);
}

class PersonalWeightProfile {
  final Weights weights;                 // 合成後、正規化（總和 1.0）的權重
  final Set<String> goalIds;
  final String source;                   // 個人化推導（依你的勾選）＋暫用值・待營養師顧問核定
  final DateTime derivedAt;
  final String baseWeightsVersion;
  final String goalProfilesVersion;
  static PersonalWeightProfile compose({
    required Weights base, required UserGoals goals,
    required GoalProfiles profiles, required DateTime now,
  });
}

abstract class LocalStore {
  Future<UserGoals> readGoals();
  Future<void> writeGoals(UserGoals g);
  Future<PersonalWeightProfile?> readPersonalWeights();
  Future<void> writePersonalWeights(PersonalWeightProfile p);
  Future<Set<String>> readFavourites();
  Future<void> writeFavourites(Set<String> ids);
  Future<List<String>> readRecentlyViewed();
  Future<void> writeRecentlyViewed(List<String> ids);
  Future<void> clearAll();               // 只刪本機
}
class PrefsLocalStore implements LocalStore { PrefsLocalStore(this.prefs); }   // shared_preferences
```

### 13.3 權重合成規則（逐字）

```
compose(base, goals, profiles):
  1. w = base.weights（clone）
  2. 對每個已選 goalId（依 profiles.goals 的 key 存在與否）：w[dim] += delta（找不到 goal 或 delta 缺該維度則略過）
  3. 正規化：各非 null 權重除以總和，總和為 1.0（gi 若為 null 則不計入總和）
  4. source = "個人化推導（依你的勾選：${goalIds.join('、')}）＋暫用值・待營養師顧問核定"
     version = "${base.version}+${profiles.version}"
     goalProfilesVersion = profiles.version；baseWeightsVersion = base.version；derivedAt = now
```

### 13.4 排序與 PHFAI 的個人化規則（逐字）

- **燈號**：仍用五維度加權，但餵入的是 `compose()` 產生的 `PersonalWeightProfile.weights`；GI 仍恆缺 → 以可用維度重新正規化並標 `degraded=true`（既有行為不變）。
- **排序**：`S(u,m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C`；`F`（偏好符合度）＝既有偏好符合度與**目標偏好分數**取較高者；目標偏好分數由該 goal 的 `preference.kind` 對餐點數值做同向正規化（值越符合方向則分數越高）。`H/P/D/C` 的權重同樣取自個人權重（此時 `w_h` 對應 `H`…需在文件中說明：排序權重沿用 canonical 的 `sorting.w`，只有**燈號五維度權重**會被個人化，避免兩套權重來源；燈號與排序的差異要在文件寫明）。
- **PHFAI**：`A(u,x)`＝該生活圈內**通過硬限制**且**個人化分數 ≥ 該生活圈分數中位數**的餐點；`M(x)`＝已收錄餐點數（不變）；覆蓋率與五項缺口照舊；資料不足回字串不輸出 0/100。
- **過敏**仍是唯一硬排除（任何目標、任何權重都不能抵銷）。

### 13.5 儲存（V1 最小版）

- 使用 `shared_preferences`（新增相依），key 命名：`nutriaccess.goals`、`nutriaccess.personal_weights`、`nutriaccess.favourites`、`nutriaccess.recently_viewed`。
- **必須在 `app/README.md` 明寫**：「MVP 文件指定資料庫用 Drift（SQLite）；本階段 V1 最小版以 shared_preferences 暫代，資料格式已設計成可直接換成 Drift 而不動 UI」。
- 啟動時載入；缺檔 → 空目標集合（＝canonical 權重）；寫入即時；「清除我的資料」清空全部本機 key。

### 13.6 措辭規範（grep 必查）

- 必含字樣：「暫用值・尚未經營養師顧問核定」「你的資料只存在這支手機」「依你的勾選推導」。
- 禁出現字樣：任何「已核定／已簽署／已上傳／已同步／療效／保證瘦／建議就醫」之類宣稱；不得出現 `g／mg` 的個人化輸入欄位（研究層的門檻不得出現在 App 介面）。
