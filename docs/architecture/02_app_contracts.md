# 02 — 裝置端本地介面契約（App Contracts）

> **這份文件取代 REST API 契約。** V1 沒有後端、沒有 HTTP、沒有 JSON-RPC。
> App 內所有跨層互動都是 **Dart 類別的方法呼叫**，簽名在此定死，Flutter worker 可直接照做。
> 評分規則與門檻的**規範來源**是 `03_scoring_and_phfai_rules.md`；本文件把可實作的介面列出。
> 研究層用 Python 實作同一套規則（`research/`），**共用同一份設定檔**。
>
> ⚠️ **2026-11-29 修訂（與引擎 v3 對齊）**
> 1. **權重設定檔**：`config/scoring_weights.yaml`，欄位 `version` / `source` / `updated_at` /
>    `weights{carbs, sugar, fiber, gi, cooking_method}` —— 檔名與欄位與引擎 v3 **完全一致**。
>    Dart 端 `Weights` 類別由本檔載入；App 內建同一份檔案作為 seed；
>    輸出帶 `weights_version` / `weights_source`。檔內不得放任何**未標註來源與版本**的權重數字。
> 2. **營養欄位列舉**（兩邊必須一致）：
>    `source` ∈ {`TFDA`, `USDA`, `type-inferred`, `model-derived`}；
>    `confidence` ∈ {`Measured`, `Estimated`, `Unknown`}。
>    型別推論一律 `type-inferred` ＋ `Estimated`；近似對應標 `Estimated`；GI 一律 `Unknown`。
>    App 端 UI 必須顯示這個標記（語意照 `ui design.md`：「數字是範圍，僅供參考」）。
> 3. **視覺模型只留擴充點、不實作（V2 規劃）**：契約保留可插拔的 `NutritionSource` 介面與一個拋
>    `NotImplementedError` 的視覺來源佔位；**V1 不含視覺模型與影像資料、
>    不得處理或存放照片**（擴充點保留給 V2，見 `02` §12 與 `05` 的 V2 規劃段落）。

---

## 0. 契約總覽

| 類別 | 檔案（建議） | 一句話 |
|---|---|---|
| `Weights` | `lib/domain/scoring/weights.dart` | 由 `config/scoring_weights.yaml` 載入的五維度權重 + 來源狀態 |
| `ScoringConfig` | `lib/domain/scoring/scoring_config.dart` | 單一設定檔 `config/scoring_weights.yaml` 的完整內容（門檻、分段表、烹調規則、排序、硬限制、PHFAI、覆蓋層級） |
| `MealScorer` | `lib/domain/scoring/meal_scorer.dart` | 一道菜 → 五維度分數 + 燈號 + 說明文字 |
| `LightLevel` | `lib/domain/scoring/light_level.dart` | 分數 → 適合／留意／少吃（必附文字） |
| `RestaurantScorer` | `lib/domain/scoring/restaurant_scorer.dart` | 店內菜色 → 整體分數與燈號（**待確認**） |
| `FilterState` | `lib/domain/filter/filter_state.dart` | 距離／價位／種類多選／燈號多選 |
| `GeoIndex` + 起點集合 | `lib/domain/geo/geo_index.dart` | 距離計算、範圍查詢；起點座標由引擎線 `START_POINTS` 匯入，App 不手寫 |
| `NutritionLookup` | `lib/domain/nutrition/nutrition_lookup.dart` | 每 100g 參照、份量縮放、缺值處理 |
| `NutritionSource`（擴充點） | `lib/domain/nutrition/nutrition_source.dart` | 可插拔營養來源；視覺來源為未實作佔位 |
| `PhfaiCalculator` | `lib/research/phfai_calculator.dart`（**不在 App 執行路徑**） | PHFAI(u,x) 與五項取得缺口 |
| `GoalPreference` / `GoalProfile` / `GoalProfiles` | `lib/domain/goals/goal_profiles.dart` | 由 `config/goal_profiles.yaml` 載入的「目標 → 權重增量 ＋ 排序偏好」 |
| `UserGoals` | `lib/domain/goals/user_goals.dart` | 使用者勾選的目標 id 集合（可切換、可儲存） |
| `PersonalWeightProfile` | `lib/domain/scoring/personal_weight_profile.dart` | canonical 權重 ＋ 目標 delta 合成、正規化後的個人權重 |
| `LocalStore` / `PrefsLocalStore` | `lib/data/local_store.dart` / `lib/data/prefs_local_store.dart` | 本機儲存抽象與 `shared_preferences` 實作（V1 最小版） |

---

## 1. 基本值型別

