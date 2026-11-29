/* NutriAccess AI — Web demo line, shared front-end helpers.
   The design system (Recipe Keeper contract) decides how things look; the
   engine in src/nutriaccess decides what they say.  Nothing here may invent a
   number or a verdict. */

const LIGHT_TEXT = {
  suitable: '適合',
  caution: '留意',
  restrict: '少吃',
  insufficient: '資料不足',
};

/* The icons of the traffic light.  They are drawn as SVG (not as a font
   character) so that they can never fall back to a tofu box — the same
   Material glyphs the Flutter app uses. */
const LIGHT_ICONS = {
  suitable: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M9 16.17 4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z"/></svg>',
  caution: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M11 15h2V7h-2v8zm0 4h2v-2h-2v2z"/></svg>',
  restrict: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M19 6.41 17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z"/></svg>',
  insufficient: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2.5c-2.4 0-4.3 1.8-4.3 4.1h1.9c0-1.3 1-2.3 2.4-2.3 1.2 0 2.2 1 2.2 2.2 0 .8-.4 1.4-1.3 2.1-1.1.9-1.6 1.7-1.6 3.2h1.9c0-.9.3-1.3 1.1-2 1.2-1 1.9-1.9 1.9-3.4 0-2.3-1.8-3.9-4.2-3.9zM11.2 17.6h1.9v2.4h-1.9z"/></svg>',
};

