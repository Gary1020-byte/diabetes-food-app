# 05 — 里程碑與風險

> 目標日：**11/30 初審送件**、**2027/02/06 決賽簡報繳交**、**2027/02/13 現場 demo**。
> 基準日：2026-11-29（本文件撰寫日；repo 最後 commit `5d73981`，2026-11-29）。
> 事實基準：`flutter` 3.50.1 與 `dart` 3.14.0 **可用**；`python3` 3.14.4 可用；
> `pytest` **可用**（`python3 -m pytest -q` → 47 passed）；
> Android SDK **已安裝**（platform-tools 37.0.3／platforms;android-36／build-tools;36.0.0）。

---

## 1. 現況盤點（2026-11-29）

| 項目 | 狀態 | 證據 |
|---|---|---|
| 產品／UI 文件 | ✅ 有 | `docs/MVP-範圍與UI設計.md`、`ui design.md` |
| 架構文件（本次交付） | ✅ 有 | `docs/architecture/00–06` |
| 資料管線 | ✅ 有（另一條線交付） | commit `af1282f`：`fetch_sources.py`、`build_processed.py`、3 支 CSV、`docs/data_provenance.md`、契約測試 |
| 餐廳種子資料 | ✅ 有 | `data/ntufood-restaurants.json`（176 筆，已取得作者同意） |
| **Flutter / Dart SDK** | ✅ 可用（Flutter 3.50.1 / Dart 3.14.0） | PM 回報 |
| **Android SDK** | ✅ 已安裝（platform-tools 37.0.3／android-36／build-tools 36.0.0） | PM 回報；**文件不得寫「已上架」「已發布」「已有 release 簽章」「可下載 App」**；只可寫「已產出 debug APK（未上架未發布）」 |
| **App 程式碼** | ✅ 有（`app/` 79 檔：Flutter V1 離線 App） | 五畫面＋菜色詳情、Dart 版評分引擎、離線資料包管線、7 張手機截圖 |
| **研究層程式碼** | ✅ 有（`src/nutriaccess/` 11 檔 ＋ `tests/` 2 檔） | 離線評分引擎、排序、PHFAI、資料管線；`pytest -q` 47 passed |
| **pytest** | ✅ 可用 | `python3 -m pytest -q` → 47 passed |
| 可跑起來的東西 | ✅ 有 | Web 示範版（FastAPI＋Leaflet，port 8010）、Flutter debug APK；Dart／Python 評分差異 0 筆 |

**結論：研究層與 Flutter App（V1 離線）皆已可執行並實測通過；仍待補者為 release 簽章、對外發布與專家適切性評估（見 §4、§5）。**

> **App 可執行性的定位（不可含糊）**
> Flutter / Dart SDK 與 Android SDK 均已就緒，**已產出 Android debug APK**
> （僅本機建置、**無 release 簽章、未上架未發布**）。
> 文件不得出現「已上架」「已發布」「已有 release 簽章」「可下載 App」等字樣；
> 可寫「已產出 debug APK（未上架未發布）」。
> 桌面（Windows）版**尚未建置**，release 簽章與對外發布列為**決賽階段規劃**。

> **研究倫理的定位（不可含糊）**
> 本專案**沒有 IRB／倫理審查管道**，只跑**模擬病歷**（合成情境）。
> 產出中不得出現「招募患者」「使用者研究已啟動」「已取得倫理審查」「受試者已納入」等字樣；
> 提到受試者或情境時，必須寫明是**模擬情境**。

> **權重的定位（不可含糊）**
> **沒有營養師／醫師顧問**可用。權重設定檔 `config/scoring_weights.yaml` 的 `source`
> 一律寫「**暫用值・待營養師顧問核定**」，且 `weights_source` 對外輸出必須顯示這個字樣。
> 所有文件、demo 腳本與報告都必須寫明：**權重是暫用值，未經臨床或專業人員核定**；
> 初審若被問到，照實回答。

> **團隊的寫法**
> 文件**不得編造人名、科系、年級**；提到團隊只寫角色分工
> （Clinical & Project Lead／AI & Data Engineer／Software & Database Engineer／
> Nutrition & Public Health Researcher／Business & UX Lead），或直接略過。

> **起點座標的單一來源＝引擎線**
> 起點（生活圈代表點）座標由引擎線 `src/nutriaccess/accessibility.py` 的 `START_POINTS` 產生，
> 經 `scripts/export_app_data.py` 匯出打包；**App 端不手寫任何座標**。
> 推導方式：由 NTUFOOD 176 筆餐廳座標**按區域取重心推導（先去重）**，
> **非官方地標座標**，精度只到「生活圈」層級（見 `02` §7.1）。

