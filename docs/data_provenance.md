# 資料來源與處理說明（data provenance）

本文件說明 NutriAccess AI 專案所有資料的**來源、授權狀態、使用邊界**，
以及 `data/processed/` 三支 CSV 的**欄位字典與重建方式**。

> 本階段的「餐點」**不是店家實際菜單**，而是依「店家名稱 + 型別（Genre）」推論出來的
> **代表性餐點目錄**。所有餐點列的 `confidence` 一律為 `Estimated`，
> `provenance_note` 一律含有「依店家名稱與型別推論之代表性餐點，非店家實際菜單」字樣。
> App、文件或任何對外說法都不得把這些餐點描述成某家店真的在賣的菜色。

---

## 1. 資料來源

### 1.1 NTUFOOD（台大美食地圖餐廳清單）

| 項目 | 內容 |
|---|---|
| 來源 | <https://github.com/pcwu2022/ntufood>（公開 GitHub repo） |
| 網站 | <https://www.ntufood.com/> |
| 抓取方式 | `git clone --depth 1`（失敗時自動改抓 GitHub tarball） |
| 上游 commit | `f89b382433bb6466f494b610cd16692e630e46b5` |
| 抓取時間 | 2026-11-28T23:47:42+08:00 |
| 資料檔 | `generate/data.csv`（15141 bytes，SHA256 `acd01712990517ee8af828cba6233fa2a58eaf91e57de314a55a1dce9543435c`）<br>`frontend/data.json`（60982 bytes，SHA256 `65c390c8596882e2ab39a5b97291b95e18e491a038c9e450846595914ba98b54`） |
| 合併 SHA256 | `b8a2fb93232017f32792917f24aa25fb5862f5e83b979b39d58260c4cd22fa23`（76123 bytes） |

**上游資料實際有什麼 / 沒什麼**

* 有：176 筆餐廳。欄位為 `Restaurant, Location, Genre, Price, OnePerson, Dating,
  Gathering, FastServe, SlowEat, Coordinates, Comments`。
  `Price` 是 1–5 級距（不是金額），`OnePerson` 等標記只有上游寫 `O` 才算有。
* **沒有：菜單、照片、餐點、價格金額、營業時間。** 這是本專案所有「推論」工作的根本限制。

**授權狀態（重要）**

* 上游 repo **沒有 LICENSE 檔**，該份清單不在任何開放授權之下，**不得**當作開放資料再散布。
* 依 `data/README.md` 記載：作者 Po-Chun Wu 已於 2026-11-25 回信同意本專案使用（標註
  NTUFOOD／ntufood.com 來源、不再散布）。引用時請標註來源。
* 本 repo 為 public，因此 `data/` 內的 raw／processed 資料**不進版控**（見第 3 節）。

### 1.2 食藥署「食品營養成分資料集」（營養參照）

| 項目 | 內容 |
|---|---|
| 來源 | <https://data.fda.gov.tw/data/opendata/export/20/csv> |
| 落地檔 | `data/raw/fda/20_2.csv.zip`（3128644 bytes，SHA256 `9aeb0cdbefad3f82be9b4089f044c8d0bc087a6b7453ba96832d126ff6ea3aa1`） |
| 抓取時間 | 2026-11-28T23:47:42+08:00 |
| 內容 | zip 內含 `20_2.csv`（66523804 bytes、約 230,152 列、2,213 個樣品） |
| 欄位（長格式） | `食品分類, 資料類別, 整合編號, 樣品名稱, 俗名, 樣品英文名稱, 內容物描述, 廢棄率, 分析項分類, 分析項, 含量單位, 每100克含量, 樣本數, 標準差, 每單位含量, 每單位重, 每單位重含量` |
| 授權 | 政府資料開放平臺開放資料，可引用（需標註來源）；非商用限制 |

本專案用到的分析項：`熱量`（kcal）、`總碳水化合物`（g）、`粗蛋白`（g）、`粗脂肪`（g）、
`膳食纖維`（g）、`鈉`（mg），皆取 `每100克含量` 欄位。

