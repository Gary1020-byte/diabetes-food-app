# Flutter App（V1）交付報告 — NutriAccess AI

**分支**：`Gary1020-byte/nutriaccess-flutter`（未 push）｜**工作樹**：乾淨（`git status --short` 空）

## 1. 階段 commit

| SHA | 內容 |
| --- | --- |
| `4d38ff8` | 匯入引擎線（`src/`、`scripts/`、`tests/`、`config/scoring_weights.yaml` 逐字不變）＋ `docs/architecture/` 契約 |
| `a540424` | Dart 評分核心（權重／燈號／菜色／餐廳／硬限制／PHFAI／排序）＋ `scripts/build_flutter_assets.py` ＋ parity 工具 |
| `a35d274` | 五個畫面（`ui design.md`）＋ 領域測試＋ 執行期自我檢查＋ 手機截圖＋ `app/README.md`／`app/demo_notes.md` |

## 2. 建置與檢查（實測輸出）

| 指令 | 結果 |
| --- | --- |
| `flutter analyze` | **No issues found**（0 error、0 warning、0 info） |
| `flutter test` | **13 tests passed** |
| `flutter build web --release` | **✓ Built build/web** |
| `flutter build apk --debug` | **✓ Built app-debug.apk** |
| `python app/tool/verify_against_engine.py` | **differences: 0** |

APK：`app/build/app/outputs/flutter-apk/app-debug.apk`，**162,828,966 bytes**，
sha256 `2bb053d968f5da693c88e179ae214176bd74fdbfa464e61842ebaecc98aa39a6`
（package `com.nutriaccess.nutriaccess`、minSdk 24／targetSdk 36、權限僅 `INTERNET`；`app/build/` 已被 `.gitignore` 排除，**未進版控**）。
本機原設定的 JDK 25 只有 JRE（無 `javac`），已補裝同版本的 `openjdk-25-jdk-headless`（僅新增 javac，未改專案設定、未降級）。

## 3. 一致性（`reports/dart_engine_parity.md`）

- **差異筆數：0**。範圍：93 道菜色模板的燈號＋加權分數、176 間餐廳的整體分數、8 個起點的 PHFAI（分子／分母／指數／五項缺口）。
- 唯一差異是**顯示標籤**：引擎標 `model-derived`，App 依契約 §12 VS4 標 `TFDA`＋`Estimated`；數值相同。
- App 啟動時另做**執行期自我檢查**（裝置端分數 vs 資料包內引擎匯出值），不一致會在畫面跳紅色警告（目前 0 處）。

## 4. 截圖（390×844，`app/screenshots/`）

`01_map_home.png`（地圖首頁）｜`02_restaurant_list.png`（餐廳列表）｜`03_restaurant_detail.png`（餐廳詳情）｜
`04_side_drawer.png`（側邊欄）｜`05_filter_dropdown.png` ＋ `05b_filter_traffic_lights.png`（篩選下拉）｜`06_dish_detail.png`（五維度條狀）
重現：`cd app && flutter build web --release && cd .. && python app/tool/take_screenshots.py`

## 5. 已知限制（誠實列出）

1. **型別推論資料**：93 道菜色為型別推論模板，非店家實際菜單；營養為 TFDA 每 100g × 推定量份量。
2. **GI 恆未知**：每個燈號都是降級評分；GI 欄位不畫長度（避免被誤讀為 0 分）。
3. **權重／門檻未核定**：`scoring-v1-provisional-2026-11-29`「暫用值・待營養師顧問核定」；目前無顧問，專家適切性評估初審後待補。
4. **暫用門檻下無「少吃」**：菜色 49.1–95.1、餐廳 56.1–92.9，門檻未校準，不自行調參。
5. **無裝置定位**：不申請定位權限，改用手動選 8 個生活圈起點（座標由引擎線推導，非官方地標）。
6. **離線時地圖圖磚空白**：資料離線可用，圖磚是唯一網路請求，無離線圖磚快取。
7. **「碳水估計範圍」＝設定檔分段區間**，不是統計信賴區間（設定檔無信賴水準參數，不編造）。
8. **PHFAI 分子＝分母**：醣類／鈉上限未設定（待確認）→ 硬限制未剔除任何餐點；Time Gap＝資料不足、Information Gap＝100%。
9. **Drift／SQLite 尚未落地**：本階段為內建 JSON 資料包＋記憶體索引（離線可用）；Drift 與原生 sqlite3 為下一步。
10. **只出 debug APK**：無 keystore → 無 release 簽章、未上架、未發布、未設 CI。
11. **Windows 版未建置**（本機無 Windows 工具鏈）；iOS 依 MVP 不在 V1。

## 6. 未動的檔案

根 `README.md`、`ui design.md`、`docs/**`（含 MVP 文件）、`src/**`、`web/**` 既有內容皆未修改；
`config/scoring_weights.yaml` 與引擎線 canonical 版**逐字相同**（sha256 已比對）。
未 push、未 force push、未 merge 其他分支、未使用 `git reset`。