---

## 2. 里程碑

### 2.1 初審前（至 2026-11-30 23:59）

| # | 里程碑 | 交付物 | 負責線 | 狀態 |
|---|---|---|---|---|
| M0.1 | 架構文件定稿 | `docs/architecture/00–06`（本批） | 架構 | ✅ 本次交付 |
| M0.2 | 資料管線可重跑 | `scripts/*.py` + `data/processed/*.csv` + 契約測試通過 | 資料 | ✅ commit `af1282f` |
| M0.3 | 研究層最小可執行（替代交付核心） | `src/nutriaccess/`（評分／PHFAI／排序；11 檔）＋ `scripts/run_evaluation.py` → `reports/sample_results.md`（200 組案例） | 研究 | ✅ 已完成（引擎與研究層已驗收；47 項測試通過） |
| M0.4 | 合成患者 fixtures | 25 組合成病歷（`scripts/build_patients.py` → `data/processed/simulated_patients.csv`；欄位見 `01` §3.2；全部 `is_synthetic=1`；固定表格、每次重建 sha256 相同） | 研究 | ✅ 已完成 |
| M0.5 | 畫面稿 | Flutter App 五畫面＋菜色詳情已交卷（`app/` 79 檔）；Web 示範線已完成（`web/` 31 檔） | 設計 | ✅ 已完成 |
| M0.6 | 截圖／錄影 | 截圖已產：App 手機截圖 390×844 共 7 張（`app/screenshots/`）、Web 示範 5 張（`web/screenshots/`）；終端執行錄影已產（研究層 asciinema ＋ Web demo 與 App 操作視訊；App 錄影為與 APK 同一份 Dart 程式碼的 web build 瀏覽器錄影，非 APK 實機錄影；存於本機 `~/orca/projects/nutriaccess-recordings/`，未入版控）。另已於 Android 模擬器實測（API 35、x86_64、headless；本機無 KVM 為 TCG 軟體模擬，開機約 221 秒）：debug APK（x86_64 版 78,961,516 bytes）安裝成功（`adb install` → Success）並完整渲染地圖首頁，實機畫面截圖存於 `~/orca/projects/nutriaccess-recordings/04_flutter_app_device/`（未入版控）；因軟體模擬過慢（冷啟動 2–3.5 分鐘、互動觸發 ANR），未錄成 APK 裝置操作影片，App 操作示範仍以 web build 錄影為準 | 設計 | ✅ 已完成（截圖 12 張 ＋ 錄影 3 支） |
| M0.7 | 送件 | 初審文件（企劃書為主體）+ 替代交付包（`deliverable/`） | PM | ⏳ 進行中（11/30 23:59 截止） |

### 2.2 初審 → 決賽（2026-12-01 → 2027-02-13）

| # | 里程碑 | 交付物 | 依賴 | 目標日 |
|---|---|---|---|---|
| M1 | **安裝 Flutter SDK**（Linux） | `flutter --version` 可用；`flutter doctor` 綠；**✅ 已完成**（Flutter 3.50.1／Dart 3.14.0 可用；Android SDK 亦已安裝） | 需要磁碟 ≥ 10 GB + 網路（首次下載 SDK／engine artifacts） | 2026-12-05 |
| M2 | App skeleton | `app/pubspec.yaml`、`windows/`（桌面優先）、Drift schema 落地；**Android 端已可產 debug APK**（未上架未發布）；release 簽章與上架待補（見 R1） | M1 | 2026-12-12 |
| M3 | 資料包產出 | `scripts/export_app_data.py` → `scripts/build_flutter_assets.py` → `app/assets/data/*`（含 `assets_manifest.json` 的 sha256） | 資料管線 + `04` §2 | 2026-12-15 |
| M4 | 離線資料包載入（**V1 未落地 Drift／SQLite**） | 改用 App 內建 JSON 離線資料包（`app/assets/data/*.json`，由 `scripts/build_flutter_assets.py` 產生、不入版控）；Drift schema 落地列為後續可選項 | M2 + M3 | 2026-12-18 |
| M5 | 五維度評分 + 燈號 | `MealScorer` / `LightLevel` / `RestaurantScorer`，含 GI 降級與「資料不足」路徑 | M4 + `02`/`03` | 2026-12-26 |
| M6 | 地圖首頁 | `flutter_map` + OSM 圖磚 + 餐廳節點（顏色＝整體燈號）+ 底部卡片 | M5 | 2027-01-02 |
| M7 | 餐廳列表 + 篩選 | 排序切換（距離／分數）、距離 500/1000/2000/5000、價位 1–5、種類多選、燈號多選 | M5 | 2027-01-09 |
| M8 | 餐廳詳情 | 五維度條狀圖（含「GI 資料不足」呈現）、估計範圍、說明文字 | M5 | 2027-01-16 |
| M9 | 側邊欄 | 我的條件（糖尿病）、收藏、最近看過、紅綠燈說明 | M5 | 2027-01-20 |
| M10 | 排序 S(u,m) + 硬限制 | 排序前硬限制過濾、`excludedReasons` 可稽核 | M5 | 2027-01-23 |
| M11 | 研究層完整 | Baseline A / Proposed 比較 + 指標 + 敏感度分析 + 圖表 | M0.3 | 2027-01-30 |
| M12 | 專家回饋 | 1–3 位營養師／醫師的適切性評估與權重核定（**後續規劃**；目前沒有顧問可用，初審前不列為必辦） | 需聯繫 | 2027-02-06 |
| M13 | **權重與門檻核定** | 在**同一個** `config/scoring_weights.yaml` 內更新（`weights{}`、`light_thresholds`、`dimension_bands`、`sorting`、`clinical`、`phfai`、`coverage`）並升 `version`／更新 `updated_at`；核定後 `source` 改為正式來源說明 | M12 | 2027-02-06 |
| M14 | Demo 錄影 | 完整走一條路：開 App → 附近餐廳 → 進詳情 → 看紅綠燈 → 改篩選 → 排序與顏色跟著變（**英文摘要與影片由隊友負責，本線不產出宣傳物**） | M6–M10 | 2027-02-08 |
| M15 | 決賽簡報 | 2027-02-06 繳交 | M11–M14 | 2027-02-06 |
| M16 | **現場 demo** | 2027-02-13 | M15 | 2027-02-13 |