**記憶體策略**：zip 直接保留在 `data/raw/fda/`，`scripts/build_processed.py` 以
`zipfile` + `csv` **逐列串流**讀取 zip 內的 CSV，只保留命中的樣品名稱，
66MB 的 CSV **不會**被解壓進 repo、也不會整份載入記憶體。

### 1.3 取得紀錄

`scripts/fetch_sources.py` 會把每個來源的 URL、取得時間（ISO8601 +08:00）、
檔案 SHA256、位元組數寫入 `data/raw/sources_manifest.json`。
腳本**冪等**：已存在的檔案會直接重用並保留原本的 `fetched_at`；
`--refresh` 強制重抓，`--offline` 只重建 manifest（離線時若缺檔會給明確錯誤訊息）。
全程**不需要任何 API key**。

---

## 2. 使用邊界與不可做的事

1. **Google Maps 僅作查詢參考**：不擷取、不永久儲存評論（reviews）或照片、
   不作為 AI 解析素材。若未來需要 Maps 查詢，只能在使用者主動觸發時進行，且結果只在記憶體中暫存。
2. **不得宣稱為店家實際菜單**：`meals.csv` 的餐點是推論產物，
   `confidence` 固定 `Estimated`，`provenance_note` 固定聲明「非店家實際菜單」。
3. **不得使用真實病歷**、不得呼叫付費模型 API、不得使用任何評論或照片素材。
4. **不得再散布 NTUFOOD 資料**（上游未見明確授權）。
5. 營養值為「每 100g」基準的**推估值**，不是任何店家的實際供應份量；
   糖尿病 App 使用時仍應以使用者實際飲食紀錄為準。

---

## 3. 為什麼 `data/` 不進版控，以及如何重建

`data/raw/`（上游原始檔）與 `data/processed/`（衍生資料）**一律不 commit**：

* 本 repo 是 **public**，而 NTUFOOD 上游未見明確 LICENSE；把上游資料放進版本控制
  等同於對外散布。
* 衍生資料可由公開來源 100% 重建，留在版控只會造成版本膨脹與授權風險。

`.gitignore` 已加入 `/data/`。**例外**：`data/.gitkeep`、`data/README.md`、
`data/ntufood-restaurants.json` 是先前提交（`2fb32a3`）就已納入版控的種子檔
（已取得作者同意使用），`.gitignore` 不影響已追蹤檔案；本次工作**未**更動這三個檔案。

任何人要重建資料，只需（在一台有網路的機器上）：

```bash
python scripts/fetch_sources.py     # 取得 NTUFOOD + FDA，寫 data/raw/sources_manifest.json
python scripts/build_processed.py   # 由 raw 重建 data/processed/*.csv（含合成模擬病歷）
pytest -q                           # 驗證資料契約（缺檔時自動 skip，不會自己下載）
```

`scripts/build_processed.py` 會在最後一併呼叫 `scripts/build_patients.py` 的產生邏輯，
因此**一條命令**就能得到 `data/processed/` 底下的
`restaurants.csv`／`nutrition_reference.csv`／`meals.csv`／`simulated_patients.csv`；
CLI 的 `recommend`／`phfai`／`evaluate` 需要 `simulated_patients.csv` 才不會報
「required dataset missing」。合成病歷表是**固定**的（無亂數、無時間戳），
每次重建的 `simulated_patients.csv` 內容與 sha256 皆相同。
若只想重建食物資料而跳過病歷，可用 `python scripts/build_processed.py --skip-patients`；
`python scripts/build_patients.py` 仍可單獨執行，只會重寫 `simulated_patients.csv`。

`pytest` 需要 pytest 本身（例如 `pip install pytest` 或 `uv run --with pytest pytest -q`），
其餘流程只用 Python 標準函式庫。

---

## 4. `data/processed/` 欄位字典

### 4.1 `restaurants.csv` — 176 列（NTUFOOD 一比一對應，無新增、無刪除）

