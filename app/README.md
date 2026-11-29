# NutriAccess AI — Flutter App（V1）

離線營養紅綠燈 App：讓糖尿病患者在台大周邊 176 間餐廳快速找到「適合／留意／少吃」的選擇。

- 本 App 是 **V1 初審示範版**：資料包內建、**離線可用**、裝置端評分、**不連 server、不需帳號**。
- 評分規則與權重與 Python 引擎**同一份設定檔、同一套規則**，並有自動一致性檢查（見 §7）。
- 畫面依 `ui design.md` 與 `docs/MVP-範圍與UI設計.md` 實作。

> ⚠️ **誠實聲明**：權重與門檻是**暫用值・待營養師顧問核定**（目前沒有營養師／醫師顧問在案，
> 專家適切性評估列為初審後待補）；菜色是**依店家名稱與型別推論**的代表性餐點，**不是店家實際菜單**；
> GI 沒有任何合法來源，恆為未知。App 內每個數字都標示來源與可信度。

---

## 1. 環境需求

| 需求 | 版本（本機實測） |
| --- | --- |
| Flutter | stable 3.50.1（Dart 3.14.0） |
| Android SDK（產 APK 用） | platform-tools 37.0.3、platforms;android-36、build-tools;36.0.0 |
| JDK | OpenJDK 25（`/usr/lib/jvm/java-25-openjdk-amd64`） |

```bash
export PATH=$HOME/tools/flutter/bin:$PATH
export ANDROID_HOME=$HOME/tools/android-sdk
```

> JDK 必須是**完整 JDK（含 `javac`）**。只有 JRE 時 Gradle 會報
> `Toolchain installation ... does not provide the required capabilities: [JAVA_COMPILER]`。

## 2. 產生資料（離線資料包）

App 內的資料全部由資料管線產生，**不入版控**（`data/` 與 `app/assets/data/` 都在 `.gitignore`）。

```bash
# 0) 先取得引擎線與資料管線（本分支已包含 src/ 與 scripts/）
python scripts/fetch_sources.py        # NTUFOOD（176 筆）＋ 食藥署 TFDA 營養資料
python scripts/build_processed.py      # data/processed/*.csv
python scripts/export_app_data.py      # data/export/*.json（含 manifest sha256）
python scripts/build_flutter_assets.py # 複製成 App assets，並產生 meal_ingredients.json
```

`scripts/build_flutter_assets.py` 會：

1. 把 `data/export/*.json` 複製到 `app/assets/data/`；
2. 把 `config/scoring_weights.yaml` **逐字複製**到 `app/assets/config/`（並比對 sha256）；
2b. 把 `config/goal_profiles.yaml` **逐字複製**到 `app/assets/config/`（目標→權重映射的唯一來源，
   同樣比對 sha256）；
3. 產生 `app/assets/data/meal_ingredients.json`（每道菜的成分克數）——匯出格式只 publish
   四類成分總重，但 Dart 端要算糖負荷代理值與油量懲罰需要成分明細；成分克數取自
   `scripts/build_processed.py::MEAL_RECIPES`（與 Python 引擎同一個來源）；
4. 產生 `app/assets/data/assets_manifest.json`（每個檔案的 sha256）。

## 3. 建置與執行

```bash
cd app
flutter pub get

# 靜態檢查（本分支：0 error、0 warning）
flutter analyze

# 單元測試（37 個：設定載入、四捨五入、燈號、資料包、GI 未知、硬限制、地理距離…
#            ＋ 目標層：flow mapping 解析、目標設定、權重推導、裝置端儲存、個人化）
flutter test

# Web 版（本機可預覽，電腦／手機瀏覽器都能開）
flutter build web --release        # 產出 app/build/web/

# Android debug APK
flutter build apk --debug          # 產出 app/build/app/outputs/flutter-apk/app-debug.apk
```

### Android APK 的現況（誠實說明）