function escapeHtml(value) {
  if (value === null || value === undefined) return '';
  return String(value).replace(/[&<>"']/g, (ch) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[ch]));
}

/** 燈號徽章：顏色 + 形狀 + 圖示 + 文字（色盲可讀）。 */
function lightBadge(light, extraClass = '') {
  if (!light) return '';
  const key = light.key || 'insufficient';
  const label = light.label || LIGHT_TEXT[key] || key;
  const shape = light.shape || 'circle';
  const icon = LIGHT_ICONS[key] || LIGHT_ICONS.insufficient;
  return `<span class="light ${escapeHtml(extraClass)}" data-light="${escapeHtml(key)}">`
    + `<span class="light__dot ${escapeHtml(shape)}">${icon}</span>`
    + `<span class="light-text">${escapeHtml(label)}</span></span>`;
}

/** 只有圓點的燈號（列表列頭用；文字在旁邊那一行）。 */
function lightDot(light, extraClass = '') {
  if (!light) return '';
  const key = light.key || 'insufficient';
  const shape = light.shape || 'circle';
  const icon = LIGHT_ICONS[key] || LIGHT_ICONS.insufficient;
  return `<span class="light light--dot ${escapeHtml(extraClass)}" data-light="${escapeHtml(key)}">`
    + `<span class="light__dot ${escapeHtml(shape)}">${icon}</span></span>`;
}

/** 營養欄位的來源／信心標記。每個營養數字都必須帶。 */
function sourceBadge(source, sourceLabel, confidence, confidenceLabel) {
  const parts = [];
  if (source) {
    parts.push(`<span class="badge">來源：${escapeHtml(sourceLabel || source)}</span>`);
  } else {
    parts.push('<span class="badge">來源：無來源</span>');
  }
  parts.push(`<span class="badge">信心：${escapeHtml(confidenceLabel || confidence || '未知')}</span>`);
  return parts.join(' ');
}

async function fetchJSON(url) {
  const response = await fetch(url);
  if (!response.ok) {
    const text = await response.text();
    throw new Error(`${response.status} ${text.slice(0, 300)}`);
  }
  return response.json();
}

function setNav() {
  const path = window.location.pathname;
  document.querySelectorAll('[data-nav]').forEach((link) => {
    const target = link.getAttribute('data-nav');
    const active = (target === 'map' && path === '/')
      || (target === 'list' && path.indexOf('/list') === 0)
      || (target === 'phfai' && path.indexOf('/phfai') === 0);
    link.classList.toggle('is-active', active);
  });
}

/**
 * 頁面頂部的聲明列：逐字顯示引擎的示範版聲明、權重版本／來源與評分引擎。
 * 權重是暫用值、資料是型別推論，這兩件事必須在畫面上說清楚。
 */
function renderBackendBanner(meta, targetId = 'backend-banner', compact = false) {
  const el = document.getElementById(targetId);
  if (!el || !meta) return;
  const weights = meta.weights || {};
  const engine = meta.engine || {};
  el.className = 'statement';
  const metaLine = `<span class="statement__meta">權重版本 <code class="mono">${escapeHtml(weights.version || '?')}</code>｜權重來源 <code class="mono">${escapeHtml(weights.source || '?')}</code>｜評分引擎 <code class="mono">src/nutriaccess</code>（${escapeHtml(engine.scoring_backend || '')}）｜設定檔 <code class="mono">${escapeHtml(engine.config_path || '')}</code></span>`;
  el.innerHTML = `
    <span class="statement__label">示範版聲明</span>
    <p class="statement__text">${escapeHtml(meta.disclaimer || '')}</p>
    <div class="row" style="margin-top: 8px">
      ${provisionalBadge()}
      ${compact ? '' : metaLine}
    </div>`;
}

/** 燈號旁一律要看到的「暫用權重・未校準」標記。 */
function provisionalBadge() {
  return '<span class="badge">暫用權重・未校準</span>';
}

function fmtDistance(metres) {
  if (metres === null || metres === undefined) return '資料不足';
  if (metres < 1000) return `${Math.round(metres)} m`;
  return `${(metres / 1000).toFixed(2)} km`;
}

function priceLabel(tier) {
  if (!tier) return '價位未知';
  return `${'$'.repeat(tier)}（${tier} 級）`;
}

/* --------------------------------------------------------------------------- *
 * 推估值以「範圍」呈現
 *
 * 設定檔的分段表（config/scoring_weights.yaml）決定一個推估值落在哪一段，
 * UI 誠實地說出那一段，而不是假裝知道小數點後第一位（NL4）。
 * 分段表由 web/tools/sync_web_assets.py 從設定檔產生，取不到時退回原值。
 * --------------------------------------------------------------------------- */
let bandTable = null;
let bandTableLoaded = false;

async function loadBands() {
  if (bandTableLoaded) return bandTable;
  bandTableLoaded = true;
  try {
    const response = await fetch('data/scoring_bands.json');
    if (response.ok) bandTable = await response.json();
  } catch (error) {
    bandTable = null;
  }
  return bandTable;
}

function bandInterval(dimension, value) {
  if (typeof value !== 'number' || !isFinite(value)) return null;
  const bands = bandTable && bandTable.dimensionBands ? bandTable.dimensionBands[dimension] : null;
  if (!bands || !bands.points || bands.points.length === 0) return null;
  const points = bands.points;
  if (points.length === 1) return { lo: points[0][0], hi: points[0][0] };
  if (value <= points[0][0]) return { lo: points[0][0], hi: points[0][0] };
  for (let i = 0; i < points.length - 1; i += 1) {
    const current = points[i];
    const next = points[i + 1];
    if (current[0] <= value && value <= next[0]) return { lo: current[0], hi: next[0] };
  }
  const last = points[points.length - 1];
  return { lo: last[0], hi: last[0] };
}

function trimNumber(value) {
  return Number.isInteger(value) ? String(value) : value.toFixed(1);
}

/**
 * 一個維度的數值。
 *
 * 注意：API 的 dimension.value 目前只有 cooking_method 有值（web/adapter.py
 * 用 values.get(key) 取值，而營養值的 key 是 carbs_g / sugar_g / fiber_g），
 * 所以碳水／糖／纖維的數字只能從引擎給的 display（例如「87.8 g」）解析。
 * 這是展示層的暫時措施，adapter 修正後即可直接用 value。
 */
function numericValue(dim) {
  if (typeof dim.value === 'number' && isFinite(dim.value)) return dim.value;
  const match = /(-?\d+(?:\.\d+)?)\s*g/.exec(dim.display || '');
  return match ? Number(match[1]) : null;
}

/** 一個維度的呈現值：能換算成區間就用區間，否則用引擎給的字串。 */
function dimensionValue(dim) {
  const suffix = dim.display.indexOf('（代理值）') >= 0 ? '（代理值）'
    : (dim.display.indexOf('（推估）') >= 0 ? '（推估）' : '');
  const interval = bandInterval(dim.key, numericValue(dim));
  if (!interval) return dim.display;
  const range = interval.lo === interval.hi
    ? `約 ${trimNumber(interval.lo)} g`
    : `${trimNumber(interval.lo)}–${trimNumber(interval.hi)} g`;
  return `${range}${suffix}`;
}

/* --------------------------------------------------------------------------- *
 * 抽屜與底部 sheet（手機 App 版面）
 * --------------------------------------------------------------------------- */
function scrim() {
  return document.getElementById('scrim');
}

function openDrawer() {
  const drawer = document.getElementById('drawer');
  if (!drawer) return;
  drawer.classList.add('on');
  drawer.setAttribute('aria-hidden', 'false');
  const toggle = document.getElementById('drawer-toggle');
  if (toggle) toggle.setAttribute('aria-expanded', 'true');
  if (scrim()) scrim().classList.add('on');
}

function closeDrawer() {
  const drawer = document.getElementById('drawer');
  if (!drawer) return;
  drawer.classList.remove('on');
  drawer.setAttribute('aria-hidden', 'true');
  const toggle = document.getElementById('drawer-toggle');
  if (toggle) toggle.setAttribute('aria-expanded', 'false');
  if (scrim()) scrim().classList.remove('on');
}

function openSheet(id) {
  const sheet = document.getElementById(id);
  if (!sheet) return;
  closeDrawer();
  document.querySelectorAll('.sheet').forEach((el) => {
    el.classList.remove('on');
    el.setAttribute('aria-hidden', 'true');
  });
  sheet.classList.add('on');
  sheet.setAttribute('aria-hidden', 'false');
  if (scrim()) scrim().classList.add('on');
  document.querySelectorAll('[data-sheet]').forEach((el) => {
    el.setAttribute('aria-expanded', el.getAttribute('data-sheet') === id ? 'true' : 'false');
  });
}

function closeSheet() {
  document.querySelectorAll('.sheet').forEach((el) => {
    el.classList.remove('on');
    el.setAttribute('aria-hidden', 'true');
  });
  document.querySelectorAll('[data-sheet]').forEach((el) => el.setAttribute('aria-expanded', 'false'));
  if (scrim()) scrim().classList.remove('on');
}

function closeOverlays() {
  closeSheet();
  closeDrawer();
}

document.addEventListener('DOMContentLoaded', () => {
  setNav();
  const toggle = document.getElementById('drawer-toggle');
  if (toggle) {
    toggle.addEventListener('click', () => {
      const drawer = document.getElementById('drawer');
      if (drawer && drawer.classList.contains('on')) closeDrawer();
      else openDrawer();
    });
  }
  document.addEventListener('click', (event) => {
    const trigger = event.target.closest('[data-sheet]');
    if (trigger) {
      event.preventDefault();
      openSheet(trigger.getAttribute('data-sheet'));
      return;
    }
    if (event.target.closest('[data-close]')) {
      event.preventDefault();
      closeOverlays();
      return;
    }
    if (event.target.id === 'scrim') {
      closeOverlays();
    }
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') closeOverlays();
  });
});