> **關鍵路徑**：M1（Flutter SDK）→ M2 → M4 → M5 → M6–M10 → M14 → M16。
> M1 若延後 1 週，demo 幾乎不可能完成；**M1 是整個計畫的單點故障**（見 R1）。

---

## 3. 風險登錄

> 欄位：風險／影響／機率／緩解／負責線。**R1、R2、R6、R8 為高優先。**

### R1（High）release 簽章與對外發布未完成；目前僅有本機建置的 debug APK

| 項目 | 內容 |
|---|---|
| **事實** | Flutter 3.50.1／Dart 3.14.0 **可用**；**Android SDK 已安裝**（platform-tools 37.0.3／platforms;android-36／build-tools 36.0.0）；**已產出 Android debug APK**（162,828,966 bytes，package `com.nutriaccess.nutriaccess`、minSdk 24／targetSdk 36，App 自身未宣告權限、僅由 Flutter debug manifest 帶入 INTERNET）；`app/` 79 檔（`git ls-files app/` 計 80，含 scaffold 遺留之 `.gitkeep`）、`src/nutriaccess/` 11 檔、`tests/` 2 檔；`flutter analyze` 無問題、`flutter test` 13 passed、`python3 -m pytest -q` 47 passed、Dart／Python 評分差異 0 筆。**仍缺**：release keystore（未提供 → 無 release 簽章）、上架與發布、Windows 桌面建置 |
| **影響** | 初審**沒有可安裝的行動端 App**；M2 之後的里程碑全部排到決賽階段；M14 的 demo 錄影只能是畫面稿／研究層操作 |
| **機率** | 確定（已發生） |
| **緩解** | ① 行動端目前僅有本機建置的 debug APK，**初審不主張已發布或可下載**；② 決賽前的可執行路徑優先做 **Windows 桌面**（省掉 Android SDK／emulator／簽章的變數）；③ 初審若需示範，以 Web 示範版（FastAPI＋Leaflet）＋Flutter debug APK 當場展示，**不對外提供下載**；④ release keystore 已列為待補項（見本節事實段），補齊後即可產 release 簽章包 |
| **禁止** | 文件不得寫「已上架」「已發布」「已有 release 簽章」「可下載 App」；對外一律說「已產出 debug APK，未上架未發布；正式發布為決賽階段規劃」 |

### R2（High）App 已可執行，但僅限本機建置、未簽章未發布