- Android SDK 已安裝，`flutter build apk --debug` **可以產出可安裝的 debug APK**。
- 本次已產出：

  | 項目 | 值 |
  | --- | --- |
  | 產物 | `app/build/app/outputs/flutter-apk/app-debug.apk` |
  | 大小 | 162,828,966 bytes（約 155 MiB；debug 版含所有 ABI 與符號） |
  | sha256 | `2bb053d968f5da693c88e179ae214176bd74fdbfa464e61842ebaecc98aa39a6` |
  | package | `com.nutriaccess.nutriaccess` |
  | minSdk / targetSdk | 24 / 36（compileSdk 36） |
  | 權限 | 僅 `android.permission.INTERNET`（地圖圖磚）；**無相機、無定位、無其他權限** |
  | versionName / versionCode | 1.0.0 / 1 |

  ```bash
  # 重現與檢查
  cd app && flutter build apk --debug
  ls -la build/app/outputs/flutter-apk/app-debug.apk
  sha256sum build/app/outputs/flutter-apk/app-debug.apk
  $ANDROID_HOME/cmdline-tools/latest/bin/apkanalyzer manifest print \
      build/app/outputs/flutter-apk/app-debug.apk
  ```

  需要較小的安裝包時可改用 `flutter build apk --debug --split-per-abi`（會依 ABI 拆成多個 APK）。
- 本次只產出 **debug 簽章**版本：**release 簽章需要 keystore，本專案未提供 keystore**，
  因此**沒有** release／上傳用的簽章版本，也**沒有**上架或發布。
- 簽章金鑰（`*.jks` / `*.keystore` / `key.properties`）**不得進版控**（根目錄與 `app/.gitignore`
  已排除）。目前**尚未設定 CI／持續建置**，APK 由開發機本機建置。
- APK 產物在 `app/build/` 下，已被 `.gitignore` 排除，**不進版控**。

```bash
# 檢查 APK 的套件名稱與 SDK 版本
$ANDROID_HOME/cmdline-tools/latest/bin/apkanalyzer manifest print \
    app/build/app/outputs/flutter-apk/app-debug.apk
```

## 4. 五個畫面（對照 `ui design.md` 與 `docs/MVP-範圍與UI設計.md`）

| 檔案 | 畫面 | `ui design.md` | MVP 文件 |
| --- | --- | --- | --- |
| `app/screenshots/01_map_home.png` | 地圖首頁 | 「地圖首頁」 | 畫面 1 |
| `app/screenshots/02_restaurant_list.png` | 餐廳列表 | 「餐廳列表」 | 畫面 2 |
| `app/screenshots/03_restaurant_detail.png` | 餐廳詳情 | 「餐廳詳情」 | 畫面 3 |
| `app/screenshots/04_side_drawer.png` | 側邊欄 | 「側邊欄」 | 畫面 4 |
| `app/screenshots/05_filter_dropdown.png` | 篩選下拉 | 「篩選下拉選單」 | 畫面 5 |
| `app/screenshots/05b_filter_traffic_lights.png` | 篩選下拉（捲動到燈號） | 同上 | 畫面 5 |
| `app/screenshots/06_dish_detail.png` | 菜色詳情（五維度條狀） | 「點一道菜展開」 | 畫面 3 |
| `app/screenshots/07_my_goals.png` | 我的目標（八個目標多選） | 側邊欄 → 我的 | 個人化層 |
| `app/screenshots/08_my_goals_less_salt.png` | 勾選「少鹽」後的權重與來源 | 同上 | 個人化層 |
| `app/screenshots/09_map_with_goals.png` | 勾選目標後重開 App 的地圖首頁 | 地圖首頁 | 畫面 1 |
| `app/screenshots/10_detail_with_goals.png` | 餐廳詳情（標註個人權重來源） | 餐廳詳情 | 畫面 3 |
| `app/screenshots/11_my_goals_after_restart.png` | 重開 App 後「少鹽」仍在 | 側邊欄 → 我的 | 個人化層 |

實作重點：

- **地圖首頁**：`flutter_map` + OpenStreetMap 圖磚；節點顏色＝該店整體燈號；點節點彈底部卡片
  （店名、距離、價位、種類、燈號、最推薦菜）；搜尋列右側的篩選鈕**展開下拉**（不是底部滑出）；
  左上漢堡鈕拉開側邊欄。
- **定位**：V1 **沒有申請定位權限**、也讀不到裝置位置（離線、零權限）；定位鈕會開啟
  「定位與起點」面板讓使用者**手動選起點**（8 個生活圈起點，座標由引擎線匯出），
  不會卡住任何流程。
- **餐廳列表**：排序切換「距離（預設）／分數」；每列＝燈號圓點＋**文字**、店名、種類＋價位、距離、
  最推薦菜色。
- **餐廳詳情**：整體燈號＋一句話（「這家有 N 道適合（綠燈）」）、菜色依分數排序、點菜色展開
  **五維度條狀**（GI 顯示「資料不足」且**不畫長度**）。
