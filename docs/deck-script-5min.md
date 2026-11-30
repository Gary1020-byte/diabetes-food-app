# NutriAccess AI — 5 分鐘講稿（含 Demo App 段落）

對應 Gary 的五頁簡報（Cover／Motivation／How it works／Experimental design／Outcomes），在其後接 Demo App 實機。
總長約 **680 字**，中等語速（140 wpm）約 **4 分 50 秒**；若要壓到剛好 5 分鐘，把括號內的補充句略過即可。

---

## 逐字稿（照唸；時間軸已標）

### 0:00–0:30 ｜ Slide 1 Cover
> Hi everyone. This is **NutriAccess AI** — a personalized food navigation system that makes healthy eating more practical and accessible.
> In the next five minutes I'll cover the problem we're solving, how the system actually works, how we plan to test it, what we already measured — and then I'll show you the app running on a real phone screen.

### 0:30–1:15 ｜ Slide 2 Motivation and Innovation
> Say your doctor tells you to eat less sugar, oil and salt. It sounds simple, right?
> But at lunch you may be wondering: what can I eat? Where is something healthy nearby? Is it affordable? Does it taste good? And how much of my day does this search cost me?
> And even when you find something, you usually don't know what's actually in it.
> That's the gap we're trying to close — and it has three parts.
> First, a **personalized dish list** that matches your health needs.
> Second, a measure of **how accessible** those meals are in the real world.
> Third, a system that **adapts to your feedback** over time.

### 1:15–2:20 ｜ Slide 3 From Real World Food to Digital Intelligence
> So how does it work?
> It starts with data we can obtain legally and reproducibly: **176 restaurants** with their structured fields — name, area, type, price tier, coordinates — with the data owner's written permission — plus Taiwan's **per-100-gram food composition database** for nutrition. From those we derive **93 representative dishes per restaurant type**.
> I want to be precise about one thing: **we do not use food images or restaurant menus in V1**, and we do not run a vision model. Images and menu parsing are our **V2** step, and we chose to leave them out rather than fake them.
> Now the core. First we **filter out** any dish that violates a hard clinical constraint — allergies, contraindications — so no amount of score can buy them back. Then we **rank** what survives by nutrition, distance, price tier and your preferences. Personalisation is explicit and transparent: you pick life-style goals, and we compose device-side weights from a documented mapping.
> The result is a **food map with a traffic light** — but always with the word next to the colour, never colour alone.
> Finally, we measure whether the system is **workable**, and use that feedback to improve it.

### 2:20–3:10 ｜ Slide 4 Experimental Design
> To see whether this actually helps, we plan a **six-week pilot with two groups** — university students, and patients with type 2 diabetes — working with dietitians and physicians.
> Three weeks of usual eating, then three weeks of AI-assisted eating. We collect weekly feedback and adjust the recommendation model, then compare before and after.
> To be clear about status: this study is **planned**. There is **no IRB approval yet**, and our participants will be simulated until that is in place.

### 3:10–3:50 ｜ Slide 5 Outcomes and Validation
> We evaluate three areas.
> **Behaviour**: can users follow dietary advice better, spend less time choosing meals, and accept our recommendations?
> **Health outcomes**: nutrition goal attainment, body composition, glucose indicators and safety.
> **Model validation**: nutrient estimation accuracy, recommendation safety, and fixed versus adaptive weights.
> We also validate **PHFAI** — our Personalized Healthy Food Accessibility Index — whether it reflects the real difficulty of reaching suitable meals.
> What we have measured so far is execution and internal consistency, not clinical benefit. And the numbers I'm about to show you are under **provisional weights with type-inferred dishes** — they are not clinical evidence.

### 3:50–4:45 ｜ Demo App（App 實機三段：地圖 → 側邊欄 → 搜索）
> Let's look at it. This is the app running on an Android device.
> The map is centred on the campus; every pin is one restaurant. **Amber means caution, green means suitable** — and notice the word is always printed next to the colour, because the score is only a provisional estimate.
> The drawer holds my conditions and the explanations, and I can filter by distance, price tier, cuisine and light.
> Now the part I like most — typing **"ramen"** narrows **111 matching shops down to 10**, and the pins update live.
> Two honesty notes: the dishes are **type-inferred placeholders, not real menus**, and the weights are **provisional — no dietitian or physician has signed off**. Everything runs **offline**: no patient data, nothing uploaded.
> (Under the hood, the same engine scores the app and the research layer: **zero difference across 93 dishes, 176 restaurants and 8 start points**.)

### 4:45–5:00 ｜ 收尾
> So: a personalized map that tells you where the acceptable meals actually are, honestly labelled, and a plan to test whether that helps.
> Thank you — I'm happy to take questions, and the code and every measurement we just mentioned are public.

---

