# NutriAccess AI 設計系統（Recipe Keeper 契約）— 對照與實作規則

> 權威契約：`/home/gary/services/open-design/.od/projects/698fab0e-8847-4194-9405-e39a2ab54fdd/DESIGN.en.md`
> （Gary 親手寫的 Recipe Keeper 設計系統；繁中版 `DESIGN.md` 的**字體權重敘述較舊，一律以 en 版為準**。）
>
> 本文件是三波改造中的**第一波（設計系統）**的交付說明，同時是**後兩波（Flutter 畫面／Web 示範線）的施工規範**與**驗收清單**。

---

## 0. 一句話

Gary 的指示是「用那份 design.en.md 把我整個 App 的**配色、邏輯、按鈕**全部重做」＋「把糖尿病 App 套上這套設計系統」。
因此第一波只做一件事：**把這套設計系統變成糖尿病 App 的唯一真實來源**（Single Source of Truth）。

| 產出 | 檔案 | 角色 |
|---|---|---|
| Flutter 主題 | `app/lib/ui/theme.dart` | App 端所有 token（顏色／字級／間距／圓角／動效／元件主題） |
| Web token 表 | `app/assets/design_tokens.css` | Web 示範線端所有 token（同名、同值） |
| 綁定字型 | `app/assets/fonts/` | Baloo 2／Nunito／Noto Sans TC，子集化後本機自足 |
| 對照文件 | `docs/design-system-recipe-keeper.md`（本檔） | 契約 → 實作對照、偏差清單、施工規則、驗收清單 |

兩端 token 由 `python scripts/extract_app_glyphs.py tokens` 自動比對，**必須 0 mismatch**。
字型由 `python scripts/extract_app_glyphs.py build` 重建，缺字由 `... verify` 檢查，**必須 0 缺字**。

---

## 1. 契約條文 → 實作位置（逐節對照）

| 契約條文 | 內容摘要 | Flutter 端 | Web 端 |
|---|---|---|---|
| §1 | 一句話系統描述：暖米白紙底＋單一橘紅＋純黑膠囊 CTA＋圓角軟插畫 | `DsColors.bg` / `DsColors.accent` / `DsColors.cta` | `--bg` / `--accent` / `--cta` |
| §2.1 | 六個核心色 token | `DsColors.bg/surface/fg/muted/border/accent` | `--bg` / `--surface` / `--fg` / `--muted` / `--border` / `--accent` |
| §2.2 | 衍生色與語意色 | `DsColors.accentSoft/accentDeep/surfaceSunk/inkSoft/good/star/leaf/apricot/lilac/sky/coral/mapTone/cta/ctaHover/ctaActive/onWhite/borderStrong` | 同名 CSS 變數 |
| §2.2 | **唯一的綠**（`--good`＝開關 on） | `DsColors.good` | `--good` |
| §2.2 | 燈號語意色（**本專案新增，見偏差 ①**） | `DsLight.good/caution/avoid/neutral` | `--light-good` / `--light-caution` / `--light-avoid` / `--light-neutral` |
| §2.3 | 量測對比（WCAG） | 見 §5 對比表 | 同左 |
| §2.4 | 色彩紀律：一畫面最多兩個橘紅物件 | 施工規則見 §8.1 | 施工規則見 §8.2 |
| §3 | 字體角色（Display / Body）與自架字型 | `DsFonts.display/body/chinese` + `app/pubspec.yaml` 的 `fonts:` | `--font-display` / `--font-body` + `@font-face` |
| §3.1 | 字級階梯（14 級） | `DsType.*` ＋ `buildTextTheme()` | `--type-*` |
| §4 | 間距與圓角階梯 | `DsSpacing.*` / `DsRadii.*` | `--pad-*` / `--gap` / `--inset` / `--r-*` |
| §5 | 裝置外框與版面（390×844） | **不移植**（見偏差 ⑧） | **不移植** |
| §6 | 互動狀態（hover／active／focus-visible／switch／sheet）與唯一動效曲線 | `DsButtons.*` / `DsSwitches.*` / `DsSheets.*` / `DsMotion.*` / `DsFocus.*` | `--ease` / `--dur-*` / `--switch-*` / `--focus-ring` |
| §7 | 元件清單 | `buildAppTheme()` 的元件主題 ＋ `DsButtons/DsCards/DsChips/DsInputs/DsSheets` | `--cta-height` / `--shadow-card` 等（下一波寫 class） |
| §8 | 影像與資產規則 | 不適用（無相片）＋ 字型資產自足 | 同左 |
| §9 | 禁用清單 | §8.1 施工規則 | §8.2 施工規則 |
| §10 | 對參考設計的已知偏差 | 本專案偏差清單見 §6 | 同左 |