```dart
// lib/data/models/models.dart

/// 燈號三態。顏色之外一律附文字（labelZh）。
enum LightLevel { suitable, caution, eatLess, unknown, unresolved }

/// 資料充足度：資料不足不是錯誤，要能被表達。
enum DataSufficiency { sufficient, partial, insufficient }

/// 營養域的可信度（與引擎 v3 一致）。
/// measured ≡ 企劃書 §4.2 的 Verified（直接取自來源實測值）。
enum Confidence { measured, estimated, unknown }

/// 營養域的來源（與引擎 v3 一致）。
/// V1 只會用到 tfda 與 typeInferred；usda 保留給未來；modelDerived 為視覺模型，V1 不實作。
enum NutritionSourceType { tfda, usda, typeInferred, modelDerived }

/// 單一維度的來源與可信度（**五維度每一個都要有**）。
class DimensionProvenance {
  final Dimension dimension;
  final NutritionSourceType? source;   // GI 為 null（無來源）
  final Confidence confidence;
  final String note;                   // 使用者看得懂的說明
  final String? modelRef;              // 模型推導時的模型/版本/權重檔；V1 恆 null

  const DimensionProvenance({
    required this.dimension, required this.source,
    required this.confidence, required this.note, this.modelRef,
  });

  /// UI 標記（顯示於菜色詳情與「紅綠燈說明」頁）
  String get badgeZh => switch ((source, confidence)) {
        (null, Confidence.unknown) => '資料不足',
        (_, Confidence.unknown) => '資料不足',
        (_, Confidence.estimated) => '推估值',
        (_, Confidence.measured) => '來源實測值',
      };
}

enum Dimension { carbs, sugar, fiber, gi, cookingMethod }

class LatLng {
  final double lat;   // 度, WGS84
  final double lng;   // 度, WGS84
  const LatLng(this.lat, this.lng);
}

class Restaurant {
  final String restaurantId;      // R001..R176
  final String nameZh;
  final String area;              // 公館 / 118 巷 / ...
  final String areaCode;          // Gongguan / Heping118 / ...
  final String genre;             // Bento / Chinese / Japanese / Noodles / ...
  final String genreZh;
  final int? priceTier;           // 1..5；null = 上游無價位（不是 0）
  final bool onePerson, dating, gathering, fastServe, slowEat;
  final LatLng position;
  final String? googleMapsUrl;    // 僅供使用者主動開啟導航
  final String templateScope;     // 'restaurant' | 'genre_only'
  final String source, sourceUrl, fetchedAt, provenanceNote;
  final Confidence confidence;
  final DataSufficiency dataSufficiency;
}

/// 菜色模板（型別推論，非店家實際菜單）。
class Meal {
  final String mealId;            // M001..M093
  final String? restaurantId;     // null = 型別通用餐點
  final String? restaurantNameZh;
  final String genre, genreZh;
  final String mealNameZh;
  final double stapleG, proteinG, vegG, sauceG;      // g
  final double estKcal;                                // kcal
  final double estCarbsG, estProteinG, estFatG, estFiberG;  // g
  final double estSodiumMg;                            // mg
  final int? priceTier;                                // 1..5 / null
  final bool containsDryWeight;                        // 含乾重成分 → UI 必須標示
  final String templateScope;
  final String coverageTier;        // 'core' | 'genre'（取自設定檔 coverage.core_genres）
  final String? coverageNote;       // core → coverage.core_label；genre → coverage.genre_label
  final Confidence confidence;      // V1 恆 estimated（型別推論）
  final NutritionSourceType source; // V1 恆 typeInferred
  final String nutritionBasis;      // 'fda_per100g_scaling'
  final DataSufficiency dataSufficiency;
  final String provenanceNote;
  final List<MealIngredient> ingredients;
  /// 五維度逐維度的來源與可信度（見 01 §0.4）
  final Map<Dimension, DimensionProvenance> dimensionProvenance;
}

class MealIngredient {
  final String mealId;
  final String ingredientKey;   // FK → NutritionReference.ingredientKey
  final double grams;           // g（推定量）
  final String role;            // 'staple' | 'protein' | 'veg' | 'sauce'
  final bool isAddedSugarSource; // 是否為添加糖來源成分
  final bool isDryWeight;        // 是否以乾重計
}

class NutritionValue {
  final double kcal;          // kcal
  final double carbsG;        // g
  final double proteinG;      // g
  final double fatG;          // g
  final double fiberG;        // g
  final double sodiumMg;      // mg
  const NutritionValue({
    required this.kcal, required this.carbsG, required this.proteinG,
    required this.fatG, required this.fiberG, required this.sodiumMg,
  });
  static const NutritionValue zero = NutritionValue(
      kcal: 0, carbsG: 0, proteinG: 0, fatG: 0, fiberG: 0, sodiumMg: 0);
}
```

---

## 2. `ScoringConfig` / `Weights` — 評分設定（**單一設定檔**）

### 2.1 `config/scoring_weights.yaml` — 唯一的可調參數來源

> **所有**權重、門檻、分段常數、烹調規則、換算常數、硬限制對應與 PHFAI 參數
> **都在同一個檔案**；程式碼內不得硬編碼任何一個數值。
> 本檔為**引擎 v3 的 canonical 版本**（逐字一致）；文件中的所有數值以本檔為準。

頂層欄位：

| 欄位 | 說明 |
|---|---|
| `version` | 設定版本；每個對外輸出都帶 `weights_version` |
| `source` | 設定性質標記；每個對外輸出都帶 `weights_source`（V1 = 「暫用值・待營養師顧問核定」） |
| `updated_at` | 更新日期 |
| `description` | 說明文字 |
| `weights` | 五維度權重：`carbs` / `sugar` / `fiber` / `gi` / `cooking_method` |
| `light_thresholds` | 燈號門檻：`suitable_at` / `caution_at` |
| `dimension_bands` | 維度子分數分段表：`carbs` / `sugar` / `fiber` / `gi`（`gi` 恆空） |
| `cooking_rules` | 烹調方式規則（油量懲罰、做法判定、懲罰／加成表） |
| `nutrition` | 營養推論參數（添加糖來源、油脂成分、高湯成分、乾重成分） |
| `sorting` | 排序權重與換算（`w` / `price_tier_to_p` / `distance_reference_m` / `confidence_to_c` / 偏好 / 預算→級距） |
| `clinical` | 硬限制：過敏原對應表 `allergen_map` + 說明 |
| `phfai` | `radius_m` / `min_denominator` / `min_coverage` + 說明 |
| `coverage` | `core_genres`（V1 核心四類）與 `core_label` / `genre_label` |

**規則**

| # | 規則 |
|---|---|
| W0 | **目前沒有營養師／醫師顧問可用**；`source` 固定寫「暫用值・待營養師顧問核定」，且 `weights_source` 對外輸出必須顯示這個字樣；所有文件／demo 腳本／報告都必須寫明「權重是暫用值，未經臨床或專業人員核定」 |
| W1 | 檔名與欄位**不得更動**（與引擎 v3 一致）；**只此一個設定檔**，不得另立第二份 |
| W2 | 程式碼不得硬編碼任何權重、門檻、分段常數或換算常數；全部從本檔載入 |
| W3 | 本檔不得放任何**未標註來源與版本**的數字 → `version` / `source` / `updated_at` 必填 |
| W4 | 換檔即換行為，**程式碼不需修改**；核定後升 `version` 並更新 `updated_at` |
| W5 | 某個值為 `null` = TBD → 對應維度不參與計分（**不得**以 0 代替）；門檻為 null 時 App 不顯示任何燈號 |
| W6 | App 內建**同一份檔案**作為 seed；`source` 含「暫用值／待核定」字樣時，UI 必須顯示「權重為暫定值，待營養師顧問核定」 |
| W7 | `gi` 權重保留位置但**不參與計分**（GI 恆 Unknown） |

### 2.2 `Weights` 類別

