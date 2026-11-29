/* 地圖首頁：Leaflet + OpenStreetMap 圖磚。
 *
 * 離線／圖磚載不到時的 graceful fallback：
 *   1. 圖磚層 tileerror 連續發生 → 移除圖磚層、鋪上佔位底圖、顯示提示；
 *      餐點節點（Leaflet 的 DOM marker）仍照原座標顯示，頁面不會空白。
 *   2. 連 Leaflet 本身都載不到 → 改用 canvas 佔位地圖（自算 Web Mercator 投影），
 *      同樣畫出所有餐點與燈號。
 *
 * 版面與 Flutter App 一致：頂列 [≡][搜尋列][篩選]、側邊抽屜、地圖、
 * 定位鈕與底部推薦卡。
 */

const state = {
  meta: null,
  restaurants: [],
  filtered: [],
  map: null,
  markerLayer: null,
  canvasMode: false,
  canvasZoom: 15,
  originId: null,
};

/* 燈號的顏色一律取自設計系統的語意色 token（--light-*），不是 API 內的
   舊 hex；圖示與形狀仍來自 API 的 light token。 */
const LIGHT_COLOR_VAR = {
  suitable: 'var(--light-good)',
  caution: 'var(--light-caution)',
  restrict: 'var(--light-avoid)',
  insufficient: 'var(--light-neutral)',
};

function lightColor(light) {
  return LIGHT_COLOR_VAR[(light && light.key) || 'insufficient'] || 'var(--light-neutral)';
}

const els = {};

document.addEventListener('DOMContentLoaded', async () => {
  els.banner = document.getElementById('backend-banner');
  els.search = document.getElementById('search');
  els.lightFilters = document.getElementById('light-filters');
  els.distance = document.getElementById('distance-filter');
  els.price = document.getElementById('price-filter');
  els.genre = document.getElementById('genre-filter');
  els.legend = document.getElementById('map-legend');
  els.card = document.getElementById('map-card');
  els.notice = document.getElementById('map-notice');
  els.fallbackBg = document.getElementById('fallback-bg');
  els.summary = document.getElementById('dataset-summary');
  els.origin = document.getElementById('origin-select');
  els.originNote = document.getElementById('origin-note');
  els.mapwrap = document.getElementById('mapwrap');

  try {
    const [meta, data] = await Promise.all([
      fetchJSON('/api/meta'),
      fetchJSON('/api/restaurants?sort=distance'),
    ]);
    state.meta = meta;
    state.restaurants = data.restaurants;
    state.originId = data.origin.id;
    renderBackendBanner(meta, 'backend-banner', true);
    els.summary.textContent = `${meta.dataset.restaurants} 間餐廳・${meta.dataset.dishes} 道型別推論餐點・${meta.dataset.genres} 種餐廳型別`;
    buildOrigins(meta, data.origin);
    buildLightFilters(meta);
    buildGenreFilter(data.genres);
    buildLegend(meta);
    buildWeights(meta);
    initMap(data.origin);
    applyFilters();
  } catch (error) {
    els.banner.className = 'banner-error';
    els.banner.textContent = `資料載入失敗：${error.message}。請先執行 scripts/fetch_sources.py 與 scripts/build_processed.py 產生 data/processed/。`;
  }
});

function buildOrigins(meta, current) {
  els.origin.innerHTML = meta.origins.map((o) => `<option value="${escapeHtml(o.id)}">${escapeHtml(o.name)}</option>`).join('');
  els.origin.value = current.id;
  els.originNote.textContent = current.derivation || '';
  els.origin.addEventListener('change', async () => {
    const data = await fetchJSON(`/api/restaurants?sort=distance&origin=${encodeURIComponent(els.origin.value)}`);
    state.restaurants = data.restaurants;
    state.originId = data.origin.id;
    els.originNote.textContent = data.origin.derivation || '';
    if (state.map) {
      state.map.setView([data.origin.lat, data.origin.lng], 15);
    }
    applyFilters();
  });
}