---

## 2. 色彩（契約 §2）

### 2.1 Token 對照表（Dart ↔ CSS，值完全相同）

| CSS 變數 | 值 | Dart | 用途 |
|---|---|---|---|
| `--bg` | `#fbf6ee` | `DsColors.bg` | App／頁面底色 |
| `--surface` | `#ffffff` | `DsColors.surface` | 卡片、列、sheet |
| `--fg` | `#1a1a1a` | `DsColors.fg` | 標題與主要內文 |
| `--muted` | `#70706f` | `DsColors.muted` | 次要註記、細字（僅小字） |
| `--border` | `#e6e3dd` | `DsColors.border` | 分隔線、輸入框邊 |
| `--border-strong` | `#d9d5cd` | `DsColors.borderStrong` | 開關 off 軌、強調分隔線 |
| `--accent` | `#e8622a` | `DsColors.accent` | 唯一品牌橘紅 |
| `--accent-soft` | `#f66f39` | `DsColors.accentSoft` | 橘紅 hover／淡底 |
| `--accent-deep` | `#c84400` | `DsColors.accentDeep` | 橘紅按下態／橘紅底上的小字 |
| `--surface-sunk` | `#f1eee8` | `DsColors.surfaceSunk` | 底部 sheet 底 |
| `--ink-soft` | `#4b4a48` | `DsColors.inkSoft` | 次要內文（sunken 底上唯一可用的小字色） |
| `--good` | `#34a853` | `DsColors.good` | 開關 on（**唯一的裝飾綠**） |
| `--star` | `#f6b82e` | `DsColors.star` | 星星評分 |
| `--leaf` | `#b8f36b` | `DsColors.leaf` | 裝飾色塊 |
| `--apricot` | `#f6c36a` | `DsColors.apricot` | 裝飾色塊 |
| `--lilac` | `#a88be5` | `DsColors.lilac` | 裝飾色塊 |
| `--sky` | `#4f7ff2` | `DsColors.sky` | 裝飾色塊 |
| `--coral` | `#f18a91` | `DsColors.coral` | 裝飾色塊 |
| `--map-tone` | `#e3d8cb` | `DsColors.mapTone` | 地圖底色 |
| `--cta` | `#111111` | `DsColors.cta` | 主按鈕黑底 |
| `--cta-hover` | `#2a2a2a` | `DsColors.ctaHover` | 主按鈕 hover |
| `--cta-active` | `#000000` | `DsColors.ctaActive` | 主按鈕 active |
| `--on-white` | `#ffffff` | `DsColors.onWhite` | 黑底／彩底上的文字 |

`--accent-soft` / `--accent-deep` 的來源是契約 §2.2 的相對色語法，本專案把它**解析成十六進位值**（同一個值，兩端一致）：

```
--accent-soft = oklch(from #e8622a calc(l*1.06) c h) = oklch(0.6966 0.1794 40.85) = #f66f39
--accent-deep = oklch(from #e8622a calc(l*0.86) c h) = oklch(0.5653 0.1794 40.85) = #c84400
```

