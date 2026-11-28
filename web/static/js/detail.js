/* 餐廳詳情（MVP 畫面 3）：整體燈號、菜色列表、五維度細節與來源標記。 */

document.addEventListener('DOMContentLoaded', async () => {
  const root = document.getElementById('detail-root');
  const id = decodeURIComponent(window.location.pathname.split('/').pop());
  try {
    const [meta, detail] = await Promise.all([
      fetchJSON('/api/meta'),
      fetchJSON(`/api/restaurants/${encodeURIComponent(id)}`),
    ]);
    window.__dishes = Object.fromEntries((detail.dishes || []).map((d) => [d.meal_id, d]));
    document.getElementById('dataset-summary').textContent =
      `權重版本 ${detail.weights_version}｜權重來源 ${detail.weights_source}`;
    root.innerHTML = renderDetail(detail);
    renderBackendBanner(meta);
    bindRows();
  } catch (error) {
    root.innerHTML = `<div class="banner banner-error">載入失敗：${escapeHtml(error.message)}</div>`;
  }
});

function renderDetail(detail) {
  const top = (detail.top_dishes || [])[0];
  const dishes = (detail.dishes || []).slice().sort((a, b) => {
    const av = a.composite === null ? -1 : a.composite;
    const bv = b.composite === null ? -1 : b.composite;
    return bv - av;
  });

  return `
  <div id="backend-banner" class="banner banner-warn"></div>
  <h1>${escapeHtml(detail.name_zh)} ${lightBadge(detail.light)} ${provisionalBadge()}</h1>
  <p class="subtle" style="margin-top:2px">
    ${escapeHtml(detail.area)}｜${escapeHtml(detail.genre_zh)}（${escapeHtml(detail.genre)}）｜
    ${escapeHtml(priceLabel(detail.price_tier))}｜距離起點 ${escapeHtml(fmtDistance(detail.distance_m))}
  </p>

  <div class="grid-2" style="margin-top:14px">
    <div class="panel" style="margin:0">
      <h3 style="margin-top:0">整體燈號</h3>
      <div class="row" style="align-items:center">
        ${lightBadge(detail.light)}
        <span class="subtle">加權分數：${detail.composite === null ? '資料不足' : detail.composite}</span>
        ${provisionalBadge()}
      </div>
      <p style="margin-bottom:6px">${escapeHtml(detail.summary_text || '')}</p>
      <p class="small subtle" style="margin:0">
        整體分數＝該型別模板菜色分數的平均（MVP 文件標記為「待確認」）；
        菜色是型別推論，不是這家店的實際菜單。
      </p>
    </div>

    <div class="panel" style="margin:0">
      <h3 style="margin-top:0">評分使用的權重</h3>
      <table>
        <tr><th>權重版本</th><td class="mono">${escapeHtml(detail.weights_version || '')}</td></tr>
        <tr><th>權重來源</th><td>${escapeHtml(detail.weights_source || '')}</td></tr>
        <tr><th>權重更新日</th><td class="mono">${escapeHtml(detail.weights_updated_at || '')}</td></tr>
        <tr><th>評分引擎</th><td class="mono">src/nutriaccess（${escapeHtml(detail.scoring_backend || '')}）</td></tr>
        <tr><th>GI</th><td>無合法來源 → 恆為「未知」，不參與計分</td></tr>
      </table>
      <p class="small subtle" style="margin-bottom:0">
        ${escapeHtml(detail.disclaimer || '')}
      </p>
    </div>
  </div>

  <div class="panel">
    <h3 style="margin-top:0">菜色（依分數排序）</h3>
    <p class="small subtle" style="margin-top:0">
      ${escapeHtml(detail.template_note)} 型別推論一律標示「推估（Estimated）」。
      點一列展開五個維度的分數與來源。
    </p>
    <div id="dishes">
      ${dishes.map((dish) => dishRow(dish)).join('')}
    </div>
  </div>

  <div class="panel">
    <h3 style="margin-top:0">資料來源與限制</h3>
    <table>
      <tr><th>餐廳資料</th><td>${escapeHtml(detail.restaurant_source.label)}</td></tr>
      <tr><th>資料來源網址</th><td class="mono small">${escapeHtml(detail.restaurant_source.url || '')}</td></tr>
      <tr><th>擷取時間</th><td class="mono small">${escapeHtml(detail.restaurant_source.fetched_at || '')}</td></tr>
      <tr><th>營養值來源</th><td>TFDA（食藥署食品營養成分資料集），每 100g 基準 × 型別推論份量</td></tr>
      <tr><th>菜色信心</th><td><span class="badge badge-estimated">推估（Estimated）</span> <span class="badge badge-typeinferred">型別推論（type-inferred）</span></td></tr>
      <tr><th>已知限制</th><td>無照片辨識（視覺模型為 V2 規劃）、無實際菜單、份量為推估值、鈉為上限估計、GI 缺漏</td></tr>
    </table>
  </div>`;
}

