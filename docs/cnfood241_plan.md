# CNFOOD-241 / 中文菜分類權重 — 可行性查證與未來視覺模型訓練資料路線圖

> 文件版本：v1（2026-11-29）
> 作者：模型權重可行性查證 worker
> 對象：Gary（NutriAccess AI）
> 狀態：**提案，未拍板**。本文不修改 `docs/MVP-範圍與UI設計.md` 與 `docs/NutriAccessAI_企劃書_合併版.md`。

---

## 0. 一頁結論

| 問題 | 結論 |
|---|---|
| 該不該把 CNFOOD-241 / `YihangF/chinese-food-classifier-weights` 導入 NutriAccess？ | **V1 不導入。** Gary 2026-11-29 已拍板：**不寫進 V1 企劃書**；視覺模型定位 **V2**；專家適切性評估**維持待補**。本文僅作為內部評估與 V2 路線圖依據。 |
| 以哪種方式導入？ | **只以「文獻／授權層面的候選來源」方式納入 roadmap**，不打包權重、不下載 10.5GB 圖片、不進版控、不影響 App 離線架構。 |
| 它能取代我們的五維度權重嗎？ | **不能，而且從來就不能。** 該權重只有 241 類「菜色辨識」輸出，**沒有營養回歸頭**；沒有 GI、沒有糖、沒有纖維、沒有烹調方式。五個維度裡只有「碳水」有現成資料來源，其餘四維（糖、纖維、GI、烹調方式）本來就必須靠 TFDA/USDA + 規則 + 專家，這一點不會因為導入視覺模型而改變。 |
| 五維度缺的那幾維怎麼辦？ | 碳水→TFDA/USDA + 份量基準；糖→設定檔的「添加糖來源成分」代理值（成分分解，下限估計）；纖維→TFDA/USDA（部分蔬菜被記為 0 是已知資料缺陷）；GI→**V1 恆為 Unknown**（`gi` 權重保留位置但**不參與計分**，缺 GI 時以可用維度重新正規化並標 `degraded=true`，**不得由其他維度反推 GI**），日後由營養師顧問核定值表補上；烹調方式→型別/菜名規則表（**規則維度，不是模型維度**）。詳見 §6。 |
| 授權能不能商用？ | **CNFOOD-241 資料集本身是 CC BY-NC 3.0（明文禁止商用）**；且其中部分圖源自 ChineseFoodNet（Midea），官方聲明「free for academic research，commercial licenses available upon request」。**HF 上的權重 repo 沒有任何 license 宣告、沒有 model card** → 授權狀態不明。 |
| 要 Gary 拍板什麼？ | 見 §11（5 項）。 |

---

## 1. 任務定位更正（Gary 2026-11-29 指示）

原始指示是「模型權重好像錯了，要改用 CNFOOD-241 的開源權重」。**此定位於 2026-11-29 更正**，本文依更正後定位撰寫：

> **CNFOOD-241 的開源權重是用在「製作視覺模型（拍照辨識）的訓練資料」階段，不是 NutriAccess V1 離線五維度加權評分的權重來源。**

因此本文的定位改為：**「未來視覺模型訓練資料來源的評估與路線圖」**。全文保留完整的第一手查證結果（因為授權風險與資料可用性仍是 V2 的必要前置），但 V1 的資料與評分路線**維持原樣不變**：

* 餐廳清單：ntufood 176 筆（來源 `pcwu2022/ntufood`，作者 Po-Chun Wu 於 2026-11-25 書面同意使用，**須標來源**）
* 菜色模板：**型別推論**之代表性餐點，全部標 `confidence = Estimated`，不得描述為店家實際菜單
* 營養值：**TFDA／USDA** 為來源，份量基準為 `fda_per100g_scaling`
* 五維度權重：**唯一來源為 `config/scoring_weights.yaml`**（`version: scoring-v1-provisional-2026-11-29`、`source: 暫用值・待營養師顧問核定`）。程式碼不得硬編碼任何權重、門檻或換算常數，一律從該檔載入。**目前為暫用值**——Gary 2026-11-29 回覆目前沒有營養師／醫師顧問，故 V1 的權重與 GI 對照表皆未經專家核定；核定後以設定檔升 `version`、更新 `updated_at`。
* V1 **不做拍照辨識**、不連 server、離線、資料包在 App 內（Drift）

本文中「CNFOOD-241」一律指**視覺模型的訓練資料來源**；「權重」一律指 `YihangF/chinese-food-classifier-weights`；兩者與 V1 評分權重無關。

---

## 2. 查證方法與證據等級

本次查證刻意**未下載 1.7GB 權重檔**，改用 HF `resolve` 端點的 HTTP Range 讀取檔頭 + ZIP 中央目錄 + `data.pkl` 來還原 checkpoint 結構（實際下載量 < 300KB）。全部證據分三級：

| 等級 | 意義 | 本文標記 |
|---|---|---|
| **A｜第一手** | 我們自己直接從原始來源取回的位元組或 API 回應 | `[A]` |
| **B｜一手轉述** | 原始文件／官方頁面的引述（論文、授權頁面） | `[B]` |
| **C｜二手** | 第三方彙整（搜尋結果摘要、第三方鏡像頁） | `[C]` |

查證日期：**2026-11-29**。所有 URL 與 sha256 見附錄 B。

---

## 3. 權重本身（第一手查證）

### 3.1 Hugging Face repo 與檔案清單

`GET https://huggingface.co/api/models/YihangF/chinese-food-classifier-weights` `[A]`

```
id            = YihangF/chinese-food-classifier-weights
author        = YihangF
sha (commit)  = 7768d8123ebf32b3e3b3d2149b1925e0d214f4c5
lastModified  = 2026-03-08T23:17:16Z
private=false  gated=false  disabled=false
downloads=0    likes=0
pipeline_tag=None   library_name=None
tags          = ['region:us']          ← 沒有 license: 標籤
```

`GET /api/models/.../tree/main?recursive=true` `[A]`

| 檔案 | 大小 | 備註 |
|---|---|---|
| `.gitattributes` | 1,519 B | LFS 設定 |
| `SEP12_y32-1_state_best.pt` | **1,707,816,150 B（1.7 GB / 1.59 GiB）** | LFS，sha256 `19eec6552844bbe1417f49ddd9f55d9f9c353fd87eef10ff517df66d3f815334` |

`GET /raw/main/README.md` → **HTTP 404「Entry not found」** `[A]` → **該 repo 沒有 model card，也沒有任何授權聲明**。

### 3.2 檔案格式（只讀檔頭，不下載）

`HEAD` 回應顯示 `accept-ranges: bytes`、`content-length: 1707816150` `[A]`。因此：

* `GET -r 0-63` → 前 4 bytes 為 `50 4B 03 04`（`PK\x03\x04`）→ **ZIP 格式**，即 PyTorch ≥1.6 的 `torch.save(..., _use_new_zipfile_serialization=True)` 格式 `[A]`
* 第一個 zip entry 名字為 `SEP12_y32-1_state_best/data.pkl` `[A]`
* `GET -r -65536`（讀檔尾 64KB）→ 找到 End of Central Directory：共 **1,308 個 entry**，中央目錄偏移 1,707,715,128、長度 100,924 `[A]`
* `GET -r 0-177000` → 取出 `data.pkl`（176,765 B，未壓縮）並以自訂 Unpickler（stub 掉 `torch._utils._rebuild_tensor_v2` 與 `torch.FloatStorage/LongStorage`）還原出完整 key 與 shape `[A]`

> **結論一：這是 PyTorch checkpoint，不是可直接 `torch.load` 的完整模型（不是 `nn.Module` pickle），必須自行重建網路架構後 `load_state_dict`。**

### 3.3 checkpoint 結構（還原結果）

頂層 dict 的 key `[A]`：

```
epoch           = 28
model_dict      = 472 個張量
optimizer_dict  = {state: 277 筆, param_groups: 1 組}
scheduler_dict  = {T_max: 30, eta_min: 0, base_lrs: [1e-05], last_epoch: 29, ...}
criterion       = <FocalLoss>          ← pickling 引用 __main__.FocalLoss
best_val_loss   = 0.6448086053588704
best_val_acc    = 0.8498662079510704   ← 84.99%
```

`model_dict` 的結構 `[A]`：

| 區塊 | 內容 |
|---|---|
| `module.` 前綴 | 訓練時用過 `DataParallel` |
| `module.stem.*` | 輸入 stem，conv 3×3，`[32, 3, 3, 3]` |
| `module.trunk_output.block1..4.*` | 4 個 stage，寬度 **232 / 696 / 1392 / 3712**，每 stage 的 block 數 **2 / 5 / 12 / 1**，grouped 3×3（group width 232）、SE 通道為輸入寬度 ×0.25 |
| `module.fc.weight` | **`[241, 3712]`** |
| `module.fc.bias` | **`[241]`** |

參數量（自行加總）`[A]`：

```
權重 + bias          142,228,603 個元素  ≈ 142.2 M（fp32 ≈ 568 MB）
BN buffers             158,353 個元素
model_dict 合計      142,386,956 個元素  ≈ 569.5 MB
optimizer state      284,457,483 個元素  ≈ 1,137.8 MB（AdamW 一階/二階動態 + 277 個參數張量）
總計 ≈ 1,707 MB ≈ 檔案大小 1,707,816,150 B ✅ 完全吻合
```