> 為什麼解析成 hex：Flutter 的 `Color` 沒有相對色語法，兩端必須是同一個字面值才對得上。
> 解析以 sRGB→OKLab 的標準轉換計算，兩者都在 sRGB 色域內，不需要裁切。

### 2.2 燈號語意色（**契約沒有，是本專案新增**）

| CSS 變數 | 值 | Dart | 燈號 |
|---|---|---|---|
| `--light-good` | `#2e7d32` | `DsLight.good` | 適合 |
| `--light-caution` | `#9c5a00` | `DsLight.caution` | 留意 |
| `--light-avoid` | `#c62828` | `DsLight.avoid` | 少吃 |
| `--light-neutral` | `#616161` | `DsLight.neutral` | 資料不足／權重待核定 |

規則：

1. 燈號是**功能語意色**，不可被 `--star`／`--leaf`／`--sky` 等裝飾色取代。
2. 燈號**永遠以「顏色＋文字＋圖示」三重呈現**（延續 App 既有的色盲可讀要求），不得只留色塊。
3. 契約 §2.2「唯一的綠」在此**讓位給燈號語意**：開關的綠是 `--good`，燈號的綠是 `--light-good`，兩者不同色階、不同意義。
4. `--light-caution` 由舊值 `#f9a825` 改為 `#9c5a00`（原因見偏差 ⑥）。

---

## 3. 字體（契約 §3、§3.1）

### 3.1 綁定方式

| 角色 | 字族 | 字重 | Flutter | Web |
|---|---|---|---|---|
| Display | `Baloo 2` | 700（hero 大標可 800） | `app/pubspec.yaml` → `Baloo 2` | `@font-face` `Baloo2-700/800.woff2` |
| Body | `Nunito` | 400、700（**不用 800**） | `app/pubspec.yaml` → `Nunito` | `@font-face` `Nunito-400/700.woff2` |
| 中文 | `Noto Sans TC` | 400、700、900 | `app/pubspec.yaml` → `Noto Sans TC` | `@font-face`（unicode-range 切 7 檔／字重） |

中文 fallback 鏈：Flutter 用 `fontFamilyFallback: ['Noto Sans TC', 'PingFang TC']`；Web 用 `--font-display` / `--font-body` 裡的 stack。
**全部字型檔都落在本機，沒有任何外連**（Flutter 走 asset bundle，Web 走相對路徑 `url('fonts/…')` / `url('assets/fonts/…')`）。

### 3.2 字級階梯（契約 §3.1）

| 契約 class | 角色 | 字體 | 字級／行高 | Dart | CSS |
|---|---|---|---|---|---|
| `.h-display` | hero 大標 | display 800 | 40 / 1.02 | `DsType.hero` | `--type-hero` |
| `.gallery__title` | 頁面標題 | display 700 | 40 / 1.05 | `DsType.pageTitle` | `--type-page-title` |
| `.h-title` | 區塊標題 | display 700 | 30 / 1.12 | `DsType.sectionTitle` | `--type-section-title` |
| `.badge-no` | 徽章數字 | display 700 | 30 / 1 | `DsType.badgeNumber` | `--type-badge-number` |
| `.cta` | 主按鈕文字 | display 700 | 18（按鈕高 58px） | `DsType.ctaLabel` | `--type-cta` + `--cta-height` |
| `.sheet__title` | sheet 標題 | display 700 | 19 | `DsType.sheetTitle` | `--type-sheet-title` |
| `.review__title` | 卡片標題 | display 700 | 16 | `DsType.cardTitle` | `--type-card-title` |
| `.feature__text` | 功能列文字 | display 700 | 15 | `DsType.feature` | `--type-feature` |
| `.trust` | 信任列 | display 700 | 12 / letter-spacing .04em | `DsType.trust` | `--type-trust` |
| `.lead` | 導言 | body 400 | 15 / 1.5 | `DsType.lead` | `--type-lead` |
| `.review__body` | 卡片內文 | body 400 | 12.5 / 1.55 | `DsType.body` | `--type-body` |
| `.plan__sub` / `.store-dev` | 次要註記 | body 400 | 11.5 | `DsType.note` | `--type-note` |
| `.fineprint` / `.account` | 法務小字 | body 400 | 11 / 1.55 | `DsType.fineprint` | `--type-fineprint` |