```dart
// lib/domain/scoring/weights.dart

class Weights {
  /// 五維度權重；由 config/scoring_weights.yaml 載入，**不得在程式碼內寫死**。
  final double? carbs;         // 碳水
  final double? sugar;         // 糖
  final double? fiber;         // 纖維
  final double? gi;            // 升糖指數（V1 恆無資料來源，權重保留但不被使用）
  final double? cookingMethod; // 烹調方式

  /// 設定檔的 version（輸出時帶 weights_version）。
  final String version;
  /// 設定檔的 source（輸出時帶 weights_source）。V1 = 「暫用值・待營養師顧問核定」。
  final String source;
  /// 設定檔的 updated_at。
  final DateTime updatedAt;
  /// 設定檔的 description。
  final String description;

  /// 是否為「暫定值」。由 source 字串判定（含「暫用值」或「待」字樣即為 true）。
  bool get isProvisional => source.contains('暫用值') || source.contains('待');

  const Weights({
    required this.carbs, required this.sugar, required this.fiber,
    required this.gi, required this.cookingMethod,
    required this.version, required this.source,
    required this.updatedAt, required this.description,
  });

  /// 從 YAML 文字載入（App 啟動時由 asset 讀出）。
  /// 缺欄位 → 該權重為 null（TBD），**不得**以任何預設數字補上。
  static Weights load(String yamlText);

  /// 五個權重是否都已填妥。
  bool get isResolved =>
      carbs != null && sugar != null && fiber != null &&
      gi != null && cookingMethod != null;

  /// 依可評估維度重新正規化（缺失維度不得以 0/1 代入，見 03 §2.3）。
  /// 只在 `isResolved == true` 時可用；否則拋出 `UnresolvedScoringConfig`。
  Weights renormalized(Set<Dimension> available);

  Map<String, dynamic> toJson();
}
```

### 2.3 `ScoringConfig` — 單一設定檔的其餘區段

```dart
// lib/domain/scoring/scoring_config.dart

/// 單一設定檔 `config/scoring_weights.yaml` 的完整內容。
class ScoringConfig {
  final Weights weights;
  final LightThresholds lightThresholds;
  final DimensionBands dimensionBands;
  final CookingRules cookingRules;
  final NutritionParams nutrition;
  final SortingParams sorting;
  final ClinicalConstraints clinical;
  final PhfaiParams phfai;
  final CoverageTiers coverage;

  /// 設定檔的 version / source / updated_at（與 Weights 同一份檔案）。
  String get version => weights.version;
  String get source => weights.source;

  static ScoringConfig load(String yamlText);

  /// 燈號門檻是否已解析；未解析時 App 不顯示任何燈號。
  bool get canRenderTrafficLight => weights.isResolved && lightThresholds.isResolved;
}

/// 燈號門檻（門檻值由設定檔提供；TBD 時 isResolved == false）。
class LightThresholds {
  final double? suitableAt;   // >= 此值為「適合」
  final double? cautionAt;    // >= 此值（且 < suitableAt）為「留意」；以下為「少吃」
  final bool isResolved;
}

/// 維度 → 子分數的分段常數表。
/// direction: lower_is_better（值越大分數越低）／higher_is_better（值越大分數越高）。
/// points: [[值域, 子分數], ...]，依值域遞增；段內線性內插，超出端點取端點值。
class DimensionBands {
  final BandSpec? carbs;
  final BandSpec? sugar;
  final BandSpec? fiber;
  final BandSpec? gi;          // V1 恆空（GI 無來源）
  final bool isResolved;
}

class BandSpec {
  final String direction;              // 'lower_is_better' | 'higher_is_better'
  final List<List<double>> points;      // [[值域, 子分數], ...]
  double? score(double value);          // 依 direction 與 points 內插
}

/// 烹調方式規則：規則依序比對，第一個命中的規則勝出。
class CookingRules {
  final double oilPenaltyPerG;
  final double oilPenaltyMax;
  final double oilFreeThresholdG;
  final Map<String, double> methodPenalties;   // 油炸 / 滷 / 濃湯 / 炒 / 燒烤 / 清蒸 / 涼拌 / 其他
  final Map<String, double> methodBonuses;     // 清蒸 / 涼拌 / 燒烤
  final List<CookingRule> rules;
}

class CookingRule {
  final String id, label;
  final List<String> ingredients;        // 成分訊號
  final List<String> nameKeywords;       // 菜名關鍵字
  final List<String> excludeIngredients; // 排除條件
}

/// 營養推論參數（添加糖來源、油脂成分、高湯成分、乾重成分）。
class NutritionParams {
  final List<String> addedSugarSources;
  final String addedSugarNote;
  final List<String> oilIngredients;
  final List<String> brothIngredients;
  final List<String> dryWeightIngredients;
}

/// 排序權重與換算。
class SortingParams {
  final double wH, wP, wD, wF, wC;
  final Map<int, double> priceTierToP;      // 1..5；null 級距 → 丟棄維度
  final String priceTierNote;
  final double distanceReferenceM;
  final Map<String, double?> confidenceToC; // Measured / Estimated / Unknown
  final double preferenceMatchScore, preferenceDefaultScore, dislikePenalty;
  final Map<int, int> budgetTwdToMaxPriceTier;
  final String budgetNote;
}

/// 臨床硬限制：過敏原對應表（命中即排除，不可被分數抵銷）。
class ClinicalConstraints {
  final Map<String, List<String>> allergenMap;
  final String allergenNote;
}

class PhfaiParams {
  final double radiusM;             // 生活圈半徑（固定，與 App 篩選半徑無關）
  final int minDenominator;
  final double minCoverage;
  final String radiusNote;
}

/// 資料覆蓋層級：core = V1 核心四類；genre = 分類層級估計（待確認覆蓋範圍）。
class CoverageTiers {
  final List<String> coreGenres;    // Bento / Chinese / Japanese / Noodles
  final String coreLabel;
  final String genreLabel;
  String tierOf(String genre) => coreGenres.contains(genre) ? 'core' : 'genre';
}
```

## 3. `LightLevel` — 燈號分類

```dart
// lib/domain/scoring/light_level.dart

class LightLevel {
  final LightLevelKind kind;
  final String labelZh;    // 適合 / 留意 / 少吃 / 資料不足 / 權重待核定
  final String colorToken; // 'success' | 'warning' | 'danger' | 'neutral'
  final String iconToken;  // 圖示語彙（無障礙：顏色 + 文字 + 圖示）

  /// **分數 → 燈號**（0..100；越高越適合）。門檻由 ScoringConfig 提供。
  /// 門檻未解析（TBD）時回傳 `unresolved`，**不得**回傳任何三態燈號。
  static LightLevel classify(double score, LightThresholds thresholds);

  /// 資料不足時一律走這裡，**不得**回傳 suitable/eatLess。
  static const LightLevel insufficient =
      LightLevel(LightLevelKind.unknown, '資料不足', 'neutral', 'help');

  /// 權重／門檻尚未核定 → 不顯示任何燈號。
  static const LightLevel unresolved =
      LightLevel(LightLevelKind.unresolved, '權重待核定', 'neutral', 'pending');

  static const LightLevel suitable =
      LightLevel(LightLevelKind.suitable, '適合', 'success', 'check');
  static const LightLevel caution =
      LightLevel(LightLevelKind.caution, '留意', 'warning', 'alert');
  static const LightLevel eatLess =
      LightLevel(LightLevelKind.eatLess, '少吃', 'danger', 'cross');
}

enum LightLevelKind { suitable, caution, eatLess, unknown, unresolved }
```