| 欄位 | 型別 | 說明 |
|---|---|---|
| `restaurant_id` | str | `R001`…`R176`，依上游 CSV 順序編號，唯一 |
| `name_zh` | str | 店家名稱（上游 `Restaurant`，原文） |
| `area` | str | 區域**中文**名（上游 `Location` 代碼轉中文：公館／118 巷／新生南路／校內／六張犁／師大／台科大／醫學院） |
| `genre` | str | 上游型別代碼（Bento, Chinese, Japanese, Noodles, Ramen, SouthEastAsian, Light, HotPot, Breakfast, BreakfastBrunch, Cafe, Dessert, Steak, Italian, HongKong, Korean, FastFood, Buffet, Vegetarian, Indian, Exotic, LouMei, Bar, American, French） |
| `genre_zh` | str | 型別中文名（取自上游 `frontend/enum.js` 的 `genreMapping`） |
| `price_tier` | str | 價位級距 1–5；**上游無價位者為空字串**（4 筆）。是級距，不是金額 |
| `one_person` / `dating` / `gathering` / `fast_serve` / `slow_eat` | str | 上游對應欄位為 `O` → `1`，否則 `0` |
| `lat` / `lng` | float | 上游 `Coordinates` 拆成緯度／經度（原值，未四捨五入） |
| `source` | str | 固定 `NTUFOOD` |
| `source_url` | str | 上游 repo URL |
| `source_fetched_at` | str | ISO8601 (+08:00) 抓取時間 |

補充：`genre_map.csv`（25 列，`genre,genre_zh`）是型別對照表，供 App 直接查表。

### 4.2 `nutrition_reference.csv` — 87 列（常見臺灣食材，每 100g 營養參照）

| 欄位 | 型別 | 說明 |
|---|---|---|
| `ingredient_key` | str | 穩定鍵，餐點用它引用（英文 snake_case） |
| `name_zh` | str | 中文名；**若對應的是 FDA 的近似樣品，名稱後一律以 `(...)` 標註說明**，例如 `雞腿(以去皮去骨雞腿計)` |
| `category` | str | FDA `食品分類`（穀物類、肉類、魚貝類、蔬菜類、調味料及香辛料類…） |
| `per100g_kcal` | float | 每 100g 熱量（kcal），直接取 FDA `熱量` |
| `per100g_carbs_g` | float | 每 100g 總碳水化合物（g） |
| `per100g_protein_g` | float | 每 100g 粗蛋白（g） |
| `per100g_fat_g` | float | 每 100g 粗脂肪（g） |
| `per100g_fiber_g` | float | 每 100g 膳食纖維（g）；FDA 該樣品未列此項者記 0 |
| `per100g_sodium_mg` | float | 每 100g 鈉（mg） |
| `fda_sample_name` | str | **實際取值的 FDA 樣品名稱**（可回查原始 CSV） |
| `source` | str | `FDA 食品營養成分資料集` |
| `source_url` | str | 下載網址 |
| `fetched_at` | str | ISO8601 (+08:00) 抓取時間 |

### 4.3 `meals.csv` — 93 列（依型別推論之代表性餐點）

| 欄位 | 型別 | 說明 |
|---|---|---|
| `meal_id` | str | `M001`…`M093` |
| `restaurant_id` | str | 關聯的 NTUFOOD `restaurant_id`；**通用餐點為空字串** |
| `restaurant_name_zh` | str | 對應店家名；`restaurant_id` 為空時為空字串 |
| `genre` / `genre_zh` | str | 餐點所屬型別（代碼／中文） |
| `meal_name_zh` | str | 餐點名稱（推論） |
| `staple_g` / `protein_g` / `veg_g` / `sauce_g` | float | 該餐「主食／蛋白質／蔬菜水果／醬料油脂」四類成分的**總重（g）** |
| `ingredient_keys` | str | 該餐用到的 `nutrition_reference.ingredient_key`，以 `|` 分隔，**順序與用量對應**（順序與 `scripts/build_processed.py` 的 `MEAL_RECIPES` 一致） |
| `est_kcal` / `est_carbs_g` / `est_protein_g` / `est_fat_g` / `est_fiber_g` / `est_sodium_mg` | float | 依 `nutrition_reference` 每 100g 值 × 該成分克數 **縮放加總** 所得 |
| `price_tier` | str | 價位級距；推導規則見第 5 節 |
| `confidence` | str | 一律 `Estimated` |
| `nutrition_basis` | str | 一律 `fda_per100g_scaling` |
| `provenance_note` | str | 一律含「依店家名稱與型別推論之代表性餐點，非店家實際菜單」，並註明份量／價位推定方式 |
| `source` | str | `NTUFOOD_genre_inference+FDA_per100g` |