| 項目 | 內容 |
|---|---|
| **事實** | 初審前已交卷 Flutter V1 離線 App（`app/` 79 檔、Android debug APK 162,828,966 bytes、7 張手機截圖）與 Web 示範線（FastAPI＋Leaflet，port 8010，四頁實測全通）；研究層 `src/nutriaccess/` 可執行（47 項測試通過、200 組案例評估）。**但**：僅 debug、無 release keystore（未提供）、未上架未發布、Windows 桌面未建置、離線資料包需 `scripts/export_app_data.py` → `scripts/build_flutter_assets.py` 產生（不入版控） |
| **替代交付（明確方案）** | **可執行研究層 ＋ 離線 Flutter App（debug APK，當場展示不提供下載）＋ Web 示範線 ＋ 資料與截圖**，具體四件：<br>① **可執行研究層**：`python3 -m pytest -q`（47 passed）＋ `python3 scripts/run_evaluation.py --cases 200 --out reports/`，產出 `reports/sample_results.md` 與 `reports/evaluation.json`；命令可現場執行、輸出可重現 = 「可執行」<br>② **離線 Flutter App**：Android debug APK（僅本機建置、未上架未發布）＋ `app/` 五畫面與菜色詳情（`flutter analyze` 無問題、`flutter test` 13 passed）；**當場展示、不提供下載**<br>③ **Web 示範線**：`.venv/bin/python -m uvicorn web.app:app --port 8010`（venv 安裝見 `web/README.md`），四頁（地圖首頁／餐廳列表／餐廳詳情／PHFAI）實測全通，`web/tools/smoke_check.py` 契約檢核通過<br>④ **資料與截圖**：`scripts/fetch_sources.py` → `scripts/build_processed.py` 可重建 `data/processed/*.csv`（176 餐廳／93 菜色模板／25 組合成病歷）＋ 授權與來源說明（`docs/data_provenance.md`）＋ App 截圖 7 張（`app/screenshots/`）與 Web 截圖 5 張（`web/screenshots/`） |
| **敘事定位** | 明說「初審為 TRL 3 概念驗證：**研究層與 App 皆已可執行並實測通過**；對外不主張已發布或可下載，正式發布列為決賽階段規劃」 |
| **緩解** | ① 行動端僅有本機建置的 debug APK，**初審不主張已發布或可下載**；② 現場示範用 Web 示範線＋debug APK，**不對外提供下載**；③ release keystore 與 CI 列為待補（見 R1） |
| **禁止** | 不得宣稱「App 已完成並可下載」；不得用生成式圖假冒實機截圖（截圖為實際 App 產物）；不得宣稱已簽章或已上架 |

### R3（High）上游完全沒有菜單與照片 → 餐點只是型別推論

| 項目 | 內容 |
|---|---|
| **事實** | NTUFOOD 176 筆只有名稱、區域、型別、價位級距、座標、用餐標記；**沒有菜單、照片、餐點、金額、營業時間**。93 筆餐點全部 `confidence=Estimated`，`provenance_note` 固定聲明「非店家實際菜單」 |
| **影響** | 推薦結果的營養適切性是「該型別的典型餐點」的適切性，不是「這家店的菜」的適切性；使用者若誤讀會造成傷害 |
| **緩解** | ① 三層誠實標示（`04` §4.1）；② 每個餐點、每個餐廳詳情都帶 `provenance_note`；③ App 內「說明 → 關於」頁說明資料來源與授權；④ 評審時主動揭露這是本專案的**核心限制**並提出解法（店家訪談、官方菜單授權） |
| **禁止** | 不得描述為店家實際菜單；不得以 Estimated 資料做「這家店的營養標示」式斷言 |

### R4（High）GI 完全沒有資料來源

| 項目 | 內容 |
|---|---|
| **事實** | 食藥署該資料集不含 GI；不得抓外部資料、不得付費 API → GI 恆 Unknown |
| **影響** | 五維度模型實際只有四維可用；所有燈號都是降級評分 |
| **緩解** | 降級規則（`03` §2.2）：權重重新正規化、`degraded` 標記、UI 顯示「GI 資料不足」。**「店內 >50% 降級 → 整體上限為留意」（G-5）在 V1 不採用**（理由見 `03` §2「G-5 為何 V1 不採用」），避免 176 間店全部只能黃燈 |
| **禁止** | 不得由醣類／纖維反推 GI；不得引用未核實的第三方 GI 表；不得畫出 GI 數值條 |

### R5（High）沒有價格金額、沒有營業時間

| 項目 | 內容 |
|---|---|
| **事實** | `price` 是 1–5 級距；上游無營業時間欄位 |
| **影響** | P 只能用級距序位代理；**Time Gap 不可計算**；餐廳無法回答「現在有開嗎」 |
| **緩解** | ① P 的換算表明確標示為「預設假設，非金額」（`03` §3.2）；② Time Gap 回報「資料不足」+ 覆蓋率 `time: 0.0`；③ UI 不顯示營業時間欄位；④ 研究層敏感度分析如實說明「時段變體在 V1 無資訊量」 |
| **禁止** | 不得顯示任何 TWD 金額；不得推估營業時間 |

### R6（High）營養師權重與燈號門檻未核定（來源未定案）

