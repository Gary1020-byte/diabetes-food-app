# 操作錄影（Operation Recordings）

NutriAccess AI 初審送件用的操作錄影。檔案由本機錄製工具產生後放入本目錄進版控。

## 檔案

| 檔案 | 內容 | 大小 | 時長 | 畫面尺寸 |
| --- | --- | --- | --- | --- |
| `03_flutter_app.mp4` | Flutter App（web build）手機視窗操作：**地圖 → 側邊欄 → 搜索** 三段短版 | 930,404 B | 41.92 s | 390×844 |

格式：H.264 / faststart，可用任何播放器（VLC、PotPlayer、瀏覽器）直接播放。

## ⚠️ 已知限制（請先讀）

1. **不是 APK 實機／模擬器操作錄影**：`03_flutter_app` 是與 APK **同一份 Dart 程式碼**的
   `flutter build web --release` 產物，以 390×844 的手機視窗在 Chromium 錄製。APK 本身已在
   Android 模擬器（API 35）安裝並完整渲染成功，實機畫面截圖與證據檔另存於
   `~/orca/projects/nutriaccess-recordings/04_flutter_app_device/`，但模擬器互動會觸發 ANR，
   為避免誤導評審而未錄成裝置影片。
2. **權重是暫用值**：錄影中所有燈號／分數來自 `config/scoring_weights.yaml`
   （`weights_version = scoring-v1-provisional-2026-11-29`，未經營養師／醫師核定），不是臨床結果。
3. **菜色是型別推論**：93 道菜色模板由店家名稱與型別推得，不是店家實際菜單；GI 沒有合法來源，
   恆為未知，所有燈號都是降級評分（缺 GI 維度 → 其餘維度重新正規化）。
4. **未上架**：沒有 release 簽章、沒有上傳到任何商店、沒有公開下載連結；錄影只是本機操作證明。

## 重播／重錄

錄製腳本位於 `~/orca/projects/nutriaccess-recordings/tools/`（`record_flutter_app_short.py`、
`cast_to_video.py`），可重跑。錄製主機為純 headless Linux（無 X11／無 DISPLAY），
工具：Playwright 1.65.2（headless Chromium 1255）、ffmpeg。