function buildLightFilters(meta) {
  const counts = (meta.dataset && meta.dataset.restaurant_light_distribution) || {};
  els.lightFilters.innerHTML = meta.legend.map((item) => `
    <label class="check">
      <input type="checkbox" class="light-check" value="${escapeHtml(item.key)}" checked>
      ${lightBadge(item)}
      <span class="note">${counts[item.label] || 0} 間</span>
    </label>`).join('');
  els.lightFilters.querySelectorAll('.light-check').forEach((box) => {
    box.addEventListener('change', applyFilters);
  });
}

function buildGenreFilter(genres) {
  els.genre.innerHTML = '<option value="">全部</option>'
    + genres.map((g) => `<option value="${escapeHtml(g.key)}">${escapeHtml(g.label)}</option>`).join('');
  els.genre.addEventListener('change', applyFilters);
}

function buildLegend(meta) {
  const counts = (meta.dataset && meta.dataset.restaurant_light_distribution) || {};
  const dishCounts = (meta.dataset && meta.dataset.dish_light_distribution) || {};
  els.legend.innerHTML = `<p class="drawer__section" style="border-top: 0; padding-top: 0; margin-top: 4px">圖例（燈號）</p>`
    + `<div class="row" style="margin-bottom: 6px">${provisionalBadge()}</div>`
    + meta.legend.map((item) => `
      <div class="legend-item">
        ${lightBadge(item)}
        <div>
          <div class="legend-item__name">${escapeHtml(item.label)}<span class="note">（餐廳 ${counts[item.label] || 0}／菜色 ${dishCounts[item.label] || 0}）</span></div>
          <div class="legend-item__desc">${escapeHtml(item.description)}</div>
        </div>
      </div>`).join('')
    + `<p class="legend-item__desc" style="margin-top: 6px">${escapeHtml(meta.light_note || '')}</p>`
    + `<p class="legend-item__desc" style="margin-top: 4px">圖磚：© OpenStreetMap 貢獻者</p>`;
}

function buildWeights(meta) {
  const box = document.getElementById('map-weights');
  if (!box) return;
  const weights = meta.weights || {};
  const engine = meta.engine || {};
  box.innerHTML = `權重版本 <span class="mono">${escapeHtml(weights.version || '?')}</span>｜權重來源 <span class="mono">${escapeHtml(weights.source || '?')}</span>｜評分引擎 <span class="mono">src/nutriaccess</span>（${escapeHtml(engine.scoring_backend || '')}）｜設定檔 <span class="mono">${escapeHtml(engine.config_path || '')}</span>`;
}

function applyFilters() {
  const needle = (els.search.value || '').trim().toLowerCase();
  const lights = new Set(
    Array.from(els.lightFilters.querySelectorAll('.light-check:checked')).map((b) => b.value),
  );
  const distance = els.distance.value ? Number(els.distance.value) : null;
  const price = els.price.value;
  const genre = els.genre.value;

  state.filtered = state.restaurants.filter((row) => {
    if (!lights.has(row.light.key)) return false;
    if (needle) {
      const haystack = `${row.name_zh} ${row.genre_zh} ${row.area}`.toLowerCase();
      if (!haystack.includes(needle)) return false;
    }
    if (distance !== null && row.distance_m > distance) return false;
    if (genre && row.genre !== genre) return false;
    if (price === 'unknown') { if (row.price_tier) return false; }
    else if (price && String(row.price_tier) !== price) return false;
    return true;
  });

  renderMarkers();
  const count = document.getElementById('filter-count');
  if (count) count.textContent = `${state.filtered.length} / ${state.restaurants.length} 間`;
}

