/* 餐廳詳情（MVP 畫面 3）：整體燈號、菜色列表、五維度細節與來源標記。
   版面與 Flutter App 的「餐廳詳情」一致：上方是整體燈號與誠實說明，
   中間是菜色清單（營養值以範圍呈現），點一列展開五個維度的長條，
   頁尾是暫用權重／型別推論／PHFAI 入口。 */

document.addEventListener('DOMContentLoaded', async () => {
  const root = document.getElementById('detail-root');
  const id = decodeURIComponent(window.location.pathname.split('/').pop());
  try {
    const [meta, detail] = await Promise.all([
      fetchJSON('/api/meta'),
      fetchJSON(`/api/restaurants/${encodeURIComponent(id)}`),
    ]);
    window.__dishes = Object.fromEntries((detail.dishes || []).map((d) => [d.meal_id, d]));
    document.getElementById('detail-title').textContent = detail.name_zh;
    document.getElementById('detail-sub').textContent =
      `${detail.genre_zh}・${priceLabel(detail.price_tier)}・距離起點 ${fmtDistance(detail.distance_m)}`;
    /* 分段表載入後再畫一次，推估值才會以範圍呈現。 */
    await loadBands();
    root.innerHTML = renderDetail(detail);
    renderBackendBanner(meta);
  } catch (error) {
    root.innerHTML = `<div class="banner-error">載入失敗：${escapeHtml(error.message)}</div>`;
  }
});

function renderDetail(detail) {
  const dishes = (detail.dishes || []).slice().sort((a, b) => {
    const av = a.composite === null ? -1 : a.composite;
    const bv = b.composite === null ? -1 : b.composite;
    return bv - av;
  });

  return `
  <div id="backend-banner" class="statement"></div>

  <div class="stack">

    <section class="card">
      <div class="row row--between">
        <span class="card__title" style="margin: 0">整體燈號</span>
        ${provisionalBadge()}
      </div>
      <div class="row" style="margin-top: 8px">
        ${lightBadge(detail.light)}
        <span class="lead">加權分數：${detail.composite === null ? '資料不足' : detail.composite}</span>
      </div>
      <p class="lead" style="margin-top: 8px">${escapeHtml(detail.summary_text || '')}</p>
      <p class="note" style="margin: 0">
        整體分數＝該型別模板菜色分數的平均（MVP 文件標記為「待確認」）；
        菜色是型別推論，不是這家店的實際菜單。
      </p>
    </section>

    <section class="card">
      <div class="card__title">評分使用的權重</div>
      <table class="kv">
        <tr><th scope="row">權重版本</th><td class="mono">${escapeHtml(detail.weights_version || '')}</td></tr>
        <tr><th scope="row">權重來源</th><td>${escapeHtml(detail.weights_source || '')}</td></tr>
        <tr><th scope="row">權重更新日</th><td class="mono">${escapeHtml(detail.weights_updated_at || '')}</td></tr>
        <tr><th scope="row">評分引擎</th><td class="mono">src/nutriaccess（${escapeHtml(detail.scoring_backend || '')}）</td></tr>
        <tr><th scope="row">GI</th><td>無合法來源 → 恆為「未知」，不參與計分</td></tr>
      </table>
      <p class="note" style="margin: 8px 0 0">${escapeHtml(detail.disclaimer || '')}</p>
    </section>

    <section class="card">
      <div class="card__title">菜色（依分數排序）</div>
      <p class="note" style="margin-top: 0">
        ${escapeHtml(detail.template_note)} 型別推論一律標示「推估（Estimated）」。
        點一列展開五個維度的分數與來源。
      </p>
      <div id="dishes">
        ${dishes.map((dish) => dishRow(dish)).join('')}
      </div>
    </section>

    <section class="card">
      <div class="card__title">資料來源與限制</div>
      <table class="kv">
        <tr><th scope="row">餐廳資料</th><td>${escapeHtml(detail.restaurant_source.label)}</td></tr>
        <tr><th scope="row">資料來源網址</th><td class="mono">${escapeHtml(detail.restaurant_source.url || '')}</td></tr>
        <tr><th scope="row">擷取時間</th><td class="mono">${escapeHtml(detail.restaurant_source.fetched_at || '')}</td></tr>
        <tr><th scope="row">營養值來源</th><td>TFDA（食藥署食品營養成分資料集），每 100g 基準 × 型別推論份量</td></tr>
        <tr><th scope="row">菜色信心</th><td><span class="badge">推估（Estimated）</span> <span class="badge">型別推論（type-inferred）</span></td></tr>
        <tr><th scope="row">已知限制</th><td>無照片辨識（視覺模型為 V2 規劃）、無實際菜單、份量為推估值、鈉為上限估計、GI 缺漏</td></tr>
      </table>
    </section>

    <section class="card card--sunk">
      <div class="card__title">頁尾：暫用權重／型別推論／PHFAI 入口</div>
      <ul class="linklist" style="margin: 0; padding-left: 18px">
        <li>暫用權重：權重版本 <span class="mono">${escapeHtml(detail.weights_version || '')}</span>、權重來源 ${escapeHtml(detail.weights_source || '')}（權重與門檻為暫用值，待營養師顧問核定）。</li>
        <li>型別推論：${escapeHtml(detail.template_note)}</li>
        <li>PHFAI 入口：<a href="/phfai">資料涵蓋（PHFAI）／取得缺口 →</a></li>
      </ul>
    </section>

  </div>`;
}