| 狀態 | 呈現 |
|---|---|
| 分數 ≥ `light_thresholds.suitable_at`（70.0） | 🟢 **適合** |
| `light_thresholds.caution_at`（45.0）≤ 分數 < 70.0 | 🟡 **留意** |
| 分數 < 45.0 | 🔴 **少吃** |
| 資料不足（可用維度 < 2） | ⚪ 資料不足（**不是燈號值**） |
| 權重／門檻 TBD | ⚪ 權重待核定（**不是燈號值**，且不顯示任何燈號） |

> **燈號輸出值統一三個中文字：適合 / 留意 / 少吃。** 不得另創名詞
> （例如「可食／小心／避免」），避免 UI、報告與 demo 腳本說法不一致。

> **色彩無障礙**：顏色（success / warning / danger）+ 文字（適合 / 留意 / 少吃）+ 圖示，三者並陳。
> 燈號一律是「3 態固定文字」，不是裸數字。

---

## 4. `MealScorer` — 一道菜的評分

```dart
// lib/domain/scoring/meal_scorer.dart

class MealScorer {
  final NutritionLookup nutrition;   // 注入，方便單元測試
  final Weights weights;             // 由 config/scoring_weights.yaml 載入
  final ScoringConfig config;         // 單一設定檔

  /// 主入口：菜 + 權重 → 分數結果。
  /// 若權重或門檻未解析 → compositeScore=null、light=unresolved。
  DishScore score(Meal meal, Weights w);

  /// 單一維度子分數（0..1，越高越適合）。缺失時回傳 null（**不得**回傳 0 或 1）。
  double? carbScore(Meal meal);
  double? sugarScore(Meal meal);
  double? fiberScore(Meal meal);
  double? giScore(Meal meal);          // V1 一律回傳 null（無資料來源）
  double? cookingMethodScore(Meal meal);
}

class DishScore {
  final String mealId;
  final String mealNameZh;
  final String? restaurantId;

  /// 五維度子分數（0..1）；不可評估者為 null（不可用 0 代替）。
  final double? carbs, sugar, fiber, gi, cookingMethod;

  /// 加權綜合分數（0..100）。資料不足或權重未定案時為 null。
  final double? compositeScore;

  /// 燈號（含文字）。資料不足 → unknown；權重未定案 → unresolved。
  final LightLevel light;

  /// 降級旗標：true 表示有維度因缺資料而被丟棄（V1 恆為 true，因 GI 缺失）。
  final bool degraded;
  final Set<Dimension> missingDimensions;

  /// 資料充足度。
  final DataSufficiency dataSufficiency;

  /// **逐維度的來源與可信度**（UI 的「這個數字從哪來」與標記「推估值／資料不足」）。
  final Map<Dimension, DimensionProvenance> dimensionProvenance;

  /// **權重來源標記**（寫入輸出：weights_version / weights_source）。
  final String weightsVersion;
  final String weightsSource;
  final bool weightsProvisional;

  /// 使用者看懂的說明文字（至少一句，含主要理由與不確定性）。
  final String explanation;

  /// 逐維度說明（給「五個維度條狀顯示」用）。
  final Map<Dimension, String> dimensionNotes;

  /// 估計範圍（UI 顯示「數字是範圍，僅供參考」）。
  final NutritionRange carbRange;   // lo / hi（g）
  final NutritionRange kcalRange;   // lo / hi（kcal）
}
```

### 4.1 子分數的來源與可信度（V1 現況；枚舉與引擎 v3 一致）

| 維度 | source | confidence | 備註 |
|---|---|---|---|
| 碳水 | `TFDA` | `Estimated` | 份量為型別推論的推定值 |
| 糖 | `TFDA` | `Estimated` | FDA 未取「糖」；以成分 × 每 100g 碳水做**近似對應**的代理推導 |
| 纖維 | `TFDA` | `Measured` / `Unknown` | 來源未列者 → unknown（不得以 0 代入） |
| GI | **NULL（無來源）** | `Unknown` | **永不填值**；降級處理見 `03` §2 |
| 烹調方式 | `type-inferred` | `Estimated` | 由成分明細推得，非店家揭露的實際工法 |

> **糖與烹調方式的具體計算式**（口徑固定；係數、規則與清單一律在 `config/scoring_weights.yaml`）：
> ```
> // 糖：只有 nutrition.added_sugar_sources 內成分的碳水計入「糖」
> estAddedSugarG = Σ_{k ∈ added_sugar_sources} per100gCarbs(k) × grams(k) / 100
>   // 設定檔註記：代理值為下限 —— soy_sauce / miso / braising_sauce 的碳水不計入
>   // （避免高估精緻糖），mango 為天然糖則偏高估。此註記須顯示於 UI。
>
> // 烹調方式：規則依序比對，第一個命中的規則勝出（cooking_rules.rules）
> method = 第一個命中（ingredients / name_keywords 命中，且未被 exclude_ingredients 排除）的規則.label
>        // 順序：fried → braised → broth → stir_fried → steamed → cold → grilled → default
>
> addedOilG = Σ grams(k) for k ∈ nutrition.oil_ingredients
> oilPenalty = (addedOilG <= oil_free_threshold_g) ? 0
>            : min(oil_penalty_max, oil_penalty_per_g × (addedOilG − oil_free_threshold_g))
> cookingMethodScore = clamp(
>     1.00 − oilPenalty − method_penalties[method] + method_bonuses[method], 0.0, 1.0)
> ```

### 4.2 綜合分數與降級

```
available = { carbs, sugar, fiber, cookingMethod } ∩ 可評估維度     // gi 永不在內
if (!weights.isResolved || !config.lightThresholds.isResolved):
    composite = null ; light = unresolved ; 說明「權重與門檻待核定」
else if (available.length < 2):
    composite = null ; light = insufficient ; dataSufficiency = insufficient
else:
    w'ᵢ = wᵢ / Σ_{j∈available} wⱼ                     // 重新正規化
    composite = 100 × Σ_{i∈available} w'ᵢ × sᵢ
    light = LightLevel.classify(composite, config.lightThresholds)
    degraded = (missingDimensions ≠ ∅)
    missingDimensions 恆含 gi
```