> **每個成分的個別克數在哪裡？**
> `meals.csv` 公開的是四個類別的總重；個別成分的克數是重建此表的**唯一真實來源**，
> 放在 `scripts/build_processed.py` 的 `MEAL_RECIPES`（`[(ingredient_key, grams), ...]`）。
> `tests/test_data_contract.py` 會用 `MEAL_RECIPES` ＋ `nutrition_reference.csv`
> 重算每一餐的熱量與其他營養素，誤差須 < 15%（其餘欄位須完全一致）。

---

## 5. 份量、營養與價位的估算規則

1. **營養**：`est_*` = Σ（該成分每 100g 營養 × 該成分克數 ÷ 100）。
   每道餐點另外計入**固定的烹調油／醬料份量**（例如沙拉油 5–15g、醬油 8–15g），
   這些油與醬同樣是 `ingredient_keys` 的一員，可被逐項檢查。
2. **乾重成分**：FDA 對米、麵條、粉、糙米只有**乾燥值**，
   因此 `rice_brown, winter_noodle, noodles, spaghetti, rice_noodle, flour`
   的克數是**生／乾重**（例：乾麵條 90g 煮成一份麵）。
   `udon`（冷凍烏龍麵）與 `soba`（濕麵）則為可食狀態克數。
3. **高湯**：`broth` 取 FDA「高湯(豬大骨)」，為**未稀釋濃高湯**，
   因此含湯的餐點 `est_sodium_mg` 應視為**上限估計**（餐廳實際會加水稀釋）。
4. **price_tier**：取「同區域 × 同型別」NTUFOOD 價位級距的**中位數**；
   該組合無價位資料時退回「同型別」中位數，再退回全體中位數。
   通用餐點（`restaurant_id` 為空）用同型別中位數，並於 `provenance_note` 標示為推定。
5. **餐點與店家的關聯**：每個型別的**第一道**餐點會掛到該型別第一家 NTUFOOD 店家
   （共 25 列），其餘 68 列為「該型別通用餐點」，`restaurant_id` 留空。
   掛到店家的餐點同樣只是「依店名與型別推論」，不代表該店真的有這道菜。

---

## 6. FDA 對應到最近似樣品的處理

`name_zh` 帶 `(...)` 的即為近似對應，要點如下（完整對照見
`scripts/build_processed.py` 的 `INGREDIENTS` 表）：