## 兩個必須調整的地方（誠實，建議改簡報或用講稿版本）

**① Slide 3 第一、二句**：你的原文是「we collect food images, restaurant menus, and data from food composition databases」＋「we use AI to identify ingredients and cooking methods」——**V1 沒有做圖片、沒做菜單辨識、沒跑視覺模型**；我們用的是 NTUFOOD 的結構化欄位（作者書面同意）＋食藥署每 100g 營養資料，93 道菜色是**依型別推論**的代表性餐點；圖片與菜單解析是我們的 **V2** 路線（`docs/cnfood241_plan.md`）。
　→ 講稿已照實改成上面那段；建議簡報文字也改成「we collect structured restaurant data and food composition data」，把 image/menu 移到 V2 或未來工作那一頁。**評審會去看 repo**，講簡報與程式碼不一致是最容易失分的地方。

**② Slide 2 第三點「learns from your feedback」**：V1 的個人化是**明示的目標式權重**（8 個生活化目標 → 裝置端權重合成，設定檔可追溯），**不是從回饋學出來的權重**；回饋學習是後續步驟。→ 講稿已寫成 "explicit and transparent: you pick life-style goals, and we compose device-side weights from a documented mapping"；若簡報要保留 "learns from your feedback"，建議加 "planned"。

**③ 兩個容易在問答被追問的點**（講稿已先講，但被問到要照實答）：
- 專家適切性評估：**目前尚未確認顧問**，所以初審**不主張**該指標結果（企劃書 §8.2 明載）
- 患者與 IRB：**規劃中、無 IRB**；所有病歷都是**合成**情境（25 組）

---

## 現場可能被問到的 8 題（照實答的版本）

| 問題 | 照實回答 |
|---|---|
| 你們的菜色資料從哪來？ | 176 間餐廳的 NTUFOOD 結構化欄位（作者書面同意使用、不得再散布）＋食藥署每 100g 營養基準；93 道菜色是**依店名與型別推論**的代表性餐點，**不是店家實際菜單**；金額沒有 → 預算用**價位級距**換算，營業時間沒有 → Time Gap 恆為「資料不足」 |
| 權重誰定的？ | **暫用值**，集中在一個設定檔（`config/scoring_weights.yaml`），可追溯版本；**沒有營養師／醫師顧問在案**，專家適切性評估列為初審後待補 |
| 為什麼沒有圖片辨識？ | 刻意不做：資料授權與可重現性不足，所以把影像與菜單解析放 V2，寧可少講也不假裝有 |
| 你們評過臨床效果了嗎？ | **沒有**。已測的是「方法可執行、可重現、報���規則正確」：200 組案例、臨床硬限制違反率 0／1388、未知資訊辨識率 1.0、Top-K 0.975、重複輸入一致性 1.0、PHFAI 中位 22.41、資料不足 25 筆回字串；**這些不是臨床驗證** |
| PHFAI 是什麼？ | Personalized Healthy Food Accessibility Index：把某起點周邊「能不能吃到合適的餐點」拆成 Price／Distance／Choice／Time／Information 五個缺口；**Time Gap 恆為資料不足**（無營業時間）、**Information Gap 恆 100%**（GI 全缺 → 全部降級評估）；中位 22.41 是**已收錄資料範圍內**的可近性，不是地區健康飲食供給的代表值 |
| 個人化怎麼做？ | 目標式：勾 8 個生活化目標（少油／少鹽／少糖／清淡／想減脂…）→ 依文件化的 mapping 合成**裝置端**權重 → 影響燈號、排序與 PHFAI；全程離線、不連後端、不需帳號 |
| App 跟研究層會不會不一致？ | 不會：兩端共用同一份權重設定檔與同一份離線資料包；parity 檢查涵蓋 93 菜色／176 餐廳／8 起點，**差異 0 筆**（`reports/dart_engine_parity.md`） |
| 你們有真實使用者嗎？ | **沒有**：目前全是**合成**病歷情境（25 組），無 IRB、未招募患者；使用者測試與六週試點是決賽前的計畫 |

---

## 交付小抄
- Demo 段用已錄好的 `03_flutter_app.mp4`（41.9 秒，三段：地圖 → 側邊欄 → 搜尋「拉麵」111→10）＋ `02_web_demo_combined.mp4`（桌機＋手機）作備援；口播照上面逐字稿，**別臨場重錄**（會不同步）
- 30 秒版口播稿（另有中文／英文）見 `demo-script-30s.md`
- 數字出處：企劃書 §8.2／§8.3、`reports/sample_results.md`、`reports/dart_engine_parity.md`；講稿裡的每個數字都可對到這些檔案
- 收尾那句「code and every measurement are public」指兩個 public repo：主專案 ＋ 送件材料 repo（連結見 README）