function dishRow(dish) {
  const carbs = dish.dimensions.find((d) => d.key === 'carbs');
  return `<div class="dish-row" data-dish="${escapeHtml(dish.meal_id)}">
    <span class="name">${escapeHtml(dish.meal_name_zh)}</span>
    ${lightBadge(dish.light)}
    <span class="score">碳水 ${escapeHtml(carbs ? carbs.display : '資料不足')}</span>
    <span class="score">加權分數 ${dish.composite === null ? '資料不足' : dish.composite}</span>
    <span class="badge badge-estimated">推估</span>
    <span class="badge badge-typeinferred">型別推論</span>
    <button class="btn" style="margin-left:auto" onclick="toggleDish('${escapeHtml(dish.meal_id)}')">展開五維度</button>
  </div>
  <div id="dish-${escapeHtml(dish.meal_id)}" class="dim-body" style="display:none"></div>`;
}

function bindRows() {
  // 展開／收合已由 onclick 直接呼叫 toggleDish()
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
        <div class="head"><span class="name">${escapeHtml(dim.label)}</span>
        <span class="value">${escapeHtml(dim.display)}</span></div>
        <div class="bar empty"></div>
        <div class="meta">${sourceBadge(dim.source, dim.source_label, dim.confidence, dim.confidence_label)}
        <span class="missing-note">${escapeHtml(dim.note || '此維度不參與計分')}（不畫任何長度條，避免被誤讀為 0）</span></div>
      </div>`;
    }
    const pct = Math.round((dim.score || 0) * 100);
    return `<div class="dim">
      <div class="head"><span class="name">${escapeHtml(dim.label)}</span>
      <span class="value">${escapeHtml(dim.display)}</span>
      <span class="badge">子分數 ${pct}/100</span>
      <span class="badge">權重 ${dim.weight === null ? '—' : dim.weight}</span></div>
      <div class="bar"><span style="width:${pct}%"></span></div>
      <div class="meta">${sourceBadge(dim.source, dim.source_label, dim.confidence, dim.confidence_label)}
      ${dim.note ? `<span>${escapeHtml(dim.note)}</span>` : ''}</div>
    </div>`;
  }).join('');

  const reasons = (dish.reasons || []).map((n) => `<li>${escapeHtml(n)}</li>`).join('');
  const kcal = dish.nutrition.kcal;
  const sodium = dish.nutrition.sodium_mg;
  return `<div class="panel" style="margin:4px 0 12px; background:#fbfcfd">
    ${rows}
    <div class="dim">
      <div class="head"><span class="name">熱量</span><span class="value">${escapeHtml(kcal.display)}</span>
      <span class="name" style="min-width:auto">鈉</span><span class="value">${escapeHtml(sodium.display)}</span></div>
      <div class="meta">${sourceBadge(kcal.source, kcal.source_label, kcal.confidence, kcal.confidence_label)}
      <span>份量與營養為推估值（每 100g 基準 × 型別推論份量），非精確數字</span></div>
    </div>
    ${reasons ? `<ul class="small subtle" style="margin:8px 0 0; padding-left:18px">${reasons}</ul>` : ''}
  </div>`;
}