**兩點與公開說法不一致，值得記錄：**

1. **骨幹不是「RegNetY-32GF」那個 32.6M 參數量的模型**，而是一個 stage 寬度 232/696/1392/3712、**約 142.2M 參數**的 RegNet-Y 系列大型變體（≈ RegNetY-128GF 量級）。`y32` 這個檔名與論文標題的「RegNet Y 32 GF」並不一致。**若照「32GF」去估裝置端記憶體，會低估 4 倍以上。**
2. `best_val_acc = 84.99%`，對應論文 Highlights 的第一條「Regnet Y 32 GF achieved **85%** top-1」，而論文最佳成果是「gated classifier head → **86.28%**」。**所以這個公開 checkpoint 是 baseline 那個 run，不是論文的最佳模型，而且沒有 gated head。**

### 3.4 關鍵結論：這份權重裡**沒有營養回歸頭**

`model_dict` 472 個 key 中，除 `fc`（241 類分類頭）與骨幹外**沒有任何第二個 head**（沒有 `fc_reg` / `regressor` / `nutrient_fc` 之類）。 `[A]`

對照論文自身的描述 `[B]`：

> Highlights：「Regnet Y 32 GF achieved 85% top-1 … The gated classifier head improved top-1 classification accuracy to 86.28%. … **Authoritative book chapters and web recipe metadata created dish nutrient labels. Probability-based algorithms supported accurate nutrient estimation.**」

即：**營養值不是模型直接回歸出來的**，而是「用分類輸出的機率去查／加權一份事先建好的每類營養標籤表」。這與 checkpoint 裡只有 241 類分類頭完全一致，也解釋了為什麼 1.7GB 的檔案裡沒有回歸層。

> **結論二：Gary 最初期待的「模型直接給 kcal/protein/carb/fat」不存在於這份權重裡。要拿到營養值，必須另外拿到那份 241 類的營養標籤表（作者未公開釋出，HF/Kaggle 上都沒有），或自行重建。**

### 3.5 241 類別清單（已取得第一手來源）

我們沒有猜測——直接從 **CNFOOD-241 官方資料集**取得：

`GET https://data.mendeley.com/public-api/datasets/fspyss5zbb` `[A]` → 列出 3 個檔案：

| 檔案 | 大小 | sha256 |
|---|---|---|
| `class_name.xls` | 46,592 B | `39e3723e05cdfdfe919543c236be9d686f9522a2fac8503975320439406fec94` |
| `train600x600.zip` | 9,314,251,486 B (9.31 GB) | `08f90ed5f0528794…` |
| `val600x600.zip` | 1,153,239,586 B (1.15 GB) | `7e80d5f1f0e0f5ac…` |

`class_name.xls` 下載後（46KB，非圖片資料）解析結果 `[A]`：**Sheet1 恰好 241 列 × 3 欄 = `[id(0–240), 中文菜名, 英文菜名]`**，sha256 與官方 API 一致。完整清單見 **附錄 A**。

> 這代表「241 道菜的 id/名稱對照」**不需要訓練、不需要推論、不需要下載圖片**，成本幾乎為零（46KB）。這是這條路線上最實用、也最沒有爭議的一項資產。

---

## 4. 授權（商用可行性是本條路線的真正門檻）

### 4.1 CNFOOD-241 資料集（Mendeley Data）

`GET https://data.mendeley.com/public-api/datasets/fspyss5zbb` `[A]` →

```json
"data_licence": {
  "short_name": "CC BY NC 3.0",
  "full_name": "Attribution-NonCommercial 3.0 Unported",
  "url": "https://creativecommons.org/licenses/by-nc/3.0",
  "description": "You are free to adapt, copy or redistribute the material, providing you attribute appropriately and do not use the material for commercial purposes."
}
```

平台說明文字 `[A]`：

> "Contains a dataset of 241 Chinese dishes with 191,811 images. There are 170843 images in the training set and 20943 images in the validation set. All images are resized to 600x600. **As some of the images in the dataset are from ChineseFoodNet, they are not supported for commercial use.**"

第三方論文獨立佐證 `[B]`（PLOS ONE 2026, 10.1371/journal.pone.0358248, Methods）：

> "The dataset is publicly available through Mendeley Data (https://doi.org/10.17632/fspyss5zbb.1) and **is distributed under the CC BY-NC 3.0 licence**."

→ **CNFOOD-241 資料集 = 明確不可商用。** 這是硬限制。

### 4.2 ChineseFoodNet（CNFOOD-241 的圖片來源之一）

* Midea 官方頁 `[B/C]`：「It is available **free of charge for academic research. Commercial licenses are available upon request.**」（亦見 arXiv:1705.02743「public available for research in related topics」）
* 官方 repo `MideaETC/ChineseFoodNet` `[B]`
* ⚠️ **衝突注意**：Kaggle 上的第三方鏡像 `yihfeng/chinesefoodnet` 把 license 標成 **Apache 2.0** `[C]`。這與 Midea 上游聲明矛盾。**以鏡像頁的 license 標籤作為商用依據是危險的**，必須以上游 Midea 條款為準。

→ **ChineseFoodNet 圖片：僅限學術研究免費；商用須另行申請授權。**

### 4.3 HF 上的權重 `YihangF/chinese-food-classifier-weights`

* repo 沒有 `license:` 標籤、沒有 model card（README 404）`[A]`
* HF 上沒有 license tag 的 repo，**預設視為「未授權」**，即保留所有權利；使用者並未獲得明示的商用授權。
* 論文本身是 **CC BY-NC 4.0**（Elsevier API 回應的 `license` 欄位 `[A]`；Unpaywall / OpenAlex 亦標示 `cc-by-nc` `[B]`）——**論文不可商用，並連帶暗示其權重與資料的用途同樣受限**。

→ **HF 權重：授權狀態 = 未明示。實務上必須先取得作者書面同意才可用於任何公開產品或競賽提交物。**

### 4.4 Kaggle 上的同作者模型 `yihfeng/chinese-dish-nutrient-estimation`

`GET https://www.kaggle.com/api/v1/models/list?search=chinese dish nutrient` `[A]`

```
ref                = yihfeng/chinese-dish-nutrient-estimation
author             = yihFeng
description        = "This repository includes Pytorch model pt files with best trained weights for
                      research article large-scale image classification and nutrient estimation for Chinese dishes."
framework          = pyTorch
licenseName        = MIT          ← 有授權
fineTunable        = true
totalUncompressedBytes = 8,115,409,418  (8.12 GB)
updateTime         = 2024-11-08
downloads = 39,  version 1
```

→ **同一個作者、同一篇論文，在 Kaggle 上把模型權重以 MIT 釋出。** 這是「權重層面」與「資料層面」授權不一致的關鍵：*模型程式碼/權重可用（MIT），但訓練資料不可商用（CC BY-NC 3.0）*。

⚠️ 但「用不可商用資料訓練出的權重能不能商用」在多數法域是灰色地帶（模型權重是否算 CC BY-NC 的衍生品）。**MIT 宣告只解決了權重本身，不能解決「商業模型是否侵權」這一層。** 這是必須由法律/競賽評審意見裁決的事項，建議列為 Gary 拍板項。

### 4.5 DFood-TJ（更貼近糖尿病的替代資料集）

`Scientific Data` 2026, 13:975, DOI 10.1038/s41597-026-07334-9 `[B]`

* 授權：文章為 **CC BY-NC-ND 4.0**；資料集存放於 Science Data Bank（DOI 10.57760/sciencedb.28012）
* 內容：`DFoodTJ-Rec` 284,933 張 / **351 類**；`DFoodTJ-Seg` 3,932 張 / 187 類（手動多邊形分割）；`DFoodTJ-F-Nutr` **3,280 張 / 101 類**，來自 **91 位住院糖尿病患者**，每餐由營養師**實際稱重**
* 營養欄位：**碳水、脂肪、蛋白質、纖維、卡路里**（依實際重量換算）；來源為 Aqua-Calc（密度）＋ Mint Health/boohee（營養，引用 2019 中國食物成分表）
* **影像營養估計的實測誤差（作者自報 ResNet101 基準）** `[B]`：
  碳水 **21.14%**、脂肪 **54.88%**、蛋白質 **40.56%**、纖維 **39.36%**、總熱量 **33.01%**（每盤相對誤差）
* 作者對 CNFOOD-241 的評價 `[B]`：「while many existing resources rely on **AI-estimated values or generic database averages**, the nutritional labels in DFood-TJ are derived from the **actual measured weights** … verified by hospital nutrition departments」

→ **DFood-TJ 的營養標註品質明顯優於 CNFOOD-241 的營養標註**，而且它原生就有「纖維」。但它同樣是 NC 授權、資料量小得多、且是上海醫院的臨床資料（個資/倫理審查邊界更敏感）。

### 4.6 競賽初審 vs 未來商業化：可行性判讀