- **側邊欄**：功能／我的／說明三區；「我的」區第一項是**「我的目標」**（取代原本的「我的條件」：
  個人化改成勾生活化目標，App 介面**不出現任何 g／mg 的個人化輸入欄位**）；另有
  「資料涵蓋（PHFAI）」頁。
- **篩選下拉**：距離滑桿（500 m／1 km／2 km／5 km）、價位 1–5 級、種類 25 種多選、燈號三態多選；
  篩選**即時**反映在地圖與列表（篩選是硬條件，與排序分數無關）。

## 5. 個人化層：目標 → 權重（使用者層）

App 的個人化**不再**是填臨床數值上限，而是勾**生活化目標**（少油／少鹽／少糖／清淡／
想減肥（控制熱量）／想減體脂／高纖維／想穩定血糖），由目標**推導出這個人專屬的評分權重**。

| 項目 | 內容 |
| --- | --- |
| 目標→權重映射 | `config/goal_profiles.yaml`（`goal-profiles-v1`）——唯一來源，App 讀 assets 內**逐字相同**的副本 |
| 型別 | `GoalPreference`／`GoalProfile`／`GoalProfiles`／`UserGoals`／`PersonalWeightProfile`／`LocalStore`＋`PrefsLocalStore`（`app/lib/domain/goals/`） |
| 推導 | `PersonalWeightProfile.compose()`：clone → 加各目標的 delta → 正規化（總和 1.0）→ 組出 source／version／derivedAt／baseWeightsVersion／goalProfilesVersion |
| 燈號 | 五維度加權**餵入個人權重**；GI 仍恆缺 → 以可用維度重新正規化並標 `degraded=true`（既有行為不變） |
| 排序 | `F`（偏好符合度）＝既有偏好符合度與**目標偏好分數取較高者**；目標偏好分數由 `preference.kind`（油量／鈉／熱量／脂肪密度）對餐點數值**同向正規化**（用**排名**而非線性 min–max，因為營養值分布極度偏斜） |
| PHFAI | `A(u,x)`＝通過硬限制**且個人化分數 ≥ 該生活圈分數中位數**的餐點；`M(x)`＝已收錄餐點數（不變）；覆蓋率與五項缺口照舊；資料不足回字串、不輸出 0／100 |
| 硬排除 | **過敏仍是唯一硬排除**，任何目標、任何權重都不能抵銷 |
| 分工的說明 | **只有燈號的五維度權重會被個人化**；排序權重（`sorting.w`）沿用 canonical，避免兩套權重來源 |
| 立即重算 | 勾選變動 → **立即**重算燈號、排序、PHFAI（沿用既有的即時重算機制） |
| 措辭 | 來源顯示「依你的勾選推導（…）＋ 暫用值・尚未經營養師顧問核定」 |

### 儲存方式（本機）

- **MVP 文件指定資料庫用 Drift（SQLite）；本階段 V1 最小版以 `shared_preferences` 暫代**，
  資料格式已設計成可直接換成 Drift 而不動 UI（`LocalStore` 抽象就是那個接縫）。
- 四個 key：`nutriaccess.goals`、`nutriaccess.personal_weights`、`nutriaccess.favourites`、
  `nutriaccess.recently_viewed`。
- 行為：啟動時載入 → 缺檔則用預設（**空目標集合 ＝ canonical 權重**）→ 任何改動**即時寫入** →
  關掉 App 重開仍在 → 「清除我的資料」只刪這四個 key（沒有伺服器，所以沒有雲端資料要刪）。
- 收藏與「最近看過」也落地了（V1 原本只有畫面、沒有存）。
- **你的資料只存在這支手機。不需帳號、不上傳、不連後端。**

## 6. 資料流與目錄