| 食材 | FDA 樣品 | 近似說明 |
|---|---|---|
| 糙米飯 | 五穀米 | FDA 無「糙米飯」，取混合糙米**生米乾重**值，份量以乾重計 |
| 地瓜 | 紅肉甘藷 | 台語「地瓜」= 甘藷 |
| 雞胸肉 | 里肌肉(肉雞) | FDA 無雞胸專項，取雞里肌肉（低脂） |
| 雞腿 | 去皮去骨雞腿(肉雞) | 去皮去骨版本 |
| 豬排 | 豬肩胛排 | FDA 無「豬排」專項 |
| 豬五花肉 | 豬去皮腹脇肉 | 五花對應腹脇肉 |
| 豬肉餡 | 豬絞肉(70％瘦肉率) | 絞肉即肉餡 |
| 牛排 | 腓力牛排 | FDA 無通稱牛排，取菲力 |
| 鯛魚 | 台灣鯛魚片(清蒸) | 以清蒸熟重計 |
| 鮭魚 | 大西洋鮭魚(台灣養殖) | 台灣養殖鮭 |
| 蛤蜊 | 文蛤 | 台灣蛤蜊＝文蛤 |
| 豆干 | 小方豆干 | 市售豆干型態 |
| 優酪乳 | 低脂濃稠發酵乳 | FDA 發酵乳即優酪乳 |
| 高麗菜 | 甘藍(圓球形) | 高麗菜＝甘藍 |
| 小白菜 | 小白菜(土植)(10月取樣) | FDA 僅有逐月取樣值，取 10 月 |
| 洋蔥 | 白洋蔥 | 取一般食用洋蔥 |
| 苦瓜 | 苦瓜(白皮) | 白皮品種 |
| 蘑菇 | 洋菇 | 洋菇＝蘑菇 |
| 香菇 | 香菇(大) | 鮮香菇（非乾香菇） |
| 木耳 | 木耳 | 鮮木耳（非乾木耳） |
| 海帶 | 海帶絲 | 切絲狀態 |
| 香蕉 | 北蕉平均值 | 台灣香蕉＝北蕉 |
| 橘子 | 柳橙 | 取一般柑橘 |
| 酪梨 | 酪梨(室溫存放3天) | 明確狀態 |
| 沙拉油 | 調合植物油 | 台灣沙拉油＝調合植物油 |
| 美乃滋 | 沙拉醬 | FDA「沙拉醬」即美乃滋 |
| 番茄醬 | 蕃茄醬 | 字形差異 |
| 滷汁 | 醬油膏 | FDA 無「滷汁」，以醬油膏近似，**鹹份偏高** |
| 高湯 | 高湯(豬大骨) | **未稀釋濃高湯**，鈉為上限估計 |
| 味增 | 味噌 | 同義 |
| 白砂糖 | 方糖 | 以方糖近似 |
| 蜂蜜 | 蜂蜜(春蜜) | 取春蜜 |
| 黑咖啡 | 美式咖啡(無糖) | 無糖黑咖啡 |
| 無糖綠茶 | 綠茶茶湯 | 無糖茶湯 |
| 含糖飲料 | 可樂 | 代表性含糖碳酸飲料 |
| 義大利麵 | 意麵 | 乾重 |
| 烏龍麵 | 冷凍烏龍麵 | 冷凍狀態，需烹煮 |
| 蕎麥麵 | 蕎麥麵(濕) | 濕麵 |
| 白飯糰 | 糯米飯糰 | 內餡未計 |

---

## 7. 已知缺口與不確定處（誠實清單）

1. **上游完全沒有菜單**：所有餐點都是推論，`confidence=Estimated`；
   熱量與碳水為估算值，不能當成該店實際營養標示。
2. **沒有價格金額、沒有營業時間、沒有照片、沒有評分**：App 在這些欄位上沒有資料可用。
3. **份量是我訂的假設值**（例如白飯 200g、乾麵條 90g、滷肉 80g），
   不是觀察到的實際份量；換一份假設，熱量就會變。
4. **乾重 vs 濕重**：米／麵／粉以乾重計，份量欄位需在 UI 標註，否則使用者會低估份量。
5. **高湯為未稀釋濃高湯**：含湯餐點的鈉偏高（上限估計）。
6. **部分食材 FDA 無完全對應**，只能用最接近樣品（見第 6 節表格），
   例如「地瓜葉→甘藷葉」、「洋蔥→白洋蔥」、「橘子→柳橙」。
7. **蔬菜的纖維值**在 FDA 有些樣品未列，該欄記 0（偏保守，會低估纖維）。
8. **上游資料本身有雜訊**：`翊芳庭生活館` 在來源重複兩筆、`Coordinates` 為原值
   （網站自己也註明地圖位置不一定準確）、4 筆缺價位。
9. **上游不會再更新**：作者已離開台大，若無使用者回報，資料將停在目前的 176 筆；
   App 不應聲稱資料會持續更新。
10. **`data/` 內既有種子檔仍在版控**（`data/ntufood-restaurants.json`、`data/README.md`，
    見第 3 節），本次未變更；本次新增的 raw／processed 資料皆未進版控。