| 項目 | 內容 |
|---|---|
| **事實** | **沒有營養師／醫師顧問可用**。`config/scoring_weights.yaml` 的 `source` 固定寫「暫用值・待營養師顧問核定」，`weights_source` 對外輸出必須顯示同一字樣；燈號門檻、維度分段表、烹調規則、排序換算、硬限制與 PHFAI 參數**全都在這同一個檔案** |
| **影響** | 評分結果**未經臨床或專業人員核定**；競賽問答會被追問「權重誰定的」——必須照實回答 |
| **緩解** | ① 全部可調數值只存在於設定檔，程式碼不寫死 → 日後換來源不需改程式碼；② App「紅綠燈說明」頁標示「權重為暫用值，待營養師顧問核定」；③ 所有文件／demo 腳本／報告都寫明「暫用值、未經臨床或專業人員核定」；④ 敏感性分析（權重 ±20%）量化「若權重不同會怎樣」，比假裝權重已定更誠實；⑤ 營養師顧問取得列為**後續規劃**，不列為初審前必須完成的里程碑 |
| **緩解（研究層）** | 敏感度分析：權重 ±20% 擾動下的燈號變動率與排序變動率 |

### R7（Medium）初審時間極短（1–2 天）

| 項目 | 內容 |
|---|---|
| **緩解** | 嚴格優先序：M0.3/M0.4（研究層）> M0.5/M0.6（畫面稿＋錄影）> M0.1 打磨。文件已在本批交付，不需再排 |
| **注意** | 不得為追求完整 App 而兩邊都做一半；**二選一**（替代交付 or 半成品 App），半成品 App 在評審中比誠實的替代交付更糟 |

### R8（Medium）NTUFOOD 授權：不可再散布 vs App 要把資料打包進 binary

| 項目 | 內容 |
|---|---|
| **事實** | 上游 repo 無 LICENSE；作者 Po-Chun Wu 已回信同意「專案用途、標註來源、不再散布」。本專案的 App **必然**把 176 筆餐廳名稱與座標打包進可散布的 binary |
| **影響** | 把資料放進 demo binary 送給評審，在字面上接近「再散布」。這是**授權邊界**問題，不是技術問題，但處理不當會造成法律與信任風險 |
| **緩解（建議照做）** | ① 在送外部署 binary 前，**先回信向作者確認**「將資料打包於 demo App 內供評審試用」是否在其同意範圍；② 在 App「說明 → 關於」頁標註來源與授權狀態；③ 若無法取得確認，demo 版改用**去識別化子集**（去除店名、只留座標與型別）或僅限評審現場的離線環境使用 |
| **禁止** | 不得把 `data/processed/*.csv` 當成開放資料再散布（`/data/` 已 gitignore，維持此狀態）；不得移除來源標註 |

### R9（Medium）資料管線與 App 契約漂移

| 項目 | 內容 |
|---|---|
| **事實** | 資料管線在另一條分支交付（`af1282f`），欄位可能再改；本架構文件定義的欄位對映需與之對齊 |
| **緩解** | ① bundle builder 開頭做**欄位斷言**（缺欄立即失敗，不默默填 0）；② `manifest.schemaVersion` ↔ Drift `schemaVersion` 對齊；③ `config/scoring_weights.yaml` 為評分規則的單一真相來源，Dart 與 Python 共用 |
| **待修項** | `04` §5 的 P1–P5（P1 影響正確性最高） |

### R10（Low–Medium）地圖圖磚需要網路

| 項目 | 內容 |
|---|---|
| **事實** | `flutter_map` + OpenStreetMap 圖磚一般需線上取得；V1 不連後端指的是**不連自家後端**，圖磚屬外部資源 |
| **影響** | 現場 demo 無網路時地圖空白 |
| **緩解** | ① 事先在 demo 機器做圖磚快取（tile prefetch / 離線圖磚套件）；② 準備無地圖時的降級呈現（列表模式仍可完整操作）；③ demo 前一週做一次「飛航模式」演練 |
| **禁止** | 不使用 Google Maps 圖磚 |

### R12（High）權重與門檻尚未經專業人員核定（V1 唯一來源＝營養師／醫師顧問）