Flutter 的 `TextTheme` 由 `buildTextTheme()` 產生，逐欄對應上表（`displayLarge`＝hero、`displayMedium`＝區塊標題、`bodyLarge`＝導言…）。

---

## 4. 間距與圓角（契約 §4）

| 契約 | 值 | Dart | CSS |
|---|---|---|---|
| 左右留白 | 22px | `DsSpacing.side` | `--pad-side` |
| 頂部留白 | 62px | `DsSpacing.top` | `--pad-top` |
| 底部留白 | 215px | `DsSpacing.bottom` | `--pad-bottom` |
| `--r-lg` | 28px | `DsRadii.lg` | `--r-lg` |
| `--r-md` | 20px（卡片） | `DsRadii.md` | `--r-md` |
| `--r-sm` | 14px（徽章、縮圖） | `DsRadii.sm` | `--r-sm` |
| 膠囊 | 999px | `DsRadii.pill` | `--r-pill` |
| 輸入框圓角 | 22px | `DsRadii.input` | `--r-input` |
| sheet 上／下圓角 | 34px / 45px | `DsRadii.sheetTop/sheetBottom` | `--r-sheet-top` / `--r-sheet-bottom` |
| 區塊間距、卡片內距 | 16px / 20px | `DsSpacing.gap/inset` | `--gap` / `--inset` |

> 間距值 16px／20px 與輸入框 22px 在契約未定義 → 見 §7「契約未定義 → 我的選擇」。

---

## 5. 互動狀態與動效（契約 §6）

| 狀態 | 契約規則 | Flutter 端 | Web 端 |
|---|---|---|---|
| hover | 只動背景／陰影／位移，**前景不變淡** | `DsButtons.primary` 的 hover 底色 `#2a2a2a`；前景恆為白 | `background`／`box-shadow`／`transform`，不動 `color`／`opacity` |
| CTA hover | 黑→`#2a2a2a`、上移 1px、陰影加深 | 底色已實作；**上移 1px 需自訂按鈕**（下一波） | `:hover { transform: translateY(-1px); }` |
| CTA active | `#000000`、`scale(.99)`、位移歸零 | `DsButtons.primary` 已實作底色；scale 需自訂 | `:active { transform: scale(.99); }` |
| focus-visible | 每個可聚焦元件 `outline: 3px solid var(--accent)`、offset 2–3px | `DsFocus.width/offset/color/side`（下一波用 `Focus` ＋ `AnimatedContainer` 畫框） | `:focus-visible { outline: var(--focus-ring); outline-offset: var(--focus-offset); }` |
| switch | off `#d9d5cd` / on `--good`、knob 走 18px | `DsSwitches.off/on/knob`（46×28 的外框由 Material 決定，見 §7） | `--switch-width/height/knob-travel` |
| sheet | scrim `rgba(0,0,0,.46)`、上滑 320ms | `DsSheets.scrim/sheetTop/sheetBottom` | `--scrim` / `--dur-sheet` |
| 動效曲線 | 全系統唯一 `cubic-bezier(0.23,1,0.32,1)`；進場 200–240ms、離場 140–180ms；**禁 `ease-in`** | `DsMotion.curve/enter/exit/sheet/scrim` | `--ease` / `--dur-enter` / `--dur-exit` |

---

## 6. 元件（契約 §7）