/* ------------------------------------------------------------------ map */
function initMap(origin) {
  if (typeof L === 'undefined') {
    state.canvasMode = true;
    initCanvasMap(origin);
    return;
  }

  state.map = L.map('map', { zoomControl: false, attributionControl: true }).setView(
    [origin.lat, origin.lng], 15,
  );

  let tileErrors = 0;
  const tiles = L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
    maxZoom: 19,
    attribution: '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> 貢獻者',
  });
  tiles.on('tileerror', () => {
    tileErrors += 1;
    if (tileErrors === 4) {
      tiles.remove();
      els.fallbackBg.classList.add('on');
      showNotice('地圖圖磚無法載入（離線或來源阻擋），已切換為佔位底圖。餐點位置與燈號仍可查詢。');
    }
  });
  tiles.addTo(state.map);

  state.markerLayer = L.layerGroup().addTo(state.map);

  L.circleMarker([origin.lat, origin.lng], {
    radius: 6, color: '#1a1a1a', weight: 2, fillColor: '#ffffff', fillOpacity: 1,
  }).addTo(state.map).bindPopup('起點：資料集中心點（台大周邊）');

  setTimeout(() => { if (state.map) state.map.invalidateSize(); }, 120);
}

function showNotice(text) {
  els.notice.textContent = text;
  els.notice.classList.add('on');
}

function renderMarkers() {
  if (state.canvasMode) {
    drawCanvas();
    return;
  }
  if (!state.markerLayer) return;
  state.markerLayer.clearLayers();
  state.filtered.forEach((row) => {
    const light = row.light;
    const icon = L.divIcon({
      className: '',
      html: `<div class="marker ${escapeHtml(light.shape)}" style="background:${lightColor(light)}">`
        + `${LIGHT_ICONS[light.key] || LIGHT_ICONS.insufficient}</div>`,
      iconSize: [20, 20],
      iconAnchor: [10, 10],
      popupAnchor: [0, -10],
    });
    const marker = L.marker([row.lat, row.lng], { icon, title: row.name_zh });
    marker.bindPopup(popupHtml(row));
    marker.on('click', () => showCard(row));
    marker.addTo(state.markerLayer);
  });
}

function popupHtml(row) {
  const top = (row.top_dishes || [])[0];
  return `<div class="pop-title">${escapeHtml(row.name_zh)}</div>`
    + `<div>${lightBadge(row.light)}｜${escapeHtml(row.genre_zh)}｜${escapeHtml(priceLabel(row.price_tier))}</div>`
    + `<div>距離起點 ${escapeHtml(fmtDistance(row.distance_m))}｜加權分數 ${row.composite === null ? '資料不足' : row.composite}</div>`
    + (top ? `<div>型別推論餐點（推估）：${escapeHtml(top.meal_name_zh)} ${lightBadge(top.light)}</div>` : '')
    + `<div class="note">菜色非店家實際菜單・${escapeHtml(row.weights_source || '')}</div>`
    + `<div><a href="/detail/${encodeURIComponent(row.restaurant_id)}">看完整詳情 →</a></div>`;
}

function showCard(row) {
  const top = (row.top_dishes || [])[0];
  els.card.innerHTML = `
    <div class="mapcard__title">${escapeHtml(row.name_zh)} ${lightBadge(row.light)} ${provisionalBadge()}</div>
    <div class="mapcard__meta">${escapeHtml(row.genre_zh)}｜${escapeHtml(priceLabel(row.price_tier))}｜距離起點 ${escapeHtml(fmtDistance(row.distance_m))}｜${escapeHtml(row.area)}</div>
    <div class="mapcard__dish">
      ${top ? `型別推論餐點（推估）：<strong>${escapeHtml(top.meal_name_zh)}</strong> ${lightBadge(top.light)}` : '資料不足'}
    </div>
    <div class="mapcard__note">${escapeHtml(row.summary_text || '')}</div>
    <div class="row" style="margin-top: 10px">
      <a class="cta" href="/detail/${encodeURIComponent(row.restaurant_id)}">看完整詳情</a>
      <span class="note">分數＝五維度加權（${escapeHtml(row.weights_source || '')}）</span>
    </div>`;
  els.card.classList.add('on');
  if (els.mapwrap) {
    els.mapwrap.classList.add('has-card');
    /* 定位鈕要讓開底部卡片（卡片高度會隨內容變動）。 */
    els.mapwrap.style.setProperty('--card-h', `${els.card.offsetHeight + 24}px`);
  }
}