### 4.3 說明文字範例（模板；數值由分數帶入）

- 綠燈未降級：「這道菜的每餐醣類約 X–Y g，纖維與蔬菜比例較高，屬於較穩妥的選擇。」
- 黃燈：「這道菜的每餐醣類約 X–Y g，偏高；可考慮要求少飯或增加配菜。」
- 紅燈：「這道菜的每餐醣類約 X–Y g 且含添加糖，血糖負荷偏高，建議少吃。」
- **所有**說明都必須附上：「GI 資料不足，此評分以可評估維度計算。」+「份量與營養為推估值，非店家實際菜單。」
- 權重未定案時：「評分權重與門檻尚待營養師顧問核定，暫不顯示紅綠燈。」

---

## 5. `RestaurantScorer` — 店內整體分數

```dart
// lib/domain/scoring/restaurant_scorer.dart

class RestaurantScorer {
  /// 店內模板菜色分數的平均。
  /// **注意：本取法為 `docs/MVP-範圍與UI設計.md` 標記的「待確認」項目。**
  /// 替代方案（最佳菜色取法）保留於 `alternativeOverallByBestDish()`，
  /// 切換只需改呼叫端，預設仍為平均。
  RestaurantScore overall(List<DishScore> dishScores);

  /// 替代取法（待確認方案 B）：取店內最高分菜色。
  RestaurantScore alternativeOverallByBestDish(List<DishScore> dishScores);
}

class RestaurantScore {
  final String restaurantId;

  /// 平均分（0..100）；無可用菜色或權重未定案時為 null。
  final double? compositeScore;
  final LightLevel light;

  /// 整體燈號的一句話說明（例：「這家有 3 道綠燈」）。
  final String summaryText;

  final int suitableCount, cautionCount, eatLessCount, insufficientCount;
  final int dishCount;

  /// 整體是否降級（**僅記錄**：V1 不套用「>50% 降級 → 上限留意」規則，
  /// 理由見 03 §2；待營養師／醫師顧問核定後若需要，再以設定檔區塊開啟）。
  final bool degraded;

  /// 店內最推薦的一道菜（最高分且非 insufficient）。
  final DishScore? topDish;

  /// 權重來源標記（weights_version / weights_source）。
  final String weightsVersion;
  final String weightsSource;
}
```

**規則**

| # | 規則 |
|---|---|
| RS1 | 平均值只取 `dataSufficiency != insufficient` 的菜色；`insufficient` 的計入 `insufficientCount` 但不進平均 |
| RS2 | 沒有任何可用菜色 → `compositeScore = null`，`light = insufficient`，**不得**輸出 0 或 100 |
| RS3 | 整體燈號門檻與 `LightLevel.classify` 相同（門檻由 `ScoringConfig` 提供） |
| RS4 | **V1 不採用**「店內 > 50% 菜色降級 → 整體燈號上限為「留意」」（理由見 `03` §2「G-5 為何 V1 不採用」）。`degraded` 仍記錄，但不影響整體燈號；待顧問核定後若需要，再以設定檔區塊開啟 |
| RS5 | `topDish` = 可用菜色中 composite 最高者；全部 insufficient 時為 null |

---

## 6. `FilterState` — 篩選條件

```dart
// lib/domain/filter/filter_state.dart

class FilterState {
  /// 距離上限（公尺）。**固定四選一**，對應畫面 5 的滑桿。
  final DistanceRange distance;   // default: DistanceRange.m1000

  /// 價位級距多選（1..5）。**不得為空**（UI 至少選一種）。
  final Set<int> priceTiers;      // default: {1,2,3,4,5}

  /// 種類多選（type code：Bento / Chinese / Japanese / Noodles / ...）。
  /// **不得為空**。
  final Set<String> genres;       // default: 全部 25 種

  /// 燈號多選。**不得為空**。
  final Set<LightLevelKind> lightLevels;  // default: {suitable, caution, eatLess}

  const FilterState({
    required this.distance,
    required this.priceTiers,
    required this.genres,
    required this.lightLevels,
  });

  static const FilterState initial = FilterState(
    distance: DistanceRange.m1000,
    priceTiers: {1, 2, 3, 4, 5},
    genres: allGenreCodes,        // 常數：25 種
    lightLevels: {LightLevelKind.suitable, LightLevelKind.caution, LightLevelKind.eatLess},
  );

  FilterState copyWith({DistanceRange? distance, Set<int>? priceTiers,
                        Set<String>? genres, Set<LightLevelKind>? lightLevels});

  Map<String, dynamic> toJson();  // 寫入 RecommendationLogs.filterSnapshot
}

enum DistanceRange {
  m500(500), m1000(1000), m2000(2000), m5000(5000);
  const DistanceRange(this.meters);
  final int meters;
  String get labelZh => meters < 1000 ? '$meters 公尺' : '${meters ~/ 1000} 公里';
  static const DistanceRange defaultRange = DistanceRange.m1000;
}
```

**篩選規則**

| # | 規則 |
|---|---|
| F1 | 距離只有 500 / 1000 / 2000 / 5000 m 四階，預設 1000 m（畫面 5 滑桿） |
| F2 | 價位多選 1–5，預設全選；**至少選一種**（不得為空） |
| F3 | 種類多選，預設全選 25 種；**至少選一種** |
| F4 | 燈號多選（綠／黃／紅），預設全勾；**至少選一個**；篩的是**餐廳整體燈號** |
| F5 | 篩選結果即時反映在地圖與列表（同一份 `FilterState` 驅動兩個畫面） |
| F6 | `priceTiers` 對 `priceTier == null` 的 4 間店：**不因無價位而被排除**，但需在使用者勾選了部分價位時，另行標示「無價位資料」（規則待產品確認） |
| F7 | 篩選是**硬條件**，與排序分數無關；篩掉的餐廳不出現在地圖與列表 |

---

## 7. `GeoIndex` — 地理查詢

```dart
// lib/domain/geo/geo_index.dart

class GeoIndex {
  /// 建立索引（V1 為 176 筆，記憶體全量掃描即可，不需要 PostGIS/R-tree）。
  GeoIndex(List<Restaurant> restaurants, List<DishTemplate> meals);

  /// 兩點距離（公尺）。Haversine，R = 6371008.8 m（平均地球半徑）。
  double distanceMeters(LatLng a, LatLng b);

  /// 半徑內的餐廳（已過濾條件），依距離由近到遠。
  List<Restaurant> withinRadius(LatLng origin, int radiusMeters);

  /// 取距離最近的 k 間（k > 實際數量時回傳全部）。
  List<Restaurant> nearest(LatLng origin, int k);

  /// 某起點範圍內的**已收錄餐點**（PHFAI 分母 |M(x)| 的來源）。
  List<Meal> mealsWithinRadius(LatLng origin, int radiusMeters);
}
```