| 契約元件 | Flutter 端 | Web 端（下一波寫 class） |
|---|---|---|
| 主按鈕 `.cta` | `DsButtons.primary`：58px 高、999px 圓角、`#111` 底、白字 display 700/18；hover `#2a2a2a`、active `#000000` | `.cta`（token 已備妥） |
| 卡片 `.card` | `DsCards.decoration`（白底＋20px 圓角＋`--border` 細邊＋`--shadow-card`）；Material `Card` 另設 `cardTheme` | `.card` |
| 開關 `.switch` | `DsSwitches` ＋ `switchTheme` | `--switch-*` |
| chip／badge | `DsChips.radius`（14px）／`DsChips.pill`（999px）＋ `chipTheme` | `--r-sm` / `--r-pill` |
| 輸入框 | `DsInputs.theme`（`--border` 邊、22px 圓角、focus 轉橘紅 2px） | `--r-input` |
| AppBar | `appBarTheme`：米白透明、返回鈕、標題 Baloo 2 700（16px） | 下一波 |
| 底部 sheet | `bottomSheetTheme`：`--surface-sunk` 底、上圓角 34px、scrim `.46` | `--r-sheet-top` / `--scrim` |
| 功能列 `.feature` | 下一波（30px 橘紅圓圖示＋display 700 文字） | 下一波 |
| 評價輪播 `.review-strip` | **不移植**（偏差 ②） | 不移植 |
| App Store sheet | **不移植**（偏差 ②） | 不移植 |
| 方案卡 `.plan` | **不移植**（偏差 ②） | 不移植 |
| 相片拼貼 `.collage__grid` | **不移植**（偏差 ②） | 不移植 |
| 地圖 pin `.map-pin` | 不移植契約樣式；沿用 Leaflet／flutter_map 既有 pin（下一波） | 同左 |
| 頁面圓點 `.dots` | 不適用（本 App 無多頁輪播） | 不適用 |

---

## 7. 偏差清單（誠實記錄）

| # | 偏差 | 原因 | 影響 |
|---|---|---|---|
| ① | **契約 §2.2「唯一的綠」讓位給燈號語意** | 開關的綠（`--good` `#34a853`）與「適合」的綠若同色，開關與燈號會互相誤讀；且本 App 的燈號是**功能**色，不在裝飾色權限內 | 新增 4 個語意 token（`--light-*`），其餘色板不變 |
| ② | **契約是「食譜 App 的相片拼貼路線」，營養 App 不適用** | 照片拼貼、App Store sheet、訂閱方案頁、評價輪播、頁面圓點、法律頁，都是食譜行銷頁的元件；NutriAccess 沒有菜單照片、沒有真實評價、沒有訂閱方案 | 這些元件**不移植**；App 改用地圖／列表／詳情／PHFAI 的既有結構 |
| ③ | **字型權重以 en 版為準** | en 版 §3 明寫 Baloo 2＝700（僅 hero 可 800）、Nunito＝400/700；繁中版敘述較舊 | 參考專案另有的 `Nunito-800.woff2` **不採用** |
| ④ | **Noto Sans TC 子集化策略與實務大小** | 一個中文字形約 150–200 bytes，「單檔 < 60KB」在 1044 個中文字上不可能達成 | 見 §9 附錄：Flutter 端每字重 1 個 `.ttf`（約 333KB）；Web 端每字重切 7 個 `unicode-range` 檔（每檔 ≤ 39.9KB） |
| ⑤ | **`--muted` 落在 `--surface-sunk` 只有 4.28:1** | 契約 §2.3 已點名此組合不通過 AA | **sunken 底（底部 sheet）上的小字一律用 `--ink-soft`（7.64:1）**，兩端都已寫入規則 |
| ⑥ | **燈號「留意」由 `#f9a825` 改為 `#9c5a00`** | 舊值在白底只有 1.97:1，而燈號徽章的「留意」**文字**直接用該色；新值保留琥珀色相且通過 AA（白底 5.42 / 米白底 5.04 / sunken 底 4.68） | App 的「留意」色由亮黃轉為深琥珀；Web 示範線原本就用自己的深琥珀 `#b06000`，統一後兩線一致 |
| ⑦ | **Flutter 沒有 `unicode-range`** | Flutter 的字型家族以「字重」選檔，不支援字元範圍切檔 | Flutter 端中文以單檔供應，App 字型 bundle 合計約 1.14MB（可接受，離線 App） |
| ⑧ | **契約 §5 的裝置外框不移植** | 390×844 外框是「用 HTML 做手機稿」的排版手法，Flutter 本身即為裝置版面 | 保留間距（22／62／215）與圓角階梯 |
| ⑨ | **頁面轉場** | 契約未定義 | 本專案選擇：唯一曲線的淡入＋2% 上移（`_DsPageTransitionsBuilder`） |

