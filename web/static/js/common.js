/* 共用前端工具：燈號徽章、資料來源標記、頁面框架。 */

const LIGHT_TEXT = {
  suitable: '適合',
  caution: '留意',
  restrict: '少吃',
  insufficient: '資料不足',
};

function escapeHtml(value) {
  if (value === null || value === undefined) return '';
  return String(value).replace(/[&<>"']/g, (ch) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[ch]));
}

/** 燈號徽章：顏色 + 形狀 + 符號 + 文字（色盲可讀）。 */
function lightBadge(light, extraClass = '') {
  if (!light) return '';
  const key = light.key || 'insufficient';
  const label = light.label || LIGHT_TEXT[key] || key;
  const symbol = light.symbol || '?';
  const color = light.color || '#5f6672';
  const shape = light.shape || 'circle';
  const inner = shape === 'diamond' ? `<span>${escapeHtml(symbol)}</span>` : escapeHtml(symbol);
  return `<span class="light ${escapeHtml(extraClass)}" data-light="${escapeHtml(key)}">`
    + `<span class="dot ${escapeHtml(shape)}" style="background:${escapeHtml(color)}">${inner}</span>`
    + `<span class="light-text">${escapeHtml(label)}</span></span>`;
}

/** 營養欄位的來源／信心標記。每個營養數字都必須帶。 */
function sourceBadge(source, sourceLabel, confidence, confidenceLabel) {
  const parts = [];
  if (source) {
    parts.push(`<span class="badge badge-source">來源：${escapeHtml(sourceLabel || source)}</span>`);
  } else {
    parts.push('<span class="badge badge-source">來源：無來源</span>');
  }
  const cls = confidence === 'Measured' ? 'badge-measured'
    : confidence === 'Estimated' ? 'badge-estimated'
      : 'badge-unknown';
  parts.push(`<span class="badge ${cls}">信心：${escapeHtml(confidenceLabel || confidence || '未知')}</span>`);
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
  document.querySelectorAll('.nav a').forEach((link) => {
    const href = link.getAttribute('href');
    const active = href === path
      || (href === '/' && path === '/')
      || (href !== '/' && path.startsWith(href));
    link.classList.toggle('active', active);
  });
}

/**
 * 頁面頂部的聲明列：逐字顯示引擎的示範版聲明、權重版本／來源與評分引擎。
 * 權重是暫用值、資料是型別推論，這兩件事必須在畫面上說清楚。
 */
function renderBackendBanner(meta, targetId = 'backend-banner') {
  const el = document.getElementById(targetId);
  if (!el || !meta) return;
  const weights = meta.weights || {};
  const engine = meta.engine || {};
  el.className = 'banner banner-warn';
  el.innerHTML = `
    <div class="row" style="justify-content:space-between; align-items:flex-start">
      <span><strong>示範版聲明</strong>：${escapeHtml(meta.disclaimer || '')}</span>
      ${provisionalBadge()}
    </div>
    <div class="small" style="margin-top:6px">
      權重版本 <code class="mono">${escapeHtml(weights.version || '?')}</code>｜
      權重來源 <code class="mono">${escapeHtml(weights.source || '?')}</code>｜
      評分引擎 <code class="mono">src/nutriaccess</code>（${escapeHtml(engine.scoring_backend || '')}）｜
      設定檔 <code class="mono">${escapeHtml(engine.config_path || '')}</code>
    </div>`;
}

/** 燈號旁一律要看到的「暫用權重・未校準」標記。 */
function provisionalBadge() {
  return '<span class="badge badge-estimated">暫用權重・未校準</span>';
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

document.addEventListener('DOMContentLoaded', () => {
  setNav();
});