| 項目 | 內容 |
|---|---|
| **事實** | **V1 的權重來源只有一條：營養師／醫師顧問核定**（`docs/MVP-範圍與UI設計.md` 的既定方向：「權重初始值：等營養師顧問」）。**目前沒有顧問可用**，因此權重與門檻都是「**暫用值・待營養師顧問核定**」；**專家適切性評估列為初審後待補** |
| **影響** | 評分在可預見的將來都是暫用值；評分輸出必須自帶 `weights_source`＝「暫用值・待營養師顧問核定」；初審若被問到權重，必須照實回答（附錄 A 已有答法） |
| **已採取的緩解** | ① **全部可調常數只存在於 `config/scoring_weights.yaml`（單一檔）**，Dart 與 Python 共用；程式碼不寫死 → 日後換正式來源不需改程式碼；② 待填表已列出全部待填項（`03` §8.2）；③ `weights_source` 對外輸出固定顯示該字樣；④ 敏感度分析量化「若權重／門檻不同會怎樣」 |
| **待補工作（初審後待補，非初審前必辦）** | 邀請／取得**營養師／醫師顧問**核定權重與門檻，並取得適切性評估；核定後更新設定檔（`weights`、`light_thresholds`、`dimension_bands` 等）並升 `version`，再重跑研究報告 |
| **風險** | 評分未經專業核定這件事本身是**可預期且可說明**的狀態；真正的風險是文件或 demo 把它講成「已核定」——由強制標示與問答稿防範 |

### R13（High）暫用門檻尚未校準 → 燈號不會出現紅燈（**不是**已驗證的分布）

| 項目 | 內容 |
|---|---|
| **事實（引擎線 `reports/sample_results.md` §2「燈號分布與門檻校準說明」）** | 全部 **93 道菜色模板**在暫用門檻（`suitable_at` 70.0、`caution_at` 45.0）下的燈號分布為：**適合 48（52%）／留意 45（48%）／少吃 0（0%）／資料不足 0**；綜合分數 **最小 49.1、中位 70.0、最大 95.1**（分布區間：40–49 有 1、50–59 有 10、60–69 有 34、70–79 有 18、80–89 有 24、90–99 有 6）。推薦清單層面同理：適合 1159／留意 229／**少吃 0** |
| **性質** | 這是「**暫用權重＋暫用門檻尚未校準**」的結果，**不是**「已驗證的燈號分布」，也不是資料錯誤：資料中確實存在高醣（>100 g）、高鈉（>9000 mg）的菜色，但它們目前是被**臨床硬限制**（醣類上限、鈉上限）排除，而不是被燈號判成「少吃」——硬限制先篩、不可被分數抵銷，邏輯一致 |
| **敏感度（僅說明，未套用）** | 若要讓三色大致各占三分之一，門檻需下移到 `caution_at ≈ 63.5`、`suitable_at ≈ 78.4` 附近；但門檻必須由**營養師／醫師顧問**依臨床分布核定，**本專案不自行調整**，也不為了讓 demo 好看而調參。設定檔門檻值與權重版本**未因此改動**（`version` 仍 `scoring-v1-provisional-2026-11-29`） |
| **影響** | 初審 demo 與研究報告會出現「**沒有紅燈**」的現象；必須主動說明原因（門檻未校準），不得讓評審誤以為是評分失效或資料造假 |
| **緩解** | ① 報告與 demo 腳本照實引用上述數字並標明「暫用門檻未校準」；② 不自行調門檻；③ 待顧問核定門檻後重跑研究報告（升 `version` 後結果才可比較）；④ 燈號分布數字一律標為「暫用權重／暫用門檻下的觀察值」 |
| **禁止** | 不得把上述分布寫成「已驗證的燈號分布」「評分已校準」；不得為了讓三色平均而自行調整 `config/scoring_weights.yaml` 的門檻 |

### R11（Low）其他上游資料雜訊

| 項目 | 內容 |
|---|---|
| **事實** | 「翊芳庭生活館」上游重複兩筆（同一點）；座標為原值（網站自註位置不一定準確）；4 筆缺價位 |
| **緩解** | 保留原樣（不擅自刪改來源資料），但 UI 上同點餐廳可合併顯示；缺價位者顯示「無價位資料」 |

---

## 4. 風險優先順序與行動

| 順位 | 立即行動（11/29–11/30） | 之後 |
|---|---|---|
| 1 | **啟動 Flutter SDK 安裝**（背景執行，不阻塞其他工作）——**✅ 已完成**（Flutter 3.50.1／Dart 3.14.0 可用，Android SDK 已安裝） | M1 完測 |
| 2 | **M0.3/M0.4 研究層最小可執行**（替代交付的核心）——**✅ 已完成**（研究層 `src/nutriaccess/`，47 項測試通過） | M11 完整化 |
| 3 | M0.5/M0.6 畫面稿 + 錄影——**✅ 已完成**（畫面稿、截圖與錄影皆已產） | M12/M13 權重核定 |
| 4 | R8：寫信問作者關於 demo binary 的授權範圍 | 取得回覆後決定是否完整打包 |
| 5 | M0.2 資料管線跑一次（需網路 + `uv run --with pytest`）——**✅ 已完成**（資料管線可重跑且已跑過） | 修正 P1–P5 |
| 6 | （無——V1 不做視覺模型與其資料來源評估；見 §5 V2 規劃） | 邀請／取得營養師顧問核定（**初審後待補**，R12 / `03` §8.2） |