> 燈號三色與 `LightColors` 的舊值對照：`suitable #2e7d32`（不變）、`caution #f9a825 → #9c5a00`（見偏差 ⑥）、`eatLess #c62828`（不變）、`neutral #616161`（不變）。

---

## 8. 下一波的施工規則

### 8.1 Flutter 畫面波

1. **底色**：`Scaffold` 不寫死底色（主題已給 `--bg`）；卡片用 `DsCards.decoration` 或 `Card`（`cardTheme` 已設 20px 圓角＋`--border` 邊、elevation 0）；若要契約的柔和陰影，用 `DsCards.decoration` 的 `boxShadow`。
2. **按鈕**：主要動作一律 `FilledButton`（`DsButtons.primary` 已達 58px／999px／`#111`／白字 display 700 18px）；次要動作 `OutlinedButton`（`DsButtons.secondary`）；文字動作 `TextButton`（`DsButtons.quiet`，橘紅小字用 `--accent-deep`）。
3. **橘紅紀律**：一個畫面最多兩個橘紅物件（主 CTA ＋ 一個強調）。裝飾色（`--leaf`／`--apricot`／`--lilac`／`--sky`／`--coral`）只能當底色塊與拼貼，**不承載文字**。
4. **橘紅底上的字**：白字只允許 ≥18px 且 800；其餘一律 `--accent-deep`。
5. **動效**：只用 `DsMotion.curve`；進場 `DsMotion.enter`（220ms）、離場 `DsMotion.exit`（160ms）；**禁用 `Curves.easeIn*`**。
6. **focus-visible**：每個可聚焦元件都要有 3px `--accent` 外框（offset 2px），用 `Focus` ＋ `AnimatedContainer` 實作。
7. **字級**：一律用 `Theme.of(context).textTheme` 或 `DsType.*`，不寫死字級。
8. **燈號**：顏色用 `DsLight.*`，且必須「顏色＋文字＋圖示」；`--light-caution` 作為**文字色**時仍偏弱（白底 5.42:1、sunken 底 4.68:1），建議徽章文字用 `--fg`、圖示與圓點用 `--light-caution`。
9. **禁用**：`ease-in`、漸層（紫漸層／漸層填色）、Inter／Roboto／Arial／Fraunces 當 display、emoji 當功能圖示（星星評分可）、熱連結（外部圖片）、自造資料不標示、「左色條＋圓角卡片」模板。

### 8.2 Web 示範線波

1. **引入**：`web/static/css/style.css` 以 `@import url('../design_tokens.css');` 或各頁 `<link>` 引入（檔案與字型的放置方式見 `app/assets/design_tokens.css` 檔頭說明）。
2. **顏色**：一律 `var(--*)`，**不寫 raw hex**（token 表已含全部所需色）。
3. **字體**：標題 `var(--font-display)`、內文 `var(--font-body)`；字級用 `var(--type-*)`。
4. **橘紅紀律、focus-visible、動效、禁用清單**：與 8.1 相同（CSS 端用 `--ease`、`--focus-ring`）。
5. **燈號**：`var(--light-good/caution/avoid/neutral)`，並且**一定要有文字**。
6. **sunken 底的小字**：用 `var(--ink-soft)`，不可用 `var(--muted)`。
7. **字型路徑**：`@font-face` 已寫在 token 表內，**不寫外連**。

---

## 9. 舊 API → 新 token 相容對照表