function dishRow(dish) {
  const carbs = dish.dimensions.find((d) => d.key === 'carbs');
  const carbsText = carbs ? dimensionValue(carbs) : '資料不足';
  return `<div class="dish-row" data-dish="${escapeHtml(dish.meal_id)}">
    <span class="dish-row__name">${escapeHtml(dish.meal_name_zh)}</span>
    ${lightBadge(dish.light)}
    <span class="dish-row__value">碳水 ${escapeHtml(carbsText)}</span>
    <span class="dish-row__value">加權分數 ${dish.composite === null ? '資料不足' : dish.composite}</span>
    <span class="badge">推估</span>
    <span class="badge">型別推論</span>
    <span class="dish-row__spacer"></span>
    <button class="btn btn--small" type="button" onclick="toggleDish('${escapeHtml(dish.meal_id)}')">展開五維度</button>
  </div>
  <div id="dish-${escapeHtml(dish.meal_id)}" class="dim-body" style="display:none"></div>`;
}

function toggleDish(mealId) {
  const box = document.getElementById(`dish-${mealId}`);
  if (!box) return;
  if (box.style.display !== 'none') {
    box.style.display = 'none';
    return;
  }
  if (!box.dataset.loaded) {
    const dish = window.__dishes ? window.__dishes[mealId] : null;
    box.innerHTML = dish ? dimensionTable(dish) : '載入中…';
    box.dataset.loaded = '1';
  }
  box.style.display = 'block';
}

function dimensionTable(dish) {
  const rows = dish.dimensions.map((dim) => {
    if (!dim.included) {
      return `<div class="dim">
        <div class="dim__head"><span class="dim__name">${escapeHtml(dim.label)}</span>
        <span class="dim__value">${escapeHtml(dim.display)}</span></div>
        <div class="dim__meta">${sourceBadge(dim.source, dim.source_label, dim.confidence, dim.confidence_label)}
        <span class="dim__missing">${escapeHtml(dim.note || '此維度不參與計分')}（不畫任何長度，避免被誤讀為 0）</span></div>
      </div>`;
    }
    const pct = Math.round((dim.score || 0) * 100);
    const level = pct >= 70 ? 'good' : (pct >= 45 ? 'caution' : 'avoid');
    return `<div class="dim">
      <div class="dim__head"><span class="dim__name">${escapeHtml(dim.label)}</span>
      <span class="dim__value">${escapeHtml(dimensionValue(dim))}</span>
      <span class="badge">子分數 ${pct}/100</span>
      <span class="badge">權重 ${dim.weight === null ? '—' : dim.weight}</span></div>
      <div class="dim__bar" data-level="${level}"><span style="width:${pct}%"></span></div>
      <div class="dim__meta">${sourceBadge(dim.source, dim.source_label, dim.confidence, dim.confidence_label)}
      ${dim.note ? `<span class="dim__note">${escapeHtml(dim.note)}</span>` : ''}</div>
    </div>`;
  }).join('');

  const reasons = (dish.reasons || []).map((n) => `<li>${escapeHtml(n)}</li>`).join('');
  const kcal = dish.nutrition.kcal;
  const sodium = dish.nutrition.sodium_mg;
  return `<div class="card card--sunk" style="margin: 4px 0 12px">
    ${rows}
    <div class="dim">
      <div class="dim__head"><span class="dim__name">熱量</span><span class="dim__value">${escapeHtml(kcal.display)}</span>
      <span class="dim__name" style="min-width: auto">鈉</span><span class="dim__value">${escapeHtml(sodium.display)}</span></div>
      <div class="dim__meta">${sourceBadge(kcal.source, kcal.source_label, kcal.confidence, kcal.confidence_label)}
      <span class="dim__note">份量與營養為推估值（每 100g 基準 × 型別推論份量），非精確數字</span></div>
    </div>
    ${reasons ? `<ul class="note" style="margin: 8px 0 0; padding-left: 18px">${reasons}</ul>` : ''}
  </div>`;
}