| 情境 | CNFOOD-241 圖片 | HF 權重 | Kaggle 權重 | 結論 |
|---|---|---|---|---|
| **TRL 3 競賽初審 demo（V1，2026-11-30）** | 不下載、不使用 → 無授權事件 | 不下載、不使用 → 無授權事件 | 不使用 | ✅ **零風險。V1 完全不碰。** |
| **競賽材料中「提及/引用」未來規劃** | 標註 DOI + CC BY-NC + 非商用限制即可 | 標註「未宣告授權，暫不使用」 | 同上 | ✅ 可接受，但**必須寫明授權狀態**，不可寫成「我們使用 XX 權重」。 |
| **競賽中實際把模型/圖片放進 App** | ❌ NC 禁止商用，且競賽若涉及商業化規劃須格外小心 | ❌ 未授權 | ⚠️ MIT 宣告但訓練資料 NC，灰色地帶 | ❌ **不建議** |
| **未來商業化產品（付費 App / 商業授權）** | ❌ 需向 Midea 取得商用授權（ChineseFoodNet 部分）+ 需與 Fan 等人確認 CC BY-NC 的解除 | ❌ 需作者書面授權 | ⚠️ 需法律意見 | ❌ **現階段不可行** |

### 4.7 「不可商用部分」與我們的避開方式

**不可商用部分（明確列出）**

1. **CNFOOD-241 的 191,811 張圖片**（train 9.31GB + val 1.15GB）— Mendeley 授權 CC BY-NC 3.0，**禁止商用**
2. **其中源自 ChineseFoodNet 的那批圖片** — Midea 僅供學術研究免費，商用需申請
3. **HF 上 `YihangF/chinese-food-classifier-weights` 的權重** — 沒有任何授權宣告，預設保留所有權利
4. **JAFR 論文本身（CC BY-NC 4.0）** — 不可商用改作

**我們的避開方式（V1 現況即已滿足）**

1. **V1 不引入視覺模型** → 上述 1–4 全部不觸發
2. **不下載 1.7GB 權重、也不下載 10.5GB 圖片** → 只取 46KB 的 `class_name.xls`（菜名對照，非訓練資料）
3. **營養值來源維持 TFDA／USDA**（台灣官方開放資料）→ 完全避開 NC 資料
4. **V1 菜色維持型別推論 + `Estimated`** → 與任何影像模型脫鉤
5. 若未來真的要做視覺模型：**優先走「我們自己拍的台大周邊餐廳照片 + 自行標註」**（授權乾淨、域匹配、體量可控），CNFOOD-241 僅作為**預訓練/遷移學習的來源**且僅限非商用研究階段
6. 若競賽或評審要求引用：只在文件裡**以「文獻依據 / 候選來源」形式提及**，並同時寫出 CC BY-NC 3.0 與 ChineseFoodNet 商用限制

---

## 5. 模型的營養輸出欄位與基準

> 這是最初任務的關鍵追問，結論如下。

### 5.1 權重本身：沒有營養輸出

`model_dict` 只有 `fc: [241, 3712]`（241 類分類頭），**無回歸頭** `[A]`。因此「模型輸出欄位」= **241 個類別機率**，沒有 kcal/protein/carb/fat 欄位。

### 5.2 營養值實際來源：事後查表 + 機率加權

* 論文 Highlights：`Authoritative book chapters and web recipe metadata created dish nutrient labels. Probability-based algorithms supported accurate nutrient estimation.` `[B]`
* 論文摘要：營養估計表現以 **mean R²-top5 = 0.8636** 呈現 `[B]`
* 論文全文（ScienceDirect 目前有 captcha / Elsevier API 需 key）→ **本次無法取得 Methods 全文** `[C]`
* PLOS ONE 對該工作的轉述 `[B]`：「the recognized dish category can be linked to a **predefined nutrition database entry** to present approximate dish-level nutrient information … no quantitative claims are made regarding nutrient estimation」

**推論（高可信但未經全文確認）**：營養值 = 以分類的 top-5 機率對 241 類的「每類營養標籤表」做加權平均。R²-top5 的寫法也與「在 top-5 類別上做回歸」一致。

### 5.3 欄位、單位與基準（**待確認**，不可當成事實使用）

| 項目 | 狀態 |
|---|---|
| 營養標籤表的欄位 | **推測為** 能量(kcal)、蛋白質(g)、脂肪(g)、碳水化合物(g)；`[C]`（未取得原文表格） |
| 基準是「每 100 g」還是「每份 / 每道菜」 | **未確認**。CNFOOD-241 原始資料是**成品菜**的圖片，沒有份量資訊；標籤來自「書本章節 + 網路食譜 metadata」，推測偏向**每 100 g 可食部**或**每道菜平均值**兩者之一 `[C]` |
| 有無纖維 / 糖 / 鈉 | **未確認**。中國食物成分表本身含膳食纖維與糖，但模型是否輸出它們未見於任何公開摘要 `[C]` |
| 標籤是否為「量測值」 | **否**。DFood-TJ 作者明確批評 CNFOOD-241 這類標註屬「AI-estimated values or generic database averages」；JAFR 論文自述來自書本章節與網路食譜 metadata `[B]` |

> **行動項（不需下載權重，只需取回論文）：** V2 若要把該資料集的營養值寫進任何對外文件，**必須**先取得論文 Methods 的營養標籤表（欄位、單位、基準），否則會重複 V1 最不能犯的錯——寫出假精確的數字。取得方式：Elsevier API key（一行 curl）或館員/文獻代理。

### 5.4 與我們既有基準的相容性

我們的營養參照基準是 `fda_per100g_scaling`（TFDA/USDA 每 100 g，再依份量換算），且我們刻意保留「米/麵/麵粉用乾重、`udon`/`soba` 用可食部克數」等混合基準，並註明「不可固定成單一基準」。`[B：專案既有 pipeline 決策]`

→ 若日後要引用 CNFOOD-241 的營養值，**必須先把它的基準翻譯成我們的基準**，否則同一道菜會有兩套數字。這是工程上最容易出錯的地方。

---

## 6. 五維度對照（決定要不要導入的關鍵）

我們的五維度：**碳水 / 糖 / 纖維 / GI / 烹調方式**（`docs/MVP-範圍與UI設計.md`）。

| 維度 | 模型能給嗎 | 說明 | 只能靠誰 |
|---|---|---|---|
| **碳水** | ❌ 不能 | 權重只有 241 類分類頭，無回歸；營養標籤（若有）也不是模型的直接輸出 | **TFDA / USDA**（每 100 g）+ 我們的份量基準；型別推論模板菜色 |
| **糖（糖類）** | ❌ 不能 | 無此欄位。中國食物成分表雖含糖，但模型未輸出 | **營養師規則**或**成分分解**（由主食種類推估）＋ TFDA/USDA 原始成分 |
| **纖維** | ❌ 不能 | 公開摘要未見纖維欄位。DFood-TJ 有纖維，CNFOOD-241 未見 | **TFDA / USDA**（但已知缺陷：部分蔬菜被記為 0，見 `docs/data_provenance.md`） |
| **GI（升糖指數）** | ❌ 不能 | **GI 是食材/成分屬性，不是圖片可推得的量**；且 GI 需要以「可消化碳水」為分母、有加工條件差異 | **V1 恆為 Unknown**：`config/scoring_weights.yaml` 的 `dimension_bands.gi.points` 為**空陣列**、`gi` 權重保留位置但**不參與計分**；缺 GI 時以可用維度重新正規化並輸出 `degraded=true` 與原因，**不得由其他維度反推 GI**。日後由營養師顧問核定「成分 → GI」對照表補上 |
| **烹調方式（蒸/煮/炒/炸/烤…）** | ❌ 不能 | 烹調方式是**我們的規則維度**，由店名/型別/菜名推得（例：麵店＝水煮；便當＝可能有炸物） | **規則 + 型別推論**；必要時請營養師覆核 |

### 6.1 關鍵推論

> **導入視覺模型只會多出「我拍到的是哪一道菜」這個訊號，完全不會多出任何一個五維度的數值。**
> 五維度裡的四維（糖、纖維、GI、烹調方式）在「規則 + TFDA/USDA + 營養師」這條路上本來就必須自己建立；視覺模型若導入，唯一新增的是「辨識到菜色 → 查那份營養標籤表」，而那份表的授權是 NC、欄位不完整、基準不明。
>
> **所以「把權重換成 CNFOOD-241 就能修好五維度評分」這個原始假設，前提就是錯的。**

### 6.2 那麼缺的四維怎麼辦（V1 的真正解法／已落地為設定檔規則）