/* --------------------------------------------------- canvas fallback map */
function initCanvasMap(origin) {
  const wrap = document.getElementById('map');
  wrap.innerHTML = `<div class="canvas-map">
      <canvas id="fallback-canvas"></canvas>
      <div class="fallback-tip">Leaflet 未能載入：已切換為離線佔位地圖（座標仍正確，無底圖圖磚）</div>
    </div>`;
  state.canvasMode = true;
  state.origin = origin;
  const canvas = document.getElementById('fallback-canvas');
  canvas.addEventListener('click', (event) => {
    const rect = canvas.getBoundingClientRect();
    const x = event.clientX - rect.left;
    const y = event.clientY - rect.top;
    const hit = state.filtered
      .map((row) => ({ row, point: project(row, canvas) }))
      .filter((entry) => Math.hypot(entry.point.x - x, entry.point.y - y) < 12)
      .sort((a, b) => a.point.y - b.point.y)[0];
    if (hit) showCard(hit.row);
  });
  window.addEventListener('resize', () => drawCanvas());
  drawCanvas();
}

function mercator(lat, lng, zoom) {
  const scale = 256 * Math.pow(2, zoom);
  const x = scale * (lng + 180) / 360;
  const sin = Math.sin(lat * Math.PI / 180);
  const y = scale * (0.5 - Math.log((1 + sin) / (1 - sin)) / (4 * Math.PI));
  return { x, y };
}

function project(row, canvas) {
  const origin = state.origin || { lat: 25.0186, lng: 121.5372 };
  const width = canvas.clientWidth;
  const height = canvas.clientHeight;
  const center = mercator(origin.lat, origin.lng, state.canvasZoom);
  const point = mercator(row.lat, row.lng, state.canvasZoom);
  return { x: point.x - center.x + width / 2, y: point.y - center.y + height / 2 };
}

function drawCanvas() {
  const canvas = document.getElementById('fallback-canvas');
  if (!canvas) return;
  const styles = getComputedStyle(document.documentElement);
  const mapTone = styles.getPropertyValue('--map-tone').trim() || '#e3d8cb';
  const ratio = window.devicePixelRatio || 1;
  const width = canvas.clientWidth;
  const height = canvas.clientHeight;
  canvas.width = width * ratio;
  canvas.height = height * ratio;
  const ctx = canvas.getContext('2d');
  ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
  ctx.clearRect(0, 0, width, height);
  ctx.fillStyle = mapTone;
  ctx.fillRect(0, 0, width, height);

  ctx.strokeStyle = 'rgba(255,255,255,0.9)';
  ctx.lineWidth = 1;
  for (let x = 0; x < width; x += 48) { ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke(); }
  for (let y = 0; y < height; y += 48) { ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke(); }

  state.filtered.forEach((row) => {
    const point = project(row, canvas);
    if (point.x < -20 || point.x > width + 20 || point.y < -20 || point.y > height + 20) return;
    ctx.beginPath();
    ctx.fillStyle = lightColor(row.light);
    ctx.strokeStyle = '#ffffff';
    ctx.lineWidth = 2;
    if (row.light.shape === 'triangle') {
      ctx.moveTo(point.x, point.y - 9);
      ctx.lineTo(point.x + 9, point.y + 8);
      ctx.lineTo(point.x - 9, point.y + 8);
      ctx.closePath();
    } else if (row.light.shape === 'square') {
      ctx.rect(point.x - 8, point.y - 8, 16, 16);
    } else {
      ctx.arc(point.x, point.y, 8, 0, Math.PI * 2);
    }
    ctx.fill();
    ctx.stroke();
  });
}

/* --------------------------------------------------------------- events */
document.addEventListener('DOMContentLoaded', () => {
  const search = document.getElementById('search');
  if (search) search.addEventListener('input', applyFilters);
  const distance = document.getElementById('distance-filter');
  if (distance) distance.addEventListener('change', applyFilters);
  const price = document.getElementById('price-filter');
  if (price) price.addEventListener('change', applyFilters);
});