（11/29–11/30 的立即行動皆已完成；送件前剩餘待決項見 PM 回報。）

---

## 5. V2 規劃／roadmap（**不屬 V1 範圍**）

> 定位說明：以下項目屬於 **V2 roadmap**，**不是 V1 的缺憾，也不是已排入初審的工作**；
> V1 不做、不承諾、也不在初審 demo 中出現。

| # | 項目 | V1 狀態 | V2 需要先做的事 |
|---|---|---|---|
| V2-1 | **營養師／醫師顧問核定權重與門檻** | 權重為「暫用值・待營養師顧問核定」（`weights_source`）；目前沒有顧問可用，**專家適切性評估列為初審後待補** | 邀請顧問、取得適切性評估 → 更新設定檔 → 升 `version` → 重跑研究報告 |
| V2-2 | **視覺模型（照片辨識／餐點影像解析）** | **V1 不含拍照辨識、不做視覺模型、不處理或存放照片**；只保留營養來源擴充點（`NutritionSource` 介面 + 拋 `NotImplementedError` 的佔位，見 `02` §12） | 取得可合法使用的素材與授權確認、定義與五維度的映射與評估方法、專家審閱 → 再以 `source=model-derived` 與 `modelRef` 回填 |
| V2-3 | **視覺模型訓練／權重來源的評估** | **不在 V1 範圍**；V1 不評估、不引用其資料 | 授權與出處確認、類別語意與本專案維度的映射評估 |
| V2-4 | 其他病別個人化（腎臟病／高血壓／高血脂／痛風／心血管） | 不在 V1（V1 只有糖尿病） | 臨床條件定義與權重分化設計 |
| V2-5 | 帳號／雲端同步／後端 | 不在 V1（全離線） | 個資與授權評估後另行決策 |

> **文件紀律**：V1 的任何文件、程式碼、資料包與報告都**不得**出現視覺模型相關的資料集或權重檔名稱，
> 也不得宣稱任何維度、燈號或權重「來自視覺模型」。

---

## 6. 初審替代交付包（目錄結構建議）

```
deliverable/
├── README.md                       一頁說明：這是什麼、怎麼跑、限制是什麼
├── docs/                           企劃書與架構契約
│   ├── NutriAccessAI_企劃書_合併版.md
│   ├── architecture/00–06          架構契約七份文件
│   └── data_provenance.md          來源、授權、欄位字典
├── app/
│   ├── screenshots/                App 手機截圖 390×844 共 7 張（實際 App 產物）
│   └── README.md                   `app/` 的執行說明與命令
├── web/
│   ├── screenshots/                Web 示範截圖 5 張
│   └── README.md                   `web/` 的執行說明與命令
└── reports/
    ├── evaluation.json             200 組案例評估結果（機器可讀）
    ├── sample_results.md           200 組案例摘要表（給評審快速看）
    └── dart_engine_parity.md       Python vs Dart 引擎一致性（differences: 0）
```

**`deliverable/README.md` 必須開頭就寫清楚三件事**：
① **App 已交卷**（V1 離線，Android debug APK 僅本機建置、未上架未發布），**對外不提供下載**；
② 資料限制（餐點為型別推論、無 GI、無金額、無營業時間）；
③ 復現方式（3 條命令）。

---

## 7. 驗收命令（給評審與團隊自查）

```bash
# 1) 資料管線可重跑（需網路）
python3 scripts/fetch_sources.py
python3 scripts/build_processed.py          # 一鍵重建 restaurants／nutrition_reference／meals／simulated_patients

# 2) 研究層測試（離線、無網路）
python3 -m pytest -q                        # 47 passed

# 3) 評估（200 組案例）
python3 scripts/run_evaluation.py --cases 200 --out reports/

# 4) App 端（需 Flutter／Android SDK）
cd app && flutter analyze && flutter test    # 無問題；13 passed

# 5) 產生 App 離線資料包（不入版控）
python3 scripts/export_app_data.py && python3 scripts/build_flutter_assets.py

# 6) 引擎一致性（Python vs Dart）
python3 app/tool/verify_against_engine.py    # differences: 0

# 7) Web 示範線（見 web/README.md；FastAPI／uvicorn 需先裝進 venv）
python3 -m venv .venv
.venv/bin/pip install -r web/requirements.txt
.venv/bin/python -m uvicorn web.app:app --port 8010
```