| 維度 | V1 解法 | 責任人 | 估時 |
|---|---|---|---|
| 碳水 | TFDA/USDA 每 100 g × 份量；份量基準寫進 `docs/data_provenance.md`（沿用既有 pipeline 決策） | 資料線 | 已完成（既有 pipeline） |
| 糖 | 只有設定檔 `nutrition.added_sugar_sources` 所列成分（sugar／honey／ketchup／chili_sauce／curry_roux／mayonnaise／mango）的碳水被計入「糖」，且為**下限估計**（soy_sauce／miso／braising_sauce 的碳水不計入，避免高估精緻糖） | 規則（`config/scoring_weights.yaml`） | 已於設定檔落地；**未經專家核定** |
| 纖維 | TFDA/USDA；已知部分蔬菜記為 0 → 在 provenance 標註為資料缺陷 | 資料線 | 已完成；待專家覆核 |
| GI | **V1 恆為 Unknown**：`dimension_bands.gi.points` 為**空陣列**、`gi` 權重保留位置但**不參與計分**；缺 GI 時以可用維度重新正規化並輸出 `degraded=true` 與原因，**不得由其他維度反推 GI** | 引擎線（規則） | 已於設定檔落地；日後由營養師顧問核定「成分 → GI」對照表補上 |
| 烹調方式 | 型別 + 菜名的規則表（設定檔 `cooking_rules`：油炸／滷／濃湯／炒／清蒸／涼拌／燒烤／其他，含油量懲罰與加成） | 引擎線（規則） | 已於設定檔落地；待專家覆核 |
| **五維度權重值** | **唯一來源 `config/scoring_weights.yaml`**（`version: scoring-v1-provisional-2026-11-29`、`source: 暫用值・待營養師顧問核定`）。權重 carbs 0.30／sugar 0.15／fiber 0.20／gi 0.15／cooking_method 0.20；燈號門檻 70／45。**這些數值是暫用值（未經營養師或專業人員核定）**；換檔即換行為，程式碼不得硬編碼；核定後升 `version` 並更新 `updated_at` | 設定檔 owner（引擎線） | 已落地（暫用值）；**待營養師顧問核定** |

> 這一節是本文對專案最實際的貢獻：**不論視覺模型做不做，§6.2 的六列都是 V1 必做，而且都跟 CNFOOD-241 無關。**
> 其中權重、GI 的處理方式、烹調方式規則與糖代理值**已於 `config/scoring_weights.yaml` 落地**；但因目前沒有營養師／醫師顧問（Gary 2026-11-29 回覆），全部為**暫用值**，對外揭露方式見 §10。

---

## 7. 與我們資料合約的對接（實測，非推測）

### 7.1 我們的現況

* 餐廳 176 筆，25 種 genre，四大模板菜色為 **便當 24 / 中式 22 / 日式 19 / 麵店 17**（合計 82 間，46.6%）`[A：由 data/ntufood-restaurants.json 統計]`
* 模板菜色是**型別推論**（`confidence = Estimated`），不是店家菜單；營養值來源 TFDA/USDA

### 7.2 CNFOOD-241 的 241 類與我們四大模板菜色的對應（用官方 class_name.xls 實測）

我們對 241 個官方菜名做了關鍵字掃描 `[A]`：

| 我們的模板菜色 | 店數 | CNFOOD-241 可對應的類別 | 判定 |
|---|---|---|---|
| **中式餐廳** | 22 | **約 220 類**（麻婆豆腐、地三鮮、糖醋里脊、魚香肉絲、宮保雞丁…） | ✅ **高度對應**。CNFOOD-241 本質就是中國菜資料集。 |
| **麵店** | 17 | 約 **9–10 類中式麵**（炸醬麵 id149、擔擔麵 id156、臊子麵 id157、紅燒牛肉麵 id161、西紅柿雞蛋麵 id152、炒麵 id158、酸辣粉 id150、河粉 id162、雞絲麵 id73、茄汁拌麵 id154）＋ 義大利麵 id153（西式） | ⚠️ **部分對應**。但我們的「麵店」與另一個 genre「拉麵店」（14 間）含日式拉麵/烏龍/蕎麥麵，**CNFOOD-241 完全沒有**。 |
| **便當** | 24 | 幾乎為 **0**。僅有 **煲仔飯 id240**；「飯」字類只有 1 類（煲仔飯），「粉蒸排骨/粉蒸肉」是菜不是飯 | ❌ **實質不對應**。便當常見的滷肉飯/雞排飯/排骨飯/魚香茄子飯… 全部不在 241 類內。 |
| **日式料理** | 19 | **0 類**。掃描 壽司/刺身/丼/天婦羅/燒肉/親子丼/唐揚/味噌/鰻魚 等日式關鍵字於 241 個官方菜名中**零命中** | ❌ **完全無對應** |

補充 `[A]`：241 類中含「飯/麵/粉/粥」的僅 **24 類**（9.9%），其餘 217 類為菜餚/肉/蔬菜/海鮮/點心。

### 7.3 覆蓋率估算（保守）

若日後真的導入視覺模型，用它去「補強」我們的模板菜色營養值：

| 口徑 | 估算 |
|---|---|
| 四大模板菜色 82 間中，能在 CNFOOD-241 找到合理對應的比例 | **約 39%**（中式 22 間全對 + 麵店 17 間中約 8–10 間部分對 + 便當/日式 ≈ 0） |
| 全部 176 間餐廳中能找到對應的比例 | **約 18%**（22/176） |
| 我們 pipeline 產出的 93 筆模板菜色（`meals.csv`）中能被覆蓋的比例 | **估 < 25%**（便當類模板菜色幾乎全無對應） |
| 五維度完整覆蓋（碳/糖/纖維/GI/烹調） | **0%**（模型只能補「辨識到哪道菜」＋至多 4 個巨量營養值） |

### 7.4 沒有對應時怎麼標可信度

我們既有規則（不可違反）：`confidence = Estimated`，`provenance_note` = 「依店家名稱與型別推論之代表性餐點，非店家實際菜單」。

日後若引入視覺模型，**建議**新增欄位（**在 DB 層，不影響既有 V1 欄位語意**）：

| 欄位 | 值域 | 說明 |
|---|---|---|
| `dish_match_source` | `type_inferred` / `cnfood241_model` / `manual` | 菜色來源 |
| `dish_match_confidence` | `High` / `Medium` / `Low` / `None` | 對應可信度 |
| `nutrition_source` | `TFDA` / `USDA` / `CNFOOD-241 model` / `type-inferred` | **營養值來源**（回應原任務「source 欄位怎麼標」） |
| `nutrition_basis` | `per100g_scaling` / `per_serving` | 基準 |
| `nutrition_confidence` | `High` / `Medium` / `Low` | 沿用既有 `confidence` 語意 |

規則建議：

* 對應不到 → 一律 `type_inferred` + `Low` + 維持 `Estimated`，**不因為「某個模型能辨識 241 類」就假設我們的菜色在裡面**
* 即使對應到，也要標 **`Medium` 起步**，理由：CNFOOD-241 的營養標籤是書本章節 + 網路食譜推得（非量測），且基準不明（§5.3）；我們自己的 TFDA 資料在「無完全對應時取最近似的 FDA sample 並在名稱加括號註明」這條規則下，其實**比** CNFOOD-241 的標籤更可追溯
* **V1 的 `Estimated` 標示不改成「模型推估」** —— 因為 V1 沒有模型；這是原任務第 5 題的答案：**維持 `Estimated` + `source = type-inferred`**

---

## 8. 三方案比較（重新定位為「視覺模型 / 訓練資料路線圖」）

> 原任務的三方案是「要不要用這個權重算評分」。依 Gary 的定位更正，評分路線已定（型別推論 + 規則），因此三方案改為「視覺模型這條線要不要走、怎麼走」。

| | **方案 A：V1 直接導入（離線預算表 / 裝置端跑模型）** | **方案 B：維持現狀（型別推論 + TFDA/USDA + 規則評分）** | **方案 C：把 CNFOOD-241 列入 V2 視覺模型訓練資料來源評估** |
|---|---|---|---|
| **工程量** | 高：需下載 1.7GB 權重 + 重建 RegNet-Y 網路 + 取得作者未公開的營養標籤表 + 做 241→我們菜色的對照表 + 校準基準 | **零**（維持既有 pipeline） | 低（本文件已完成 80%）；剩 20% = 取得論文 Methods 的營養標籤表 + 授權意見 |
| **離線可行性** | 技術上可行但不划算：fp32 權重 568MB、fp16 284MB、int8 約 142MB；作者自己的 iOS App 就要 **459MB** `[B]`（App Store） | ✅ 完美：Drift 資料包、裝置端算、不連 server | ✅ 對 V1 零影響（純文件層） |
| **資料量級** | 需 10.5GB 圖片（train 9.31 + val 1.15） | 0 | 只取 46KB `class_name.xls`；圖片「視需要再說」 |
| **與 V1 約束相容性** | ❌ 直接衝突：「不在 V1：拍照辨識」；體積與安裝包不合 V1 定位 | ✅ 完全相容 | ✅ 完全相容（V1 零改動） |
| **最終資料覆蓋率（對我們模板菜色）** | 估 **< 25%**（便當/日式無對應），且只能補巨量營養，**五維度完整覆蓋 0%** | 模板菜色 93 筆全覆蓋（型別推論）；營養值 100% 可追溯到 TFDA/USDA | V1 覆蓋率不變；為 V2 的視覺模型建立**有授權意識的候選清單** |
| **授權風險** | ❌ 高：圖片 NC、權重未授權、論文 NC、商用灰色地帶 | ✅ 無（ntufood 已取得作者書面同意） | ⚠️ 中：只要**不商用、不下載圖片**就無事件；寫文件時須標明限制 |
| **與「不寫假精確數字」的原則** | ❌ 危險：模型基準不明、標籤非量測 | ✅ 一致 | ✅ 一致 |
| **推薦度** | ★☆☆☆☆ **不推薦** | ★★★★★ **強烈推薦（V1 就走這條）** | ★★★★☆ **推薦（作為 roadmap 項，不列 V1 交付）** |

### 8.1 明確建議