**距離公式（實作規定）**

```
a = sin²(Δφ/2) + cos φ₁ · cos φ₂ · sin²(Δλ/2)
d = 2R · asin(√a)     R = 6371008.8 m
```

### 7.1 `START_POINTS` — 起點集合（**座標由引擎線產出，App 端不手寫**）

> **單一來源＝引擎線。** 起點座標的**唯一**來源是引擎線
> `src/nutriaccess/accessibility.py` 的 `START_POINTS`；App 端**不得**手寫任何座標，
> 而是由 `scripts/export_app_data.py` 匯出同一份起點資料、打包進 App 資料包後讀取。

```dart
/// 起點（生活圈代表點）。**座標值不由 App 端撰寫**：
/// 由引擎線 `src/nutriaccess/accessibility.py` 的 `START_POINTS` 產生，
/// 經 `scripts/export_app_data.py` 匯出到 App 資料包後讀取。
class StartPoint {
  final String id;             // 穩定 key（RecommendationLogs.originLabel 用）
  final String name;           // 顯示名稱
  final double lat, lng;       // 度（WGS84）
  final String derivationNote; // 依據說明（顯示於「起點說明」）
}
```

**不變式（App 端在讀入時檢查）**

| # | 不變式 |
|---|---|
| G1 | 起點數量恆為 **8**（落在 5–10 區間） |
| G2 | 每點皆須有非空 `name`、合法的 `lat`／`lng`（落在臺北市範圍內）、非空 `derivationNote` |
| G3 | App 端**不得**出現任何寫死的座標常數；起點集合只能來自資料包（引擎線匯出） |
| G4 | 讀入的起點集合若與資料包內的 `start_points` 不一致（數量或 key 不符）→ 視為資料不一致，**不顯示任何起點**並記錄警告 |
| G5 | 使用者「定位」功能若啟用，以實際定位為起點，並標 `originLabel = null` |
| G6 | 起點只影響**距離**與**範圍查詢**，不影響營養評分（評分與位置無關） |

**座標的推導方式（必須寫清楚，不得省略）**

> 起點**不是**官方地標座標，也不是憑空指定的地理點，而是
> **由 NTUFOOD 已收錄的 176 筆餐廳座標，按「區域」分組後各取重心（算術平均）推導**；
> 計算前**先去重**（上游有同一店家／同一地點重複出現的情形）。
> 這樣可確保每個起點都落在**實際有收錄餐點的範圍**內，且可由
> `data/ntufood-restaurants.json` 完整重現。
>
> **精度只到「生活圈」層級**：它是該區域餐點分佈的代表點，**不是**任何一棟建築、
> 任何一間店家、任何一個官方地標的座標；不可在 UI 或報告中描述成「某地標坐標」。
> 取樣點數很少的區域，代表性尤其有限，其 `derivationNote` 必須如實標明（例如「n=1，僅代表該區有收錄點」）。

**App 端的取得方式**

```
引擎線 src/nutriaccess/accessibility.py → START_POINTS
        └─ scripts/export_app_data.py → app/assets/data/*（start_points 區段）
                └─ Drift seed 匯入 → App 讀取（不寫死座標）
```

> **待補（引擎線）**：匯出腳本需把起點集合寫進 App 資料包（建議欄位：
> `id` / `name` / `lat` / `lng` / `derivation_note`），並與 `manifest.json` 的
> 列數與校驗值一致；App 端只消費，不計算。

---

## 8. `NutritionLookup` — 營養查詢

```dart
// lib/domain/nutrition/nutrition_lookup.dart

class NutritionLookup {
  NutritionLookup(Map<String, NutritionReference> byKey,
                  Map<String, List<MealIngredient>> ingredientsByMeal,
                  {List<NutritionSource> sources = const []});

  /// 每 100g 參照值。**找不到時回傳 null**（不得回傳 0 值）。
  NutritionValue? per100g(String ingredientKey);

  /// 份量縮放：per100g × grams / 100。
  NutritionValue? scale(String ingredientKey, double grams);

  /// 一道菜的營養加總（由 meal_ingredients 展開計算）。
  /// 找不到任何成分時回傳 null。
  NutritionValue? totalForMeal(String mealId);

  /// 缺少哪些成分（供 data_sufficiency 判定與稽核）。
  List<String> missingIngredientsFor(String mealId);

  /// 估計範圍：不確定度 u 由設定檔提供（`phfai` 區段的相對不確定度）。
  NutritionRange range(NutritionValue value, Confidence confidence);

  /// 添加糖負荷代理值（g）。找不到成分 → null（不可當 0）。
  double? estAddedSugarG(String mealId);
}

class NutritionRange {
  final double lo, hi;   // lo <= 值 <= hi
  final double relativeUncertainty;
  bool get isRange => lo != hi;
}
```

**缺值規則（硬規則）**

| # | 規則 |
|---|---|
| NL1 | 查不到成分 → 回傳 `null`，**不得**回傳 0 值（0 會被當成「該成分無營養」） |
| NL2 | `totalForMeal` 若有任一成分查不到 → 回傳 `null`（整道菜的營養不可信），並列於 `missingIngredientsFor` |
| NL3 | 缺成分 → 該菜 `dataSufficiency` 降為 `partial`（缺 1 維）或 `insufficient`（缺 ≥2 維 / carbs 不可算） |
| NL4 | `estimated` 一律以範圍呈現（u 由設定檔提供），UI 不得顯示假精確數字 |
| NL5 | 乾重成分（`isDryWeight`）→ UI 標註「含乾重成分，份量以乾重計」 |

---

## 9. 排序契約 `RecommendationEngine`