---

## 8. 附錄 A：初審現場問答準備（照實回答）

> 原則：**權重是暫用值、未經臨床或專業人員核定**；資料是型別推論、不是店家實際菜單；
> 沒有 IRB 管道、只跑模擬病歷；App 僅有本機建置的 **debug APK**（未上架未發布、無 release 簽章）。
> 被問到就照實說，不要用模糊語句帶過。

| 問題 | 建議答法（照實） |
|---|---|
| **你們的權重與目標是誰定的？** | **暫用值，待營養師顧問核定；目前沒有營養師／醫師顧問可用，招募與專家評估列為後續規劃。** 權重集中在 `config/scoring_weights.yaml`，之後換正式來源只要改檔、不用改程式。 |
| 這個紅綠燈是臨床驗證過的嗎？ | 沒有。五維度加權的**權重與門檻都是暫用值，未經臨床或專業人員核定**；GI 因為沒有資料來源一律標「資料不足」，評分以可評估維度計算。 |
| 餐點是這家店真的在賣的嗎？ | 不是。NTUFOOD 的公開資料只有店名、區域、型別、價位級距、座標，**沒有菜單、照片、餐點、金額、營業時間**；餐點是依「店名 + 型別」推論的代表性餐點，App 內每道菜都標「推估／Estimated」。 |
| 你們有做過使用者研究嗎？ | 沒有 IRB 管道，**只跑模擬病歷**（合成情境），不做患者招募、不做受試者納入。 |
| App 可以下載嗎？ | App 已有可執行的 V1 離線版本（Android **debug APK**，僅本機建置、**未上架未發布、無 release 簽章**）與 Web 示範版；初審示範以可重現的研究層與現場展示呈現，**不對外提供下載**。 |
| 為什麼沒有紅燈／少吃？ | 在**暫用門檻**下，93 道菜目前沒有落到「少吃」區間（最低分 49.1，仍高於 `caution_at` 45.0；適合 48／留意 45）。這是**暫用權重＋暫用門檻尚未校準**的結果，不是評分失效；高醣、高鈉的菜色是被**臨床硬限制**（醣類／鈉上限）先篩掉。門檻要由營養師／醫師顧問核定，**我們不自行調參**。 |
| PHFAI 的分母是什麼？ | 是該生活圈內**已收錄**的餐點數，不是全體餐點數；同時會輸出分子、資料覆蓋率與五項取得缺口，資料不足時回報「資料不足」而不是 0 或 100。 |

---

## 9. 附錄 B：Web 線對齊要求（交接用）

> Web 線由另一條工作流負責；以下兩段**逐字**採用，避免兩邊說法不一致。

### 8.1 給 Web 線 README 的聲明（必須放在顯眼處）

> **聲明位置：`web/README.md`（由 Web 線負責撰寫與維護）。**
> 專案**根目錄 `README.md` 是受保護檔案**（企劃書改寫線與其他線都會動），
> 架構線**不修改根 README**，也不在此處複製其內容。

> **示範版使用型別推論資料與暫用權重，非臨床核定結果。**

（延伸說明可加：餐點為依店家名稱與型別推論的代表性餐點，非店家實際菜單；
權重與燈號門檻為暫用值，未經臨床或專業人員核定；GI 因無資料來源標示為資料不足。）

> ⚠️ 專案根目錄 `README.md` 屬**受保護檔案**（架構線不得修改），因此上述聲明請放在
> **Web 線自己的 README：`web/README.md`**（Web 線負責）。

### 8.2 給 `web/demo_script.md` 的新增題目

在「初審現場可能被問的 5 題」之後**追加第 6 題**（原 5 題保留不動）：

> **你們的權重與目標是誰定的？**
>
> 建議答法：**暫用值，待營養師顧問核定；招募與專家評估列為後續規劃。**
> （權重集中於 `config/scoring_weights.yaml`，之後換正式來源只需改設定檔、不需改程式碼。）

### 8.3 兩邊都必須避免的說法

| ❌ 不可說 | ✅ 改說 |
|---|---|
| 「已上架／已發布／已有 release 簽章／可下載 App」 | 「已產出 Android debug APK（僅本機建置、未上架未發布）；正式發布為決賽階段規劃」 |
| 「權重由營養師核定」 | 「權重是暫用值，未經臨床或專業人員核定」 |
| 「我們招募了患者／已通過倫理審查」 | 「只跑模擬病歷，沒有 IRB 管道」 |
| 「這個分數是 AI 算出來的」 | 「五維度加權，權重與門檻是暫用值；GI 資料不足」 |
| （任何團隊人名、科系、年級） | 角色分工，或略過 |