* **V1 = 方案 B。** 這也是 §1 的定位更正、§6.2 的五維度解法、§11 拍板項共同指向的結論。
* **方案 C 以「roadmap 候選 + 授權清理紀錄」的形式保留**，不進 V1 交付、不排入初審工作量。
* **方案 A 在可預見的未來不成立**，除非同時滿足：(1) 拿到作者書面授權；(2) 取得營養標籤表與基準定義；(3) 業務上真的需要拍照辨識；(4) 接受數百 MB 的 App 體積。目前四項皆不成立。

---

## 9. 落地步驟

### 9.1 V1（不依賴 CNFOOD-241，與既有 pipeline 並行）

| # | 事項 | 負責 | 估時 | 備註 |
|---|---|---|---|---|
| 1 | 五維度**權重設定檔對齊**：沿用架構線已交付的 `config/scoring_weights.yaml`（**唯一**權重／門檻／換算常數來源，`version: scoring-v1-provisional-2026-11-29`、`source: 暫用值・待營養師顧問核定`），確認引擎只從該檔載入、程式碼不硬編碼 | 引擎線 | 0.5 天 | 檔案已存在；本項是**確認與對齊，不是新建** |
| 2 | **營養師／醫師顧問**：**目前沒有顧問**（Gary 2026-11-29 回覆）。本項改列「初審後待補」；初審期間以設定檔暫用值 + 文件揭露方式處理 | Gary 決（見 §11 第 4、6 項） | 待補 | 權重初值、GI 對照表、糖／烹調規則的**專家適切性評估**都卡在這裡 |
| 3 | 糖／纖維／GI／烹調方式的**規則草案與揭露語句**（含資料不足時的呈現語句）：由內部依設定檔既有規則撰寫，一律標記為**未經專家核定** | 資料線 + 引擎線 | 3–5 天 | 沿用「資料不足」而非捏造數字；**不得寫成已核定** |
| 4 | `source` 欄位落地（`nutrition_source`、`nutrition_basis`、`confidence`） | 資料線 | 1 天 | 見 §7.4 |
| 5 | 授權呈現：ntufood 來源標註（已在 `data/README.md`），TFDA/USDA 標註 | 資料線 | 0.5 天 | 已有，複查即可 |

### 9.2 V2（視覺模型評估，視資源而定）

| # | 事項 | 負責 | 估時 | 需要的授權 |
|---|---|---|---|---|
| 6 | 取回 JAFR 論文 Methods 全文，抄出**營養標籤表**（欄位、單位、基準、來源書名） | 文獻（Elsevier API key / 館員） | 0.5 天 | 論文的閱讀權（CC BY-NC 禁止改作，但閱讀/引用 OK） |
| 7 | 取得作者（Yihang Feng）對**權重**的書面授權意向 | Gary 發信 | 3–5 天 | 明確授權範圍（含能否商用） |
| 8 | 取得 Midea 對 **ChineseFoodNet 圖片**的商用授權報價／可行性 | Gary | 2–4 週 | 商業授權 |
| 9 | **評估我們自己的資料**：台大周邊 176 間餐廳拍照 + 人工標註（授權乾淨、域匹配） | 資料線 + 全員 | 見 §9.3 | 自有 |
| 10 | 若要走視覺模型：先做**離線評估**（不進 App）：在我們自己拍的資料上量測 top-1/top-5 與營養估計誤差 | 引擎線 | 2–3 週 | 需要步驟 6/9 的素材 |

### 9.3 取得與每類標註的工作量估算

| 項目 | 單位 | 估算 | 說明 |
|---|---|---|---|
| `class_name.xls`（241 菜名對照） | 1 個檔案 46KB | **已取得，0.5 小時** | 官方第一手，已驗 sha256 |
| CNFOOD-241 圖片下載 | 10.47 GB | 1–3 小時（視頻寬） | **不建議**：授權 NC，且便當/日式無對應 |
| **241 類營養標註**（份量 g + kcal + 蛋白/脂肪/碳水/纖維/糖/鈉） | 241 類 | **32–60 小時**（8–15 分/類，含查表與交叉檢核）；含烹調方式與基準定義與資深審核 → **60–90 小時** | 需具備中國食物成分表經驗者 |
| **我們自己的 93 筆模板菜色標註** | 93 筆 | **15–25 小時** | 這才是 V1 真正要花的；與 CNFOOD-241 無關 |
| 我們自己拍 176 間餐廳照片 + 標註 | 176 間 | **40–60 小時**（拍攝 2–3 天 + 標註） | 授權乾淨，V2 的推薦路徑 |

> **重點：V1 的標註成本取決於「我們的 93 筆模板菜色」，不是「CNFOOD-241 的 241 類」。** 導入視覺模型不會讓這個數字變小，只會多出授權與體積的風險。

---

## 10. 與企劃書敘事的對應（可直接貼回的段落）

> ⚠️ **前置說明**：`docs/NutriAccessAI_企劃書_合併版.md` **不在本工作區**（本工作區 `docs/` 只有 `MVP-範圍與UI設計.md` 與 `.gitkeep`；`git branch -a` 所有分支皆無此檔案）。因此下列 § 編號是依 Gary 指示所給，**必須在拿到企劃書本體後重新對齊段落位置**；段落文字本身可直接使用。
> （下方標題一律冠以「企劃書 §」，以免與本文章節編號混淆。）

> 📌 **Gary 2026-11-29 已拍板的三件事（已寫入下方所有可貼回段落）**
> 1. **CNFOOD-241 不寫進 V1 企劃書。** → 下方「企劃書 §15」段落已改為**不點名任何具體公開資料集**的版本；點名版另存為「V2 參考版（不貼進 V1 企劃書）」。
> 2. **視覺模型定位 V2。** → 下方所有「決賽階段」字樣改為「V2」。
> 3. **專家適切性評估維持待補。** → 不在初審前邀請外部專家；改以設定檔暫用值 + 文件揭露方式處理（見企劃書 §8.5／§19）。

### 建議的敘事主軸

> **V1 = 型別推論（Estimated）＋ 規則評分（權重為暫用值、示範性質）；視覺模型與訓練資料 = V2 規劃，V1 企劃書不點名任何具體公開影像資料集或模型權重。**

### 企劃書 §4.2（資料來源／資料涵蓋範圍）

```
V1 的餐廳資料來自 NTUFOOD 台大美食地圖（176 間，已取得原作者書面同意使用並標註來源），
菜色為「依店家名稱與型別推論之代表性餐點」，全部標示為 Estimated，不宣稱為店家實際菜單；
營養值以台灣食藥署（TFDA）與 USDA 開放資料為依據，並保留每項營養值的來源、基準與推估說明。
NTUFOOD 的「價位」為 1–5 級距而非金額，價格相關換算僅為序位代理值，不可用於實際花費預估。

營養評分採五維度（碳水／糖／纖維／GI／烹調方式）加權模型，權重設定以可版本控制的設定檔管理。
該權重目前為暫用值（尚未經營養師或專業人員核定），評分結果屬示範性質，
不可作為臨床或飲食建議依據；營養師顧問核定後將以設定檔升版更新。
V1 不進行拍照辨識，App 完全離線運作。
```

### 企劃書 §4.5（評分方法／排序／可及性）

```
燈號分數由五維度加權合成：每個維度先依設定檔的分段線性常數表換算成 0–1 子分數，
再以權重加權並正規化為 0–100 的燈號分數，依門檻（目前暫用值 70／45）輸出「適合／留意／少吃」。
GI 於 V1 恆為 Unknown，不參與計分；缺 GI 或其他維度時以可用維度重新正規化，
並於輸出標示資料不完整狀態與原因，不以其他維度反推 GI。

排序分數 S(u,m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C。
H 直接取自同一套燈號分數（不另立第二套營養分數），P 為由價位級距換算的可負擔性代理值，
D 為距離，F 為偏好符合度，C 為資料可信度；各分項先正規化至 0–1。
距離同時以硬條件形式呈現，不被分數吸收。

醫療硬限制優先於分數：過敏命中、已知醫療禁忌、超過每餐碳水上限或鈉上限者一律排除，
其結果不可被任何排序分數抵銷；限制值未設定者僅列入「待確認」。

可及性指數 PHFAI(u,x) = 100 × |A(u,x)| / |M(x)|：分母為生活圈內已收錄的餐點數，
分子為同時符合臨床硬限制與價格、距離、用餐時段等條件的餐點數；
每次輸出須同時附上分子、分母與資料覆蓋率，並分別呈現價格、距離、選擇、時段與資訊落差。

資料不足時一律回報「資料不足」，不以 0 分或 100 分代替；生活圈無可用資料時亦不輸出分數。
```

### 企劃書 §8.1（技術架構／離線策略）

```
V1 為純離線架構：Flutter（Android + Windows）、flutter_map + OpenStreetMap 地圖、
Drift 本機資料庫（資料包隨 App 發佈）、營養評分於裝置端計算，不連伺服器、不需帳號。
本階段不引入任何端上視覺模型，以確保離線可用性、啟動速度與安裝包大小，
並避免將「辨識結果」誤植為「營養事實」。
```

### 企劃書 §8.5（模型／評分方法）