第一波**沒有**修改 `app/lib/ui/screens/**` 與 `app/lib/ui/widgets/**`，因此舊 API 全部保留、只是改指向。

| 舊 API（仍在編譯） | 新 token | 值的變化 |
|---|---|---|
| `LightColors.suitable` | `DsLight.good` / `--light-good` | `#2e7d32`（不變） |
| `LightColors.caution` | `DsLight.caution` / `--light-caution` | `#f9a825` → `#9c5a00`（偏差 ⑥） |
| `LightColors.eatLess` | `DsLight.avoid` / `--light-avoid` | `#c62828`（不變） |
| `LightColors.neutral` | `DsLight.neutral` / `--light-neutral` | `#616161`（不變） |
| `LightColors.of(level)` | `DsLight.of(level)` | 行為不變 |
| `LightColors.iconOf(level)` | `DsLight.iconOf(level)` | 行為不變 |
| `buildAppTheme()` | 仍為 App 主題入口 | 內容改為設計系統主題 |
| 主題 `cardTheme`（12px 圓角＋`#e0e0e0` 邊） | `DsRadii.md`（20px）＋ `DsColors.border` | 圓角與邊色改變 |
| 主題 `colorScheme`（`ColorScheme.fromSeed(seed #2e7d32)`） | `buildColorScheme()`（token 色） | 全 App 主色由種子綠改為契約色 |
| 主題預設字體（Roboto） | `DsFonts.display/body` ＋ Noto Sans TC fallback | 全 App 字體改為 Baloo 2／Nunito |

> 下一波畫面 agent 請改用 `DsLight.*` 與 `DsColors.*`，並把 `LightColors` 的用法一併換掉（`LightColors` 會在畫面波之後標記為 deprecated）。

---

## 10. 契約未定義 → 我的選擇

| 項目 | 本專案的選擇 | 理由 |
|---|---|---|
| 區塊間距、卡片內距 | 16px / 20px | 與 22px 側留白同一量級的 4px 網格 |
| 輸入框圓角 | 22px | 與左右留白同值，契約只給了三階圓角（28／20／14） |
| 次要按鈕 | 白底＋`--border` 細邊＋999px 膠囊＋48px 高 | 主按鈕之外唯一允許的按鈕外觀；契約未定義 |
| 文字按鈕 | `--accent-deep` 字色 | 橘紅底上的小字規則延伸；契約未定義 |
| 頁面轉場 | 唯一曲線的淡入＋2% 上移 | 契約未定義，且必須服從單一曲線 |
| 開關外框尺寸 | Material 預設 track（Flutter 端無法直接設定 46×28） | 契約 §6 的 46×28 留給 Web 端以 CSS 實作 |
| 燈號中性色 | `#616161` | App 既有的「資料不足／權重待核定」色，直接沿用 |
| PHFAI 缺口條外觀 | 尚未定義 | 下一波畫面波再定；本波只提供 token |

---

## 11. 驗收清單（PM 可逐項勾選）

**A. 唯一真實來源**

- [ ] `app/lib/ui/theme.dart` 有完整 token（顏色／字級／間距／圓角／動效／元件主題），畫面內不得出現 raw hex。
- [ ] `app/assets/design_tokens.css` 有同名 token，`python scripts/extract_app_glyphs.py tokens` 輸出 **token parity failures: 0**。
- [ ] `app/assets/fonts/` 有每個字重的 `.ttf`（Flutter）與 `.woff2`（Web），`... verify` 輸出 **missing-glyph failures: 0**。

**B. 字型**

- [ ] Baloo 2 = 700／800（800 僅 hero），Nunito = 400／700，Noto Sans TC = 400／700／900。
- [ ] 所有字型檔為本機相對路徑，**無任何外連**（`grep -rn "https\?://" app/assets/design_tokens.css` 無字型來源）。
- [ ] 中文子集涵蓋 App 實際會顯示的字（含資料帶來的餐廳／餐點名稱），不會出現豆腐方塊。

**C. 配色與紀律**