```dart
// lib/domain/recommendation/recommendation_engine.dart

class RecommendationEngine {
  RecommendationEngine({
    required this.geoIndex,
    required this.mealScorer,
    required this.restaurantScorer,
    required this.nutrition,
    required this.config,     // config/scoring_weights.yaml（單一檔）
  });

  /// 完整流程：
  ///  1. 地理範圍查詢（距離硬條件）
  ///  2. 篩選條件套用（距離／價位／種類／燈號）
  ///  3. 醫療硬限制過濾（**在排序前，不可被分數抵銷**）
  ///  4. 排序 S(u,m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C
  ///  5. 回傳結果 + 排除原因 + 覆蓋率
  RecommendationResult recommend({
    required LatLng origin,
    required FilterState filter,
    required UserCondition condition,
    int limit = 20,
  });
}

class RecommendationResult {
  final List<ScoredRestaurant> restaurants;   // 已排序
  final List<ScoredRestaurant> dishes;         // 菜色層（詳情頁用）
  final int candidateCount;                    // 進入排序前
  final int excludedCount;                     // 被硬限制／資料不足排除
  final Map<String, int> excludedReasons;      // {'carb_cap':2,'insufficient':11}
  final double? coverage;                      // 資料覆蓋率（null = 資料不足）

  /// **權重來源標記**（寫入 RecommendationLogs）
  final String weightsVersion;   // ← config/scoring_weights.yaml 的 version
  final String weightsSource;    // ← config/scoring_weights.yaml 的 source
  final bool degraded;
}
```

> 排序公式、硬限制、權重與 P/D/F/C 的換算假設，全部定義在
> `03_scoring_and_phfai_rules.md` §3–§5。**App 端與研究層必須共用同一份
> `config/scoring_weights.yaml`**，不得各寫一套，
> 也不得在程式碼內寫死數值。

---

## 10. `PhfaiCalculator` — 研究層契約（Dart 版，供研究層介面一致性；正式實作在 Python）

```dart
// lib/research/phfai_calculator.dart
// **注意**：App 使用者路徑不呼叫本類別；它存在是為了讓研究層與 App 共用語意，
//           Python 端 `research/phfai.py` 為正式實作，兩者共用同一份設定檔。

class PhfaiCalculator {
  PhfaiCalculator({
    required this.geoIndex,
    required this.mealScorer,
    required this.hardConstraintEvaluator,
    required this.config,
  });

  /// PHFAI(u,x) = 100 × |A(u,x)| / |M(x)|
  ///   |M(x)| = 起點範圍內**已收錄**的餐點數（不是全體餐點數）
  ///   |A(u,x)| = 同時符合臨床硬限制與生活條件（價格／距離／時段）的餐點數
  PhfaiResult compute(Patient patient, Origin origin);
}

class PhfaiResult {
  final String patientId;
  final String originId;

  /// 'ok' | 'insufficient_data'
  final String status;

  final int numerator;      // |A(u,x)|
  final int denominator;    // |M(x)|
  final double? phfai;      // 100 * numerator / denominator；status != 'ok' 時為 null

  /// 資料覆蓋率（0..1）：可評估的餐點數 / |M(x)|
  final double? coverage;
  final Map<String, double?> coverageByDimension; // carbs/sugar/fiber/cooking/price/distance/time

  /// 五項取得缺口。value 為 null 且 computable=false 者 → 顯示「資料不足」。
  final List<AccessGap> gaps;

  /// 各條件剔除數（可稽核）：{'carb_cap':12,'price_tier':5,'distance':30,'time':null}
  final Map<String, int?> excludedByReason;

  final String weightsVersion;
  final String weightsSource;
  final Map<String, dynamic> params;
}

class AccessGap {
  final String code;    // 'price' | 'distance' | 'choice' | 'time' | 'information'
  final String labelZh; // Price Gap / Distance Gap / Choice Gap / Time Gap / Information Gap
  final double? value;
  final String unit;    // 'TWD(tier)' | 'm' | '%' | 'ratio'
  final bool computable;
  final String note;
}
```

**硬規則**

| # | 規則 |
|---|---|
| PH1 | 分母是**已收錄餐點數**（該範圍內的餐點記錄），**不是**全體餐點數、不是餐廳數 |
| PH2 | `denominator == 0` → `status='insufficient_data'`、`phfai = null`（**不得** 0 或 100） |
| PH3 | `denominator < min_denominator`（設定檔）→ 同上（樣本過少，PHFAI 會劇烈跳動） |
| PH4 | `coverage < min_coverage`（設定檔）→ 可輸出數值，但必須標記 `lowCoverage = true`，且**不得**作為主要證據 |
| PH5 | Time Gap 在 V1 **不可計算**（無營業時間資料）→ `computable=false`，顯示「資料不足」 |
| PH6 | 五項缺口必須全部輸出（可計算的給值，不可計算的明確標「資料不足」） |
| PH7 | 必須同時輸出分子、分母、覆蓋率（企劃書 §5 要求） |

---

## 11. 非功能契約

| 項目 | 要求 |
|---|---|
| 離線 | App 從啟動到可互動**不得**發出任何網路請求（地圖圖磚除外；圖磚可離線快取或接受 demo 現場需網路，須在風險文件註明） |
| 啟動時間 | 首次匯入資料 < 3 s；後續啟動 < 1 s |
| 評分效能 | 93 道菜全量評分 < 50 ms（純記憶體運算） |
| 可測試性 | `MealScorer` / `RestaurantScorer` / `GeoIndex` / `NutritionLookup` / `PhfaiCalculator` 皆為**無 I/O 的純類別**，可單元測試（不需 Drift） |
| **設定檔驅動** | **所有**可調常數（權重、門檻、分段表、烹調規則、換算、硬限制、PHFAI）**只在單一設定檔 `config/scoring_weights.yaml`**；換檔即換行為，不需改程式碼；每次評分記錄 `weights_version` / `weights_source` |
| **權重未定案** | 權重或門檻為 null（TBD）時，App 顯示「權重待核定」而非任何燈號；**不得**以預設數字運算 |
| **來源標記可見** | 菜色詳情與「紅綠燈說明」頁必須顯示營養欄位的 `source` 與 `confidence` 標記（推估值／資料不足） |
| 隱私 | V1 無帳號、無上傳、無遙測；`Feedback.consentShared` 恆 false |
| **不處理照片** | App **不申請相機權限**、不寫入或快取任何影像、不呼叫任何視覺模型 |

---

## 12. 營養來源擴充點（V1 不含視覺模型；擴充點保留給 V2）