```
營養評分使用可解釋的規則式五維度加權模型：
碳水與纖維來自 TFDA／USDA 營養參照並依份量基準換算；
糖以設定檔所列「添加糖來源成分」之碳水作代理值（下限估計）；烹調方式由規則表判定；
GI 於 V1 恆為 Unknown、不參與計分，缺 GI 時以可用維度重新正規化並標示資料不完整狀態。
每一維度的判定依據、權重與門檻皆記錄於同一份可版本控制的設定檔中，
換檔即換行為，不需改動程式碼。所有數字以估計範圍呈現，不顯示假精確值。
該權重目前為暫用值（未經營養師或專業人員核定），評分結果屬示範性質，
不可作為臨床或飲食建議依據；營養師顧問核定後將以設定檔升版更新。

照片辨識與自動營養估計列為 V2 階段的延伸規劃（見 §15／§19），
其資料來源與授權限制已於內部完成盤點，但 V1 企劃書不點名任何具體公開資料集或權重，
亦不計入 V1 的交付範圍。
```

### 企劃書 §15（未來規劃／roadmap）

> **依 Gary 2026-11-29 決定：CNFOOD-241 不寫進 V1 企劃書。以下為不點名的 V2 版本，可直接貼回。**

```
V2 階段規劃一項「拍照辨識 → 菜色辨識 → 營養標籤查詢」的延伸功能。
本階段已就公開影像数据集與公開模型權重的授權條件完成盤點，結論如下：
現有公開的中文菜影像数据集多為非商用授權（部分另含僅供學術研究免費使用的第三方來源），
公開發布的模型權重亦普遍未於發布平台宣告授權範圍。

因此 V2 的原則為：
（1）訓練資料以「自行採集之台大周邊餐廳影像 + 人工標註」為主軸，授權清晰且與使用情境相符；
（2）公開資料集僅作為非商用研究階段的參考，不進入產品、不進入版控；
（3）任何公開資料或權重若要進入商業化產品，皆須先完成商用授權確認；
（4）上述資料集與權重的具體名稱、授權條款與風險記錄，保留於內部評估文件，
     V1 企劃書不逐項列示。
```

<details>
<summary><b>V2 參考版（含具體資料集名稱與授權細節；<b>不貼進 V1 企劃書</b>，僅供內部 roadmap 文件或日後 V2 版本使用）</b></summary>

```
V2 階段規劃一項「拍照辨識 → 菜色辨識 → 營養標籤查詢」的延伸功能，
候選訓練資料來源已評估如下：
CNFOOD-241（241 類／191,811 張中國菜圖片，Mendeley Data DOI 10.17632/fspyss5zbb.1，
授權為 CC BY-NC 3.0，禁止商用；其中部分圖源自 ChineseFoodNet，僅供學術研究免費使用）。
公開的中文菜分類權重（RegNetY 系列，241 類分類）亦已查證：
其輸出僅為菜色分類，營養值係另行查表取得，且授權狀態未於發布平台宣告。

因此本階段採取的原則是：
（1）V1 不採用上述資料與權重；
（2）視覺模型的訓練資料以「自行採集之台大周邊餐廳影像 + 人工標註」為主軸，授權清晰且與使用情境相符；
（3）公開資料僅作為非商用研究階段的參考，並於文件中完整揭露其授權限制。
```

</details>

### 企劃書 §19（風險與限制／資料邊界）

```
資料與授權風險：
（1）本專案使用之餐廳清單為 NTUFOOD 公開資料集，已取得原作者書面同意並標註來源，不再散布；
（2）營養值來自 TFDA／USDA 開放資料，缺漏時回報「資料不足」而非填補推測值；
（3）任何公開影像或模型權重若用於後續開發，皆須先完成商用授權確認，
     本階段不使用 CC BY-NC 或授權未明之資料與權重。

專家適切性：
（1）本系統的五維度權重、門檻與各維度判定規則目前均為暫用值，尚未經營養師或專業人員核定；
（2）因此評分結果屬示範性質，不足以支撐臨床或飲食建議，對外呈現時須一併揭露此限制；
（3）GI 因無合法來源恆為 Unknown、不參與計分；缺 GI 或其他維度時以可用維度重新正規化並標示資料不完整狀態；
（4）營養師／醫師顧問的適切性評估列為初審後待補項目。

模型風險：
（1）以視覺模型推估營養值的誤差在公開研究中可達每盤 21%–55%，
     不足以支撐「精確營養值」之宣稱，故僅能作為使用者輸入之輔助建議；
（2）GI 與烹調方式屬成分與做法層面的屬性，無法由影像推得；GI 於 V1 恆為 Unknown、不參與計分，
      缺 GI 時以可用維度重新正規化並標示資料不完整狀態，烹調方式則由規則表與專家覆核提供；
（3）所有對外呈現之營養數字皆為估計範圍，並標示其信賴度與來源。
```

---

## 11. 待 Gary 拍板的事項（最終版）

### 11.1 已拍板（Gary 2026-11-29）

| # | 事項 | 決定 | 對文件的影響（已套用） |
|---|---|---|---|
| **1** | **CNFOOD-241 是否寫進 V1 企劃書／授權呈現方式** | **不寫進 V1 企劃書。** 企劃書 §15 改為不點名任何具體公開資料集的版本；點名版另存為「V2 參考版（不貼進 V1 企劃書）」的可摺疊區塊 | §10 敘事主軸、企劃書 §15 段落、§0 一頁結論 |
| **2** | **視覺模型何時進 roadmap** | **定位 V2。** 文中「決賽階段」統一改為「V2」 | §0、§1、§5.3 行動項、§8 方案 C、§9.2、§9.3、§10 |
| **3** | **專家適切性評估** | **維持待補。** 不在初審前邀請外部專家；改以設定檔暫用值 ＋ 文件揭露方式處理 | §6.2、§9.1 第 2／3 項、§10 企劃書 §8.5／§19（新增「專家適切性」段） |

### 11.2 仍待 Gary 拍板

| # | 事項 | 選項 | 建議 | 為何需要你決定 |
|---|---|---|---|---|
| **4** | **營養師／醫師顧問的安排**（時程與人選） | (a) 初審前聘請；(b) 初審後補；(c) 不聘 | **(b)** | Gary 已回覆**目前沒有營養師／醫師顧問**。因此 V1 的權重與 GI 對照表全部是**暫用值**，專家適切性評估只能列為初審後待補。這是 V1 的單一路徑瓶頸，與 CNFOOD-241 完全無關。**本項不影響 V1 交付，只影響對外揭露的強度。** |
| **5** | **CNFOOD-241 授權清案由誰發起** | (a) 你；(b) 委派 worker／顧問 | **(a)，但放到 V2 之後** | 需以機構／個人名義向 Yihang Feng 與 Midea 發信；成本低但對外代表專案，且 NC 解除可行性未知。**不應在 V1 期間消耗你的注意力。** |
| **6** | **日後 V2 版本是否要點名 CNFOOD-241** | (a) 不點名，維持通則表述；(b) 點名並附完整授權揭露 | **(b)，但需先完成第 5 項的授權可行性確認** | 企劃書目前是「V1 定位」。若日後擴寫 V2 段落，點名能讓授權風險敘述更具體；但在確認可否商用之前點名，等於自曝一個尚未解決的商業化阻礙。 |

**不需要你拍板、但已可直接執行的**：§9.1 的 1、3、4、5 項（設定檔對齊、規則與揭露語句、欄位 `source` 落地、授權複查）與 §9.2 的第 6 項（取回論文 Methods 的營養標籤表 —— 只影響文件正確性，不影響 V1）。

---

## 12. 附錄 A：CNFOOD-241 官方 241 類別清單

來源：CNFOOD-241 資料集內含的 `class_name.xls`（46,592 B，sha256 `39e3723e05cdfdfe919543c236be9d686f9522a2fac8503975320439406fec94`），Sheet1 恰為 241 列 × 3 欄。
授權：隨 CNFOOD-241 釋出，**CC BY-NC 3.0（不可商用）**，引用時須標示 CNFOOD-241 / Mendeley Data DOI 10.17632/fspyss5zbb.1。
（下方為 `id｜中文名｜英文名` 完整轉錄，僅作規劃與對照用。）