```
data/export/*.json ──build_flutter_assets.py──► app/assets/data/*.json  ┐
config/scoring_weights.yaml ──────────────────► app/assets/config/…     ├─► app/assets（不進版控）
scripts/build_processed.py::MEAL_RECIPES ─────► app/assets/data/meal_ingredients.json ┘

app/lib/domain/   純 Dart 領域層（無 Flutter import，可單元測試、可從命令列執行）
  models/         Restaurant / Meal / NutritionReference / Dimension…
  scoring/        weights.dart、scoring_config.dart、light_level.dart、meal_scorer.dart、restaurant_scorer.dart
  nutrition/      nutrition_lookup.dart、nutrition_source.dart（含 V2 視覺來源佔位）
  filter/         filter_state.dart（距離四階／價位／種類／燈號）
  geo/            geo_index.dart（haversine、範圍查詢）
  clinical/       clinical.dart（過敏／醣類上限／鈉上限，硬限制不可被分數抵銷）
  recommendation/ recommendation_engine.dart（S = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C）
  research/       phfai_calculator.dart（PHFAI + 五項取得缺口）
  goals/          goal_profiles.dart（目標→權重映射）、user_goals.dart、personal_weights.dart、
                 local_store.dart（LocalStore／PrefsLocalStore）、goal_preference_scorer.dart
  util/           yaml_mini.dart（YAML 子集解析）、rounding.dart（Python 相容四捨五入）
app/lib/ui/       Flutter 介面層（畫面、widget、主題）
app/tool/         score_dump.dart（Dart 分數匯出，支援 --goal）、verify_against_engine.py（parity）、
                 goal_profiles.py（Python 端讀同一份 goal_profiles 並推導個人權重）、take_screenshots.py
```

**權重不在程式碼裡**：`lib/domain/scoring/` 只從 `assets/config/scoring_weights.yaml` 載入；
缺檔或缺欄位會直接報錯（`UnresolvedScoringConfig`），**不會**退回任何預設數值。
每個畫面都顯示 `weights_version` 與 `weights_source`，並標示「權重為暫定值・未校準」。

## 7. 與 Python 引擎的一致性驗證

```bash
python app/tool/verify_against_engine.py     # 產出 reports/dart_engine_parity.md
```

- Dart 端：`dart run tool/score_dump.dart`（讀 App 內建的 assets，純 Dart 領域層）。
- Python 端：`nutriaccess.scoring.score_meal` / `score_restaurant` / `nutriaccess.accessibility.phfai`。
- 比較範圍：93 道菜色模板的燈號與加權分數、176 間餐廳的整體分數、8 個起點的 PHFAI
  （分子／分母／指數／五項缺口）。
- **目前差異筆數：0**（詳見 `reports/dart_engine_parity.md`）。
- 工具**同時**跑第二輪：勾選「少鹽」後，Python 端讀**同一份** `config/goal_profiles.yaml`
  （`app/tool/goal_profiles.py`，研究層 `src/nutriaccess/` **未修改**）並用同樣的四步推導個人權重，
  兩端在**同樣的目標下仍是差異 0**；報告 §6 附上分子≠分母的對照表。
- 唯一的差異是**顯示標籤**：引擎把糖負荷代理值標為 `model-derived`，App 依
  `docs/architecture/02_app_contracts.md` §12 規則 VS4（V1 沒有任何 `model-derived` 實例）
  標為 `TFDA` ＋ `Estimated`；數值完全相同。

App 另有**執行期自我檢查**：啟動時把裝置端算出的分數與資料包內引擎匯出的分數逐一比對，
不一致時畫面會出現紅色警告（目前 0 處不一致）。這是為了讓「web 版與手機版算錯」這種問題
在手上就被發現。

## 8. 截圖（手機視窗 390×844）

```bash
cd app && flutter build web --release && cd ..
python app/tool/take_screenshots.py          # 需要 Python 的 playwright 套件
```

腳本會啟動本機靜態伺服器、用 390×844 的手機視窗開啟 App、走過五個畫面，
把截圖寫到 `app/screenshots/`（圖磚需要網路；其餘畫面離線也能跑）。

## 9. 已知限制（V1，如實列出）

1. **資料是型別推論，不是實際菜單**：93 道菜色模板由店家名稱與型別推得（每餐份量與營養為
   食藥署每 100g 值 × 推定量份量）。其餘 151 間餐廳只有該型別的模板（`templateScope=genre_only`），
   介面上有標示。
2. **GI 恆為未知**：沒有任何合法可引用的 GI 來源，所以每一個燈號都是**降級評分**
   （缺 GI 維度 → 其餘維度重新正規化）。菜色詳情的 GI 欄位不畫長度，避免被誤讀為 0 分。
3. **權重與門檻未經核定**：`scoring-v1-provisional-2026-11-29`，「暫用值・待營養師顧問核定」。
   目前**沒有**營養師／醫師顧問在案，專家適切性評估**初審後待補**。