- [ ] 底色 `--bg`、卡片 `--surface`、文字 `--fg`／`--ink-soft`、邊 `--border`、品牌橘紅 `--accent`、主按鈕黑底白字。
- [ ] 燈號仍是功能語意色，且「顏色＋文字＋圖示」三重呈現；「唯一的綠」已讓位給燈號（偏差 ① 已記錄）。
- [ ] 沒有任何畫面出現三個以上橘紅物件；橘紅底上的白字 ≥18px 且 800，其餘用 `--accent-deep`。
- [ ] sunken 底上的小字沒有用 `--muted`（4.28:1 不合格）。

**D. 動效與可及性**

- [ ] 全系統只有一條曲線 `cubic-bezier(0.23, 1, 0.32, 1)`；`grep -c 'ease-in' app/lib/ui/theme.dart` = **0**。
- [ ] 每個可聚焦元件有 3px 橘紅 focus 外框；hover 不讓前景變淡。

**E. 迴歸**

- [ ] `flutter analyze` → `No issues found!`
- [ ] `flutter test` → 37 項全數通過
- [ ] `grep -cE 'Inter|Roboto|Arial|Fraunces' app/lib/ui/theme.dart` = **0**
- [ ] 工作樹乾淨、未 commit、未 push。

---

## 附錄 A. 字型檔案清單

（`app/assets/fonts/`，由 `scripts/extract_app_glyphs.py` 產生）

| 檔案 | 字重 | 格式 | 大小 | 涵蓋字數 |
|---|---|---|---|---|
| `Baloo2-700.ttf` / `.woff2` | 700 | TTF／WOFF2 | 39,292 B / 17,492 B | 225 |
| `Baloo2-800.ttf` / `.woff2` | 800 | TTF／WOFF2 | 39,292 B / 16,568 B | 225 |
| `Nunito-400.ttf` / `.woff2` | 400 | TTF／WOFF2 | 30,000 B / 12,852 B | 210 |
| `Nunito-700.ttf` / `.woff2` | 700 | TTF／WOFF2 | 29,944 B / 12,812 B | 210 |
| `NotoSansTC-400.ttf` / `.woff2` | 400 | TTF／WOFF2 | 334,028 B / 167,860 B | 1,213 |
| `NotoSansTC-700.ttf` / `.woff2` | 700 | TTF／WOFF2 | 333,536 B / 171,556 B | 1,213 |
| `NotoSansTC-900.ttf` / `.woff2` | 900 | TTF／WOFF2 | 333,200 B / 169,520 B | 1,213 |
| `NotoSansTC-{400,700,900}-1..7.woff2` | 各 | WOFF2（unicode-range 切檔） | 每檔 1.9–39.9 KB | 合計 1,213 |
| `glyphs-app.txt` | — | 用字清單 | — | 1,213（含 1,044 CJK） |

重建：

```bash
python scripts/extract_app_glyphs.py all      # extract + build + verify
python scripts/extract_app_glyphs.py css      # 產生 @font-face 段落
python scripts/extract_app_glyphs.py tokens   # 兩端 token 比對
```

## 附錄 B. 來源與授權

| 字型 | 來源（本機） | 授權 |
|---|---|---|
| Baloo 2 | `/home/gary/orca/workspaces/rk-rebuild/fontsrc/Baloo2-var.ttf` | SIL OFL 1.1 |
| Nunito | `/home/gary/orca/workspaces/rk-rebuild/fontsrc/Nunito-var.ttf` | SIL OFL 1.1 |
| Noto Sans TC | `/home/gary/videos/ai-agents-report/assets/fonts/NotoSansTC-var.ttf` | SIL OFL 1.1 |

三者皆為可變字型，本專案以 `fontTools.varLib.instancer` 實例化到指定字重、再以 `fontTools.subset` 依實際用字子集化；
衍生檔僅供本專案使用，原始授權（OFL 1.1）允許子集與再散布，衍生檔案已於 `name` 表保留原始授權字串。