| id | 中文菜名 | English | id | 中文菜名 | English |
|---:|---|---|---:|---|---|
| 0 | 麻婆豆腐 | Mapo Tofu | 121 | 清炒虾仁 | Sauteed Shrimp meat |
| 1 | 家常豆腐 | Home style sauteed Tofu | 122 | 皮皮虾 | Pipi shrimp |
| 2 | 煎豆腐 | Fried Tofu | 123 | 扇贝 | Scallop in Shell |
| 3 | 豆腐花 | Bean curd | 124 | 生蚝 | Oysters |
| 4 | 臭豆腐 | Stinky tofu | 125 | 鱿鱼 | squid |
| 5 | 酸辣土豆丝 | Potato silk | 126 | 鲍鱼 | Abalone |
| 6 | 土豆泥 | Pan fried potato | 127 | 螃蟹 | Crab |
| 7 | 香煎土豆 | Pan fried potato | 128 | 炖甲鱼 | Turtle |
| 8 | 土豆焖豆角 | Braised beans with potato | 129 | 炒鳝鱼 | eel |
| 9 | 地三鲜 | Fried Potato, Green Pepper & Eggplant | 130 | 炒饭 | fried rice |
| 10 | 薯条 | French fries | 131 | 蛋包饭 | Omelette |
| 11 | 鱼香茄子 | Yu-Shiang Eggplant | 132 | 小笼汤包 | Steamed Bun Stuffed |
| 12 | 蒜泥茄子 | Mashed garlic eggplant | 133 | 烧麦 | Steamed Pork Dumplings |
| 13 | 肉末茄子 | Eggplant with mince pork | 134 | 家常早餐鸡蛋饼 | egg omelet |
| 14 | 辣白菜 | Spicy cabbage | 135 | 土豆鸡蛋饼 | Potato omelet |
| 15 | 醋溜白菜 | Sour cabbage | 136 | 鸡蛋灌饼 | Egg pie cake |
| 16 | 上汤娃娃菜 | Steamed Baby Cabbage | 137 | 卤蛋 | Marinated Egg |
| 17 | 手撕包菜 | Shredded cabbage | 138 | 荷包蛋 | Poached Egg |
| 18 | 蚝油生菜 | Sauteed Lettuce in Oyster Sauce | 139 | 葱花手抓饼 | Pine cake with Diced Scallion |
| 19 | 炒青菜 | Saute vegetable | 140 | 芝麻烧饼 | Sesame seed cake |
| 20 | 炒空心菜 | tumis kangkung | 141 | 肉夹馍 | Chinese hamburger |
| 21 | 蒜蓉油麦菜 | Lettuce with smashed garlic | 142 | 韭菜盒子 | Leek box |
| 22 | 清炒菠菜 | Sauteed spainch | 143 | 南瓜紫薯馒头 | steamed bun with purple potato and pumpkin |
| 23 | 炒豆芽 | Sauteed bean sprouts | 144 | 馒头 | steamed bun |
| 24 | 炒蚕豆 | Sauteed broad beans | 145 | 包子 | Steamed stuffed bun |
| 25 | 毛豆炒肉 | Soybean with pork | 146 | 南瓜饼 | Pumpkin pie |
| 26 | 蚝油西兰花 | Broccoli with Oyster Sauce | 147 | 披萨 | Pizza |
| 27 | 香煎藕盒 | Deep Fried lotus root | 148 | 油条 | Deep-Fried Dough Sticks |
| 28 | 莲藕 | Lotus root | 149 | 炸酱面 | sauteed noodles with minced meat |
| 29 | 凉拌西红柿 | Tomato salad | 150 | 重庆酸辣粉 | Chongqing Hot and Sour Rice Noodles |
| 30 | 鸡鸭胗 | Gizzard | 151 | 凉拌凉面 | Cold noodles |
| 31 | 凉拌木耳 | Black Fungus in Vinegar Sauce | 152 | 西红柿鸡蛋面 | Noodles with egg and tomato |
| 32 | 口水黄瓜 | Cucumber in Sauce | 153 | 肉酱意大利面 | spaghetti with meat sauce |
| 33 | 花生米 | peanut | 154 | 茄汁拌面 | Noodles with tomato sauce |
| 34 | 凉拌海带丝 | Seaweed salad | 155 | 凉皮 | Cold Rice Noodles |
| 35 | 拔丝山药 | Chinese Yam in Hot Toffee | 156 | 担担面 | Sichuan noodles with peppery sauce |
| 36 | 清炒山药 | Fried Yam | 157 | 臊子面 | Qishan noodles |
| 37 | 干煸豆角 | Fried beans | 158 | 炒面 | fried noodles |
| 38 | 蚝油杏鲍菇 | Oyster mushroom | 159 | 饺子 | Dumplings |
| 39 | 酿苦瓜 | stuffed bitter melon | 160 | 玉米棒 | Corn Cob |
| 40 | 炒苦瓜 | sauteed bitter melon | 161 | 红烧牛肉面 | Braised beef noodle |
| 41 | 虎皮青椒 | pepper with tiger skin | 162 | 河粉 | fried rice noodles |
| 42 | 凉拌腐竹 | Yuba salad | 163 | 肠粉 | Steamed vermicelli roll |
| 43 | 炒花菜 | fried cauliflower | 164 | 鲜肉小馄饨 | Pork wonton |
| 44 | 松仁玉米 | Sauteed Sweet Corn with Pine Nuts | 165 | 煎饺 | Fried Dumplings |
| 45 | 香菇青菜 | Sauted Chinese Greens with Mushrooms | 166 | 汤圆 | Tang-yuan |
| 46 | 椒盐蘑菇 | Spiced mushroom | 167 | 小米粥 | Millet congee |
| 47 | 芹菜香干 | Celery and tofu | 168 | 红薯粥 | Sweet potato porridge |
| 48 | 西芹百合 | Sauteed Lily Bulbs and Celery | 169 | 凉拌海蛰 | Jellyfish |
| 49 | 韭菜炒香干 | Leak and tofu | 170 | 皮蛋瘦肉粥 | Minced Pork Congee with Preserved Egg |
| 50 | 西红柿炒鸡蛋 | Scrambled egg with tomato | 171 | 大米粥 | Rice porridge |
| 51 | 韭菜炒鸡蛋 | Scrambled Egg with Leek | 172 | 米饭 | Rice |
| 52 | 黄瓜炒鸡蛋 | Scrambled Egg with cucumber | 173 | 紫菜包饭 | Laver rice |
| 53 | 鸡蛋羹 | Steamed egg custard | 174 | 石锅饭 | Stone pot of rice |
| 54 | 猪肝 | Pork liver | 175 | 乌鸡汤 | Black bone chicken soup |
| 55 | 猪耳朵 | Pig ears | 176 | 鲫鱼豆腐汤 | Crucian and Bean Curd Soup |
| 56 | 叉烧 | roast pork | 177 | 疙瘩汤 | Dough Drop and Assorted Vegetable Soup |
| 57 | 粉蒸排骨 | Steamed pork with rice powder | 178 | 酸辣汤 | Hot and Sour Soup |
| 58 | 糖醋排骨 | Sweet and sour spareribs | 179 | 萝卜排骨汤 | Pork ribs soup with radish |
| 59 | 海带炖排骨 | Braised spareribs with kelp | 180 | 西红柿鸡蛋汤 | Tomato and Egg Soup |
| 60 | 可乐鸡翅 | Cola Chicken wings | 181 | 西湖牛肉羹 | West Lake beef soup |
| 61 | 泡椒凤爪 | Chicken Feet with Pickled Peppers | 182 | 莲藕排骨汤 | Lotus Root and Rib soup |
| 62 | 红烧鸡爪 | Chicken Feet with black bean sauce | 183 | 紫菜蛋花汤 | Seaweed and Egg Soup |
| 63 | 口水鸡 | Steamed Chicken with Chili Sauce | 184 | 海带豆腐汤 | Seaweed tofu soup |
| 64 | 烧鹅 | Roast goose | 185 | 玉米排骨汤 | Corn and sparerib soup |
| 65 | 白斩鸡 | Boiled chicken | 186 | 菠菜猪肝汤 | Spinach and pork liver soup |
| 66 | 大盘鸡 | Saute Spicy Chicken | 187 | 罗宋汤 | Borsch |
| 67 | 香菇蒸鸡 | Steamed Chicken with Mushroom | 188 | 银耳汤 | White fungus soup |
| 68 | 黄焖鸡 | chicken braised with brown sauce | 189 | 冬瓜汤 | White gourd soup |
| 69 | 豉油鸡 | Soy sauce chicken | 190 | 酱汤 | Miso soup |
| 70 | 辣子鸡 | Spicy Chicken | 191 | 毛血旺 | Duck Blood in Chili Sauce |
| 71 | 宫保鸡丁 | Kung Pao Chicken | 192 | 夫妻肺片 | Pork Lungs in Chili Sauce |
| 72 | 三杯鸡 | Stewed Chicken with Three Cups Sauce | 193 | 麻辣香锅 | Spicy pot |
| 73 | 鸡丝、鸡丝面 | Shredded chicken | 194 | 黄金如意肉卷 | Golden meat rolls |
| 74 | 炸鸡腿 | Fried chicken drumsticks | 195 | 蛋糕 | Chiffon Cake |
| 75 | 啤酒鸭 | Beer duck | 196 | 蛋挞 | Egg Tart |
| 76 | 腰花 | Scalloped pork or lamb kidneys | 197 | 面包 | Bread |
| 77 | 红烧肉 | Braised pork | 198 | 牛角包 | Croissant |
| 78 | 红烧牛肉 | Braised beef | 199 | 吐司 | toast |
| 79 | 酱牛肉 | Beef Seasoned with Soy Sauce | 200 | 饼干 | Biscuits |
| 80 | 西红柿牛腩 | Sirloin tomatoes | 201 | 曲奇饼干 | cookies |
| 81 | 土豆炖牛腩 | Stewed sirloin potatoes | 202 | 苏打饼干 | Soda biscuit |
| 82 | 杭椒牛柳 | Sauteed Beef Fillet with Hot Green Pepper | 203 | 双皮奶 | Double skin milk |
| 83 | 梅菜扣肉 | Pork with salted vegetable | 204 | 冰激凌 | ice cream |
| 84 | 回锅肉 | Double cooked pork slices | 205 | 鸡蛋布丁 | Egg pudding |
| 85 | 猪肉炖粉条 | Braised Pork with Vermicelli | 206 | 冰糖雪梨 | Sweet stewed snow pear |
| 86 | 水煮肉片 | Boiled Shredded pork in chili oil | 207 | 水果沙拉 | Fruit salad |
| 87 | 糖醋里脊 | Fried Sweet and Sour Tenderloin | 208 | 萝卜炖牛肉 | Beef stew with radish |
| 88 | 咕噜肉 | Cripsy sweet & sour pork slices | 209 | 北京烤鸭 | Beijing Roast Duck |
| 89 | 锅包肉 | Pot bag meat | 210 | 蛋蒸肉饼 | Egg steamed meat pie |
| 90 | 农家小炒肉 | Shredded Pork with Vegetables | 211 | 干炸带鱼 | dry fried hairtail |
| 91 | 培根金针菇卷 | Tiger lily buds in Baconic | 212 | 干锅肥肠 | Griddle Pork Intestines |
| 92 | 京酱肉丝 | Sauteed Shredded Pork in Sweet Bean Sauce | 213 | 菊花鱼 | Chrysanthemum fish |
| 93 | 豆角肉丝 | Shredded pork with bean | 214 | 粉蒸肉 | Steamed pork with rice powder |
| 94 | 酱焖猪蹄 | Braised pig feet with soy sauce | 215 | 南瓜粥 | Pumpkin porridge |
| 95 | 肚丝 | Tripe | 216 | 小鸡炖蘑菇 | Braised mushroom with chicken |
| 96 | 青椒肉丝 | Shredded pork and green pepper | 217 | 柠檬鸡爪 | Lemon chicken feet |
| 97 | 鱼香肉丝 | Yu-Shiang Shredded Pork | 218 | 溜肉段 | Sliced meat |
| 98 | 木耳炒肉丝 | Braised Fungus with pork slice | 219 | 蒜苗炒肉 | Stir-fried Pork with Garlic |
| 99 | 木须肉 | Sauteed Sliced Pork,Eggs and Black Fungus | 220 | 辣椒酿肉 | Stuffed Pork with Chillies |
| 100 | 莴笋肉丝 | Lettuce shredded meat | 221 | 香煎鲫鱼 | Pan-fried Crucian Carp |
| 101 | 蚂蚁上树 | Sauteed Vermicelli with Spicy Minced Pork | 222 | 俄式红菜汤 | Russian red cabbage soup |
| 102 | 孜然羊肉 | Fried Lamb with Cumin | 223 | 干锅菜花 | Dry-aged Cauliflower |
| 103 | 羊肉串 | Lamb shashlik | 224 | 醪糟鸡蛋 | Poached Egg in Fermented Glutinous Rice Soup |
| 104 | 葱爆羊肉 | Sauteed Sliced Lamb with Scallion | 225 | 红糖冰粉 | Brown sugar ice powder |
| 105 | 红烧狮子头 | Stewed Pork Ball in Brown Sauce | 226 | 麻花 | Twist |
| 106 | 酸菜鱼 | Boiled Fish with Picked Cabbage and Chili | 227 | 腊肉 | Preserved meat |
| 107 | 烤鱼 | grilled fish | 228 | 咖喱鸡块 | Curry Chicken Nuggets |
| 108 | 糖醋鲤鱼 | Sweet and sour fish | 229 | 手撕鸡 | Shredded chicken |
| 109 | 松鼠桂鱼 | Sweet and Sour Mandarin Fish | 230 | 椰子鸡 | Coconut Chicken |
| 110 | 红烧带鱼 | Braised Hairtail in Brown Sauce | 231 | 羊肉汤 | Goat Meat Soup |
| 111 | 剁椒鱼头 | Steamed Fish Head with Diced Hot Red Peppers | 232 | 蒜泥白肉 | Sliced Boiled Pork with Garlic Sauce |
| 112 | 水煮鱼 | Fish Filets in Hot Chili Oil | 233 | 炸鲜奶 | Fried milk |
| 113 | 清蒸鲈鱼 | Steamed Perch | 234 | 白灼大虾 | scalded prawns |
| 114 | 芝士虾球 | Cheese Shrimp Meat | 235 | 清蒸小黄鱼 | Steamed small yellow croaker |
| 115 | 虾仁西兰花 | Shrimp broccoli | 236 | 蒜蓉虾尾 | Shrimp tail with garlic |
| 116 | 油焖大虾 | Braised Shrimp in chili oil | 237 | 凉拌毛豆 | edamame beans |
| 117 | 香辣虾 | Spicy shrimp | 238 | 糖油粑粑 | Sugar oil cake |
| 118 | 香辣小龙虾 | Spicy crayfish | 239 | 凉拌皮蛋 | Preserved egg salad |
| 119 | 水晶虾饺 | Shrimp Duplings | 240 | 煲仔饭 | clay pot rice |
| 120 | 蒜茸粉丝蒸虾 | Steamed shrimp with garlic and vermicelli |  | |  |