4. **暫用門檻下不會出現「少吃」**：93 道菜色最低 49.1、最高 95.1，全部落在「適合／留意」，
   這是門檻尚未校準的結果；我們不自行調參。餐廳整體分數落在 56.1～92.9。
5. **沒有裝置定位**：V1 不申請定位權限，改用手動選起點（8 個生活圈代表點，座標由餐廳座標
   按區域取重心推導，**不是官方地標**、精度只到生活圈層級）。
6. **地圖圖磚需要網路**：資料本身離線可用，但 OSM 圖磚是唯一的網路請求；離線時節點仍顯示在
   空白底圖上（沒有離線圖磚快取）。
7. **「碳水估計範圍」的定義**：範圍取自**設定檔分段表**中該估計值所在的區間（例如 87.8 g 落在
   80–100 g 區間），**不是**統計信賴區間——設定檔裡沒有信賴水準的參數，我們不編造一個。
8. **每餐醣類／鈉上限皆為「待確認」**：V1 沒有讓使用者輸入醫療限制的介面，因此硬限制不會
   剔除任何菜色；「待確認」會如實顯示，不會假設 45 g 之类的數值。
9. **PHFAI 的分子等於分母**：因為上述限制尚未設定，|A(u,x)| = |M(x)|，PHFAI = 100。
   Time Gap 顯示「資料不足」（上游沒有營業時間），Information Gap 顯示 100%（V1 每道菜都是降級評分）。
10. **Drift／SQLite 尚未落地**：MVP 文件指定資料庫用 Drift（SQLite）。本階段實作為
    **內建 JSON 資料包 + 記憶體索引**（離線可用、可在 web 預覽版執行）；Drift 落地與
    `sqlite3` 原生相依是下一步（見 §10）。
11. **只做了 Android 與 web 預覽**：Windows 版未建置（本機沒有 Windows 工具鏈）；
    iOS 依 MVP 文件不在 V1。
12. **只有 debug APK**：沒有 release 簽章（沒有 keystore）、沒有上架、沒有 CI。
13. **目標→權重的對應尚未核定**：`goal-profiles-v1` 的 `source` 寫著「暫用值・待營養師顧問核定」。
    目前**沒有**營養師／醫師顧問在案，「少油該加多少權重」是我們的暫用值，**未經專業核定**。
14. **個人化只到「推估」層級**：菜色是**型別推論非實際菜單**、份量是**假設值**，所以
    「少油」的油量判定只能靠**烹調方式與成分規則**推估（精度有限）；「少鹽」的鈉是 TFDA 每 100 g
    乘上推定量份量的推估值，不是店家的實際含鈉量。
15. **GI 沒有資料來源**：「想穩定血糖」只能用**碳水**近似（畫面上有寫），而且**每一個**燈號都是
    降級評分。
16. **排序偏好不在燈號五維度內**：鈉／熱量／脂肪密度的偏好**只影響排序**，不改燈號；
    只有五維度權重會被個人化，排序權重沿用 canonical。
17. **換手機不會保留**：權重與目標都存在本機，**沒有帳號也沒有雲端同步**（這是刻意的取捨）。
18. **儲存用 `shared_preferences` 暫代 Drift**：MVP 文件指定資料庫用 Drift（SQLite）；
    本階段 V1 最小版以 shared_preferences 暫代，資料格式已設計成可直接換成 Drift 而不動 UI。
19. **個人化不改變硬排除**：過敏仍是唯一硬排除；目標層**不引入**任何 g／mg 門檻，
    App 介面也**沒有**任何 g／mg 的個人化輸入欄位。

## 10. 下一步（尚未做）

- 把 `app/lib/data/` 的資料存取換成 Drift（SQLite）＋原生 `sqlite3`，離線快取與增量更新。
- 裝置定位（取得權限後）與「回到我的位置」。
- 依專案規範補齊 release keystore 流程與 CI（持續建置產出 APK／IPA）。
- Windows 桌面版（同一份 Dart code）。

## 11. 相關文件

- `ui design.md`（畫面草稿）、`docs/MVP-範圍與UI設計.md`（產品範圍）
- `docs/architecture/02_app_contracts.md`（Dart 介面契約）、`docs/architecture/03_scoring_and_phfai_rules.md`（評分規則）
- `docs/app_data_schema.md`（資料包欄位）、`config/scoring_weights.yaml`（唯一權重來源）
- `reports/dart_engine_parity.md`（Dart／Python 一致性報告）
- `app/demo_notes.md`（30–60 秒操作示範腳本與初審問答）