```dart
// lib/domain/nutrition/nutrition_source.dart

/// 可插拔的營養來源。V1 只有 TFDA（每 100g 參照）與型別推論的成分明細兩個來源。
abstract class NutritionSource {
  /// 對應營養域 `source` 枚舉：'tfda' | 'usda' | 'type-inferred' | 'model-derived'
  String get id;
  String get displayNameZh;
  bool isAvailable();
  NutritionValue? per100g(String ingredientKey);
}

/// TFDA（食藥署）每 100g 參照 —— V1 的正式營養來源。
class TfdaNutritionSource implements NutritionSource {
  final Map<String, NutritionValue> byIngredientKey;
  TfdaNutritionSource(this.byIngredientKey);
  @override String get id => 'tfda';
  @override String get displayNameZh => '食藥署食品營養成分資料集';
  @override bool isAvailable() => byIngredientKey.isNotEmpty;
  @override NutritionValue? per100g(String key) => byIngredientKey[key];
}

/// 視覺／照片來源佔位 —— **V1 不實作**（V2 roadmap）。
/// V1 不含視覺模型與影像資料；營養來源擴充點保留給 V2（見 05 的 V2 規劃段落）。
class VisionNutritionSource implements NutritionSource {
  @override String get id => 'model-derived';
  @override String get displayNameZh => '照片辨識（視覺模型）';
  @override bool isAvailable() => false;

  @override
  NutritionValue? per100g(String ingredientKey) {
    throw UnimplementedError(
      'V1 不含視覺模型與影像資料；營養來源擴充點保留給 V2（見 05 的 V2 規劃段落）',
    );
  }
}
```

**擴充點規則（硬規則）**

| # | 規則 |
|---|---|
| VS1 | **視覺模型不在 V1**：`VisionNutritionSource` 只是佔位，`isAvailable() == false`，呼叫即拋 `NotImplementedError` |
| VS2 | **V1 不含視覺模型與影像資料**：模型權重檔、標註、類別定義與影像素材一律不進 repo、不進資料包 |
| VS3 | **不得處理或存放照片**：App 不申請相機權限、不寫入／快取任何影像、不呼叫任何視覺模型；V1 的營養值一律來自 TFDA 參照 + 型別推論的成分明細 |
| VS4 | `source=model-derived` 在 V1 **沒有任何實例**（擴充點保留給 V2）；一旦導入，必須同時補上 `modelRef`（模型名稱／版本／權重檔／授權）與評估紀錄 |
| VS5 | 若導入，必須保留本擴充點的介面，不得把模型邏輯寫死進 `MealScorer`／`NutritionLookup` |

> **為什麼保留擴充點**：視覺模型屬於 **V2 roadmap**（不是 V1 的缺憾，也不是已排入初審的工作），
> 需要一個穩定的插拔位置；但 V1 **只留介面與佔位**，以免在沒有素材、沒有授權、沒有評估的情況下
> 產生「模型算出來」的營養數字。

---

## 13. 使用者目標層（個人化權重）— 類別與簽名

> **權威契約**：本節的**類別名、欄位名、方法名逐字**取自
> `docs/specs/goal-based-personalization-spec.md` §13.2（設定檔與文件兩條 worker 線共用；
> 該規格檔已入版控）。
> **不得自創同義詞**（不得另立 `UserPreference`／`GoalSetting` 之類的替代命名）。
>
> 本節只定義**介面**；`app/lib` 的實作由 App 線負責，架構線不動程式碼。
> 評分與排序的**行為規則**寫在 `03_scoring_and_phfai_rules.md` §10。

### 13.1 設定檔來源

| 項目 | 值 |
|---|---|
| 目標→權重映射 | `config/goal_profiles.yaml`：`version: goal-profiles-v1`、`source: 暫用值・待營養師顧問核定`、`updated_at: 2026-11-29`、`base_weights_ref: config/scoring_weights.yaml`、8 個 goal 的 `label` / `description` / `weight_delta` / `preference` |
| App 端資產 | `assets/config/goal_profiles.yaml` —— **逐字相同**，由 `scripts/build_flutter_assets.py` 複製（禁止手貼） |
| 基礎權重 | 仍以 `config/scoring_weights.yaml` 為**唯一**可調常數來源（§2.1）。本檔只放「目標 → 權重增量」與排序偏好，**不含**門檻／分段表／排序權重／PHFAI 參數 |
| 目標 id | `less_oil` / `less_salt` / `less_sugar` / `light_taste` / `lose_weight` / `lose_fat` / `high_fiber` / `steady_glucose` |

> `preference.kind` 允許值：`oil_g` / `sodium_mg` / `kcal` / `fat_density`；
> `preference.direction` 目前只允許 `lower`。
> `weight_delta` 的鍵必須是既有五維度 key：`carbs` / `sugar` / `fiber` / `gi` / `cooking_method`。

### 13.2 Dart 類別與簽名（逐字）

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

### 13.3 儲存與邊界規則

| # | 規則 |
|---|---|
| **GP-1** | 儲存 key：`nutriaccess.goals` / `nutriaccess.personal_weights` / `nutriaccess.favourites` / `nutriaccess.recently_viewed` |
| **GP-2** | 啟動時載入；**缺檔 → 空目標集合（＝ canonical 權重）**；寫入即時；「清除我的資料」清空全部本機 key |
| **GP-3** | **你的資料只存在這支手機**：不需帳號、不上傳、不連後端、不做雲端同步 |
| **GP-4** | 目標層**不得**引入任何 g／mg 門檻；App 介面不出現 g／mg 輸入欄位（研究層的門檻不得出現在 App） |
| **GP-5** | 過敏是**唯一**硬排除；任何目標、任何權重都不得抵銷（見 `03` §10.8） |
| **GP-6** | `source` 必須帶「暫用值」與「待營養師顧問核定」類字樣（合成字串見 `03` §10.2）；不得出現任何「核定完成」或健康效果暗示的宣稱字眼（清單見規格 §13.6） |
| **GP-7** | `goalIds` 為空時，個人權重**必須逐項等於** canonical 權重（研究層 parity 基準，見 `03` §10.3） |

### 13.4 解析相依（跨線：App 線／引擎線處理）

> ⚠️ `config/goal_profiles.yaml` 的 `weight_delta` 與 `preference` 使用 **flow mapping**
> （`{cooking_method: 0.15}`、`{kind: oil_g, direction: lower}`）。
> 現有 YAML 子集解析器——App 端 `app/lib/domain/util/yaml_mini.dart`、
> Python 端 `src/nutriaccess/_yaml.py`——**只支援 inline list，不支援 flow mapping**，
> 必須擴充後才讀得到本檔。兩處都在**別條 worker 線**（`app/lib`、`src/`），
> 架構線不修改它們。
>
> **設定檔形狀以規格 §13.1 為準**，不得為了配合舊解析器而改寫成 block style；
> 解析器擴充是另一條線的工作（見 `03` §10.9 的連動清單）。