---

## 13. 附錄 B：證據與查證紀錄

查證日期：**2026-11-29**（全部為 `[A]` 第一手，除非另標）

| 項目 | 取得方式 | 結果 |
|---|---|---|
| HF model metadata | `GET https://huggingface.co/api/models/YihangF/chinese-food-classifier-weights` | 200；無 license tag；downloads=0 |
| HF file tree | `GET .../tree/main?recursive=true` | 2 個檔案；`.pt` = 1,707,816,150 B |
| HF model card | `GET .../raw/main/README.md` | **404** |
| HF 檔案 header | `HEAD .../resolve/main/SEP12_y32-1_state_best.pt` | `accept-ranges: bytes`；`x-linked-size`；sha256 `19eec655…` |
| 檔頭（zip 確認） | `GET -r 0-63` | `PK\x03\x04`；第一 entry `…/data.pkl` |
| 檔尾（中央目錄） | `GET -r -65536` | EOCD；1,308 entries；CD offset 1,707,715,128 |
| checkpoint pickle | `GET -r 0-177000` + 自訂 Unpickler | epoch 28 / 472 keys / `fc [241,3712]` / FocalLoss / best_val_acc 0.8499 |
| Mendeley dataset metadata | `GET https://data.mendeley.com/public-api/datasets/fspyss5zbb` | `data_licence` = CC BY NC 3.0；3 個檔案與 sha256 |
| 241 類別清單 | `GET .../file_downloaded`（class_name.xls）→ xlrd | 241 列；sha256 與官方一致 |
| Kaggle model metadata | `GET https://www.kaggle.com/api/v1/models/list?search=chinese dish nutrient` | licenseName=MIT；8,115,409,418 B；fineTunable=true |
| 論文授權 | `GET https://api.elsevier.com/content/article/doi/10.1016/j.jafr.2025.101733` | `license` = CC BY-NC 4.0；OA=true |
| 論文摘要/Highlights | `GET https://r.jina.ai/https://www.sciencedirect.com/science/article/pii/S2666154325001048` | Highlights + Abstract（Methods 全文仍被 captcha 阻擋） |
| 論文全文（其他路徑） | Elsevier `view=FULL` | **401 Invalid API Key** → Methods 全文未取得 |
| 論文全文（其他路徑） | `api.elsevier.com/…?httpAccept=text/plain` | 400 invalid view |
| DFood-TJ | `https://www.nature.com/articles/s41597-026-07334-9` | 全文可讀；CC BY-NC-ND 4.0；營養欄位與誤差數字 |
| PLOS ONE 佐證 | `https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0358248` | 明文「distributed under the CC BY-NC 3.0 licence」 |
| App Store | `https://apps.apple.com/us/app/chinesedishnutrientestimation/id6742421042` | 459 MB；iOS 18+；作者 Yihang Feng |
| 我們的 genre 統計 | `data/ntufood-restaurants.json` | 176 筆；便當 24 / 中式 22 / 日式 19 / 麵店 17 |

### 本次**未**取得（若後續需要，必須補）

1. **JAFR 論文的 Methods 全文**（營養標籤表欄位、單位、基準、來源書名）— 需 Elsevier API key 或文獻代理
2. **Kaggle 模型內含的檔案清單**（該 API 端點對未認證請求回 404／HTML）— 需 Kaggle 帳號
3. **CNFOOD-241 圖片中「源自 ChineseFoodNet 的那批」的確切比例** — 官方僅文字說明「some of the images」，未提供清單
4. **中文植物名與台灣常見菜色的對應表** — 需自行建立（收錄 241 類中的 220 類為中國大陸菜名，含大量台灣不常見的菜）

---

## 14. 一句話總結

> **CNFOOD-241 是一份品質不錯但明確「不可商用」的中國菜影像数据集；它的公開權重只有 241 類分類頭、沒有營養回歸層、授權未宣告；它對我們的便當與日式模板菜色幾乎零覆蓋；而我們的五維度缺的四維（糖、纖維、GI、烹調方式）本來就必須靠 TFDA／USDA 與營養師規則——與這個模型無關。**
> **所以：V1 不導入、權重不下載、圖片不下載；把它寫成 roadmap 候選並附上授權限制即可；真正該馬上推動的是「權重設定檔的正確對齊」與「專家適切性評估的安排」——目前沒有營養師／醫師顧問，V1 的權重與 GI 皆為暫用值。**
